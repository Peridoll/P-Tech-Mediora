"""HeriCamの実LuaをFiveM/Qboxモックで検証。実機・実NUI描画の試験ではない。"""
import json
from pathlib import Path
import unittest
from lupa.lua54 import LuaRuntime

ROOT = Path(__file__).resolve().parents[2]
P = 'ptech_mediora_vehicles:helicam:'

HARNESS = r'''
Config = {}
clock, source, invoking = 10000, 1, nil
callbacks, events, exported, commands, mappings = {}, {}, {}, {}, {}
timers, threads, kvps, sent, messages, notifications = {}, {}, {}, {}, {}, {}
states = {qbx_core='started', qbx_vehicles='started', ptech_keyconfig_core='missing', ptech_keyconfig_mediora='missing'}
players = {
  [1]={PlayerData={citizenid='one',job={name='police',onduty=true}}},
  [2]={PlayerData={citizenid='two',job={name='ambulance',onduty=true}}},
  [3]={PlayerData={citizenid='three',job={name='unemployed',onduty=false}}},
}
vehicleOf, seats, buckets = {[1]=101,[2]=101,[3]=0}, {[-1]=1,[0]=2,[1]=0}, {}
adminAllowed, rawKeys, controlKeys = false, {}, {}
function joaat(s) local h=0; for i=1,#s do h=(h*31+s:byte(i))%2147483647 end; return h end
models, plates = {[101]=joaat('polmav')}, {[101]='EMS001'}
dbRecord = { id=100, modelName='polmav' }
exports = setmetatable({
  qbx_core={GetPlayer=function(_,id)return players[id] end},
  qbx_vehicles={GetVehicleIdByPlate=function()return 100 end,GetPlayerVehicle=function()return dbRecord end},
},{__call=function(_,name,fn)exported[name]=fn end})
lib={callback={register=function(name,fn)callbacks[name]=fn end},notify=function(value)notifications[#notifications+1]=value end}
function GetGameTimer()return clock end
function GetCurrentResourceName()return 'ptech_mediora_vehicles' end
function GetInvokingResource()return invoking end
function GetResourceState(name)return states[name]or 'missing'end
function GetResourceKvpString(name)return kvps[name]end
function SetResourceKvp(name,value)if not failSave then kvps[name]=value end end
function AddEventHandler(name,fn)events[name]=events[name]or {};table.insert(events[name],fn)end
RegisterNetEvent=AddEventHandler
function emit(name,...)for _,fn in ipairs(events[name]or {})do fn(...)end end
TriggerEvent=emit
function RegisterCommand(name,fn)commands[name]=fn end
function RegisterKeyMapping(name,label,mapper,key)mappings[#mappings+1]={name=name,mapper=mapper,key=key}end
function TriggerClientEvent(name,target,...)sent[#sent+1]={name=name,target=target,args={...}}end
function TriggerServerEvent(name,...)sent[#sent+1]={name=name,args={...}}end
function SetTimeout(ms,fn)timers[#timers+1]={at=clock+ms,fn=fn}end
function CreateThread(fn)threads[#threads+1]={at=clock,co=coroutine.create(fn)}end
function Wait(ms)return coroutine.yield(ms)end
function advance(ms)
  local target=clock+ms
  while true do
    local stamp=target+1
    for _,t in ipairs(timers)do if t.at<stamp then stamp=t.at end end
    for _,t in ipairs(threads)do if t.at<stamp then stamp=t.at end end
    if stamp>target then break end
    clock=stamp
    for i=#timers,1,-1 do
      if timers[i].at<=clock then local fn=table.remove(timers,i).fn;fn()end
    end
    for _,t in ipairs(threads)do
      if t.at<=clock then
        local ok,delay=coroutine.resume(t.co);assert(ok,delay)
        t.at=coroutine.status(t.co)=='dead'and math.huge or clock+math.max(1,delay or 1)
      end
    end
  end
  clock=target
end
function GetPlayers()local r={};for id in pairs(players)do r[#r+1]=tostring(id)end;return r end
function GetPlayerPed(id)return players[id]and id or 0 end
function DoesEntityExist(entity)return entity~=0 and(entity<10 and players[entity]~=nil or models[entity]~=nil)end
function GetEntityType(entity)return entity>=100 and 2 or 1 end
function GetVehicleType()return vehicleType or 'heli'end
function GetEntityModel(entity)return models[entity]end
function GetVehicleNumberPlateText(entity)return plates[entity]end
function NetworkGetEntityFromNetworkId(id)return id==201 and 101 or 0 end
function NetworkGetNetworkIdFromEntity(entity)return entity==101 and 201 or 0 end
function GetVehiclePedIsIn(ped)return vehicleOf[ped]or 0 end
function GetPedInVehicleSeat(vehicle,seat)return vehicle==101 and seats[seat]or 0 end
function GetPlayerRoutingBucket(id)return buckets[id]or 0 end
function GetEntityRoutingBucket(entity)return buckets[entity]or 0 end
function IsPlayerAceAllowed()return adminAllowed end
local function vec(x,y,z)return setmetatable({x=x,y=y,z=z},{__sub=function(a,b)return vec(a.x-b.x,a.y-b.y,a.z-b.z)end,
  __len=function(a)return math.sqrt(a.x*a.x+a.y*a.y+a.z*a.z)end})end
function GetEntityCoords(entity)return vec(entity==1 and distance or 0,0,0)end
function invoke(name,id,...)source=id;return callbacks['ptech_mediora_vehicles:helicam:'..name](id,...)end
function remote(name,id,...)source=id;emit('ptech_mediora_vehicles:helicam:'..name,...)end
function IsPauseMenuActive()return paused or false end
function IsNuiFocused()return focused or false end
function IsPlayerSwitchInProgress()return false end
function IsRawKeyDown(key)return rawKeys[key]or false end
function IsDisabledControlPressed(_,key)return controlKeys[key]or false end
function IsDisabledControlJustPressed(_,key)return controlKeys[key]or false end
function GetControlInstructionalButton()return 't_E'end
function PlayerPedId()return 1 end
function IsThisModelAHeli()return vehicleType~='automobile'end
function NetworkGetEntityIsNetworked()return true end
function GetRenderingCam()return rendering or -1 end
function CreateCam()cameraExists=true;return 71 end
function DoesCamExist()return cameraExists or false end
function DestroyCam()cameraExists=false;destroyed=(destroyed or 0)+1 end
function SetCamCoord(_,x,y,z)lastPosition={x=x,y=y,z=z}end
function SetCamRot(_,pitch,roll,yaw)lastRotation={pitch=pitch,roll=roll,yaw=yaw}end
function SetCamFov(_,value)lastFov=value end
function SetCamNearClip()end
function RenderScriptCams(enabled)rendering=enabled and 71 or -1 end
function GetUsingnightvision()return night or false end
function GetUsingseethrough()return thermal or false end
function SetNightvision(value)night=value end
function SetSeethrough(value)thermal=value end
function IsEntityDead()return dead or false end
function GetEntityHeading()return 0 end
function GetOffsetFromEntityInWorldCoords(_,x,y,z)return vec(x,y,z)end
function GetEntityHeightAboveGround()return 100 end
function SendNUIMessage(value)messages[#messages+1]=value end
function DisableControlAction(_,key)disabled=disabled or {};disabled[key]=true end
function GetDisabledControlNormal(_,key)return axes and axes[key]or 0 end
function GetFrameTime()return 1/60 end
'''


