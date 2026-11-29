"""EMS請求・組織からの引落・支払後分配の回帰試験（外部サービスは置換）。"""
import unittest
from pathlib import Path
from lupa.lua54 import LuaRuntime

ROOT = Path(__file__).resolve().parents[2]
HARNESS = r'''
Config={EmsBilling={Jobs={ambulance=true},InvoicePercent=50,PaymentPollMs=3000}}
threads={};events={};ledger={};invoices={};eventKeys={};credits={};notices={};bank=0;nextId=1
adapterReady=true;dbFail=false;creditDenied=false;creditError=false;creditThenError=false
function CreateThread(fn)threads[#threads+1]=fn end
function Wait()end
function AddEventHandler(name,fn)events[name]=fn end
function GetResourceState()return 'started' end
function TriggerClientEvent(...)notices[#notices+1]={...}end
exports={oxmysql={},okokBilling={medioraEmsAdapter=function()return{version=1,fullSocietyDeposit=adapterReady}end},qbx_core={
 AddMoney=function(_,id,kind,amount)
   if creditError then error('credit unknown')end
   if creditDenied then return false end
   credits[#credits+1]={doctor=id,kind=kind,amount=amount}
   if creditThenError then error('credit reached account')end
   return true
 end,
 GetPlayerByCitizenId=function()if not offline then return {PlayerData={source=9}}end end,
 Save=function()if saveError then error('save uncertain')end end,
}}
local tokens={};local db=exports.oxmysql
function db:scalar_async(_,args)
 if not tokens[args[1]]then tokens[args[1]]=string.format('%064d',#tokens+1);tokens[#tokens+1]=args[1]end
 return tokens[args[1]]
end
function db:single_async(_,args)return ledger[args[1]]end
local function matched(p,b)
 return b and b.status=='paid' and b.author_identifier==p.doctor_id and b.receiver_identifier==p.patient_id
  and b.invoice_value==p.amount and b.society==p.society and b.notes:sub(1,16)=='[MEDIORA_EMS_V1]'
end
function db:query_async(sql,args)
 if sql:find('CREATE TABLE',1,true) or sql:find('ALTER TABLE',1,true)then return{}end
 if sql:find('SELECT society FROM',1,true)then return missingSociety and {}or{{society='ambulance'}}end
 local result={}
 if sql:find("WHERE status='cash_waiting'",1,true)then
  for _,p in pairs(ledger)do
   if p.status=='cash_waiting' and (args[1]==0 or p.invoice_id==args[1])then result[#result+1]=p end
  end
  return result
 end
 for _,p in pairs(ledger)do
   if (args[1]==0 or p.invoice_id==args[1])and(p.status=='debited'or p.status=='waiting'and(p.payment_confirmed==1 or matched(p,invoices[p.invoice_id])))then
     local copy={};for k,v in pairs(p)do copy[k]=v end;result[#result+1]=copy
   end
 end
 return result
end
function db:transaction_async(steps)
 if dbFail then return false end
 for _,step in ipairs(steps)do
   local _,n=step.query:gsub('%?','');assert(n==#step.values,'SQL placeholder count')
 end
 local a,b=steps[1].values,steps[2].values
 for i=3,#steps do local e=steps[i].values;if eventKeys[e[1]..':'..e[2]]then return false end end
 local id=nextId;nextId=id+1
 invoices[id]={id=id,receiver_identifier=a[1],author_identifier=a[3],society=a[5],invoice_value=a[7],notes=a[8],status='unpaid'}
 ledger[b[1]]={request_token=b[1],invoice_id=id,chart_id=b[2],doctor_id=b[3],patient_id=b[4],society=b[5],amount=b[6],
  treatment_amount=b[7],revive_amount=b[8],revive_count=b[9],payout_amount=b[10],payer_id=b[11],status='cash_waiting',payment_confirmed=0}
 for i=3,#steps do local e=steps[i].values;eventKeys[e[1]..':'..e[2]]=true end
 return true
end
function db:update_async(sql,args)
 if sql:find("WHERE status='paying'",1,true)then
   for _,p in pairs(ledger)do if p.status=='paying'then p.status='review'end end;return 1
 end
 if sql:find("status IN ('paying','cash_paying')",1,true)then
  for _,p in pairs(ledger)do if p.status=='paying' or p.status=='cash_paying' then p.status='review' end end;return 1
 end
 if sql:find("SET status='cash_paying'",1,true)then
  local p=ledger[args[1]]
  if not p or p.status~='cash_waiting' then return 0 end
  p.status='cash_paying';return 1
 end
 if sql:find('SET status=?',1,true)then
  if finalWriteError then error('status save lost after cash grant')end
  local p=ledger[args[3]]
  if p.status~='cash_paying' then return 0 end
  p.status=args[1];return 1
 end
 local p=ledger[args[1]];assert(p,'missing ledger')
 if sql:find("p.status='debited'",1,true)then
   if p.status~='waiting'or bank<p.payout_amount or not(p.payment_confirmed==1 or matched(p,invoices[p.invoice_id]))then return 0 end
   bank=bank-p.payout_amount;p.status='debited';p.payment_confirmed=1;return 2
 elseif sql:find("SET status='paying'",1,true)then
   if p.status~='debited'then return 0 end;p.status='paying';return 1
 elseif sql:find("SET status='paid'",1,true)then
   if finalWriteError then error('database lost after credit')end
   assert(p.status=='paying');p.status='paid';return 1
 elseif sql:find("SET status='review'",1,true)then p.status='review';return 1
 elseif sql:find('s.value=s.value+p.payout_amount',1,true)then
   if p.status~='paying'then return 0 end;bank=bank+p.payout_amount;p.status='waiting';return 2
 end
 error('unexpected query '..sql)
end
function issue(total,revive,revives,ids,payer)
 local list={};for _,id in ipairs(ids or {1})do list[#list+1]={id=id,actorId='doctor'}end
 return MedicalEmsBilling.create({target=2,chart='chart-1',doctor='doctor',doctorName='医師',patient='patient',patientName='患者',
 society='ambulance',societyName='EMS',payer=payer,payerName=payer and '代理支払者',amount=total,reviveAmount=revive,revives=revives,events=list,notes='診療記録'})
end
function pay(id)
 local b=invoices[id];b.status='paid';bank=bank+b.invoice_value
end
function row(id)for _,p in pairs(ledger)do if p.invoice_id==id then return p end end end
'''


