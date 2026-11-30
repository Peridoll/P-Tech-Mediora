"""Run the active transport Lua against server/client mocks for automatic rescue."""
from pathlib import Path
import unittest

from lupa.lua54 import LuaRuntime
from test_rescue import COMMON, SERVER
from test_pickup import HARNESS

ROOT = Path(__file__).resolve().parents[2]

AUTO_SERVER = """
revives=0
function GetResourceState() return wasabiMissing and 'missing' or 'started' end
exports.wasabi_ambulance={RevivePlayer=function(_,src)
    if reviveFail then return false end
    revives=revives+1
end}

exports.ptech_mediora_core={getRescueSettings=function(_,pd) return pd,300000 end}
function GetEntityHealth(ped)
    for _,p in pairs(players) do
        if p.ped==ped then return p.PlayerData.metadata.isdead and 0 or 200 end
    end
    return 200
end
function SetPlayerRoutingBucket(src,bucket) buckets[src]=bucket end
function SetRoutingBucketPopulationEnabled() end
function SetTimeout(ms,fn) CreateThread(function() Wait(ms);fn() end) end
function call(name,src,...) return callbacks['ptech_mediora_rescue:pickupTest:'..name](src,...) end
function down(src,value)
    players[src].PlayerData.metadata.isdead=value
    players[src].state.dead=value and 'dead' or false
end
"""

AUTO_CLIENT = """
autoReady,manualEnabled,delivered=false,false,false
begins,finishes,cleanupCalls={},{},0
lib.callback.await=function(name,_,request,automatic)
    if name:find(':status$') then
        return {enabled=manualEnabled,duration=300000,remaining=0,
            autoReady=autoReady and not delivered}
    elseif name:find(':begin$') then
        wasAutomatic=automatic;begins[#begins+1]={request=request,automatic=automatic}
        return not rejectBegin
    elseif name:find(':revive$') then
        assert(delivered and wasAutomatic and not entities[heli] and not faded)
        if reviveRejected then return false end
        revived=true;reviveCalls=(reviveCalls or 0)+1;dead=false;return true
    elseif name:find(':finish$') then
        finishes[#finishes+1]=request;delivered=true;return true
    end
    error('unknown callback '..name)
end
function TriggerServerEvent(name,request) cleanupCalls=cleanupCalls+1 end
function CreateVehicle(_,x,y,z)
    nextEntity=nextEntity+1;heli=nextEntity;createdHelis=createdHelis+1
    entities[heli]={pos=vector3(x,y,z)};return heli
end
function CreatePedInsideVehicle(vehicle,_,_,seat)
    nextEntity=nextEntity+1;pilot=nextEntity;createdPilots=createdPilots+1
    entities[pilot]={pos=entities[vehicle].pos};seats[pilot]=vehicle;seatNumbers[pilot]=seat
    return pilot
end
function DoScreenFadeOut() faded=true end
function IsScreenFadedOut() return faded end
function DoScreenFadeIn() faded=false end
function RequestCollisionAtCoord() end
function HasCollisionLoadedAroundEntity() return true end
"""


def load(lua, name):
    lua.execute((ROOT / name).read_text(encoding='utf-8'))


