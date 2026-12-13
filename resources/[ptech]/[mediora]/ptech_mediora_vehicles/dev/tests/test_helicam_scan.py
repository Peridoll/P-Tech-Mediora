"""第4モード・装備を実Luaで確認。サーバー/NUIはモック、FiveM実機未検証。"""
from test_helicam import Base, P

SERVER_MOCK = '''
slots = {[1]={[7]={name='pmediora_scanhelmet',count=1}},[3]={[7]={name='pmediora_scanhelmet',count=1}}}
exports.ox_inventory={GetSlot=function(_,src,slot)return slots[src]and slots[src][slot]end}
positions={[1]={x=0,y=0,z=0},[2]={x=0,y=0,z=0},[3]={x=0,y=20,z=0},[101]={x=0,y=0,z=0}}
function GetEntityCoords(entity)return positions[entity]or {x=0,y=0,z=0}end
function lastEvent(suffix)
  for i=#sent,1,-1 do if sent[i].name:sub(-#suffix)==suffix then return sent[i]end end
end
'''


class ScanServerTest(Base):
    def setUp(self):
        super().setUp()
        self.check(SERVER_MOCK)
        self.load('main/server/helicam.lua')
        self.load('main/server/helicam_scan.lua')

    def start_scan(self):
        self.check("parent=invoke('start',1,201);assert(parent.ok);scan=invoke('scanSubscribe',1,'helicam',parent.token);assert(scan.ok);advance(251)")

    def test_unauthorized_or_forged_context_rejected(self):
        self.check("assert(invoke('scanSubscribe',3,'helicam','fake').error);advance(251);assert(invoke('scanSubscribe',3,'helmet','fake').error);advance(251);assert(invoke('scanSubscribe',3,'other','fake').error)")

    def test_only_server_positions_and_others_outside_aircraft(self):
        self.start_scan()
        self.check("local f=lastEvent('scanFrame');assert(f.target==1);local t=f.args[1].targets;assert(#t==1 and t[1].id==3 and t[1].y==20 and t[1].z==0.9);assert(t[1].distance==nil)")

    def test_different_bucket_excluded(self):
        self.check('buckets[3]=5')
        self.start_scan()
        self.check("assert(#lastEvent('scanFrame').args[1].targets==0)")

    def test_distance_limit_applied_server_side(self):
        self.check('positions[3].y=601')
        self.start_scan()
        self.check("assert(#lastEvent('scanFrame').args[1].targets==0)")

    def test_cap_sorts_nearest_first(self):
        self.check("Config.Helicam.Scan.HideSameAircraft=false;Config.Helicam.Scan.MaxTargets=1")
        self.start_scan()
        self.check("local t=lastEvent('scanFrame').args[1].targets;assert(#t==1 and t[1].id==2)")

    def test_last_duty_ems_leaving_ends_scan(self):
        self.start_scan()
        self.check("players[2].PlayerData.job.onduty=false;advance(251);assert(lastEvent('scanEnd').target==1)")

    def test_stale_stop_does_not_close_new_subscription(self):
        self.start_scan()
        self.check("new=invoke('scanSubscribe',1,'helicam',parent.token);assert(new.ok and new.id~=scan.id);remote('scanStop',1,scan.id);advance(251);assert(lastEvent('scanFrame').args[1].id==new.id)")

    def test_character_change_revokes_subscription(self):
        self.start_scan()
        self.check("players[1].PlayerData.citizenid='new';advance(251);assert(lastEvent('scanEnd').target==1)")

    def test_helmet_requires_item_but_no_job_or_vehicle(self):
        self.check("h=invoke('helmetStart',3,7);assert(h.ok);assert(invoke('scanSubscribe',3,'helmet',h.token).ok);advance(251);assert(lastEvent('scanFrame').target==3);assert(#lastEvent('scanFrame').args[1].targets==2)")

    def test_absent_item_and_forged_slot_rejected(self):
        self.check("assert(invoke('helmetStart',2,7).error);assert(invoke('helmetStart',3,'7').error);advance(501);slots[3][7].name='water';assert(invoke('helmetStart',3,7).error)")

    def test_item_removal_revokes_helmet_and_scan(self):
        self.check("h=invoke('helmetStart',3,7);assert(invoke('scanSubscribe',3,'helmet',h.token).ok);slots[3][7]=nil;advance(251);assert(lastEvent('helmetEnd').args[1]==h.token);assert(lastEvent('scanEnd').target==3)")

    def test_helmet_range_is_independent(self):
        self.check("positions[1].y=150;positions[2].y=150;h=invoke('helmetStart',3,7);assert(invoke('scanSubscribe',3,'helmet',h.token).ok);advance(251);assert(#lastEvent('scanFrame').args[1].targets==0)")

    def test_missing_heartbeat_expires_helmet(self):
        self.check("h=invoke('helmetStart',3,7);advance(6501);assert(lastEvent('helmetEnd').args[1]==h.token)")

    def test_helmet_and_subscription_heartbeats_renew_independently(self):
        self.check("h=invoke('helmetStart',3,7);s=invoke('scanSubscribe',3,'helmet',h.token);for i=1,7 do advance(1000);remote('helmetHeartbeat',3,h.token);remote('scanHeartbeat',3,s.id)end;assert(not lastEvent('helmetEnd'));assert(lastEvent('scanFrame').args[1].id==s.id)")

    def test_old_helmet_stop_does_not_close_replacement(self):
        self.check("old=invoke('helmetStart',3,7);advance(501);h=invoke('helmetStart',3,7);remote('helmetStop',3,old.token);assert(invoke('scanSubscribe',3,'helmet',h.token).ok)")

    def test_inventory_stop_revokes_equipment(self):
        self.check("h=invoke('helmetStart',3,7);emit('onResourceStop','ox_inventory');assert(lastEvent('helmetEnd').args[1]==h.token)")


