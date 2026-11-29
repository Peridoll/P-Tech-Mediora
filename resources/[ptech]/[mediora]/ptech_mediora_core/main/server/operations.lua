local C = Config.Operations
local Core = MedioraCoreServer
local function fail(message) error({ userMessage=message }, 0) end
local function integer(n, minimum, maximum)
    return type(n)=='number' and n==n and n%1==0 and n>=minimum and n<=maximum
end
local function text(value, maximum, optional)
    if type(value)~='string' then if optional then return '' end; fail('入力内容を確認してください。') end
    value = value:match('^%s*(.-)%s*$')
    if (not optional and value=='') or not utf8.len(value) or utf8.len(value)>maximum then fail('入力内容の長さを確認してください。') end
    return value
end
local function name(data)
    local info=data.charinfo or {}
    return ((info.firstname or '')..' '..(info.lastname or '')):match('^%s*(.-)%s*$')
end
local function access(source)
    local player=exports.qbx_core:GetPlayer(source)
    local data=player and player.PlayerData
    if not data or not data.job or not C.jobs[data.job.name] or (exports.ox_inventory:GetItemCount(source,Config.Tablet.item) or 0)<1 then
        fail('医療端末とEMSへの所属が必要です。')
    end
    if not Core.ready() then fail('DBを準備中です。しばらくしてから更新してください。') end
    return data,player
end
local function samePlayer(source,cid)
    local data,player=access(source)
    if data.citizenid~=cid then fail('プレイヤーが切り替わりました。開き直してください。') end
    return data,player
end
local function review(data) return (tonumber(data.job.grade.level) or -1)>=C.reviewMinGrade end
local function manager(data) return (tonumber(data.job.grade.level) or -1)>=C.bonusMinGrade end
local function period(req)
    if not integer(req.startAt,0,os.time()) or not integer(req.endAt,1,os.time()+60) or req.startAt>=req.endAt then
        fail('集計期間を確認してください。終了は開始より後で、未来日時は指定できません。')
    end
    return req.startAt,req.endAt
