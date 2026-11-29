-- EMSの未請求差額を即時現金支給。旧請求の支払後分配は既存台帳だけ維持する。
MedicalEmsBilling = {}
local B, C = MedicalEmsBilling, Config.EmsBilling
local ready, settling = false, false
local tag = '[MEDIORA_CASH_V1]'
local function db(method, ...) return exports.oxmysql[method](exports.oxmysql, ...) end
local function integer(n) return type(n)=='number' and n==n and n%1==0 and n>=0 and n<math.huge end
local function adapter()
    if GetResourceState('okokBilling')~='started' then return false end
    local ok, info=pcall(function() return exports.okokBilling:medioraEmsAdapter() end)
    return ok and type(info)=='table' and info.version==1 and info.fullSocietyDeposit==true
end
function B.available()
    return ready and GetResourceState('okokBilling')=='started' and GetResourceState('qbx_core')=='started'
end
function B.split(total,reviveAmount,revives,percent)
    if not integer(total) or total<1 or total>100000000 or not integer(reviveAmount)
        or reviveAmount>total or not integer(revives) or revives>100
        or (revives==0 and reviveAmount~=0) then return nil,'請求内訳が無効です' end
    local treatment=total-reviveAmount
    local charged=Medical.emsInvoiceAmount(total,percent)
    return {treatment=treatment,revive=reviveAmount,revives=revives,payout=total-charged,retained=charged}
end
-- UTC秒で計算し、ホストのタイムゾーンに依存せず日付を区切る。
function B.ticketDayStart(now)
    local ticket=C.Ticket
    local shift=(ticket.TimeZoneOffsetHours-ticket.DayResetHour)*3600
    return math.floor((now+shift)/86400)*86400-shift