class ProjectionTest(Base):
    def test_front_center_and_behind(self):
        self.check("local H=MedioraHelicam;local p=H.projectPoint({x=0,y=20,z=0},{x=0,y=0,z=0},{x=0,y=0,z=0},60,16/9);assert(p.x==0.5 and p.y==0.5);assert(not H.projectPoint({x=0,y=-20,z=0},{x=0,y=0,z=0},{x=0,y=0,z=0},60,16/9))")

    def test_camera_rotation_and_offscreen_clipping(self):
        self.check("local H=MedioraHelicam;local p=H.projectPoint({x=-20,y=0,z=0},{x=0,y=0,z=0},{x=0,y=0,z=90},60,16/9);assert(math.abs(p.x-0.5)<0.001);assert(not H.projectPoint({x=100,y=1,z=0},{x=0,y=0,z=0},{x=0,y=0,z=0},60,16/9))")

    def test_pitch_and_roll_projection(self):
        self.check("local H=MedioraHelicam;local p=H.projectPoint({x=0,y=10,z=-10},{x=0,y=0,z=0},{x=-45,y=0,z=0},60,16/9);assert(math.abs(p.y-0.5)<0.001);local r=H.projectPoint({x=1,y=10,z=0},{x=0,y=0,z=0},{x=0,y=90,z=0},60,1);assert(math.abs(r.x-0.5)<0.001 and r.y>0.5)")