class EmsBillingTest(unittest.TestCase):
    def setUp(self):
        self.lua=LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(HARNESS)
        self.lua.execute((ROOT/'main/shared/shared.lua').read_text(encoding='utf-8'))
        self.lua.execute((ROOT/'main/server/ems_billing.lua').read_text(encoding='utf-8'))
        self.lua.execute('threads[1]()')

    def check(self,code): self.lua.execute(code)

    def test_immediate_cash_equals_unbilled_half(self):
        self.check("local id=issue(100000,0,0);assert(invoices[id].invoice_value==50000 and invoices[id].status=='unpaid');assert(#credits==1 and credits[1].kind=='cash' and credits[1].amount==50000 and row(id).status=='cash_paid' and bank==0)")

    def test_revive_uses_same_half_and_no_fixed_reward(self):
        self.check("local id=issue(800000,800000,1);assert(invoices[id].invoice_value==400000 and credits[1].amount==400000 and credits[1].kind=='cash')")

    def test_treatment_and_revive_are_both_included(self):
        self.check("issue(1300000,800000,1);assert(invoices[1].invoice_value==650000 and credits[1].amount==650000)")

    def test_alternate_payer_is_stored_without_replacing_patient(self):
        self.check("issue(100000,0,0,nil,'payer');assert(invoices[1].receiver_identifier=='payer');assert(row(1).patient_id=='patient' and row(1).payer_id=='payer');assert(#credits==1 and credits[1].amount==50000);assert(not pcall(issue,100000,0,0,nil,'other'));assert(nextId==2 and #credits==1)")

    def test_no_adapter_or_society_funds_required_for_cash(self):
        self.check("adapterReady=false;bank=0;assert(MedicalEmsBilling.available());issue(500000,0,0);assert(credits[1].amount==250000 and bank==0)")

    def test_patient_payment_does_not_pay_doctor_again(self):
        self.check("issue(500000,0,0);pay(1);MedicalEmsBilling.settle();MedicalEmsBilling.settleCash();assert(#credits==1 and credits[1].amount==250000 and bank==250000)")

    def test_system_issuer_prevents_standard_author_share(self):
        self.check("issue(100000,0,0);assert(invoices[1].author_identifier=='mediora_ems:ambulance' and row(1).doctor_id=='doctor')")

    def test_duplicate_request_cannot_grant_twice(self):
        self.check("assert(issue(100000,0,0)==1);assert(issue(100000,0,0)==1 and nextId==2 and #credits==1)")

    def test_changed_amount_rejected_for_existing_events(self):
        self.check("issue(100000,0,0);assert(not pcall(issue,120000,0,0));assert(#credits==1 and nextId==2)")

    def test_overlapping_events_cannot_grant_twice(self):
        self.check("issue(100000,0,0,{1});assert(not pcall(issue,200000,0,0,{1,2}));assert(nextId==2 and #credits==1)")

    def test_transaction_failure_has_no_cash_or_invoice(self):
        self.check("dbFail=true;assert(not pcall(issue,100000,0,0));assert(nextId==1 and #credits==0 and next(ledger)==nil)")

    def test_explicit_credit_denial_is_retryable(self):
        self.check("creditDenied=true;issue(100000,0,0);assert(#credits==0 and row(1).status=='cash_waiting');creditDenied=false;assert(issue(100000,0,0)==1);assert(#credits==1 and row(1).status=='cash_paid')")

    def test_uncertain_credit_is_not_retried(self):
        self.check("creditThenError=true;issue(100000,0,0);assert(#credits==1 and row(1).status=='cash_review');creditThenError=false;issue(100000,0,0);MedicalEmsBilling.settleCash();assert(#credits==1)")

    def test_save_failure_does_not_repeat_cash(self):
        self.check("saveError=true;issue(100000,0,0);assert(#credits==1 and row(1).status=='cash_review');saveError=false;MedicalEmsBilling.settleCash();assert(#credits==1)")

    def test_status_save_failure_retains_invoice_and_blocks_second_grant(self):
        self.check("finalWriteError=true;assert(issue(100000,0,0)==1);assert(#credits==1 and row(1).status=='cash_paying');finalWriteError=false;assert(issue(100000,0,0)==1);assert(#credits==1)")

    def test_restart_preserves_review_for_unknown_cash_outcome(self):
        self.check("finalWriteError=true;issue(100000,0,0);assert(#credits==1)")
        self.lua.execute((ROOT/'main/server/ems_billing.lua').read_text(encoding='utf-8'))
        self.check("threads[3]();finalWriteError=false;assert(row(1).status=='review');issue(100000,0,0);assert(#credits==1)")

    def test_zero_difference_has_no_cash_grant(self):
        self.check("Config.EmsBilling.InvoicePercent=100;issue(100000,0,0);assert(#credits==0 and row(1).status=='cash_paid')")

    def test_odd_nominal_preserves_total(self):
        self.check("issue(100001,0,0);assert(invoices[1].invoice_value==50001 and credits[1].amount==50000)")

    def test_invalid_totals_and_revive_arguments_rejected(self):
        self.check("assert(not MedicalEmsBilling.split(1,2,0));assert(not MedicalEmsBilling.split(1.5,0,0));assert(not MedicalEmsBilling.split(100,1,0));assert(not MedicalEmsBilling.split(0/0,0,0));assert(MedicalEmsBilling.split(100000,100000,1).payout==50000)")

    def test_missing_society_blocks_invoice_and_cash(self):
        self.check("missingSociety=true;assert(not pcall(issue,100000,0,0));assert(nextId==1 and #credits==0)")

    def test_legacy_paid_invoice_still_uses_stored_bank_payout(self):
        self.check("""
        issue(500000,0,0);credits={}
        local p=row(1);p.status='waiting';p.payout_amount=350000
        invoices[1].author_identifier='doctor';invoices[1].notes='[MEDIORA_EMS_V1] legacy'
        bank=100000;pay(1);MedicalEmsBilling.settle()
        assert(#credits==1 and credits[1].kind=='bank' and credits[1].amount==350000 and bank==0)
        MedicalEmsBilling.settleCash();MedicalEmsBilling.settle();assert(#credits==1)
        """)

    def test_legacy_unpaid_invoice_does_not_pay_early(self):
        self.check("""
        issue(500000,0,0);credits={};row(1).status='waiting'
        invoices[1].author_identifier='doctor';invoices[1].notes='[MEDIORA_EMS_V1] legacy'
        MedicalEmsBilling.settle();assert(#credits==0)
        """)

    def test_legacy_waiting_invoice_is_not_given_immediate_cash(self):
        self.check("issue(500000,0,0);row(1).status='waiting';credits={};MedicalEmsBilling.settleCash();assert(#credits==0)")




