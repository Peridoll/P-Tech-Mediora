"""実際のMedicalサーバーでカルテの有効期間と履歴の遷移を検証する。"""
import unittest
import test_wounds


class LifecycleTest(unittest.TestCase):
    def setUp(self):
        test_wounds.ServerTest.setUp(self)
        self.lua.execute((test_wounds.ROOT / 'main/shared/private_billing.lua').read_text(encoding='utf-8'))
    check = test_wounds.ServerTest.check

    def load_phoenix(self):
        for file in ['main/shared/private_medic.lua','main/server/private_medic.lua']:
            self.lua.execute((test_wounds.ROOT/file).read_text(encoding='utf8'))
        self.check("""
        stock.pmediora_phoenixkit=1
        exports.wasabi_ambulance={RevivePlayer=function(_,target)deadFlags[target]=false end}
        function phoenix(target,mode)
            local task=invoke('private:begin',1,target,mode or 'revive')
            assert(task.ok,task.error);clock=clock+task.duration
            local result=invoke('private:finish',1,task.token)
            assert(result.ok,result.error)
            assert(invoke('private:finish',1,task.token).error)
        end
        """)

    def test_phoenix_then_examination_bills_one_revive_and_preserves_history(self):
        self.load_phoenix()
        self.check("""
        deadFlags[2]=true
        phoenix(2)
        local chart=invoke('chartStatus',1,2,chartId)
        assert(chart.treatmentComplete and chart.pendingBilling.revives==1)
        assert(makeChart()==chartId)
        chart=invoke('chartStatus',1,2,chartId)
        assert(chart.pendingBilling.revives==1 and chart.pendingBilling.hasPending)
        local calls=0
        exports.oxmysql={insert_async=function(_,_,params)
            calls=calls+1;assert(params[7]==500000);return 999
        end}
        assert(invoke('billChart',1,2,chartId,'hospital').ok)
        assert(invoke('billChart',1,2,chartId,'hospital').ok and calls==1)
        """)

    def test_phoenix_ends_old_exams_but_later_examination_keeps_new_chart_invoice(self):
        self.load_phoenix()
        self.check("""
        damage(3,'cut',30)
        assert(not invoke('inspect',1,3).error)
        assert(not invoke('confirm',1,3,{},true).error)
        -- 別患者を診察中の医師は終了させない。
        assert(not invoke('inspect',3,2).error)
        local other=invoke('confirm',3,2,{},true)
        local ended=0
        TriggerClientEvent=function(name,examiner,target)
            if name=='ptech_mediora_medical:phoenixExaminationFinished' then
                assert(examiner==1 and target==3);ended=ended+1
            end
        end
        deadFlags[3]=true;phoenix(3)
        assert(ended==1 and invoke('createChart',1,3).error)
        local chart=invoke('getPatientCharts',1,3).charts[1]
        assert(chart.treatmentComplete and chart.pendingBilling.revives==1)
        local originalId=chart.chartId
        assert(not invoke('inspect',1,3).error)
        local exam=invoke('confirm',1,3,{},true)
        clock=clock+exam.duration
        chart=invoke('createChart',1,3).chart
        assert(chart and chart.chartId==originalId and chart.pendingBilling.revives==1)
        assert(ended==1) -- 別患者の診察には終了通知を送らない。
        """)

    def test_phoenix_heal_then_examination_preserves_one_billable_treatment(self):
        self.load_phoenix()
        self.check("""
        phoenix(2,'heal')
        assert(makeChart()==chartId)
        local chart=invoke('chartStatus',1,2,chartId)
        assert(chart.treatmentComplete and #chart.pendingBilling.events==1 and chart.pendingBilling.revives==0)
        local calls=0
        exports.oxmysql={insert_async=function(_,_,params)
            calls=calls+1;assert(params[7]==400000);return 777
        end}
        assert(invoke('billChart',1,2,chartId,nil,400000).ok)
        assert(invoke('billChart',1,2,chartId,nil,400000).ok and calls==1)
        """)

    def run_real_invoice_flow(self, legacy=False, obsolete_coupon=False):
        self.check("""
        cashGrants={};invoiceRows={};billingThreads={};savedInvoice=nil;heldTickets=0
        local originalSearch=exports.ox_inventory.Search
        exports.ox_inventory.Search=function(self,target,mode,item,...)
            if item=='medicticket_v2'then return heldTickets end
            return originalSearch(self,target,mode,item,...)
        end
        function GetResourceState()return 'started'end
        function CreateThread(fn)billingThreads[#billingThreads+1]=fn end
        exports.qbx_core.GetPlayerByCitizenId=function(_,id)
            for _,p in pairs(players)do if p.PlayerData.citizenid==id then return p end end
        end
        exports.qbx_core.Save=function()end
        exports.qbx_core.AddMoney=function(_,id,kind,amount)
            cashGrants[#cashGrants+1]={id=id,kind=kind,amount=amount};return true
        end
        exports.oxmysql={
            scalar_async=function()return string.rep('a',64)end,
            single_async=function(_,sql)
                if sql:find('MIN(UNIX_TIMESTAMP',1,true) or sql:find('MIN(issued_at)',1,true)then return {}end
                return savedInvoice
            end,
            query_async=function(_,sql,args)
                if sql:find('CREATE TABLE',1,true) or sql:find('ALTER TABLE',1,true)then return {}end
                if sql:find('SELECT society FROM',1,true)then return {{society='ambulance'}}end
                if sql:find("WHERE status='cash_waiting'",1,true)then
                    return savedInvoice and savedInvoice.status=='cash_waiting' and {savedInvoice}or{}
                end
                error('unexpected query '..sql)
            end,
            update_async=function(_,sql,args)
                if sql:find("status IN ('paying','cash_paying')",1,true)then return 0 end
                if sql:find("SET status='cash_paying'",1,true)then
                    if savedInvoice.status~='cash_waiting'then return 0 end
                    savedInvoice.status='cash_paying';return 1
                end
                if sql:find('SET status=?',1,true)then savedInvoice.status=args[1];return 1 end
                error('unexpected update '..sql)
            end,
            transaction_async=function(_,steps)
                local a,b=steps[1].values,steps[2].values
                local eventId=steps[3].values[2]
                assert(type(eventId)=='number' and eventId>0,'real chart event must have a stable ID')
                assert(invoke('getPatientCharts',1,2).charts[1].events[eventId].kind=='treatment')
                invoiceRows[#invoiceRows+1]=a
                savedInvoice={invoice_id=77,request_token=b[1],doctor_id=b[3],amount=b[6],
                    treatment_amount=b[7],revive_amount=b[8],payout_amount=b[10],payer_id=b[11],status='issued'}
                return true
            end,
        }
        """)
        self.lua.execute((test_wounds.ROOT/'main/server/ems_billing.lua').read_text(encoding='utf-8'))
        self.check("billingThreads[1]();assert(finish(start('pmediora_icepack')).ok)")
        if obsolete_coupon:
            self.check("heldTickets=1")
        if legacy:
            self.check("for _,e in ipairs(invoke('getPatientCharts',1,2).charts[1].events)do e.id=nil end")
        self.check("""
        assert(invoke('billChart',1,2,chartId).ok)
        local expected=80000
        local grants=0
        assert(#invoiceRows==1 and invoiceRows[1][7]==expected)
        assert(#cashGrants==grants)
        if grants>0 then assert(cashGrants[1].id=='citizen-1' and cashGrants[1].kind=='cash' and cashGrants[1].amount==40000)end
        local chart=invoke('getPatientCharts',1,2).charts[1]
        assert(chart.invoiceTotal==expected and chart.invoicePercent==nil and not chart.pendingBilling.hasPending)
        assert(invoke('billChart',1,2,chartId).ok and #cashGrants==grants and #invoiceRows==1)
        """)

    def test_real_treatment_to_invoice_and_cash_uses_actual_billing_module(self):
        self.run_real_invoice_flow()

    def test_obsolete_coupon_does_not_reduce_real_invoice_or_pay_cash(self):
        self.run_real_invoice_flow(obsolete_coupon=True)

    def test_saved_events_without_ids_can_be_billed_once(self):
        self.run_real_invoice_flow(legacy=True)

    def test_examination_and_chart_no_longer_query_discount_history(self):
        self.check("""
        MedicalEmsBilling={ticketPercent=function()error('obsolete lookup must not be called')end}
        assert(makeChart()==chartId)
        local chart=invoke('getPatientCharts',1,2).charts[1]
        assert(chart and chart.invoicePercent==nil)
        local original=os.time();os.time=function()return original+1801 end
        assert(makeChart()~=chartId)
        """)

    def test_ems_treatment_rates_match_approved_table(self):
        self.check("""
        local cases={
            {'pmediora_firstaidkit',1,100000},
            {'pmediora_coolingspray',3,60000},
            {'pmediora_icepack',3,60000},
            {'pmediora_protectivecast',1,50000},
            {'pmediora_suturekit',3,60000},
            {'pmediora_needleandthread',3,60000},
            {'pmediora_bandage',1,0},
            {'pmediora_hemostatic',1,0},
            {'pmediora_bulletextractionkit',3,30000},
            {'pmediora_surgicalforceps',3,30000},
            {'pmediora_burncream',3,60000},
            {'pmediora_medicatedbandage',3,60000},
            {'pmediora_ivdrip',1,50000},
        }
        local total=0
        for _,case in ipairs(cases)do
            MedicalRecordTreatment(2,chartId,case[1],case[2],'right_leg',1)
            total=total+case[3]
            local chart=invoke('getPatientCharts',1,2).charts[1]
            assert(chart.pendingBilling.amount==total,case[1])
            assert(chart.totalCharge==total and chart.treatmentFee==0)
            assert(not chart.unpriced and not chart.pendingBilling.unpriced)
            assert(chart.events[#chart.events].amount==case[3])
        end
        assert(Config.PrivateBilling.Presets.heal==400000)
        assert(Config.PrivateBilling.Presets.revive==1200000)
        assert(Config.PrivateBilling.NoCrutchFee==2800000)
        """)

    def test_ems_cooling_invoice_uses_point_rate_without_common_fee(self):
        self.check("""
        local billed
        exports.oxmysql={insert_async=function(_,_,params)billed=params[7];return 101 end}
        MedicalRecordTreatment(2,chartId,'pmediora_coolingspray',3,'right_leg',1)
        assert(invoke('billChart',1,2,chartId).ok and billed==60000)
        assert(not invoke('getPatientCharts',1,2).charts[1].pendingBilling.hasPending)
        """)

    def test_expiry_is_thirty_minutes_from_last_update(self):
        self.check("""
        local original=os.time()
        os.time=function()return original+1799 end
        assert(not invoke('getPatientCharts',1,2).charts[1].expired)
        chartId=makeChart()
        os.time=function()return original+1801 end
        assert(not invoke('getPatientCharts',1,2).charts[1].expired)
        os.time=function()return original+3599 end
        assert(invoke('getPatientCharts',1,2).charts[1].expired)
        assert(start('pmediora_icepack').error and writes==0)
        assert(makeChart()~=chartId)
        """)

    def test_reexam_merges_new_wound_and_clears_warning(self):
        self.check("""
        damage(2,'pin',0,'head')
        local chart=invoke('getPatientCharts',1,2).charts[1]
        assert(chart.needsReview and not chart.canTreat)
        assert(start('pmediora_icepack').error and writes==0)
        assert(makeChart()==chartId)
        chart=invoke('getPatientCharts',1,2).charts[1]
        assert(not chart.needsReview and #chart.injuries==3 and chart.canTreat)
        """)

    def test_health_loss_does_not_require_reexam_or_interrupt_treatment(self):
        self.check("""
        local task=start('pmediora_icepack')
        assert(task.token,task.error)
        healths[2]=175
        local chart=invoke('chartStatus',1,2,chartId)
        assert(not chart.needsReview and chart.vitals.health==75 and chart.canTreat)
        healths[2]=150
        MedicalChartHealthChanged(2)
        assert(finish(task).ok and writes>0)
        assert(not invoke('chartStatus',1,2,chartId).needsReview)
        """)

    def test_unaccounted_health_gain_still_requires_reexam(self):
        self.check("""
        healths[2]=150;chartId=makeChart()
        healths[2]=175
        local chart=invoke('chartStatus',1,2,chartId)
        assert(chart.needsReview and not chart.canTreat)
        assert(makeChart()==chartId)
        assert(not invoke('chartStatus',1,2,chartId).needsReview)
        """)

    def test_health_loss_with_new_wound_or_down_still_requires_reexam(self):
        self.check("""
        local task=start('pmediora_icepack')
        healths[2]=175
        damage(2,'pin',0,'head')
        assert(invoke('chartStatus',1,2,chartId).needsReview)
        assert(finish(task).error and writes==0)
        chartId=makeChart()
        deadFlags[2]=true;healths[2]=0
        assert(invoke('chartStatus',1,2,chartId).needsReview)
        """)

    def test_health_loss_before_medication_acknowledgement_keeps_chart_valid(self):
        self.check("""
        healths[2]=150;chartId=makeChart();stock.pmediora_firstaidkit=1
        assert(finish(start('pmediora_firstaidkit','upper_body')).ok)
        healths[2]=140
        MedicalChartHealthChanged(2)
        assert(not invoke('chartStatus',1,2,chartId).needsReview)
        healths[2]=175
        assert(not invoke('chartStatus',1,2,chartId).needsReview)
        """)

    def test_expected_medication_healing_does_not_require_reexam(self):
        self.check("""
        healths[2]=150;chartId=makeChart();stock.pmediora_firstaidkit=1
        assert(finish(start('pmediora_firstaidkit','upper_body')).ok)
        healths[2]=200
        assert(not invoke('chartStatus',1,2,chartId).needsReview)
        """)

    def test_treated_findings_become_reviewed_after_reexam(self):
        self.check("""
        assert(finish(start('pmediora_icepack')).ok)
        local chart=invoke('chartStatus',1,2,chartId)
        assert(chart.findingStates['1']=='treated')
        assert(chart.findingTreatments['1'][1].actor=='患者 1')
        assert(chart.findingTreatments['1'][1].amount==80000)
        assert(makeChart()==chartId)
        chart=invoke('chartStatus',1,2,chartId)
        assert(chart.findingStates['1']=='reviewed')
        assert(chart.findingStates['2']=='active')
        """)

    def test_down_is_not_complete_even_without_wounds(self):
        self.check("""
        assert(finish(start('pmediora_icepack')).ok)
        assert(finish(start('pmediora_protectivecast')).ok)
        deadFlags[2]=true
        chartId=makeChart()
        assert(not invoke('chartStatus',1,2,chartId).treatmentComplete)
        """)

    def test_complete_and_invoiced_is_used_even_before_expiry(self):
        self.check("""
        exports.oxmysql={insert_async=function()return 99 end}
        assert(finish(start('pmediora_icepack')).ok)
        assert(finish(start('pmediora_protectivecast')).ok)
        assert(invoke('billChart',1,2,chartId).ok)
        local chart=invoke('chartStatus',1,2,chartId)
        assert(chart.used and chart.treatmentComplete and not chart.expired)
        assert(makeChart()~=chartId)
        """)

    def test_partial_invoice_does_not_make_chart_used(self):
        self.check("""
        exports.oxmysql={insert_async=function()return 99 end}
        assert(finish(start('pmediora_icepack')).ok)
        assert(invoke('billChart',1,2,chartId).ok)
        assert(not invoke('chartStatus',1,2,chartId).used)
        assert(finish(start('pmediora_protectivecast')).ok)
        assert(not invoke('chartStatus',1,2,chartId).used)
        assert(invoke('billChart',1,2,chartId).ok)
        assert(invoke('chartStatus',1,2,chartId).used)
        """)

    def test_required_count_uses_actual_server_plan(self):
        self.check("""
        local result=invoke('getPatientCharts',1,2)
        assert(result.treatmentPlans['pmediora_icepack:right_leg'].count==4)
        assert(result.treatmentPlans['pmediora_protectivecast:right_leg'].count==1)
        assert(not result.treatmentPlans['pmediora_icepack:left_arm'])
        """)

    def test_phoenix_and_private_invoice_record_history(self):
        self.check("""
        local before=MedicalWoundServer.report(2).rows
        players[1].PlayerData.job.name='private_medic'
        MedicalWoundServer.restorePrivatePatient(2,'citizen-2','heal')
        MedicalRecordPrivateCare(1,2,'heal',before)
        local chart=invoke('getPatientCharts',3,2).charts[1]
        assert(chart.events[#chart.events].item=='pmediora_phoenixkit')
        assert(chart.findingStates['1']=='treated')
        MedicalRecordPrivateInvoice(1,2,123,400000,'heal')
        MedicalRecordPrivateInvoice(1,2,123,400000,'heal')
        chart=invoke('getPatientCharts',3,2).charts[1]
        assert(chart.invoiceId==123 and chart.used)
        assert(chart.events[#chart.events].kind=='invoice')
        assert(chart.events[#chart.events-1].kind=='treatment')
        """)

    def test_status_authorization_and_identity(self):
        self.check("""
        players[1].PlayerData.job.onduty=false
        assert(invoke('chartStatus',1,2,chartId).error)
        players[1].PlayerData.job.onduty=true
        players[2].PlayerData.citizenid='replacement'
        assert(invoke('chartStatus',1,2,chartId).error)
        """)

    def test_staged_billing_only_own_unbilled_events(self):
        self.check("""
        local amounts={}
        exports.oxmysql={insert_async=function(_,_,params)amounts[#amounts+1]=params[7];return #amounts end}
        assert(finish(start('pmediora_icepack')).ok)
        assert(invoke('billChart',1,2,chartId).ok and amounts[1]==80000)
        assert(finish(start('pmediora_protectivecast',nil,3),3).ok)
        local mine=invoke('getPatientCharts',1,2).charts[1]
        local theirs=invoke('getPatientCharts',3,2).charts[1]
        assert(not mine.pendingBilling.hasPending and theirs.pendingBilling.amount==50000)
        assert(mine.unbilledCount==1 and not mine.used)
        assert(invoke('billChart',1,2,chartId).ok and #amounts==1)
        assert(invoke('billChart',3,2,chartId).ok and amounts[2]==50000)
        assert(invoke('billChart',3,2,chartId).ok and #amounts==2)
        local done=invoke('chartStatus',1,2,chartId)
        assert(done.invoiceTotal==130000 and done.unbilledCount==0 and done.used)
        """)

    def test_treatment_then_revive_invoice_does_not_repeat_materials(self):
        self.check("""
        local amounts={}
        exports.oxmysql={insert_async=function(_,_,params)amounts[#amounts+1]=params[7];return #amounts end}
        assert(finish(start('pmediora_icepack')).ok)
        assert(invoke('billChart',1,2,chartId).ok and amounts[1]==80000)
        deadFlags[2]=true;chartId=makeChart()
        exports.wasabi_ambulance={RevivePlayer=function(_,target)deadFlags[target]=false end}
        assert(invoke('reviveChart',1,2,chartId).ok)
        local pending=invoke('getPatientCharts',1,2).charts[1].pendingBilling
        assert(pending.hasPending and pending.amount==0 and pending.revives==1)
        assert(invoke('billChart',1,2,chartId,'field').ok and amounts[2]==900000)
        """)

    def test_failed_invoice_preserves_unbilled_flags(self):
        self.check("""
        exports.oxmysql={insert_async=function()return nil end}
        assert(finish(start('pmediora_icepack')).ok)
        assert(invoke('billChart',1,2,chartId).error)
        local chart=invoke('getPatientCharts',1,2).charts[1]
        assert(chart.pendingBilling.amount==80000 and chart.unbilledCount==1 and not chart.invoiceId)
        """)

    def test_private_care_does_not_create_an_ems_chart(self):
        self.check("""
        players[1].PlayerData.job.name='private_medic'
        MedicalRecordPrivateCare(1,3,'heal',{})
        local result=invoke('getPatientCharts',3,3)
        assert(#result.charts==0 and #result.treatmentHistory==1)
        assert(result.treatmentHistory[1].private and not result.treatmentHistory[1].invoiceId)
        MedicalRecordPrivateInvoice(1,3,222,400000,'heal')
        assert(invoke('getPatientCharts',3,3).treatmentHistory[1].invoiceId==222)
        """)

    def test_ems_phoenix_creates_chart_and_records_kit(self):
        self.check("""
        MedicalRecordPrivateCare(1,3,'heal',{})
        local result=invoke('getPatientCharts',3,3)
        assert(#result.charts==1)
        local event=result.charts[1].events[1]
        assert(event.item=='pmediora_phoenixkit' and event.billable and event.actorId=='citizen-1')
        """)

    def test_reexam_correction_clears_on_next_completion(self):
        self.check("""
        assert(finish(start('pmediora_icepack')).ok)
        assert(finish(start('pmediora_protectivecast')).ok)
        assert(invoke('chartStatus',1,2,chartId).treatmentComplete)
        damage(2,'pin',0,'head');stock.pmediora_bulletextractionkit=1
        assert(makeChart()==chartId)
        assert(invoke('chartStatus',1,2,chartId).stampCorrected)
        assert(finish(start('pmediora_bulletextractionkit','head')).ok)
        local done=invoke('chartStatus',1,2,chartId)
        assert(done.treatmentComplete and not done.stampCorrected)
        """)

    def test_health_change_notice_requires_own_session(self):
        self.check("""
        local session=syncPatient(2);local checks=0
        MedicalChartHealthChanged=function(target)assert(target==2);checks=checks+1 end
        source=2
        emit('ptech_mediora_medical:healthChanged','citizen-2','forged')
        emit('ptech_mediora_medical:healthChanged','citizen-3',session.token)
        assert(checks==0)
        emit('ptech_mediora_medical:healthChanged','citizen-2',session.token)
        assert(checks==1)
        """)

    def test_private_invoice_does_not_revalidate_expired_chart(self):
        self.check("""
        players[1].PlayerData.job.name='private_medic'
        local before=MedicalWoundServer.report(2).rows
        MedicalWoundServer.restorePrivatePatient(2,'citizen-2','heal')
        MedicalRecordPrivateCare(1,2,'heal',before)
        local original=os.time();os.time=function()return original+1801 end
        MedicalRecordPrivateInvoice(1,2,555,400000,'heal')
        local chart=invoke('getPatientCharts',3,2).charts[1]
        assert(chart.expired and chart.invoiceId==555)
        """)

    def test_concurrent_invoice_does_not_duplicate_charge(self):
        self.check("""
        local calls=0
        exports.oxmysql={insert_async=function()
            calls=calls+1
            assert(invoke('billChart',1,2,chartId).error)
            return 77
        end}
        assert(finish(start('pmediora_icepack')).ok)
        assert(invoke('billChart',1,2,chartId).ok and calls==1)
        """)

    def test_ems_invoice_passes_server_calculated_split_to_ledger(self):
        self.check("""
        MedicalEmsBilling={create=function(data)captured=data;return 77 end}
        assert(finish(start('pmediora_icepack')).ok)
        assert(invoke('billChart',1,2,chartId).ok)
        assert(captured.amount==80000 and captured.reviveAmount==0 and captured.revives==0)
        assert(captured.society=='ambulance' and captured.doctor=='citizen-1')
        assert(#captured.events==1 and captured.events[1].actorId=='citizen-1')
        """)

    def test_manual_revive_invoice_requires_category_and_keeps_split(self):
        self.check("""
        MedicalEmsBilling={create=function(data)captured=data;return 77 end}
        deadFlags[2]=true;chartId=makeChart()
        exports.wasabi_ambulance={RevivePlayer=function(_,target)deadFlags[target]=false end}
        assert(invoke('reviveChart',1,2,chartId).ok)
        assert(invoke('billChart',1,2,chartId,nil,1000000).error and not captured)
        assert(invoke('billChart',1,2,chartId,'field',1000000).ok)
        assert(captured.amount==1000000 and captured.reviveAmount==900000 and captured.revives==1)
        """)


if __name__ == '__main__':
    unittest.main()
