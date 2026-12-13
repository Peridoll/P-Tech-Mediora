-- サバゲーからのサーバー内呼び出し専用。患者・料金はクライアントから受け取らない。
MedicalActivityCare = {}
local A, W = MedicalActivityCare, MedicalWounds
local completed, busy = {}, false
local kinds = { 'blunt', 'bruise', 'cut', 'shot', 'burn', 'pin', 'fracture', 'bleeding' }

-- 同じ症状に複数の道具を重ねない最小料金の組合せ。数量は通常治療のW.planで算出。
function A.quote(state)
    local total, lines = 0, {}
    local names = {}
    for name in pairs(Config.Wounds.Items) do names[#names+1]=name end
    table.sort(names)
    for _, part in ipairs(W.parts) do
        local p=state.parts[part]
        local full=0
        for i,kind in ipairs(kinds) do
            if p.wounds[kind] or ((kind=='fracture' or kind=='bleeding') and p[kind]) then full=full | (1 << (i-1)) end
        end
        local memo={[0]={amount=0,lines={}}}
        local function solve(mask)
            if memo[mask]~=nil then return memo[mask] or nil end
            local current=W.copy(state)
            for i,kind in ipairs(kinds) do
                if mask & (1 << (i-1)) == 0 then
                    current.parts[part].wounds[kind]=nil
                    if kind=='fracture' or kind=='bleeding' then current.parts[part][kind]=nil end
                end
            end
            local best
            for _,name in ipairs(names) do
                local price=Config.EmsTreatmentPrices[name]
                local spec=Config.Wounds.Items[name]
                if W.finite(price) and price>=0 and not spec.suppressBleeding and not spec.suppressFracture then
                    local plan=W.plan(current,part,name)
                    local covered=0
                    for i,kind in ipairs(kinds) do
                        if plan and plan.actions[kind] then covered=covered | (1 << (i-1)) end
                    end
                    covered=covered & mask
                    if covered~=0 then
                        local rest=solve(mask & (~covered))
                        local amount=rest and price*plan.count+rest.amount
                        if amount and (not best or amount<best.amount) then
                            local chosen=W.copy(rest.lines)
                            chosen[#chosen+1]={part=part,item=name,count=plan.count,amount=price*plan.count,label=spec.label}
                            best={amount=amount,lines=chosen}
                        end
                    end
                end
            end
            memo[mask]=best or false
            return best
        end
        local best=solve(full)
        if not best then return nil,'料金を計算できない傷があります' end
        total=total+best.amount
        for _,line in ipairs(best.lines) do lines[#lines+1]=line end
    end
    if state.ivCondition then
        local price=Config.EmsTreatmentPrices.pmediora_ivdrip
        if not W.finite(price) or price<0 then return nil,'点滴料金が未設定です' end
        total=total+price
        lines[#lines+1]={item='pmediora_ivdrip',count=1,amount=price,label='点滴'}
    end
    return {amount=total,lines=lines,injured=#W.rows(state)>0}
end

local function playerName(data)
    local c=data.charinfo or {}
    return ((c.firstname or '')..' '..(c.lastname or '')):match('^%s*(.-)%s*$')
end

exports('survivalGameCare',function(members,phase,runId)
    local config=Config.SurvivalGameCare
    if GetInvokingResource()~=config.Resource then return {error='呼び出し元が無効です'} end
    if busy then return {error='医療処理中です。少し待ってから開始してください'} end
    if phase~='start' and phase~='finish' then return {error='処理の種類が無効です'} end
    if type(runId)~='string' or #runId>40 or not runId:match('^[%w:_-]+$')
        or type(members)~='table' or #members<1 or #members>100 then return {error='参加者情報が無効です'} end
    busy=true
    local ok,result=pcall(function()
        local requests,steps,seen={},{},{}
        for _,src in ipairs(members) do
            if not Medical.validId(src) or seen[src] then error('参加者が無効です') end
            seen[src]=true
            local player=exports.qbx_core:GetPlayer(src)
            local current=player and MedicalWoundServer.get(src)
            if not current or current.error then error('参加者情報を取得できません') end
            local id=player.PlayerData.citizenid
            local key=runId..':'..id..':'..phase
            if not completed[key] then
                if MedicalWoundServer.busy(src) then error('治療中の参加者がいます') end
                if phase=='start' and PrivateMedic.down(Player(src).state,player.PlayerData.metadata,GetEntityHealth(GetPlayerPed(src))) then
                    error('ダウン中の参加者は先に蘇生を受けてください')
                end
                local quote,err
                if phase=='start' then quote,err=A.quote(current.state)
                else quote={amount=0,lines={},injured=false} end
                if not quote then error(err) end
                local row={source=src,id=id,key=key,revision=current.revision,rows=W.rows(current.state),quote=quote}
                requests[#requests+1]=row
                if phase=='start' and quote.amount>0 then
                    if not MedicalEmsBilling.available() then error('EMS請求の準備ができていません') end
                    local db=exports.oxmysql
                    local society=config.Society
                    if not Config.EmsBilling.Jobs[society] then error('EMS口座が未設定です') end
                    local accounts=db:query_async('SELECT society FROM okokbanking_societies WHERE society=?',{society})
                    if not accounts or #accounts~=1 then error('EMS口座を確認できません') end
                    row.token=db:scalar_async('SELECT SHA2(?,256)',{row.key})
                    if type(row.token)~='string' or #row.token~=64 then error('請求識別子を作成できません') end
                    row.invoice=db:single_async('SELECT invoice_id FROM pmediora_ems_billing WHERE request_token=?',{row.token})
                    if not row.invoice then
                        local chart=('sg:%s:%d'):format(runId,src)
                        local notes={'サバゲー開始前の自動治療'}
                        for _,line in ipairs(quote.lines) do notes[#notes+1]=('%s ×%d: %d円'):format(line.label,line.count,line.amount) end
                        steps[#steps+1]={query=[[INSERT INTO okokbilling
                            (ref_id,fees_amount,receiver_identifier,receiver_name,author_identifier,author_name,society,society_name,item,invoice_value,status,notes,sent_date,limit_pay_date)
                            VALUES(CONCAT('OK',UPPER(LEFT(UUID(),8))),0,?,?,?,?,?,?,'医療費',?,'unpaid',?,CURRENT_TIMESTAMP(),DATE_ADD(CURRENT_DATE,INTERVAL 7 DAY))]],
                            values={id,playerName(player.PlayerData),'mediora_ems:'..society,config.Label,society,config.Label,quote.amount,table.concat(notes,'\n')}}
                        steps[#steps+1]={query=[[INSERT INTO pmediora_ems_billing
                            (request_token,invoice_id,chart_id,doctor_id,patient_id,society,amount,treatment_amount,revive_amount,revive_count,payout_amount,status,payer_id)
                            VALUES(?,LAST_INSERT_ID(),?,?,?,?,?,?,0,0,0,'issued',?)]],
                            values={row.token,chart,'mediora_ems:'..society,id,society,quote.amount,quote.amount,id}}
                    end
                end
            end
        end
        -- DB照合中のキャラ変更・別の処置・負傷変化を、請求保存直前に確認する。
        for _,row in ipairs(requests) do
            local current=MedicalWoundServer.get(row.source)
            if current.citizenId~=row.id or current.revision~=row.revision or MedicalWoundServer.busy(row.source) then
                error('参加者の状態が変わりました。もう一度開始してください')
            end
        end
        -- 全員分を同じトランザクションで保存。1人分だけ請求して開始失敗する状態を避ける。
        if #steps>0 and not exports.oxmysql:transaction_async(steps) then error('治療費の請求を保存できません') end
        for _,row in ipairs(requests) do
            row.healed=MedicalWoundServer.completeActivityCare(row.source,row.id)
            if row.healed then
                completed[row.key]=true
                SetTimeout(2*60*60*1000,function()completed[row.key]=nil end)
            else
                print('[Medical Activity Care] patient disconnected or changed after invoice commit: '..row.id)
            end
        end
        for _,row in ipairs(requests) do
            if row.healed and phase=='start' and row.quote.injured then
                TriggerClientEvent('ox_lib:notify',row.source,{title='治療',description='医者の治療を受けました',type='success'})
                if row.token then
                    local read,saved=pcall(function()return exports.oxmysql:single_async('SELECT invoice_id FROM pmediora_ems_billing WHERE request_token=?',{row.token})end)
                    row.invoiceId=read and saved and saved.invoice_id
                    TriggerClientEvent('ox_lib:notify',row.source,{title=config.Label,description=('%d円の治療費請求が届きました'):format(row.quote.amount),type='inform'})
                end
            end
            if row.healed and MedicalRecordActivityCare then
                local recorded,err=pcall(MedicalRecordActivityCare,row.source,row.id,row.rows,phase=='start' and row.quote.amount or 0,row.invoiceId,phase)
                if not recorded then print('[Medical Activity Care] history failed: '..tostring(err)) end
            end
        end
        return {ok=true}
    end)
    busy=false
    if not ok then print('[Medical Activity Care] '..tostring(result));return {error='自動治療を完了できません。管理者に確認してください'} end
    return result
end)