class CouponTest(unittest.TestCase):
    check = EmsBillingTest.check

    def setUp(self):
        EmsBillingTest.setUp(self)
        self.check("""
        Config.EmsBilling.InvoicePercent=100
        Config.EmsBilling.Ticket={Item='medicticket',InvoicePercent=50,DayResetHour=17,TimeZoneOffsetHours=9}
        now=2000000000;os.time=function()return now end
        tickets=1;removed=0;patientId='patient';historyFail=false;removeFail=false
        exports.qbx_core.GetPlayer=function(_,target)
            assert(target==2);return {PlayerData={citizenid=patientId}}
        end
        exports.ox_inventory={
            Search=function(_,target,mode,item)assert(target==2 and mode=='count' and item=='medicticket');return tickets end,
            RemoveItem=function(_,target,item,count)
                error('medicticket must never be removed')
            end,
        }
        local original=exports.oxmysql.single_async
        exports.oxmysql.single_async=function(self,sql,args)
            if sql:find('MIN(UNIX_TIMESTAMP',1,true)then
                historySql=sql;historyArgs=args
                assert(args[1]=='patient' and args[2]=='ambulance' and #args==2)
                assert(sql:find('receiver_identifier=?',1,true) and sql:find('society IN',1,true))
                if historyFail then error('history unavailable')end
                if afterHistory then afterHistory()end
                return firstInvoice and {first_billed_at=firstInvoice}or{}
            end
            if sql:find('MIN(issued_at)',1,true)then
                assert(args[1]=='patient' and #args==1)
                if chartHistoryFail then error('chart history unavailable')end
                return firstChart and {first_chart_at=firstChart}or{}
            end
            return original(self,sql,args)
        end
        """)

    def test_no_ticket_is_full_price_without_cash(self):
        self.check("tickets=0;issue(100000,0,0);assert(invoices[1].invoice_value==100000 and #credits==0)")

    def test_alternate_payer_still_uses_patients_ticket(self):
        self.check("issue(100000,0,0,nil,'payer');assert(invoices[1].receiver_identifier=='payer' and row(1).patient_id=='patient');assert(invoices[1].invoice_value==50000 and credits[1].amount==50000)")

    def test_first_invoice_keeps_ticket_and_compensates_half(self):
        self.check("issue(100000,0,0);assert(invoices[1].invoice_value==50000 and credits[1].amount==50000 and tickets==1 and removed==0)")

    def test_same_day_invoice_allows_discount(self):
        self.check("firstInvoice=MedicalEmsBilling.ticketDayStart(now);issue(100000,0,0);assert(invoices[1].invoice_value==50000)")

    def test_previous_day_invoice_keeps_tickets_and_charges_full_price(self):
        self.check("firstInvoice=MedicalEmsBilling.ticketDayStart(now)-1;tickets=3;issue(100000,0,0);assert(removed==0 and tickets==3 and invoices[1].invoice_value==100000 and #credits==0);assert(notices[1][2]==2 and notices[1][3].description=='治療半額券は有効期限切れのようだ')")

    def test_17_jst_boundary_is_exact_and_independent_of_host_clock(self):
        self.check("now=86400*20000+8*3600-1;firstInvoice=now;assert(MedicalEmsBilling.ticketPercent(2,'patient',false)==50);now=now+1;assert(MedicalEmsBilling.ticketDayStart(now)==now);assert(MedicalEmsBilling.ticketPercent(2,'patient',false)==100)")

    def test_preview_does_not_discard_or_notify(self):
        self.check("firstInvoice=MedicalEmsBilling.ticketDayStart(now)-1;assert(MedicalEmsBilling.ticketPercent(2,'patient',false)==100);assert(tickets==1 and removed==0 and #notices==0)")

    def test_repeat_after_day_rollover_returns_original_amount(self):
        self.check("local id,amount=issue(100000,0,0);assert(amount==50000);firstInvoice=now;now=now+86400;local again,original=issue(100000,0,0);assert(id==again and original==50000 and #credits==1 and removed==0)")

    def test_new_invoice_after_rollover_expires_ticket(self):
        self.check("issue(100000,0,0);firstInvoice=now;now=now+86400;issue(100000,0,0,{2});assert(invoices[2].invoice_value==100000 and #credits==1 and removed==0 and tickets==1)")

    def test_lookup_failure_prevents_invoice_and_releases_lock(self):
        self.check("historyFail=true;assert(not pcall(issue,100000,0,0));assert(nextId==1 and #credits==0);historyFail=false;assert(issue(100000,0,0)==1)")

    def test_expired_ticket_never_calls_inventory_remove(self):
        self.check("firstInvoice=MedicalEmsBilling.ticketDayStart(now)-1;assert(issue(100000,0,0)==1);assert(tickets==1 and removed==0)")

    def test_ticket_moved_during_lookup_is_not_discounted(self):
        self.check("afterHistory=function()tickets=0 end;issue(100000,0,0);assert(invoices[1].invoice_value==100000 and #credits==0)")

    def test_character_changed_during_lookup_is_rejected(self):
        self.check("afterHistory=function()patientId='different'end;assert(not pcall(issue,100000,0,0));assert(nextId==1)")

    def test_revive_and_materials_discount_preserves_nominal_total(self):
        self.check("issue(1300001,800000,1);assert(invoices[1].invoice_value==650001 and credits[1].amount==650000)")


    def test_history_query_uses_only_this_patients_medical_bills(self):
        import sqlite3
        self.check("MedicalEmsBilling.ticketPercent(2,'patient',false)")
        conn=sqlite3.connect(':memory:')
        conn.create_function('UNIX_TIMESTAMP',1,lambda value:int(value))
        conn.execute('CREATE TABLE okokbilling(receiver_identifier TEXT, item TEXT, society TEXT, sent_date TEXT)')
        conn.executemany('INSERT INTO okokbilling VALUES(?,?,?,?)',[
            ('patient','医療費','ambulance','100'),
            ('patient','治療費','ambulance','110'),
            ('patient','個人医療費','','90'),
            ('patient','罰金','police','10'),
            ('patient','医療費','mechanic','20'),
            ('other','医療費','ambulance','1'),
        ])
        args=self.lua.globals().historyArgs
        self.assertEqual(conn.execute(self.lua.globals().historySql,[args[i] for i in range(1,len(args)+1)]).fetchone()[0],90)
        conn.execute("DELETE FROM okokbilling WHERE item='個人医療費'")
        self.assertEqual(conn.execute(self.lua.globals().historySql,[args[i] for i in range(1,len(args)+1)]).fetchone()[0],100)
        conn.close()

    def test_old_unbilled_chart_expires_ticket(self):
        self.check("firstChart=MedicalEmsBilling.ticketDayStart(now)-1;assert(MedicalEmsBilling.ticketPercent(2,'patient',true)==100);assert(tickets==1 and removed==0 and #notices==1)")

    def test_today_chart_does_not_expire_ticket(self):
        self.check("firstChart=MedicalEmsBilling.ticketDayStart(now);assert(MedicalEmsBilling.ticketPercent(2,'patient',true)==50);assert(tickets==1 and #notices==0)")

    def test_chart_expiry_notifies_only_once(self):
        self.check("firstChart=MedicalEmsBilling.ticketDayStart(now)-1;MedicalEmsBilling.ticketPercent(2,'patient',true);MedicalEmsBilling.ticketPercent(2,'patient',true);assert(#notices==1 and removed==0 and tickets==1)")

    def test_chart_history_failure_blocks_discount_check(self):
        self.check("chartHistoryFail=true;assert(not pcall(MedicalEmsBilling.ticketPercent,2,'patient',true));assert(tickets==1 and #notices==0)")


if __name__=='__main__': unittest.main()