class Base(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(HARNESS)

        def plain(value):
            if hasattr(value, 'items'):
                items = list(value.items())
                if items and {k for k, _ in items} == set(range(1, len(items) + 1)):
                    return [plain(value[i]) for i in range(1, len(items) + 1)]
                return {str(k): plain(v) for k, v in items}
            return value

        self.lua.globals().json = self.lua.table_from({
            'encode': lambda data: json.dumps(plain(data), ensure_ascii=False),
            'decode': lambda data: self.lua.table_from(json.loads(data), recursive=True),
        })
        self.load('config/helicam.lua')
        self.load('main/shared/helicam.lua')

    def load(self, name):
        self.lua.execute((ROOT / name).read_text(encoding='utf-8'))

    def check(self, code):
        self.lua.execute(code)


class ServerTest(Base):
    def setUp(self):
        super().setUp()
        self.check('distance=0')
        self.load('main/server/helicam.lua')

    def test_police_and_civilian_may_use_when_duty_ems_onboard(self):
        self.check("assert(invoke('start',1,201).ok);players[1].PlayerData.job.name='unemployed';advance(501);assert(invoke('start',1,201).ok)")

    def test_no_ems_off_duty_and_different_vehicle_rejected(self):
        self.check("players[2].PlayerData.job.onduty=false;assert(invoke('start',1,201).error);advance(501);players[2].PlayerData.job.onduty=true;vehicleOf[2]=102;assert(invoke('start',1,201).error)")

    def test_rear_seat_ems_authorizes_front_seat_operator(self):
        self.check("seats[0]=0;seats[1]=2;assert(invoke('start',1,201).ok)")

    def test_operator_rear_seat_wrong_vehicle_and_bucket_rejected(self):
        self.check("seats[-1]=0;seats[1]=1;assert(invoke('start',1,201).error);advance(501);seats[-1]=1;buckets[1]=2;assert(invoke('start',1,201).error)")

    def test_car_invalid_net_id_and_forged_input_rejected(self):
        self.check("assert(invoke('start',1,'201').error);advance(501);assert(invoke('start',1,999).error);advance(501);vehicleType='automobile';assert(invoke('start',1,201).error)")

    def test_last_ems_leaves_or_retires_revokes_all_operators(self):
        self.check("local a=invoke('start',1,201);local b=invoke('start',2,201);assert(a.ok and b.ok);advance(1);players[2].PlayerData.job.onduty=false;advance(500);local n=0;for _,e in ipairs(sent)do if e.name:match('revoke$')then n=n+1 end end;assert(n==2)")

    def test_ems_leaves_revokes_but_second_duty_ems_preserves(self):
        self.check("players[3].PlayerData.job={name='ambulance',onduty=true};vehicleOf[3]=101;assert(invoke('start',1,201).ok);advance(1);vehicleOf[2]=0;advance(500);for _,e in ipairs(sent)do assert(not e.name:match('revoke$'))end;vehicleOf[3]=0;advance(500);assert(sent[#sent].name:match('revoke$'))")

    def test_other_session_cannot_be_closed_with_guessed_token(self):
        self.check("local a=invoke('start',1,201);remote('stop',2,a.token);advance(1501);assert(sent[#sent].name:match('lease$'));assert(sent[#sent].target==1)")

    def test_session_stops_without_client_heartbeat(self):
        self.check("assert(invoke('start',1,201).ok);advance(6501);assert(sent[#sent].name:match('revoke$'))")

    def test_client_heartbeat_keeps_session_and_old_token_does_not_refresh(self):
        self.check("local a=invoke('start',1,201);advance(5001);remote('heartbeat',1,a.token);advance(5000);assert(not sent[#sent].name:match('revoke$'));remote('heartbeat',1,'old');advance(1500);assert(sent[#sent].name:match('revoke$'))")

    def test_character_change_revokes(self):
        self.check("assert(invoke('start',1,201).ok);advance(1);players[1].PlayerData.citizenid='new';advance(500);assert(sent[#sent].name:match('revoke$'))")

    def test_non_admin_cannot_read_or_save(self):
        self.check("assert(invoke('adminRead',1,201).error);assert(invoke('adminSave',1,{scope='jobs',revision=0,jobs={'police'}}).error);assert(next(kvps)==nil)")

    def test_partial_aircraft_override_is_persistent_after_server_reload(self):
        self.check("adminAllowed=true;local d=invoke('adminRead',1,201);assert(d.aircraft.id=='100');assert(invoke('adminSave',1,{scope='aircraft',netId=201,revision=0,patch={offset={z=-2.5}}}).ok)")
        self.load('main/server/helicam.lua')
        self.check("local d=invoke('adminRead',1,201);assert(d.revision==1 and d.aircraft.config.offset.z==-2.5);assert(d.aircraft.config.offset.x==0);assert(d.aircraft.override.patch.offset.x==nil)")

    def test_model_defaults_then_per_vehicle_patch(self):
        self.check("Config.Helicam.Models={polmav={enabled=true,offset={y=2},fovMin=15}}")
        self.load('main/server/helicam.lua')
        self.check("adminAllowed=true;assert(invoke('adminSave',1,{scope='aircraft',netId=201,revision=0,patch={offset={z=-2}}}).ok);local d=invoke('adminRead',1,201);assert(d.aircraft.config.offset.y==2 and d.aircraft.config.offset.z==-2 and d.aircraft.config.fovMin==15)")

    def test_model_dependent_sparse_override_survives_reload(self):
        self.check("Config.Helicam.Models={polmav={enabled=true,fovMin=5,fovStart=7}}")
        self.load('main/server/helicam.lua')
        self.check("adminAllowed=true;assert(invoke('adminSave',1,{scope='aircraft',netId=201,revision=0,patch={fovStart=6}}).ok)")
        self.load('main/server/helicam.lua')
        self.check("assert(invoke('adminRead',1,201).aircraft.config.fovStart==6)")

    def test_aircraft_disabled_revokes_active_user(self):
        self.check("adminAllowed=true;assert(invoke('start',1,201).ok);assert(invoke('adminSave',1,{scope='aircraft',netId=201,revision=0,patch={enabled=false}}).ok);assert(sent[#sent].name:match('revoke$'))")

    def test_invalid_ranges_and_unknown_fields_rejected_without_writing(self):
        self.check("adminAllowed=true;assert(invoke('adminSave',1,{scope='aircraft',netId=201,revision=0,patch={pitchMin=30,pitchMax=20}}).error);advance(501);assert(invoke('adminSave',1,{scope='aircraft',netId=201,revision=0,patch={admin=true}}).error);assert(next(kvps)==nil)")

    def test_job_setting_updates_permission_and_can_be_reset(self):
        self.check("adminAllowed=true;assert(invoke('adminSave',1,{scope='jobs',revision=0,jobs={'police'}}).ok);players[2].PlayerData.job.onduty=false;assert(invoke('start',1,201).ok);advance(501);assert(invoke('adminSave',1,{scope='jobs',revision=1,reset=true}).ok);assert(sent[#sent].name:match('revoke$'))")

    def test_job_reset_ignores_supplied_replacement(self):
        self.check("adminAllowed=true;assert(invoke('adminSave',1,{scope='jobs',revision=0,jobs={'police'}}).ok);advance(501);assert(invoke('adminSave',1,{scope='jobs',revision=1,reset=true,jobs={'police'}}).ok);assert(invoke('adminRead',1,201).jobs[1]=='ambulance')")

    def test_stale_revision_is_rejected(self):
        self.check("adminAllowed=true;assert(invoke('adminSave',1,{scope='jobs',revision=0,jobs={'police'}}).ok);advance(501);assert(invoke('adminSave',1,{scope='jobs',revision=0,jobs={'ambulance'}}).error)")

    def test_missing_identity_provider_and_wrong_model_do_not_save(self):
        self.check("adminAllowed=true;states.qbx_vehicles='missing';assert(invoke('adminSave',1,{scope='aircraft',netId=201,revision=0,patch={enabled=false}}).error);advance(501);states.qbx_vehicles='started';dbRecord.modelName='swift';assert(invoke('adminSave',1,{scope='aircraft',netId=201,revision=0,patch={enabled=false}}).error);assert(next(kvps)==nil)")

    def test_identity_outage_does_not_bypass_individual_camera_off(self):
        self.check("adminAllowed=true;assert(invoke('adminSave',1,{scope='aircraft',netId=201,revision=0,patch={enabled=false}}).ok);states.qbx_vehicles='stopped';emit('onResourceStop','qbx_vehicles');assert(invoke('start',1,201).error)")

    def test_generic_config_works_without_identity_provider_if_no_individual_overrides(self):
        self.check("states.qbx_vehicles='missing';assert(invoke('start',1,201).ok)")

    def test_character_change_during_identity_lookup_does_not_open_camera(self):
        self.check("exports.qbx_vehicles.GetVehicleIdByPlate=function()players[1].PlayerData.citizenid='changed';return 100 end;assert(invoke('start',1,201).error)")

    def test_admin_distance_and_routing_bucket_checked(self):
        self.check("adminAllowed=true;distance=20;assert(invoke('adminSave',1,{scope='aircraft',netId=201,revision=0,patch={enabled=false}}).error);advance(501);distance=0;buckets[1]=1;assert(invoke('adminSave',1,{scope='aircraft',netId=201,revision=0,patch={enabled=false}}).error)")

    def test_save_failure_does_not_publish_candidate(self):
        self.check("adminAllowed=true;failSave=true;assert(invoke('adminSave',1,{scope='jobs',revision=0,jobs={'police'}}).error);local d=invoke('adminRead',1,201);assert(d.revision==0 and d.jobs[1]=='ambulance')")

    def test_corrupt_storage_disables_camera_and_protects_original(self):
        self.check("kvps['helicam:aircraft:v1']='corrupt'")
        self.load('main/server/helicam.lua')
        self.check("adminAllowed=true;assert(invoke('start',1,201).error);assert(invoke('adminSave',1,{scope='jobs',revision=0,jobs={'police'}}).error);assert(kvps['helicam:aircraft:v1']=='corrupt')")


class KeyConfigTest(Base):
    def setUp(self):
        super().setUp()
        # 任意に割り当てた場合の入力・復帰試験用。実際の初期値は未設定。
        self.check("Config.Helicam.Keys={toggle={mapper='keyboard',key='E'},vision={mapper='mouse_button',key='MOUSE_RIGHT'},zoomIn={mapper='mouse_wheel',key='IOM_WHEEL_UP'},zoomOut={mapper='mouse_wheel',key='IOM_WHEEL_DOWN'}}")
        self.check("actions={};MedioraHelicam.Client={inHelicopter=function()return true end,action=function(name)actions[#actions+1]=name end}")
        self.load('main/client/helicam_keys.lua')

    def dedicated(self):
        self.check("states.ptech_keyconfig_core='started';states.ptech_keyconfig_mediora='started';invoking='ptech_keyconfig_mediora'")

    def test_standalone_registers_exactly_four_standard_bindings(self):
        self.check("emit('onClientResourceStart',GetCurrentResourceName());assert(#mappings==4);assert(mappings[1].key=='E');assert(mappings[2].key=='MOUSE_RIGHT')")

    def test_ready_provider_before_start_prevents_standard_registration(self):
        self.dedicated()
        self.check("AddEventHandler('ptech_mediora_vehicles:helicam:keyconfigOffer',function()assert(exported.helicamAttachKeyConfig(1).mode=='dedicated')end);emit('onClientResourceStart',GetCurrentResourceName());advance(6000);assert(#mappings==0)")

    def test_short_restart_keeps_custom_operation_without_standard_items(self):
        self.dedicated()
        self.check("assert(exported.helicamAttachKeyConfig(1).mode=='dedicated');advance(1);states.ptech_keyconfig_mediora='stopped';emit('onClientResourceStop','ptech_keyconfig_mediora');rawKeys[69]=true;advance(1);assert(actions[1]=='toggle');advance(3999);states.ptech_keyconfig_mediora='started';assert(exported.helicamAttachKeyConfig(1).mode=='dedicated');advance(2000);assert(#mappings==0)")

    def test_held_key_during_attach_does_not_fire_until_released(self):
        self.dedicated()
        self.check("rawKeys[69]=true;exported.helicamAttachKeyConfig(1);advance(1);assert(#actions==0);rawKeys[69]=false;advance(1);rawKeys[69]=true;advance(1);assert(actions[1]=='toggle')")

    def test_consecutive_wheel_ticks_are_not_dropped(self):
        self.dedicated()
        self.check("exported.helicamAttachKeyConfig(1);advance(1);controlKeys[241]=true;advance(2);assert(#actions==2 and actions[1]=='zoomIn'and actions[2]=='zoomIn')")

    def test_five_second_timeout_falls_back_once_then_recovery_ignores_old_commands(self):
        self.dedicated()
        self.check("exported.helicamAttachKeyConfig(1);states.ptech_keyconfig_mediora='stopped';emit('onClientResourceStop','ptech_keyconfig_mediora');advance(4999);assert(#mappings==0);advance(1);assert(#mappings==4);commands['+mediora_helicam_toggle']();assert(#actions==1);states.ptech_keyconfig_mediora='started';exported.helicamAttachKeyConfig(1);commands['+mediora_helicam_toggle']();assert(#actions==1);advance(6000);assert(#mappings==4)")

    def test_old_timer_cannot_override_new_attach(self):
        self.dedicated()
        self.check("emit('onClientResourceStart',GetCurrentResourceName());advance(2000);exported.helicamAttachKeyConfig(1);advance(5000);assert(MedioraHelicam.keyMode()=='dedicated' and #mappings==0)")

    def test_untrusted_resource_cannot_attach_or_modify(self):
        self.dedicated()
        self.check("invoking='other';assert(exported.helicamAttachKeyConfig(1).error);assert(exported.helicamSetKeyConfig({revision=0,keys=Config.Helicam.Keys}).error);assert(next(kvps)==nil)")

    def test_key_edits_persist_and_duplicate_keys_are_rejected(self):
        self.dedicated()
        self.check("exported.helicamAttachKeyConfig(1);local k=MedioraHelicam.copy(Config.Helicam.Keys);k.toggle.key='G';local r=exported.helicamSetKeyConfig({revision=0,keys=k});assert(r.revision==1);k.vision={mapper='keyboard',key='G'};assert(exported.helicamSetKeyConfig({revision=1,keys=k}).error);assert(exported.helicamSetKeyConfig({revision=0,reset=true}).error)")
        self.load('main/client/helicam_keys.lua')
        self.check("assert(exported.helicamGetKeyConfig().keys.toggle.key=='G')")

    def test_focus_blocks_raw_key_actions(self):
        self.dedicated()
        self.check("exported.helicamAttachKeyConfig(1);focused=true;rawKeys[69]=true;advance(1);assert(#actions==0);focused=false;advance(1);assert(#actions==0);rawKeys[69]=false;advance(1);rawKeys[69]=true;advance(1);assert(actions[1]=='toggle')")

    def test_no_raw_key_support_is_reported_to_adapter(self):
        self.dedicated()
        self.check("IsRawKeyDown=nil;assert(exported.helicamAttachKeyConfig(1).error)")


class CameraTest(Base):
    def setUp(self):
        super().setUp()
        self.check("MedioraHelicam.keyMode=function()return 'standard'end;MedioraHelicam.keyLabels=function()return {}end")
        self.check("lib.callback.await=function()return {ok=true,token='session',config=MedioraHelicam.copy(Config.Helicam.Defaults)}end")
        self.load('main/client/helicam.lua')

    def test_camera_keeps_flight_controls_and_fov_changes(self):
        self.check("MedioraHelicam.Client.action('toggle');advance(1);assert(rendering==71);advance(201);assert(disabled[1]and disabled[2]);assert(not disabled[87]and not disabled[88]and not disabled[107]);MedioraHelicam.Client.action('zoomIn');advance(50);assert(lastFov<60)")

    def test_command_acknowledges_and_reports_missing_helicopter(self):
        self.check("vehicleOf[1]=0;commands[Config.Helicam.Commands.Toggle]();assert(#notifications==2);assert(notifications[1].description:match('受け付け'));assert(notifications[2].description:match('ヘリの運転席'));assert(not cameraExists)")

    def test_disabled_and_focused_start_report_reason(self):
        self.check("Config.Helicam.Enabled=false;MedioraHelicam.Client.action('toggle');assert(notifications[#notifications].description:match('無効'));Config.Helicam.Enabled=true;focused=true;MedioraHelicam.Client.action('toggle');assert(notifications[#notifications].description:match('メニュー'));assert(not cameraExists)")

    def test_vision_cycles_and_restores_previous_effect(self):
        self.check("night=true;MedioraHelicam.Client.action('toggle');advance(1);assert(not night and not thermal);MedioraHelicam.Client.action('vision');assert(night and not thermal);MedioraHelicam.Client.action('vision');assert(not night and thermal);MedioraHelicam.Client.action('vision');assert(not night and not thermal);MedioraHelicam.Client.stop();assert(night and not thermal)")

    def test_lease_expiry_closes_camera(self):
        self.check("MedioraHelicam.Client.action('toggle');advance(6500);assert(not cameraExists);assert(messages[#messages].action=='helicam:hide')")

    def test_old_revocation_does_not_stop_current_camera(self):
        self.check("MedioraHelicam.Client.action('toggle');advance(1);emit('ptech_mediora_vehicles:helicam:revoke','old','stop');assert(cameraExists);emit('ptech_mediora_vehicles:helicam:revoke','session','stop');assert(not cameraExists)")

    def test_cancel_before_late_start_response_cleans_server_session(self):
        self.check("lib.callback.await=function()Wait(100);return {ok=true,token='late',config=MedioraHelicam.copy(Config.Helicam.Defaults)}end;MedioraHelicam.Client.action('toggle');advance(1);MedioraHelicam.Client.action('toggle');advance(100);assert(not cameraExists);assert(sent[#sent].args[1]=='late')")

    def test_close_between_frames_then_reopen_keeps_camera_loop_alive(self):
        self.check("MedioraHelicam.Client.action('toggle');advance(201);MedioraHelicam.Client.action('toggle');advance(1);assert(not cameraExists);MedioraHelicam.Client.action('toggle');advance(400);assert(cameraExists);MedioraHelicam.Client.action('zoomIn');advance(20);assert(lastFov<60)")

    def test_revoke_received_before_late_start_response_prevents_open(self):
        self.check("lib.callback.await=function()Wait(100);return {ok=true,token='late',config=MedioraHelicam.copy(Config.Helicam.Defaults)}end;MedioraHelicam.Client.action('toggle');advance(1);emit('ptech_mediora_vehicles:helicam:revoke','late','stop');advance(100);assert(not cameraExists)")

    def test_new_ui_focus_closes_camera_without_releasing_other_focus(self):
        self.check("MedioraHelicam.Client.action('toggle');advance(1);focused=true;advance(201);assert(not cameraExists and focused)")

    def test_resource_stop_cleans_only_own_camera(self):
        self.check("MedioraHelicam.Client.action('toggle');advance(1);emit('onClientResourceStop','ptech_keyconfig_mediora');assert(cameraExists);emit('onClientResourceStop',GetCurrentResourceName());assert(not cameraExists)")

    def test_rear_seat_operator_rejected_before_server_request(self):
        self.check("seats[-1]=0;seats[1]=1;MedioraHelicam.Client.action('toggle');advance(1);assert(not cameraExists)")


class UnboundDefaultsTest(Base):
    def test_standard_items_have_no_default_key(self):
        self.load('main/client/helicam_keys.lua')
        self.check("emit('onClientResourceStart',GetCurrentResourceName());assert(#mappings==4);for _,m in ipairs(mappings)do assert(m.key=='')end;assert(exported.helicamGetKeyConfig().title=='ヘリカメラ(調整中)')")

    def test_unbound_dedicated_keys_do_not_call_input_natives(self):
        self.check("actions={};MedioraHelicam.Client={inHelicopter=function()return true end,action=function(name)actions[#actions+1]=name end};function IsRawKeyDown(key)assert(type(key)=='number');return false end")
        self.load('main/client/helicam_keys.lua')
        self.check("states.ptech_keyconfig_core='started';states.ptech_keyconfig_mediora='started';invoking='ptech_keyconfig_mediora';assert(exported.helicamAttachKeyConfig(1).mode=='dedicated');advance(2);focused=true;advance(2);assert(#actions==0);assert(MedioraHelicam.validateKeys(Config.Helicam.Keys))")

    def test_polmav_allowed_and_other_models_disabled(self):
        self.load('main/server/helicam.lua')
        self.check("assert(invoke('start',1,201).ok);advance(501);models[101]=joaat('maverick');dbRecord.modelName='maverick';assert(invoke('start',1,201).error)")


if __name__ == '__main__':
    unittest.main()
