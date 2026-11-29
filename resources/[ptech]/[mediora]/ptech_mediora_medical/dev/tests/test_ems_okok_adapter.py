"""導入用okokBilling差し替えコードの実関数をLuaで試験する。"""
from pathlib import Path
import unittest
from lupa.lua54 import LuaRuntime

ROOT = Path(__file__).resolve().parents[2]
SOURCE = (ROOT/'install/okokBilling/sv_utils.lua').read_text(encoding='utf-8')
PREFIX = SOURCE[:SOURCE.index('QBCore =')]
MYSQL_EXECUTE = SOURCE[SOURCE.index('function MySQLexecute('):SOURCE.index('function MySQLfetchAll(')]
AUTHOR = SOURCE[SOURCE.index('function authorInvoiceReceive('):SOURCE.index('function societyPayInvoice(')]
SOCIETY = SOURCE[SOURCE.index('function societyPayInvoice('):SOURCE.index('QBCore.Functions.CreateCallback(Config.EventPrefix..":PayReference"')]
REFERENCE = SOURCE[SOURCE.index('QBCore.Functions.CreateCallback(Config.EventPrefix..":PayReference"'):SOURCE.index('RegisterServerEvent(Config.EventPrefix..":PayInvoice")')]


class AdapterTest(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute('''
        Config={DatabaseTable='okokbilling',AuthorReceivesAPercentage=true,AuthorPercentage=10,
          SocietyReceivesLessWithVAT=false,EventPrefix='okokBilling',AuthorReceiveNotification=false}
        local registered={}
        exports=setmetatable({okokBanking={AddMoney=function(_,society,amount)deposit=amount end}},
          {__call=function(_,name,fn)registered[name]=fn end})
        function capability()return registered.medioraEmsAdapter()end
        receiver={PlayerData={source=1,citizenid='patient'}}
        author={PlayerData={source=2,citizenid='doctor'}}
        callbacks={}
        QBCore={Functions={GetPlayerByCitizenId=function(id)return id=='patient'and receiver or author end,
          GetPlayer=function()return receiver end,CreateCallback=function(name,fn)callbacks[name]=fn end}}
        function getMoneyAmount()return 2000000 end
        function removeMoney(_,_,amount)charged=amount end
        function addMoney(_,_,amount)authorMoney=(authorMoney or 0)+amount end
        function TriggerClientEvent()end
        function TriggerEvent(name,id)receipts=(receipts or 0)+1;assert(name=='ptech_mediora_medical:emsBill:paid'and id==77)end
        Webhook=''
        invoice={id=77,ref_id='OK123',invoice_value=1300000,receiver_identifier='patient',author_identifier='doctor',
          society='ambulance',notes='[MEDIORA_EMS_V1] a',status='unpaid'}
        MySQL={Async={}}
        function MySQL.Async.execute(sql,args,cb)
          if sql:find('SET status = "paid"',1,true)then invoice.status='paid';cb(1)
          elseif sql:find('payment_confirmed=1',1,true)then confirmed=true;cb(1)
          elseif sql:find('UPDATE okokbanking_societies',1,true)then societyQuery=sql;bankChange=args['@value'];cb(1)
          else error('unexpected SQL '..sql)end
        end
        function MySQL.Async.fetchAll(sql,args,cb)
          if sql:find('status="paid"',1,true)then cb(invoice.status=='paid'and{invoice}or{})
          elseif sql:find('FROM okokbilling',1,true)then cb({invoice})
          else cb({{value=0,society='ambulance'}})end
        end
        function MySQLfetchAll(sql,args,cb)return MySQL.Async.fetchAll(sql,args,cb)end
        ''')
        self.lua.execute(PREFIX + MYSQL_EXECUTE + AUTHOR + SOCIETY + REFERENCE)

    def check(self, code):
        self.lua.execute(code)

    def test_managed_invoice_full_deposit_without_default_commission(self):
        self.check("societyPayInvoice(invoice,function(result)assert(result=='paid with success')end);assert(charged==1300000 and deposit==1300000);assert(not authorMoney and confirmed and receipts==1)")

    def test_other_society_invoice_keeps_original_ten_percent(self):
        self.check("invoice.notes='通常の請求';societyPayInvoice(invoice,function()end);assert(deposit==1170000 and authorMoney==130000 and not confirmed and not receipts)")

    def test_autopay_without_callback_still_confirms_receipt(self):
        self.check("societyPayInvoice(invoice,nil);assert(deposit==1300000 and confirmed and receipts==1 and not authorMoney)")

    def test_reference_payment_update_uses_same_receipt_hook(self):
        self.check("MySQLexecute('UPDATE okokbilling SET status = \"paid\", paid_date=CURRENT_TIMESTAMP() WHERE ref_id=@ref_id',{['@ref_id']='OK123'},function()finished=true end);assert(finished and confirmed and receipts==1)")

    def test_incompatible_banking_or_tax_is_reported(self):
        self.check("assert(capability().version==1 and capability().fullSocietyDeposit);Config.QBManagement=true;assert(not capability().fullSocietyDeposit);Config.QBManagement=false;Config.SocietyReceivesLessWithVAT=true;assert(not capability().fullSocietyDeposit)")

    def test_personal_invoice_does_not_trigger_medical_hook(self):
        self.check("invoice.society='';invoice.notes='個人医療費';MySQLexecute('UPDATE okokbilling SET status = \"paid\" WHERE ref_id=@ref_id',{['@ref_id']='OK123'},function()end);assert(not confirmed and not receipts)")

    def test_reference_payment_uses_atomic_full_society_deposit(self):
        self.check("callbacks['okokBilling:PayReference'](1,function(result)assert(result=='paid with success')end,'OK123');assert(charged==1300000 and bankChange==1300000 and societyQuery:find('value = value + @value',1,true));assert(confirmed and receipts==1 and not authorMoney)")

    def test_managed_payment_stops_when_bank_configuration_is_incompatible(self):
        self.check("Config.SocietyReceivesLessWithVAT=true;societyPayInvoice(invoice,function()stopped=true end);assert(stopped and not charged and not deposit and not receipts)")


if __name__ == '__main__':
    unittest.main()
