"""EMS請求・組織からの引落・支払後分配の回帰試験（外部サービスは置換）。"""
import unittest
from pathlib import Path
from lupa.lua54 import LuaRuntime

ROOT = Path(__file__).resolve().parents[2]
HARNESS = r'''
Config={EmsBilling={Jobs={ambulance=true},PaymentPollMs=3000}}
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
  treatment_amount=b[7],revive_amount=b[8],revive_count=b[9],payout_amount=b[10],payer_id=b[11],status='issued',payment_confirmed=0}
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
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(HARNESS)
        self.lua.execute((ROOT/'main/shared/shared.lua').read_text(encoding='utf8'))
        self.lua.execute((ROOT/'main/server/ems_billing.lua').read_text(encoding='utf8'))
        self.lua.execute('threads[1]()')

    def check(self, code):
        self.lua.execute(code)

    def test_full_price_and_no_compensation(self):
        self.check("local id,amount=issue(100000,0,0);assert(amount==100000 and invoices[id].invoice_value==100000);"
                   "assert(invoices[id].status=='unpaid' and row(id).status=='issued' and row(id).payout_amount==0 and #credits==0)")

    def test_revive_and_materials_are_charged_in_full(self):
        self.check('issue(1100000,900000,1);assert(invoices[1].invoice_value==1100000 and '
                   'row(1).treatment_amount==200000 and row(1).revive_amount==900000 and #credits==0)')

    def test_old_config_and_items_cannot_enable_discount(self):
        self.check("""
        Config.EmsBilling.InvoicePercent=50
        Config.EmsBilling.Ticket={Item='medicticket_v2',InvoicePercent=50}
        exports.ox_inventory={Search=function()error('inventory must not be read')end}
        local original=exports.oxmysql.single_async
        exports.oxmysql.single_async=function(self,sql,args)
            assert(not sql:find('MIN(',1,true),'expiry history must not be read')
            return original(self,sql,args)
        end
        issue(100000,0,0)
        assert(invoices[1].invoice_value==100000 and #credits==0)
        assert(MedicalEmsBilling.ticketPercent==nil and MedicalEmsBilling.ticketDayStart==nil)
        assert(MedicalEmsBilling.settleCash==nil and Medical.emsInvoiceAmount==nil)
        """)

    def test_alternate_payer_preserves_patient_and_full_price(self):
        self.check("issue(100000,0,0,nil,'payer');assert(invoices[1].receiver_identifier=='payer');"
                   "assert(row(1).patient_id=='patient' and row(1).payer_id=='payer' and #credits==0);"
                   "assert(not pcall(issue,100000,0,0,nil,'other') and nextId==2)")

    def test_payment_does_not_grant_removed_compensation(self):
        self.check('issue(500000,0,0);pay(1);MedicalEmsBilling.settle();MedicalEmsBilling.settle();'
                   'assert(bank==500000 and #credits==0)')

    def test_duplicate_and_overlapping_events_cannot_invoice_twice(self):
        self.check('assert(issue(100000,0,0)==1);assert(issue(100000,0,0)==1);'
                   'assert(not pcall(issue,120000,0,0));assert(not pcall(issue,200000,0,0,{1,2}));'
                   'assert(nextId==2 and #credits==0)')

    def test_transaction_failure_can_retry_without_issuing_twice(self):
        self.check('dbFail=true;assert(not pcall(issue,100000,0,0));assert(nextId==1);'
                   'dbFail=false;assert(issue(100000,0,0)==1 and #credits==0)')

    def test_missing_society_rejects_invoice(self):
        self.check('missingSociety=true;assert(not pcall(issue,100000,0,0));assert(nextId==1)')

    def test_concurrent_requests_share_patient_lock(self):
        self.check('local original=exports.oxmysql.transaction_async;exports.oxmysql.transaction_async=function(self,steps)'
                   'assert(not pcall(issue,100000,0,0));return original(self,steps)end;'
                   'assert(issue(100000,0,0)==1 and nextId==2)')

    def test_odd_amount_and_all_revive_categories_are_not_rounded_down(self):
        self.check('issue(100001,0,0);assert(invoices[1].invoice_value==100001);'
                   'for i,fee in ipairs({500000,900000,300000,400000}) do '
                   'local id=issue(fee,fee,1,{i+1});assert(invoices[id].invoice_value==fee)end;assert(#credits==0)')

    def test_invalid_totals_and_revive_details_still_rejected(self):
        self.check('assert(not MedicalEmsBilling.split(1,2,0));assert(not MedicalEmsBilling.split(1.5,0,0));'
                   'assert(not MedicalEmsBilling.split(100,1,0));assert(not MedicalEmsBilling.split(0/0,0,0));'
                   'assert(MedicalEmsBilling.split(100000,100000,1).payout==0)')

    def test_existing_discounted_invoice_keeps_recorded_amount_on_retry(self):
        self.check("issue(100000,0,0);row(1).amount=50000;row(1).status='cash_paid';"
                   'invoices[1].invoice_value=50000;local id,amount=issue(100000,0,0);'
                   'assert(id==1 and amount==50000 and nextId==2 and #credits==0)')

    def test_old_compensation_queue_is_not_paid(self):
        self.check("issue(100000,0,0);row(1).status='cash_waiting';row(1).payout_amount=50000;"
                   "MedicalEmsBilling.settle();assert(#credits==0 and row(1).status=='cash_waiting')")

    def test_legacy_non_coupon_bank_distribution_is_preserved(self):
        self.check("""
        issue(500000,0,0)
        local p=row(1);p.status='waiting';p.payout_amount=350000
        invoices[1].author_identifier='doctor';invoices[1].notes='[MEDIORA_EMS_V1] legacy'
        pay(1);MedicalEmsBilling.settle()
        assert(#credits==1 and credits[1].kind=='bank' and credits[1].amount==350000 and bank==150000)
        MedicalEmsBilling.settle();assert(#credits==1)
        """)

    def test_system_issuer_and_record_validation_remain(self):
        self.check("issue(100000,0,0);assert(invoices[1].author_identifier=='mediora_ems:ambulance');"
                   "assert(row(1).doctor_id=='doctor');"
                   "assert(not pcall(MedicalEmsBilling.create,{society='fake'}))")


if __name__ == '__main__':
    unittest.main()