class ScanClientTest(Base):
    def setUp(self):
        super().setUp()
        self.check("function GetActiveScreenResolution()return 1920,1080 end;lib.callback.await=function()return {ok=true,id='child',serverTime=clock}end")
        self.load('main/client/helicam_scan.lua')
        self.check("function draw()MedioraHelicam.Scan.draw({x=0,y=0,z=0},{x=0,y=0,z=0},60)end;function frame(seq,stamp)emit('"+P+"scanFrame',{id='child',sequence=seq,sampledAt=stamp or clock,targets={{x=0,y=10,z=0}}})end;MedioraHelicam.Scan.activate('helicam','root');advance(1)")

    def test_frame_projection_and_old_sequence_rejected(self):
        self.check("frame(2);draw();assert(#messages[#messages].points==1);emit('"+P+"scanFrame',{id='child',sequence=1,sampledAt=clock,targets={}});advance(34);draw();assert(#messages[#messages].points==1)")

    def test_old_sample_and_missing_updates_disappear(self):
        self.check("frame(1,clock-1300);draw();assert(#messages[#messages].points==0);frame(2);advance(34);draw();assert(#messages[#messages].points==1);advance(1300);draw();assert(#messages[#messages].points==0)")

    def test_wrong_subscription_cannot_inject_positions(self):
        self.check("emit('"+P+"scanFrame',{id='old',sequence=99,sampledAt=clock,targets={{x=0,y=10,z=0}}});draw();assert(#messages[#messages].points==0)")

    def test_parent_scoped_stop_and_hide(self):
        self.check("MedioraHelicam.Scan.deactivate('helmet','root');frame(1);draw();assert(#messages[#messages].points==1);MedioraHelicam.Scan.deactivate('helicam','root');assert(messages[#messages].active==false and sent[#sent].args[1]=='child')")

    def test_late_subscribe_is_stopped_after_cancel(self):
        self.check("lib.callback.await=function()Wait(100);return {ok=true,id='late',serverTime=clock}end;MedioraHelicam.Scan.activate('helmet','parent');advance(1);MedioraHelicam.Scan.deactivate();advance(101);assert(sent[#sent].args[1]=='late');assert(messages[#messages].active==false)")

    def test_server_revocation_hides_background_and_does_not_reopen(self):
        self.check("frame(1);draw();emit('"+P+"scanEnd','child','stopped');assert(messages[#messages].active==false);advance(34);draw();assert(messages[#messages].active==false);advance(34);draw();assert(messages[#messages].active==false)")

    def test_timed_out_subscribe_cannot_activate_late(self):
        self.check("lib.callback.await=function()Wait(6500);return {ok=true,id='late',serverTime=clock}end;MedioraHelicam.Scan.activate('helmet','parent');advance(6600);draw();assert(messages[#messages].active==false);assert(sent[#sent].args[1]=='late')")

    def test_rejected_subscribe_hides_background(self):
        self.check("lib.callback.await=function()return {error='denied'}end;MedioraHelicam.Scan.activate('helmet','parent');advance(1);draw();assert(messages[#messages].active==false)")


HELMET_MOCK = '''
models[1]=joaat('mp_m_freemode_01');propDrawable,propTexture=12,2
function GetPedPropIndex()return propDrawable end
function GetPedPropTextureIndex()return propTexture end
function SetPedPropIndex(_,slot,drawable,texture)propDrawable,propTexture=drawable,texture end
function ClearPedProp()propDrawable,propTexture=-1,0 end
function GetNumberOfPedPropDrawableVariations()return 200 end
function GetNumberOfPedPropTextureVariations()return 20 end
function GetGameplayCamCoord()return {x=0,y=0,z=0}end
function GetGameplayCamRot()return {x=0,y=0,z=0}end
function GetGameplayCamFov()return 60 end
function GetActiveScreenResolution()return 1920,1080 end
blips, nextBlip = {}, 900
function AddBlipForCoord(x,y,z)nextBlip=nextBlip+1;blips[nextBlip]={x=x,y=y,z=z};return nextBlip end
function RemoveBlip(id)blips[id]=nil end
function SetBlipCoords(id,x,y,z)blips[id].x=x;blips[id].y=y;blips[id].z=z end
function SetBlipSprite()end
function SetBlipColour()end
function SetBlipScale()end
function SetBlipDisplay(id,value)blips[id].display=value end
function SetBlipAsShortRange()end
function BeginTextCommandSetBlipName()end
function AddTextComponentString()end
function EndTextCommandSetBlipName()end
function blipCount()local n=0;for _ in pairs(blips)do n=n+1 end;return n end
function helmetFrame(seq,targets)emit('ptech_mediora_vehicles:helicam:scanFrame',
 {id='scan',sequence=seq,sampledAt=clock,targets=targets})end
exports.ox_inventory={useItem=function(_,data,cb)cb(data)end}
MedioraHelicam.keyMode=function()return 'standard'end
MedioraHelicam.keyLabels=function()return {}end
lib.callback.await=function(name)
 if name:match('scanSubscribe$')then return {ok=true,id='scan',serverTime=clock}end
 return {ok=true,token='helmet'}
end
function useHelmet()exported.useScanHelmet({slot=7},7)end
'''


