"""実サーバーの請求先候補・選択・送信時の検証。FiveM/DBはモック。"""
import unittest
from test_wounds import ServerTest

class RecipientTest(unittest.TestCase):
    check=ServerTest.check
    def setUp(self):
        ServerTest.setUp(self)
        self.check("""
        locations={[1]=0,[2]=1,[3]=2};buckets={};sent={};notifications={}
        local function vector(x)return setmetatable({x=x},{__sub=function(a,b)return setmetatable({x=a.x-b.x},{__len=function(v)return math.abs(v.x)end})end})end
        function GetEntityCoords(ped)return vector(locations[ped]or 100)end
        function GetPlayerRoutingBucket(id)return buckets[id]or 0 end
        function TriggerClientEvent(name,target,value)notifications[#notifications+1]={name,target,value}end
        exports.oxmysql={insert_async=function(_,sql,args)sent[#sent+1]=args;return #sent end}
        assert(finish(start('pmediora_icepack')).ok)
        function bill(payer,id)return invoke('billChart',1,2,chartId,nil,nil,payer,id)end
        """)

    def test_nearby_people_exclude_doctor(self):
        self.check("local r=invoke('billingRecipients',1,2,chartId);assert(#r.recipients==2);assert(r.recipients[1].serverId==2 and r.recipients[1].isPatient);assert(r.recipients[2].citizenId=='citizen-3' and r.recipients[2].distance==2)")

    def test_other_bucket_and_out_of_range_excluded(self):
        self.check("buckets[3]=1;assert(#invoke('billingRecipients',1,2,chartId).recipients==1);buckets[3]=0;locations[3]=3.1;assert(#invoke('billingRecipients',1,2,chartId).recipients==1)")

    def test_default_remains_patient(self):
        self.check("assert(bill().ok);assert(sent[1][1]=='citizen-2' and sent[1][7]==80000)")

    def test_selected_payer_changes_bill_but_preserves_patient_chart(self):
        self.check("assert(bill(3,'citizen-3').ok);assert(sent[1][1]=='citizen-3' and sent[1][7]==80000);local r=invoke('getPatientCharts',1,2);assert(r.patient.citizenId=='citizen-2' and r.charts[1].invoiceTotal==80000);local e=r.charts[1].events[#r.charts[1].events];assert(e.payerId=='citizen-3');assert(notifications[#notifications][2]==3)")

    def test_missing_or_changed_identity_rejected(self):
        self.check("assert(bill(3).error);assert(bill(3,'different').error);assert(#sent==0)")

    def test_disconnected_out_of_range_or_other_bucket_rejected(self):
        self.check("locations[3]=3.1;assert(bill(3,'citizen-3').error);locations[3]=2;buckets[3]=1;assert(bill(3,'citizen-3').error);buckets[3]=0;players[3]=nil;assert(bill(3,'citizen-3').error);assert(#sent==0)")

    def test_off_duty_and_self_payer_rejected(self):
        self.check("assert(bill(1,'citizen-1').error);players[1].PlayerData.job.onduty=false;assert(invoke('billingRecipients',1,2,chartId).error);assert(bill(3,'citizen-3').error)")

    def test_repeated_request_does_not_send_again(self):
        self.check("assert(bill(3,'citizen-3').ok);assert(bill(2,'citizen-2').ok);assert(#sent==1)")

    def test_recipient_rechecked_after_billing_lookup(self):
        self.check("MedicalEmsBilling={split=function()return{}end,available=function()return true end,create=function(data)locations[3]=10;data.validate();return 100 end};assert(bill(3,'citizen-3').error);assert(#sent==0);assert(invoke('getPatientCharts',1,2).charts[1].pendingBilling.hasPending)")

if __name__=='__main__':unittest.main()