class AutoRescueServerTest(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(COMMON + SERVER + AUTO_SERVER)
        load(self.lua, 'config.lua')
        load(self.lua, 'main/server/pickup_test.lua')

    def test_civilian_off_duty_is_allowed_only_after_full_30_minutes(self):
        self.lua.execute("""
        players[2].PlayerData.job={name='unemployed',onduty=false};down(2,true)
        runUntil(0) -- server observes even before the client polls status
        clock=1799999
        assert(not call('status',2).enabled and not call('status',2).autoReady)
        assert(not call('begin',2,11,true))
        assert(not call('begin',2,12,false))
        clock=1800000
        assert(call('status',2).autoReady)
        assert(call('begin',2,13,true))
        assert(not call('begin',2,14,true),'only one transport can run')
        """)

    def test_manual_pd_permission_and_wait_are_preserved(self):
        self.lua.execute("""
        runUntil(0);clock=299999
        assert(not call('begin',1,1,false))
        clock=300000
        assert(call('status',1).enabled and not call('status',1).autoReady)
        assert(call('begin',1,2,false))
        """)

    def test_arrival_waits_for_client_cleanup_before_revive_and_never_retransports(self):
        self.lua.execute("""
        runUntil(0);clock=1800000
        assert(call('begin',1,1,true));assert(call('finish',1,1))
        assert(players[1].PlayerData.metadata.isdead)
        assert(players[1].state.dead=='dead' and buckets[1]==0)
        assert(entities[1].coords.x==Config.Hospital.Entrance.x)
        clock=4800000
        assert(not call('status',1).autoReady)
        assert(not call('begin',1,2,true))
        """)

    def test_manual_success_also_prevents_later_automatic_retransport(self):
        self.lua.execute("""
        runUntil(0);clock=300000
        assert(call('begin',1,1,false));assert(call('finish',1,1))
        clock=1800000;assert(not call('status',1).autoReady)
        """)

    def test_recovery_then_new_down_starts_a_new_30_minute_wait(self):
        self.lua.execute("""
        runUntil(0);clock=1700000;down(1,false)
        assert(not call('status',1).autoReady)
        clock=1800000;down(1,true)
        assert(call('status',1).autoRemaining==1800000)
        clock=4800000;assert(call('status',1).autoReady)
        """)

    def test_identity_and_ped_changes_restart_wait(self):
        self.lua.execute("""
        runUntil(0);clock=1800000
        players[1].PlayerData.citizenid='new-character'
        assert(call('status',1).autoRemaining==1800000)
        clock=4800000;players[1].ped=2
        assert(call('status',1).autoRemaining==1800000)
        """)

    def test_failure_retries_only_after_cooldown(self):
        self.lua.execute("""
        runUntil(0);clock=1800000
        assert(call('begin',1,1,true))
        source=1;emit('ptech_mediora_rescue:pickupTest:cleanup',1)
        assert(not call('begin',1,2,true))
        clock=1859999;assert(not call('status',1).autoReady)
        clock=1860000;assert(call('status',1).autoReady)
        assert(call('begin',1,3,true))
        """)

    def test_disabled_setting_and_disconnect(self):
        self.lua.execute("""
        runUntil(0);Config.AutoRescue.Enabled=false;clock=1800000
        assert(not call('status',1).autoReady and not call('begin',1,1,true))
        Config.AutoRescue.Enabled=true
        source=1;emit('playerDropped');players[1]=nil
        assert(not call('status',1).autoReady)
        """)


    def test_free_revive_requires_auto_arrival_without_input(self):
        self.lua.execute("""
        runUntil(0);clock=1800000
        assert(not call('revive',1))
        assert(call('begin',1,1,true));assert(not call('revive',1))
        assert(call('finish',1,1) and revives==0)
        assert(call('revive',1) and revives==1)
        assert(not call('revive',1) and revives==1)
        """)

    def test_manual_arrival_cannot_revive(self):
        self.lua.execute("""
        runUntil(0);clock=300000
        assert(call('begin',1,1,false));assert(call('finish',1,1))
        assert(not call('revive',1) and revives==0)
        """)

    def test_auto_revive_validates_location_bucket_identity_and_provider(self):
        self.lua.execute("""
        runUntil(0);clock=1800000
        assert(call('begin',1,1,true));assert(call('finish',1,1))
        entities[1].coords=vector3(0,0,0);assert(not call('revive',1))
        local a=Config.Hospital.Entrance;entities[1].coords=vector3(a.x,a.y,a.z)
        buckets[1]=12;assert(not call('revive',1));buckets[1]=0
        wasabiMissing=true;assert(not call('revive',1));wasabiMissing=false
        reviveFail=true;assert(not call('revive',1));reviveFail=false
        players[1].PlayerData.citizenid='changed';assert(not call('revive',1))
        assert(revives==0)
        """)

    def test_pd_arrival_notifies_only_on_duty_ems_in_same_bucket_once(self):
        self.lua.execute("""
        players[3].PlayerData.job.onduty=false;buckets[4]=12
        runUntil(0);clock=300000
        assert(call('begin',1,1,false));assert(call('finish',1,1))
        assert(#notifications==1 and notifications[1].target==2)
        assert(not call('finish',1,1) and #notifications==1)
        """)

class AutoRescueClientTest(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(COMMON + HARNESS + AUTO_CLIENT)
        load(self.lua, 'config.lua')
        self.lua.execute('Config.Helicopter.TestDuration=0.1')
        load(self.lua, 'main/client/client.lua')

    def test_starts_without_input_even_when_manual_rescue_is_disabled(self):
        self.lua.execute("""
        autoReady=true;runUntil(2000)
        assert(#begins==1 and begins[1].automatic==true)
        assert(createdHelis==1 and #finishes==1 and revived and not dead)
        runUntil(65000)
        assert(#begins==1,'a transported down player must not immediately start again')
        """)

    def test_no_automatic_start_before_server_approval_or_after_recovery(self):
        self.lua.execute("""
        runUntil(1000);assert(#begins==0)
        dead=false;autoReady=true;runUntil(2000)
        assert(#begins==0)
        """)

    def test_automatic_transport_does_not_require_keyboard_focus(self):
        self.lua.execute("""
        autoReady=true;paused=true;focused=true
        runUntil(2000)
        assert(#begins==1 and begins[1].automatic and #finishes==1)
        """)

    def test_manual_hold_still_starts_manual_transport(self):
        self.lua.execute("""
        manualEnabled=true;press();runUntil(5000)
        assert(#begins==1 and begins[1].automatic==false)
        assert(#finishes==1)
        """)

    def test_auto_arrival_revives_without_input_after_cleanup(self):
        self.lua.execute("""
        autoReady=true;paused=true;focused=true;runUntil(2000)
        assert(delivered and revived and reviveCalls==1 and #begins==1)
        assert(not panels.rescue)
        """)

    def test_manual_arrival_has_no_free_revive(self):
        self.lua.execute("""
        manualEnabled=true;press();runUntil(5000)
        release();runUntil(5200)
        assert(delivered and not wasAutomatic and not revived)
        assert(not panels.rescue or not panels.rescue.text:find('無料'))
        """)

    def test_auto_revive_failure_notifies_without_retransport(self):
        self.lua.execute("""
        autoReady=true;reviveRejected=true;runUntil(2000)
        assert(delivered and not revived and #notices==1 and #begins==1)
        runUntil(65000);assert(#begins==1 and #notices==1)
        """)

    def test_model_failure_does_not_spam_automatic_retries(self):
        self.lua.execute("""
        autoReady=true;invalidModel=true;runUntil(1000)
        assert(#notices==1 and #begins==0)
        runUntil(59999);assert(#notices==1)
        runUntil(61000);assert(#notices==2)
        """)


if __name__ == '__main__':
    unittest.main()