end
local expiryNotices={}
function B.ticketPercent(target,patientId,notifyExpired)
    local ticket=C.Ticket
    if not ticket then return C.InvoicePercent or 100 end
    if GetResourceState('ox_inventory')~='started' then error('半額券の所持を確認できません') end
    local function count()
        local player=exports.qbx_core:GetPlayer(target)
        if not player or player.PlayerData.citizenid~=patientId then error('対象患者が変わりました') end
        local value=exports.ox_inventory:Search(target,'count',ticket.Item)
        if not integer(value) then error('半額券の所持を確認できません') end
        return value
    end
    if count()==0 then return C.InvoicePercent or 100 end
    local jobs,marks={},{}
    for job,enabled in pairs(C.Jobs) do
        if enabled then jobs[#jobs+1]=job;marks[#marks+1]='?' end
    end
    if #jobs==0 then error('医療費請求の組織が未設定です') end
    local args={patientId};for _,job in ipairs(jobs) do args[#args+1]=job end
    local history=db('single_async',[[SELECT MIN(UNIX_TIMESTAMP(sent_date)) AS first_billed_at
        FROM okokbilling WHERE receiver_identifier=?
        AND ((item IN ('医療費','治療費') AND society IN (]]..table.concat(marks,',')..")) OR item='個人医療費')",args)
    if not history then error('治療請求履歴を確認できません') end
    -- 未請求の診察も初日の手掛かりにする。保存済みカルテの発行日は更新しない。
    local charts=db('single_async',[[SELECT MIN(issued_at) AS first_chart_at
        FROM mediora_medical_charts WHERE patient_id=?]],{patientId})
    if not charts then error('カルテ履歴を確認できません') end
    local dayStart=B.ticketDayStart(os.time())
    local expired=(history.first_billed_at and tonumber(history.first_billed_at)<dayStart)
        or (charts.first_chart_at and tonumber(charts.first_chart_at)<dayStart)
    local held=count() -- DB待機中の切断・キャラ変更・券の移動を再確認。
    if expired then
        if notifyExpired and held>0 and expiryNotices[patientId]~=dayStart then
            TriggerClientEvent('ox_lib:notify',target,{title='治療半額券',
                description='治療半額券は有効期限切れのようだ',type='inform'})
            expiryNotices[patientId]=dayStart
        end
        return C.InvoicePercent or 100
    end
    return held>0 and ticket.InvoicePercent or (C.InvoicePercent or 100)
end
CreateThread(function()
    local ok,err=pcall(function()
        db('query_async',[[CREATE TABLE IF NOT EXISTS pmediora_ems_billing (
            request_token CHAR(64) NOT NULL PRIMARY KEY, invoice_id INT NOT NULL UNIQUE,
            chart_id VARCHAR(80) NOT NULL, doctor_id VARCHAR(64) NOT NULL, patient_id VARCHAR(64) NOT NULL,
            society VARCHAR(255) NOT NULL, amount INT NOT NULL, treatment_amount INT NOT NULL,
            revive_amount INT NOT NULL, revive_count INT NOT NULL, payout_amount INT NOT NULL,
            status VARCHAR(20) NOT NULL DEFAULT 'waiting', payment_confirmed TINYINT NOT NULL DEFAULT 0,
            created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP, payment_at VARCHAR(255) NULL,
            payout_at DATETIME NULL, payer_id VARCHAR(64) NULL, INDEX ems_payout_queue(status)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
        db('query_async',[[CREATE TABLE IF NOT EXISTS pmediora_ems_billing_events (
            chart_id VARCHAR(80) NOT NULL,event_id INT NOT NULL,request_token CHAR(64) NOT NULL,
            PRIMARY KEY(chart_id,event_id),INDEX ems_invoice_events(request_token)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
        db('query_async', 'ALTER TABLE pmediora_ems_billing ADD COLUMN IF NOT EXISTS payer_id VARCHAR(64) NULL')
        -- payingはQboxへ入金済みの可能性がある。再起動後は再支給せず確認待ちにする。
        db('update_async',"UPDATE pmediora_ems_billing SET status='review' WHERE status IN ('paying','cash_paying')")
        ready=true
    end)
    if not ok then print('[EMS Billing] database init failed: '..tostring(err)) end
end)
local function shortened(value)
    while #value>255 do value=value:sub(1,(utf8.offset(value,-1) or #value)-1) end
    return value
end
-- 現金支給は病院口座からの引落・患者の支払いを待たない。
-- SQLの状態遷移で一度だけ支給し、結果不明の送金は自動再送しない。
local function payCash(row)
    local claimed=db('update_async',"UPDATE pmediora_ems_billing SET status='cash_paying' WHERE request_token=? AND status='cash_waiting'",{row.request_token})
    if claimed~=1 then return end
    local ok,paid=pcall(function()
        if row.payout_amount==0 then return true end
        local added=exports.qbx_core:AddMoney(row.doctor_id,'cash',row.payout_amount,'mediora-ems-cash:'..row.invoice_id)
        if added==true then
            local player=exports.qbx_core:GetPlayerByCitizenId(row.doctor_id)
            if player then exports.qbx_core:Save(player.PlayerData.source) end
        end
        return added
    end)
    local status=ok and paid==true and 'cash_paid' or ok and paid==false and 'cash_waiting' or 'cash_review'
    db('update_async',"UPDATE pmediora_ems_billing SET status=?,payout_at=IF(?='cash_paid',CURRENT_TIMESTAMP(),payout_at) WHERE request_token=? AND status='cash_paying'",{status,status,row.request_token})
    local player=exports.qbx_core:GetPlayerByCitizenId(row.doctor_id)
    if player then
        TriggerClientEvent('ox_lib:notify',player.PlayerData.source,{title='EMS診療報酬',
            description=status=='cash_paid' and ('請求しなかった分の%d円を現金で受け取りました'):format(row.payout_amount)
                or '請求は発行済みです。現金支給を保留しました。管理者へ確認してください。',
            type=status=='cash_paid' and 'success' or 'error'})
    end
    if status=='cash_review' then print('[EMS Billing] cash payout requires review: '..row.invoice_id..' '..tostring(paid)) end
end
local function settleCash(invoiceId)
    local rows=db('query_async',[[SELECT * FROM pmediora_ems_billing
        WHERE status='cash_waiting' AND (?=0 OR invoice_id=?) ORDER BY created_at LIMIT 50]],{invoiceId or 0,invoiceId or 0}) or {}
    for _,row in ipairs(rows) do payCash(row) end
end
B.settleCash=settleCash
local function createInvoice(data)
    if not B.available() then error('EMS請求のデータベースまたはQboxの準備ができていません') end
    if not C.Jobs[data.society] then error('EMSの入金先JOBが設定されていません') end
    local split,err=B.split(data.amount,data.reviveAmount,data.revives)
    if not split then error(err) end
    local ids={}
    for _,event in ipairs(data.events) do
        if not integer(event.id) or event.id<1 or event.actorId~=data.doctor then error('処置履歴が無効です') end
        ids[#ids+1]=event.id
    end
    if #ids==0 then error('未請求の履歴がありません') end
    table.sort(ids)
    local token=db('scalar_async','SELECT SHA2(?,256)',{data.chart..':'..data.doctor..':'..table.concat(ids,',')})
    if type(token)~='string' or #token~=64 then error('請求識別子を作成できません') end
    local existing=db('single_async','SELECT invoice_id,amount,treatment_amount,revive_amount,patient_id,payer_id FROM pmediora_ems_billing WHERE request_token=?',{token})
    if existing then
        if existing.treatment_amount+existing.revive_amount~=data.amount or existing.revive_amount~=data.reviveAmount then error('保存済みの請求と金額が異なります') end
        if (existing.payer_id or existing.patient_id)~=(data.payer or data.patient) then error('発行済み請求の送信先は変更できません') end
        local ok,err=pcall(settleCash,existing.invoice_id)
        if not ok then print('[EMS Billing] cash settlement failed: '..tostring(err)) end
        return existing.invoice_id,existing.amount
    end
    local accounts=db('query_async','SELECT society FROM okokbanking_societies WHERE society=?',{data.society}) or {}
    if #accounts~=1 then error('EMS組織口座を一意に確認できません') end
    local percent=B.ticketPercent(data.target,data.patient,true)
    split,err=B.split(data.amount,data.reviveAmount,data.revives,percent)
    if not split then error(err) end
    local chargedAmount=split.retained
    if data.validate then data.validate() end
    local notes=shortened(tag..' '..token..'\n'..data.notes)
    local steps={
        {query=[[INSERT INTO okokbilling
            (ref_id,fees_amount,receiver_identifier,receiver_name,author_identifier,author_name,
             society,society_name,item,invoice_value,status,notes,sent_date,limit_pay_date)
            VALUES(CONCAT('OK',UPPER(LEFT(UUID(),8))),0,?,?,?,?,?,?,'医療費',?,'unpaid',?,
             CURRENT_TIMESTAMP(),DATE_ADD(CURRENT_DATE,INTERVAL 7 DAY))]],
         values={data.payer or data.patient,data.payerName or data.patientName,'mediora_ems:'..data.society,data.societyName,data.society,data.societyName,chargedAmount,notes}},
        {query=[[INSERT INTO pmediora_ems_billing
            (request_token,invoice_id,chart_id,doctor_id,patient_id,society,amount,treatment_amount,revive_amount,revive_count,payout_amount,status,payer_id)
            VALUES(?,LAST_INSERT_ID(),?,?,?,?,?,?,?,?,?,'cash_waiting',?)]],
         values={token,data.chart,data.doctor,data.patient,data.society,chargedAmount,split.treatment,split.revive,split.revives,split.payout,data.payer or data.patient}},
    }
    for _,id in ipairs(ids) do
        steps[#steps+1]={query='INSERT INTO pmediora_ems_billing_events(chart_id,event_id,request_token) VALUES(?,?,?)',values={data.chart,id,token}}
    end
    if not db('transaction_async',steps) then error('請求と分配台帳を保存できませんでした。重複した履歴がないか確認してください') end
    local saved=db('single_async','SELECT invoice_id FROM pmediora_ems_billing WHERE request_token=?',{token})
    if not saved then error('請求の保存結果を確認できません。同じ内容で再試行してください') end
    local ok,err=pcall(settleCash,saved.invoice_id)
    if not ok then print('[EMS Billing] cash settlement failed: '..tostring(err)) end
    return saved.invoice_id,chargedAmount
end
-- 患者単位で並行請求を防ぎ、再送時は既存台帳の請求額を返す。
local billingPatients={}
function B.create(data)
    if billingPatients[data.patient] then error('この患者の請求を処理中です') end
    billingPatients[data.patient]=true
    local ok,id,amount=pcall(createInvoice,data)
    billingPatients[data.patient]=nil
    if not ok then error(id) end
    return id,amount
end
local function settle(invoiceId)
    if settling or not B.available() or not adapter() then return end
    settling=true
    local ok,err=pcall(function()
        local rows=db('query_async',[[SELECT p.* FROM pmediora_ems_billing p LEFT JOIN okokbilling b ON b.id=p.invoice_id
            WHERE (p.status='debited' OR (p.status='waiting' AND (p.payment_confirmed=1 OR (b.status='paid'
             AND b.author_identifier=p.doctor_id AND b.receiver_identifier=COALESCE(p.payer_id,p.patient_id)
             AND b.invoice_value=p.amount AND b.society=p.society AND LEFT(b.notes,16)='[MEDIORA_EMS_V1]'))))
             AND (?=0 OR p.invoice_id=?) ORDER BY p.created_at LIMIT 50]],{invoiceId or 0,invoiceId or 0}) or {}
        for _,row in ipairs(rows) do
            if row.status=='waiting' then
                -- 組織からの引落と台帳更新を同じSQLで確定。別ワーカーは再引落できない。
                local changed=db('update_async',[[UPDATE okokbanking_societies s
                    JOIN pmediora_ems_billing p ON p.society=s.society LEFT JOIN okokbilling b ON b.id=p.invoice_id
                    SET s.value=s.value-p.payout_amount,p.status='debited',p.payment_at=COALESCE(p.payment_at,b.paid_date),p.payment_confirmed=1
                    WHERE p.request_token=? AND p.status='waiting' AND s.value>=p.payout_amount
                     AND (p.payment_confirmed=1 OR (b.status='paid' AND b.author_identifier=p.doctor_id AND b.receiver_identifier=COALESCE(p.payer_id,p.patient_id)
                     AND b.invoice_value=p.amount AND b.society=p.society AND LEFT(b.notes,16)='[MEDIORA_EMS_V1]'))]],{row.request_token})
                if changed and changed>0 then row.status='debited' end
            end
            if row.status=='debited' then
                local claimed=db('update_async',"UPDATE pmediora_ems_billing SET status='paying' WHERE request_token=? AND status='debited'",{row.request_token})
                if claimed==1 then
                    local credited,result=pcall(function()
                        if row.payout_amount==0 then return true end
                        local added=exports.qbx_core:AddMoney(row.doctor_id,'bank',row.payout_amount,'mediora-ems-invoice:'..row.invoice_id)
                        if added==true then
                            local player=exports.qbx_core:GetPlayerByCitizenId(row.doctor_id)
                            if player then exports.qbx_core:Save(player.PlayerData.source) end
                        end
                        return added
                    end)
                    if credited and result==true then
                        db('update_async',"UPDATE pmediora_ems_billing SET status='paid',payout_at=CURRENT_TIMESTAMP() WHERE request_token=? AND status='paying'",{row.request_token})
                        local doctor=exports.qbx_core:GetPlayerByCitizenId(row.doctor_id)
                        if doctor then TriggerClientEvent('ox_lib:notify',doctor.PlayerData.source,{title='EMS診療報酬',description=('患者の支払いを確認し、%d円を銀行口座へ支給しました'):format(row.payout_amount),type='success'}) end
                    elseif credited and result==false then
                        -- Qboxが入金を拒否したと確認できた場合のみ組織へ戻して再試行する。
                        db('update_async',[[UPDATE okokbanking_societies s JOIN pmediora_ems_billing p ON p.society=s.society
                            SET s.value=s.value+p.payout_amount,p.status='waiting'
                            WHERE p.request_token=? AND p.status='paying']],{row.request_token})
                    else
                        db('update_async',"UPDATE pmediora_ems_billing SET status='review' WHERE request_token=? AND status='paying'",{row.request_token})
                        print('[EMS Billing] payout requires review: '..row.invoice_id..' '..tostring(result))
                    end
                end
            end
        end
    end)
    settling=false
    if not ok then print('[EMS Billing] settlement failed: '..tostring(err)) end
end
-- サーバー内イベントのみ。クライアントから支払い完了を通知する入口は作らない。
AddEventHandler('ptech_mediora_medical:emsBill:paid',function(invoiceId)
    if integer(invoiceId) and invoiceId>0 then settle(invoiceId) end
end)
CreateThread(function()
    while true do
        Wait(C.PaymentPollMs)
        if B.available() then
            local ok,err=pcall(settleCash)
            if not ok then print('[EMS Billing] cash settlement failed: '..tostring(err)) end
        end
        settle() -- 旧方式で既に発行された請求だけを処理する。
    end
end)
B.settle=settle
