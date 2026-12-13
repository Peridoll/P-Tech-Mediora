"""実際の傷モデル・料金計算・アクティビティ治療を実行。FiveMと請求DBのみモック。"""
import unittest
import test_wounds
from lupa.lua54 import LuaRuntime


class ActivityCareTest(unittest.TestCase):
    check = test_wounds.ServerTest.check

    def setUp(self):
        test_wounds.ServerTest.setUp(self)
        self.lua.execute((test_wounds.ROOT/'main/shared/private_medic.lua').read_text(encoding='utf8'))
        self.check("""
        caller='nova-survivalgame';invoiceRows={};ledgers={};notices={};txCalls=0;nextInvoice=100
        function GetInvokingResource()return caller end
        local oldExport=getmetatable(exports).__call
        getmetatable(exports).__call=function(self,name,fn)oldExport(self,name,fn)end
        MedicalEmsBilling={available=function()return not unavailable end}
        TriggerClientEvent=function(name,target,data)
            notices[#notices+1]={name=name,target=target,data=data}
            if name=='ptech_mediora_medical:health' then healths[target]=200 end
        end
        local tokens={}
        exports.oxmysql={
          query_async=function()return {{society='ambulance'}}end,
          scalar_async=function(_,_,args)
            if not tokens[args[1]]then tokens[args[1]]=string.format('%064d',#tokens+1);tokens[#tokens+1]=args[1]end
            return tokens[args[1]]
          end,
          single_async=function(_,_,args)return ledgers[args[1]]end,
          transaction_async=function(_,steps)
            txCalls=txCalls+1
            if failDB then return false end
            for i=1,#steps,2 do
                local a,b=steps[i].values,steps[i+1].values
                local _,n=steps[i].query:gsub('%?','');assert(n==#a,'invoice placeholders')
                local _,m=steps[i+1].query:gsub('%?','');assert(m==#b,'ledger placeholders')
                nextInvoice=nextInvoice+1
                invoiceRows[#invoiceRows+1]={patient=a[1],author=a[3],society=a[5],amount=a[7]}
                ledgers[b[1]]={invoice_id=nextInvoice}
            end
            return true
          end,
        }
        """)
        self.lua.execute((test_wounds.ROOT/'main/server/activity_care.lua').read_text(encoding='utf8'))
        self.check("function care(ids,phase,run)return exported.survivalGameCare(ids,phase or 'start',run or 'test')end")

    def test_injured_start_bills_normal_ems_price_and_completely_heals(self):
        self.check("""
        healths[2]=140
        local quote=MedicalActivityCare.quote(state())
        assert(quote.amount==130000) -- 重打撲4p×2万円＋骨折5万円
        assert(care({2}).ok)
        assert(#invoiceRows==1 and invoiceRows[1].amount==130000)
        assert(invoiceRows[1].society=='ambulance' and invoiceRows[1].author=='mediora_ems:ambulance')
        assert(#MedicalWoundServer.report(2).rows==0 and healths[2]==200)
        local chart=invoke('getPatientCharts',1,2).charts[1]
        assert(not chart.pendingBilling.hasPending and chart.invoiceTotal==130000)
        local found=false
        for _,n in ipairs(notices)do if n.data and type(n.data)=='table' and n.data.description=='医者の治療を受けました'then found=true end end
        assert(found)
        """)

    def test_healthy_hp_only_is_free_and_has_no_doctor_notice(self):
        self.check("healths[3]=120;assert(care({3}).ok);assert(healths[3]==200 and #invoiceRows==0 and txCalls==0);"
                   "for _,n in ipairs(notices)do assert(type(n.data)~='table' or n.data.description~='医者の治療を受けました')end")

    def test_repeat_start_and_finish_do_not_issue_another_bill(self):
        self.check("""
        assert(care({2}).ok and care({2}).ok and #invoiceRows==1)
        damage(2,'cut',30,'head');healths[2]=130
        assert(care({2},'finish').ok and #invoiceRows==1 and healths[2]==200)
        assert(#MedicalWoundServer.report(2).rows==0)
        assert(invoke('getPatientCharts',1,2).charts[1].unbilledCount==0)
        """)

    def test_group_transaction_failure_does_not_heal_or_charge_anyone(self):
        self.check("damage(3,'cut',30);healths[2]=140;healths[3]=150;failDB=true;"
                   "assert(care({2,3}).error and #invoiceRows==0 and healths[2]==140 and healths[3]==150);"
                   "assert(#MedicalWoundServer.report(2).rows>0);failDB=false;assert(care({2,3}).ok and #invoiceRows==2)")

    def test_finish_does_not_require_billing_or_prices(self):
        self.check("unavailable=true;Config.EmsTreatmentPrices={};assert(care({2},'finish').ok);"
                   "assert(#invoiceRows==0 and #MedicalWoundServer.report(2).rows==0)")

    def test_only_survival_server_can_call_and_invalid_members_are_rejected(self):
        self.check("caller='other';assert(care({2}).error);caller='nova-survivalgame';"
                   "assert(care({2,2}).error and care({}).error and care({2},'fake').error);"
                   "assert(#invoiceRows==0 and #MedicalWoundServer.report(2).rows>0)")

    def test_down_or_busy_player_does_not_start_and_billing_unavailable_does_not_treat(self):
        self.check("deadFlags[2]=true;assert(care({2}).error);deadFlags[2]=false;"
                   "local task=start('pmediora_icepack');assert(task.token and care({2}).error);"
                   "invoke('treatment:cancel',1,task.token);unavailable=true;assert(care({2}).error and #invoiceRows==0)")

    def test_compound_tools_do_not_double_charge_bleeding(self):
        self.check("""
        local s=MedicalWounds.new()
        s.parts.head.wounds.cut=true;s.parts.head.sharp=30;s.parts.head.bleeding='active'
        local quote=MedicalActivityCare.quote(s)
        assert(quote.amount==40000)
        s.parts.head.wounds={};s.parts.head.bleeding='active'
        assert(MedicalActivityCare.quote(s).amount==0)
        """)

    def test_game_damage_is_not_recorded(self):
        self.check("""
        local old=Player
        Player=function(id)if id==2 then return {state={inSurvivalGame=true}}end;return old(id)end
        local revision=state().revision
        damage(2,'cut',30,'head')
        assert(state().revision==revision and not state().parts.head.wounds.cut)
        """)