class HelmetClientTest(Base):
    def setUp(self):
        super().setUp()
        self.check(HELMET_MOCK)
        self.load('main/client/helicam_scan.lua')
        self.load('main/client/helicam.lua')
        self.load('main/client/helicam_helmet.lua')

    def test_equip_preserves_vision_and_toggle_restores_hat(self):
        self.check("night=true;thermal=true;useHelmet();advance(1);assert(propDrawable==116 and night and thermal);useHelmet();assert(propDrawable==12 and propTexture==2 and night and thermal)")

    def test_scan_starts_without_mode_selection_and_camera_key_can_exit(self):
        self.check("useHelmet();advance(201);MedioraHelicam.Client.action('vision');assert(not night and not thermal and not cameraExists);assert(messages[#messages].overlay==true);assert(not disabled[25]);MedioraHelicam.Client.action('toggle');assert(not MedioraHelicam.Helmet.isActive() and propDrawable==12)")

    def test_blips_follow_frames_and_disappeared_targets_are_removed(self):
        self.check("useHelmet();advance(201);helmetFrame(1,{{id=3,x=0,y=20,z=1}});advance(34);assert(blipCount()==1);local id=nextBlip;assert(blips[id].y==20 and blips[id].display==4);helmetFrame(2,{{id=3,x=0,y=30,z=1}});advance(34);assert(blipCount()==1 and nextBlip==id and blips[id].y==30);helmetFrame(3,{});advance(34);assert(blipCount()==0)")

    def test_menu_hides_overlay_but_updates_map(self):
        self.check("useHelmet();advance(201);focused=true;helmetFrame(1,{{id=3,x=0,y=20,z=1}});advance(34);assert(blipCount()==1 and messages[#messages].active==false);helmetFrame(2,{{id=3,x=0,y=40,z=1}});advance(34);assert(blips[nextBlip].y==40)")

    def test_stale_frames_clear_blips_and_markers(self):
        self.check("useHelmet();advance(201);helmetFrame(1,{{id=3,x=0,y=20,z=1}});advance(34);assert(blipCount()==1);advance(1300);assert(blipCount()==0 and #messages[#messages].points==0)")

    def test_item_toggle_and_server_revocation_clear_blips(self):
        self.check("useHelmet();advance(201);helmetFrame(1,{{id=3,x=0,y=20,z=1}});advance(34);useHelmet();assert(blipCount()==0);useHelmet();advance(201);helmetFrame(2,{{id=3,x=0,y=20,z=1}});advance(34);assert(blipCount()==1);emit('"+P+"scanEnd','scan','revoked');assert(blipCount()==0);advance(34);assert(not MedioraHelicam.Helmet.isActive())")

    def test_external_hat_change_not_overwritten(self):
        self.check("useHelmet();advance(1);propDrawable=30;advance(201);assert(propDrawable==30 and not MedioraHelicam.Helmet.isActive())")

    def test_unloaded_character_and_inventory_stop_cleanup(self):
        self.check("useHelmet();advance(1);emit('onClientResourceStop','ox_inventory');assert(propDrawable==12 and not night)")

    def test_late_equip_after_cancel_is_rejected(self):
        self.check("lib.callback.await=function()Wait(100);return {ok=true,token='late'}end;useHelmet();advance(1);MedioraHelicam.Client.action('toggle');advance(101);assert(propDrawable==12 and not MedioraHelicam.Helmet.isActive());assert(sent[#sent].args[1]=='late')")

    def test_unsupported_model_does_not_replace_hat(self):
        self.check("models[1]=joaat('custom');useHelmet();advance(1);assert(propDrawable==12 and not MedioraHelicam.Helmet.isActive())")

    def test_root_lease_expiry_restores_gear_and_effect(self):
        self.check("useHelmet();advance(6500);assert(propDrawable==12 and not MedioraHelicam.Helmet.isActive() and not night)")

    def test_focus_temporarily_hides_scan_keeps_helmet(self):
        self.check("useHelmet();advance(1);MedioraHelicam.Client.action('vision');MedioraHelicam.Client.action('vision');advance(201);focused=true;advance(201);assert(MedioraHelicam.Helmet.isActive());local hidden=false;for i=#messages-3,#messages do if messages[i]and messages[i].action=='helicam:scan'and messages[i].active==false then hidden=true end end;assert(hidden)")

    def test_camera_fourth_mode_uses_shared_scan_and_returns_to_normal(self):
        self.check("lib.callback.await=function(name)if name:match('scanSubscribe$')then return {ok=true,id='scan',serverTime=clock}end;return {ok=true,token='camera',config=MedioraHelicam.copy(Config.Helicam.Defaults)}end;MedioraHelicam.Client.action('toggle');advance(1);for i=1,3 do MedioraHelicam.Client.action('vision')end;advance(201);assert(cameraExists and not night and not thermal);local shown=false;for _,m in ipairs(messages)do if m.action=='helicam:scan'and m.active then shown=true end end;assert(shown);MedioraHelicam.Client.action('vision');assert(messages[#messages].action=='helicam:scan'and messages[#messages].active==false)")