end
local function history(row, action, actor)
    local ok, entries=pcall(json.decode,row.history or '[]')
    if not ok or type(entries)~='table' then fail('申請履歴を確認できません。管理者に連絡してください。') end
    entries[#entries+1]={at=os.time(),action=action,actor=actor}
    return json.encode(entries)
end
local function route(routeName,fn)
    lib.callback.register('ptech_mediora_core:'..routeName,function(source,req)
        local ok,result=pcall(function()
            local live,player=access(source)
            local data={citizenid=live.citizenid,source=live.source,charinfo=live.charinfo,job={name=live.job.name,onduty=live.job.onduty,grade={level=live.job.grade.level}}}
            local result=fn(source,type(req)=='table' and req or {},data,player)
            local current=samePlayer(source,data.citizenid)
            if current.job.name~=data.job.name or current.job.grade.level~=data.job.grade.level then fail('所属・階級が変わりました。画面を開き直してください。') end
            return result
        end)
        if not ok then
            local message=type(result)=='table' and result.userMessage or nil
            if not message then print(('[ptech_mediora_core] %s failed: %s'):format(routeName,tostring(result))) end
            return {ok=false,error=message or '保存処理でエラーが発生しました。管理者に連絡してください。'}
        end
        return result
    end)
end
local function listExpenses(data)
    local rows
    if review(data) then rows=MySQL.query.await('SELECT * FROM ptech_mediora_core_expenses WHERE job=? AND (citizenid=? OR state=?) ORDER BY id DESC LIMIT 500',{data.job.name,data.citizenid,'pending'})
    else rows=MySQL.query.await('SELECT * FROM ptech_mediora_core_expenses WHERE job=? AND citizenid=? ORDER BY id DESC LIMIT 500',{data.job.name,data.citizenid}) end
    for _,row in ipairs(rows or {}) do
        row.id=tonumber(row.id);row.amount=tonumber(row.amount);row.occurred_at=tonumber(row.occurred_at)
        row.revision=tonumber(row.revision)
        local ok,entries=pcall(json.decode,row.history);row.history=ok and entries or {}
    end
    return {ok=true,records=rows or {},citizenid=data.citizenid,reviewer=review(data),manager=manager(data),crimes=C.crimes,scales=C.scales}
end
route('tabletExpenses',function(_,_,data) return listExpenses(data) end)

local function expenseValues(req)
    local category=req.category
    if category~='incident' and category~='vehicle' and category~='other' then fail('申請区分を選択してください。') end
    local values={category=category,body=text(req.body,2000),vehicle='',crime='',scale='',metric=''}
    if not integer(req.occurredAt,1,os.time()+60) then fail('発生日時を確認してください。') end
    values.occurredAt=req.occurredAt
    if category=='incident' then
        local scale=type(req.scale)=='string' and C.scales[req.scale]
        if not scale then fail('事件の規模を選択してください。') end
        values.scale=req.scale;values.title=scale.label;values.amount=scale.amount;values.metric='incident_'..req.scale
    else
        values.title=text(req.title,120)
        if category=='vehicle' then
            values.vehicle=text(req.vehicle,120)
            if req.workKind~='maintenance' and req.workKind~='refuel' then fail('整備・給油の作業種別を選択してください。') end
            values.metric=req.workKind
        end
        if not integer(req.amount,1,C.maxAmount) then fail('申請金額を確認してください。') end
        values.amount=req.amount
    end
    return values
end
route('tabletExpenseSave',function(source,req,data)
    local v=expenseValues(req)
    local id=req.id
    if id~=nil and not integer(id,1,9007199254740991) then fail('申請IDを確認してください。') end
    local success,result=Core.lock('expense:'..(id or data.citizenid),function()
        local current=samePlayer(source,data.citizenid)
        if current.job.name~=data.job.name then fail('所属が変わりました。') end
        if id then
            local row=MySQL.single.await('SELECT * FROM ptech_mediora_core_expenses WHERE id=? AND citizenid=? AND job=?',{id,data.citizenid,data.job.name})
            if not row or row.state~='returned' or tonumber(row.revision)~=req.revision then fail('申請が更新されています。更新して確認してください。') end
            local updated=MySQL.update.await([[UPDATE ptech_mediora_core_expenses SET category=?,title=?,crime=?,scale=?,vehicle=?,occurred_at=?,body=?,amount=?,metric=?,state='pending',reason=NULL,history=?,revision=revision+1 WHERE id=? AND state='returned' AND revision=?]],
                {v.category,v.title,v.crime,v.scale,v.vehicle,v.occurredAt,v.body,v.amount,v.metric,history(row,'修正して再申請',data.citizenid),id,req.revision})
            if updated~=1 then fail('再申請できませんでした。更新してください。') end
        else
            id=MySQL.insert.await([[INSERT INTO ptech_mediora_core_expenses (citizenid,job,name,category,title,crime,scale,vehicle,occurred_at,body,amount,metric,history) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)]],
                {data.citizenid,data.job.name,name(data),v.category,v.title,v.crime,v.scale,v.vehicle,v.occurredAt,v.body,v.amount,v.metric,json.encode({{at=os.time(),action='申請を提出',actor=data.citizenid}})})
            if not id then fail('申請を保存できませんでした。') end
        end
        return true,{ok=true,id=id}
    end)
    if not success then fail(result or '保存に失敗しました。') end
    return result
end)
route('tabletExpenseAction',function(source,req,data)
    if not integer(req.id,1,9007199254740991) then fail('申請IDを確認してください。') end
    local ok,result=Core.lock('expense:'..req.id,function()
        local row=MySQL.single.await('SELECT * FROM ptech_mediora_core_expenses WHERE id=? AND job=?',{req.id,data.job.name})
        local current=samePlayer(source,data.citizenid)
        if not row or tonumber(row.revision)~=req.revision or current.job.name~=row.job then fail('申請が更新されています。更新してください。') end
        local nextState,reason,action
        if req.action=='withdraw' then
            if row.citizenid~=data.citizenid or (row.state~='pending' and row.state~='returned') then fail('取下げできません。') end
            nextState='withdrawn';action='本人が取下げ'
        else
            if not review(current) or row.citizenid==data.citizenid or row.state~='pending' then fail('他の隊員の審査待ち申請のみ審査できます。') end
            if req.action=='approve' then nextState='approved';action='承認'
            elseif req.action=='return' then nextState='returned';reason=text(req.reason,1000);action='差戻し：'..reason
            else fail('操作を確認してください。') end
        end
        local queries={{query='UPDATE ptech_mediora_core_expenses SET state=?,reason=?,history=?,revision=revision+1 WHERE id=?',values={nextState,reason or '',history(row,action,data.citizenid),req.id}}}
        -- 事件対応の実績は審査で認められた時に1回記録する。
        if nextState=='approved' and row.metric~='' then
            local metric=row.metric
            queries[#queries+1]={query='INSERT INTO ptech_mediora_core_activity_log (citizenid,job,metric_key,amount,source_resource,reason) VALUES (?,?,?,?,?,?)',values={row.citizenid,row.job,metric,1,'ptech_mediora_core','経費承認 #'..req.id}}
            queries[#queries+1]={query='INSERT INTO ptech_mediora_core_activity_stats (citizenid,metric_key,total) VALUES (?,?,1) ON DUPLICATE KEY UPDATE total=total+1',values={row.citizenid,metric}}
        end
        if nextState=='approved' and row.metric~='' then
            local granted,reason=Core.lock(row.citizenid,function()
                local points=row.category=='incident' and C.scales[row.scale].points or C.points[row.metric]
                local account=MySQL.single.await('SELECT mp_balance FROM ptech_mediora_core_accounts WHERE citizenid=?',{row.citizenid})
                queries[#queries+1]={query='INSERT INTO ptech_mediora_core_accounts (citizenid,mp_balance,mp_earned) VALUES (?,?,?) ON DUPLICATE KEY UPDATE mp_balance=mp_balance+VALUES(mp_balance),mp_earned=mp_earned+VALUES(mp_earned)',values={row.citizenid,points,points}}
                queries[#queries+1]={query='INSERT INTO ptech_mediora_core_point_log (citizenid,delta,balance_after,action,source_resource,reason,actor_citizenid) VALUES (?,?,?,?,?,?,?)',values={row.citizenid,points,(account and tonumber(account.mp_balance) or 0)+points,'grant','ptech_mediora_core','業務経費承認 #'..req.id,data.citizenid}}
                local checker=samePlayer(source,data.citizenid)
                if not review(checker) or checker.job.name~=row.job then fail('審査権限が変わりました。') end
                return MySQL.transaction.await(queries)==true
            end)
            if not granted then fail(reason or '審査結果を保存できませんでした。') end
        else
            local checker=samePlayer(source,data.citizenid)
            if checker.job.name~=row.job or (nextState~='withdrawn' and not review(checker)) then fail('審査権限が変わりました。') end
            if not MySQL.transaction.await(queries) then fail('審査結果を保存できませんでした。') end
        end
        return true,{ok=true}
    end)
    if not ok then fail(result or '操作を保存できませんでした。') end
    return result
end)

-- 残高下限をSQLで保護する。銀行のRemoveMoneyは残高下限を確認しないため利用しない。
-- 個人口座の入金はQbox APIを使用し、オンラインのメモリーと整合させる。
local function payout(source,data,kind,id)
    local tableName=kind=='expense' and 'ptech_mediora_core_expenses' or 'ptech_mediora_core_bonus_awards'
    local reference=kind..':'..id
    local ok,result=Core.lock('finance:'..data.job.name,function()
        local current,player=samePlayer(source,data.citizenid)
        if current.job.name~=data.job.name then fail('所属が変わりました。') end
        if GetResourceState(C.bankingResource)~='started' then fail('病院口座を利用できません。') end
        local row=MySQL.single.await('SELECT * FROM '..tableName..' WHERE id=? AND citizenid=? AND job=?',{id,data.citizenid,data.job.name})
        if not row or row.state~='approved' or not integer(tonumber(row.amount),1,C.maxAmount) then fail('受取待ちの対象を選択してください。') end
        local count=MySQL.scalar.await('SELECT COUNT(*) FROM okokbanking_societies WHERE society=?',{C.society})
        if tonumber(count)~=1 then fail('病院口座を一意に確認できません。設定を確認してください。') end
        -- 一度処理を開始した支払は、途中結果不明のまま自動再実行しない。
        local reserved=MySQL.transaction.await({
            {query='UPDATE '..tableName.." SET state='paying' WHERE id=? AND state='approved'",values={id}},
            {query="INSERT INTO ptech_mediora_core_payouts (reference,citizenid,job,amount,stage) VALUES (?,?,?,?,'prepared')",values={reference,data.citizenid,data.job.name,row.amount}},
        })
        if not reserved then fail('受取を開始できませんでした。更新してください。') end
        local debitOk,debit=pcall(MySQL.update.await,'UPDATE okokbanking_societies SET value=value-? WHERE society=? AND value>=?',{row.amount,C.society,row.amount})
        if not debitOk then fail('引落結果が不明です。管理者による支払記録の確認が必要です。') end
        if debit~=1 then
            if not MySQL.transaction.await({
                {query='UPDATE '..tableName.." SET state='approved' WHERE id=?",values={id}},
                {query='DELETE FROM ptech_mediora_core_payouts WHERE reference=?',values={reference}},
            }) then fail('残高不足・受取状態の復元未確認です。管理者に連絡してください。') end
            fail('病院口座の残高が不足しています。')
        end
        MySQL.update.await("UPDATE ptech_mediora_core_payouts SET stage='debited' WHERE reference=?",{reference})
        local stillOnline=exports.qbx_core:GetPlayer(source)
        if not stillOnline or stillOnline.PlayerData.citizenid~=data.citizenid then fail('切断のため入金できませんでした。管理者が支払記録を確認してください。') end
        local creditOk,credited=pcall(stillOnline.Functions.AddMoney,'bank',tonumber(row.amount),'mediora-'..reference)
        if not creditOk or credited~=true then
            -- AddMoney例外時は入金済みの可能性を否定できないので、自動返金・再支払をしない。
            fail('入金結果を確認できません。管理者が支払記録を確認してください。')
        end
        MySQL.update.await("UPDATE ptech_mediora_core_payouts SET stage='credited' WHERE reference=?",{reference})
        local queries={
            {query='UPDATE '..tableName.." SET state='paid' WHERE id=?",values={id}},
            {query="UPDATE ptech_mediora_core_payouts SET stage='settled' WHERE reference=?",values={reference}},
        }
        if kind=='expense' then queries[1]={query="UPDATE ptech_mediora_core_expenses SET state='paid',revision=revision+1,history=? WHERE id=?",values={history(row,'本人が受取',data.citizenid),id}} end
        if not MySQL.transaction.await(queries) then fail('入金後の記録更新が未確認です。再送金せず管理者へ連絡してください。') end
        return true,{ok=true,amount=tonumber(row.amount)}
    end)
    if not ok then fail(result or '精算に失敗しました。') end
    return result
end
route('tabletReceive',function(source,req,data)
    if req.kind~='expense' and req.kind~='bonus' then fail('受取区分を確認してください。') end
    if not integer(req.id,1,9007199254740991) then fail('受取IDを確認してください。') end
    return payout(source,data,req.kind,req.id)
end)

local function workTotals(job,cid,startAt,endAt)
    local where=cid and ' AND citizenid=?' or ''
    local params={endAt,startAt,job,endAt,startAt}
    if cid then params[#params+1]=cid end
    local duty=MySQL.query.await([[SELECT citizenid,SUM(LEAST(ended_at,?)-GREATEST(started_at,?)) AS seconds FROM ptech_mediora_core_duty_log
        WHERE job=? AND started_at<? AND ended_at>?]]..where..' GROUP BY citizenid',params) or {}
    local actParams={job,startAt,endAt};if cid then actParams[#actParams+1]=cid end
    local logs=MySQL.query.await([[SELECT citizenid,metric_key,SUM(amount) AS amount FROM ptech_mediora_core_activity_log
        WHERE job=? AND created_at>=FROM_UNIXTIME(?) AND created_at<FROM_UNIXTIME(?)]]..where..' GROUP BY citizenid,metric_key',actParams) or {}
    local totals={}
    local function get(id)
        if not totals[id] then totals[id]={citizenid=id,seconds=0,points=0,activities={}} end
        return totals[id]
    end
    for _,row in ipairs(duty) do local item=get(row.citizenid);item.seconds=tonumber(row.seconds) or 0;item.points=math.floor(item.seconds/600) end
    for _,row in ipairs(logs) do
        local item=get(row.citizenid);local amount=tonumber(row.amount) or 0
        item.activities[row.metric_key]=amount
        local scale=row.metric_key:match('^incident_(.+)$')
        local weight=scale and C.scales[scale] and C.scales[scale].points or C.points[row.metric_key] or 0
        item.points=item.points+amount*weight
    end
    return totals
end
route('tabletWork',function(source,req,data)
    local startAt,endAt=period(req)
    Core.flushDuty()
    local current=samePlayer(source,data.citizenid)
    local all=req.all==true and manager(current)
    local totals=workTotals(data.job.name,not all and data.citizenid or nil,startAt,endAt)
    local rows={}
    for cid,item in pairs(totals) do
        local online=exports.qbx_core:GetPlayerByCitizenId(cid)
        local player=online or exports.qbx_core:GetOfflinePlayer(cid)
        item.name=player and name(player.PlayerData) or cid
        rows[#rows+1]=item
    end
    table.sort(rows,function(a,b)return a.citizenid<b.citizenid end)
    local profile=exports.ptech_mediora_core:GetProfile(source)
    local segments=MySQL.query.await('SELECT started_at,ended_at,seconds FROM ptech_mediora_core_duty_log WHERE citizenid=? AND job=? AND started_at<? AND ended_at>? ORDER BY started_at DESC LIMIT 200',{data.citizenid,data.job.name,endAt,startAt}) or {}
    local pointLog=MySQL.query.await('SELECT delta,balance_after,reason,UNIX_TIMESTAMP(created_at) AS at FROM ptech_mediora_core_point_log WHERE citizenid=? ORDER BY id DESC LIMIT 200',{data.citizenid}) or {}
    return {ok=true,rows=rows,segments=segments,profile=profile,pointLog=pointLog,manager=manager(current)}
end)

local function bonusPreview(data,req)
    if not manager(data) then fail('ボーナスの管理権限がありません。') end
    if C.bonusRecipients~='active' then fail('固定額の配分対象が未確定のため、ボーナス計算・確定は停止中です。') end
    local startAt,endAt=period(req)
    if not integer(req.fixed,0,C.maxAmount) or not integer(req.pool,0,C.maxAmount) then fail('固定額と按分原資を確認してください。') end
    if tonumber(MySQL.scalar.await('SELECT COUNT(*) FROM ptech_mediora_core_bonus_batches WHERE job=? AND started_at<? AND ended_at>?',{data.job.name,endAt,startAt}))>0 then fail('確定済みの集計期間と重複しています。') end
    if tonumber(MySQL.scalar.await("SELECT COUNT(*) FROM ptech_mediora_core_bonus_awards WHERE job=? AND state='paying'",{data.job.name}))>0 then fail('支払結果の確認が必要なボーナスがあります。管理者へ連絡してください。') end
    local totals=workTotals(data.job.name,nil,startAt,endAt)
    local carry=MySQL.query.await("SELECT citizenid,SUM(amount) AS amount FROM ptech_mediora_core_bonus_awards WHERE job=? AND state='approved' GROUP BY citizenid",{data.job.name}) or {}
    for _,row in ipairs(carry) do
        if not totals[row.citizenid] then totals[row.citizenid]={citizenid=row.citizenid,seconds=0,points=0,activities={},carryOnly=true} end
        totals[row.citizenid].carry=tonumber(row.amount)
    end
    local rows,totalPoints={},0
    for cid,item in pairs(totals) do
        local player=exports.qbx_core:GetPlayerByCitizenId(cid) or exports.qbx_core:GetOfflinePlayer(cid)
        item.name=player and name(player.PlayerData) or cid
        item.fixed=item.carryOnly and 0 or req.fixed;item.carry=item.carry or 0
        totalPoints=totalPoints+item.points;rows[#rows+1]=item
    end
    if #rows==0 then fail('対象期間の勤務・実績と繰越対象がありません。') end
    if req.pool>0 and totalPoints<=0 then fail('按分対象のポイントがありません。') end
    local distributed=0
    for _,row in ipairs(rows) do
        local raw=totalPoints>0 and req.pool*row.points/totalPoints or 0
        row.share=math.floor(raw);row.remainder=raw-row.share;distributed=distributed+row.share
    end
    table.sort(rows,function(a,b)if a.remainder~=b.remainder then return a.remainder>b.remainder end;return a.citizenid<b.citizenid end)
    for i=1,req.pool-distributed do rows[i].share=rows[i].share+1 end
    table.sort(rows,function(a,b)return a.citizenid<b.citizenid end)
    local total=0;local fingerprint={tostring(startAt),tostring(endAt),tostring(req.fixed),tostring(req.pool)}
    for _,row in ipairs(rows) do
        row.amount=row.fixed+row.share+row.carry;total=total+row.amount
        fingerprint[#fingerprint+1]=table.concat({row.citizenid,row.seconds,row.points,row.amount,row.carry},':')
    end
    if total>C.maxAmount then fail('配分合計が上限を超えています。') end
    return {ok=true,rows=rows,total=total,points=totalPoints,fingerprint=table.concat(fingerprint,'|')}
end
route('tabletBonusPreview',function(source,req,data)
    Core.flushDuty();data=samePlayer(source,data.citizenid)
    return bonusPreview(data,req)
end)
route('tabletBonusConfirm',function(source,req,data)
    local ok,result=Core.lock('finance:'..data.job.name,function()
        local current=samePlayer(source,data.citizenid)
        if current.job.name~=data.job.name then fail('所属が変わりました。') end
        Core.flushDuty()
        local preview=bonusPreview(current,req)
        if preview.fingerprint~=req.fingerprint then fail('集計結果が変わりました。再計算して確認してください。') end
        local batch=MySQL.scalar.await('SELECT UUID()')
        local queries={
            {query='INSERT INTO ptech_mediora_core_bonus_batches (id,job,started_at,ended_at,fixed_amount,pool,actor) VALUES (?,?,?,?,?,?,?)',values={batch,data.job.name,req.startAt,req.endAt,req.fixed,req.pool,data.citizenid}},
            {query="UPDATE ptech_mediora_core_bonus_awards SET state='carried' WHERE job=? AND state='approved'",values={data.job.name}},
        }
        for _,row in ipairs(preview.rows) do
            if row.amount>0 then queries[#queries+1]={query='INSERT INTO ptech_mediora_core_bonus_awards (batch,citizenid,job,name,points,fixed_amount,share,carry,amount) VALUES (?,?,?,?,?,?,?,?,?)',values={batch,row.citizenid,data.job.name,row.name,row.points,row.fixed,row.share,row.carry,row.amount}} end
        end
        local checker=samePlayer(source,data.citizenid)
        if not manager(checker) or checker.job.name~=data.job.name then fail('ボーナスの管理権限が変わりました。') end
        if not MySQL.transaction.await(queries) then fail('ボーナスを確定できませんでした。') end
        return true,{ok=true,batch=batch}
    end)
    if not ok then fail(result or 'ボーナスを確定できませんでした。') end
    return result
end)
route('tabletBonus',function(_,_,data)
    local awards=MySQL.query.await('SELECT a.*,b.started_at,b.ended_at FROM ptech_mediora_core_bonus_awards a JOIN ptech_mediora_core_bonus_batches b ON b.id=a.batch WHERE a.citizenid=? AND a.job=? ORDER BY a.id DESC LIMIT 200',{data.citizenid,data.job.name}) or {}
    local batches=manager(data) and MySQL.query.await('SELECT * FROM ptech_mediora_core_bonus_batches WHERE job=? ORDER BY created_at DESC LIMIT 100',{data.job.name}) or {}
    return {ok=true,awards=awards,batches=batches,manager=manager(data)}
end)
route('tabletIncidents',function(_,_,data)
    if GetResourceState(C.radioResource)~='started' then fail('無線リソースが停止中です。') end
    local ok,channels=pcall(function()return exports[C.radioResource]:getMedioraChannels(data.source)end)
    if not ok or type(channels)~='table' then fail('nova-radioのMediora連携コードを導入してください。') end
    local rows={}
    for _,channel in ipairs(channels) do
        local freq=tonumber(channel.freq)
        if freq and freq>=1 and freq<21 then
            local allowed=channel.allowed~=false and (math.floor(freq)==math.floor(C.emsFrequency) or (math.floor(freq)>=C.policeMinFrequency and math.floor(freq)<=C.policeMaxFrequency))
            local row={freq=freq,title=channel.title or '名称未設定',locked=channel.locked==true,active=#(channel.members or {})>0,count=#(channel.members or {}),restricted=channel.restricted==true,joinable=allowed,pd={},ems={}}
            for _,member in ipairs(channel.members or {}) do
                local player=exports.qbx_core:GetPlayer(tonumber(member.id))
                local job=player and player.PlayerData.job
                local group=job and (job.name=='police' and row.pd or C.jobs[job.name] and row.ems)
                if group then group[#group+1]={id=member.id,name=member.name or name(player.PlayerData)} end
            end
            rows[#rows+1]=row
        end
    end
    table.sort(rows,function(a,b)return a.freq<b.freq end)
    return {ok=true,channels=rows,emsFrequency=C.emsFrequency}
end)
route('tabletIncidentAccess',function(_,req,data)
    if data.job.onduty~=true then fail('勤務中のみ無線に参加できます。') end
    local freq=tonumber(req.freq)
    if not freq or freq~=freq or freq<=0 or freq>=1000 or math.abs(freq*100-math.floor(freq*100+0.5))>0.00001 then fail('周波数を確認してください。') end
    if math.floor(freq)~=math.floor(C.emsFrequency) and (math.floor(freq)<C.policeMinFrequency or math.floor(freq)>C.policeMaxFrequency) then fail('接続できる無線帯ではありません。') end
    return {ok=true}
end)

-- 他モジュールの検証済み業務完了からだけ呼ぶサーバーexport。ネットイベントは公開しない。
exports('RecordWork',function(source,metric,amount,reason,expectedCitizenid,pointsOverride)
    if not Core.ready() or not C.points[metric] or not integer(amount,1,1000) then return false,'invalid_activity' end
    local player=exports.qbx_core:GetPlayer(source)
    local data=player and player.PlayerData
    if not data or not data.job or not C.jobs[data.job.name] or data.job.onduty~=true
        or (expectedCitizenid and expectedCitizenid~=data.citizenid) then return false,'not_on_duty' end
    local points=pointsOverride or C.points[metric]*amount
    if not integer(points,0,Config.Points.maxChangePerTransaction) then return false,'invalid_points' end
    return Core.lock(data.citizenid,function()
        local online=exports.qbx_core:GetPlayer(source)
        if not online or online.PlayerData.citizenid~=data.citizenid then return false,'player_changed' end
        local row=MySQL.single.await('SELECT mp_balance FROM ptech_mediora_core_accounts WHERE citizenid=?',{data.citizenid})
        local queries={
            {query='INSERT INTO ptech_mediora_core_activity_log (citizenid,job,metric_key,amount,source_resource,reason) VALUES (?,?,?,?,?,?)',values={data.citizenid,data.job.name,metric,amount,GetInvokingResource() or 'work',reason or metric}},
            {query='INSERT INTO ptech_mediora_core_activity_stats (citizenid,metric_key,total) VALUES (?,?,?) ON DUPLICATE KEY UPDATE total=total+VALUES(total)',values={data.citizenid,metric,amount}},
            {query='INSERT INTO ptech_mediora_core_accounts (citizenid,mp_balance,mp_earned) VALUES (?,?,?) ON DUPLICATE KEY UPDATE mp_balance=mp_balance+VALUES(mp_balance),mp_earned=mp_earned+VALUES(mp_earned)',values={data.citizenid,points,points}},
        }
        if points>0 then queries[#queries+1]={
            query='INSERT INTO ptech_mediora_core_point_log (citizenid,delta,balance_after,action,source_resource,reason) VALUES (?,?,?,?,?,?)',
            values={data.citizenid,points,(row and tonumber(row.mp_balance) or 0)+points,'grant',GetInvokingResource() or 'work',reason or metric},
        } end
        return MySQL.transaction.await(queries)==true
    end)
end)