class SurvivalGameIntegrationTest(unittest.TestCase):
    def setUp(self):
        self.lua=LuaRuntime()
        self.lua.execute("""
        Config={MinPerTeam=1,Arenas={{label='arena',center={x=0,y=0,z=0},radius=50,
          spawns={red={},blue={}}}},BucketBase=7000,OverviewTime=6,Countdown=5,ResultTime=8,KeepStress=false,HouseCut=0}
        l={id=1,host=1,bet=0,arenaChoice=1,timeLimit=10,players={[1]={name='one',team='red'},[2]={name='two',team='blue'}}}
        Lobbies={[1]=l};PlayerLobby={};InMatch={};calls={};timers={};started=0;aborted=0
        function GetGameTimer()return 100 end
        function getPlayer()return {}end
        function GetPlayerName()return 'player'end
        function getMoney()return 100 end
        function removeMoney()return true end
        function addMoney()end
        function GetPlayerPed(src)return src end
        function GetEntityCoords()return{x=0,y=0,z=0}end
        function GetEntityHeading()return 0 end
        function storeItems()return true end
        function restoreItems()end
        function teamCount(l,team)local n=0;for _,p in pairs(l.players)do if p.team==team then n=n+1 end end;return n end
        function pushUpdate()end
        function abortStart()aborted=aborted+1 end
        function medicalCare(ids,phase,key)
          calls[#calls+1]={phase=phase,key=key,count=#ids}
          if reject then return false,'medical unavailable'end
          return true
        end
        function SetRoutingBucketPopulationEnabled()end
        function SetPlayerRoutingBucket()end
        function acExempt()end
        function Player()return{state={set=function()end}}end
        function getStress()return 0 end
        function giveLoadout()return 1 end
        function TriggerClientEvent(name)if name=='nova-survivalgame:client:start'then assert(#calls==1);started=started+1 end end
        function CreateThread()end
        function SetTimeout(_,fn)timers[#timers+1]=fn end
        """)
        root=test_wounds.ROOT.parents[4]/'Novill Resource/nova-survivalgame'
        source=(root/'server/main.lua').read_text(encoding='utf8')
        start=source.split('local function startMatch(l)',1)[1].split('endMatch = function(l, forced)',1)[0]
        self.lua.execute('local function startMatch(l)'+start+';runStart=startMatch')
        finish=source.split('endMatch = function(l, forced)',1)[1].split('-- ロビー内の操作',1)[0]
        self.lua.execute('endMatch = function(l, forced)'+finish)
        self.root=root

    def test_start_and_finish_call_medical_once_at_correct_boundaries(self):
        self.lua.execute("assert(runStart(l));assert(started==2 and calls[1].phase=='start' and calls[1].count==2);"
                         "endMatch(l,'draw');assert(#calls==1);timers[1]();assert(#calls==2 and calls[2].phase=='finish');"
                         "assert(calls[1].key==calls[2].key)")

    def test_medical_failure_aborts_before_players_enter_match(self):
        self.lua.execute('reject=true;assert(not runStart(l));assert(aborted==1 and started==0 and next(InMatch)==nil)')

    def test_return_restores_normal_maximum_and_full_hp(self):
        source=(self.root/'client/main.lua').read_text(encoding='utf8')
        block='local function resetPed()'+source.split('local function resetPed()',1)[1].split('local function createZoneBlips()',1)[0]
        self.lua.execute("""
          saved={health=120,maxHealth=200,armour=10}
          function PlayerPedId()return 1 end
          function SetPedMaxHealth(_,n)max=n end
          function SetEntityMaxHealth(_,n)max=n end
          function SetEntityHealth(_,n)hp=n end
          function SetPedArmour()end;function SetPedSuffersCriticalHits()end
          function SetPlayerHealthRechargeMultiplier()end;function PlayerId()return 1 end
          function SetEntityInvincible()end;function ResetEntityAlpha()end;function FreezeEntityPosition()end
        """+block+';resetPed();assert(max==200 and hp==200)')


if __name__ == '__main__':
    unittest.main()
