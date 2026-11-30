"""Lua 5.4 + FiveM/Qboxモック。実機・実DB試験ではない。python -m unittest discover -s dev/tests"""
import json
import os
from pathlib import Path
import sys
import unittest

if os.environ.get('MEDIORA_TEST_DEPS'):
  sys.path.insert(0, os.environ['MEDIORA_TEST_DEPS'])
from lupa.lua54 import LuaRuntime

ROOT = Path(__file__).resolve().parents[5]
CORE = 'ptech_mediora_core_v2'
TABLET = 'ptech_mediora_utilities_tablet'
BRIDGE = 'ptech_mediora_utilities_tablet_bridge_core_v1'
LEGACY = 'ptech_mediora_core'

def resource_path(resource):
  if resource == LEGACY:
    return ROOT / '[mediora]' / resource
  if resource == CORE:
    return ROOT / '[mediora_v2]' / resource
  return ROOT / '[mediora_v2]' / '[utility]' / resource

HARNESS = r'''
Harness = { states = {}, envs = {}, exports = {}, callbacks = {}, events = {}, nui = {}, commands = {},
  threads = {}, timers = {}, kvp = {}, messages = {}, calls = {}, now = 100, focus = nil,
  itemCount = 1, players = { [1] = { PlayerData = { citizenid = 'CHAR_A' } }, [2] = { PlayerData = { citizenid = 'CHAR_B' } } } }
local H = Harness
local invoking = setmetatable({}, { __mode = 'k' })
local function stack()
  local key = coroutine.running()
  invoking[key] = invoking[key] or {}
  return invoking[key]
end
function H.emit(event, ...)
  local handlers = {}
  for _, row in ipairs(H.events[event] or {}) do handlers[#handlers + 1] = row end
  for _, row in ipairs(handlers) do
    if H.states[row.owner] == 'started' then row.fn(...) end
  end
end
function H.start(owner, fn) H.threads[#H.threads + 1] = { owner = owner, co = coroutine.create(fn), due = H.now } end
function H.step()
  local rows = H.threads; H.threads = {}
  for _, row in ipairs(rows) do
    if H.states[row.owner] == 'started' then
      if row.due <= H.now then
        local ok, delay = coroutine.resume(row.co)
        if not ok then error(delay) end
        if coroutine.status(row.co) ~= 'dead' then row.due = H.now + (tonumber(delay) or 0); H.threads[#H.threads + 1] = row end
      else H.threads[#H.threads + 1] = row end
    end
  end
end
function H.advance(ms)
  H.now = H.now + ms
  local timers = H.timers; H.timers = {}
  for _, timer in ipairs(timers) do
    if timer.due <= H.now then H.start(timer.owner, timer.fn) else H.timers[#H.timers + 1] = timer end
  end
  H.step()
end
function H.environment(name)
  if H.envs[name] then return H.envs[name] end
  local env = setmetatable({}, { __index = _G })
  H.envs[name] = env
  env.Config = {}
  env.GetCurrentResourceName = function() return name end
  env.GetInvokingResource = function() local s = stack(); return s[#s] end
  env.GetResourceState = function(target) return H.states[target] or 'missing' end
  env.GetGameTimer = function() return H.now end
  env.GetResourceKvpString = function(key) return (H.kvp[name] or {})[key] end
  env.SetResourceKvp = function(key, value) H.kvp[name] = H.kvp[name] or {}; H.kvp[name][key] = value end
  env.LoadResourceFile = function(target, file) return read_file(target, file) end
  env.CreateThread = function(fn) H.start(name, fn) end
  env.Wait = function(ms) return coroutine.yield(ms) end
  env.SetTimeout = function(ms, fn) H.timers[#H.timers + 1] = { owner = name, due = H.now + ms, fn = fn } end
  env.AddEventHandler = function(event, fn)
    H.events[event] = H.events[event] or {}; H.events[event][#H.events[event] + 1] = { owner = name, fn = fn }
  end
  env.RegisterNetEvent = env.AddEventHandler
  env.TriggerEvent = H.emit
  env.TriggerClientEvent = function(event, target, ...) H.calls[#H.calls + 1] = { event = event, target = target } end
  env.RegisterNUICallback = function(route, fn) H.nui[name] = H.nui[name] or {}; H.nui[name][route] = fn end
  env.RegisterCommand = function(command, fn) assert(not H.commands[command]); H.commands[command] = fn end
  env.SendNUIMessage = function(value) H.messages[#H.messages + 1] = { owner = name, value = value } end
  env.IsPauseMenuActive = function() return false end
  env.IsNuiFocused = function() return H.focus ~= nil end
  env.SetNuiFocus = function(keyboard, mouse)
    if keyboard or mouse then H.focus = name elseif H.focus == name then H.focus = nil end
  end
  env.PlayerId = function() return 1 end
  env.DisableControlAction = function() end
  env.DisablePlayerFiring = function() end
  env.LocalPlayer = { state = { invOpen = false } }
  env.json = { encode = json_encode, decode = json_decode }
  env.lib = { notify = function(value) H.lastNotification = value.description end, callback = {} }
  env.lib.callback.register = function(route, fn) H.callbacks[route] = fn end
  env.lib.callback.await = function(route, delay, ...)
    H.calls[#H.calls + 1] = { route = route, delay = delay, args = { ... } }
    local fn = H.callbacks[route]
    if not fn then error('missing callback: ' .. route) end
    return fn(1, ...)
  end
  local proxies = {}
  env.exports = setmetatable({}, {
    __call = function(_, key, fn) H.exports[name] = H.exports[name] or {}; H.exports[name][key] = fn end,
    __index = function(_, target)
      if proxies[target] then return proxies[target] end
      local proxy = setmetatable({}, { __index = function(_, key)
        return function(self, ...)
          assert(self == proxies[target], 'export must use colon semantics: ' .. target .. ':' .. key)
          local fn = H.exports[target] and H.exports[target][key]
          assert(fn, 'missing export ' .. target .. ':' .. key)
          local s = stack(); s[#s + 1] = name
          local result = table.pack(pcall(fn, ...)); s[#s] = nil
          if not result[1] then error(result[2]) end
          return table.unpack(result, 2, result.n)
        end
      end })
      proxies[target] = proxy; return proxy
    end,
  })
  return env
end
function H.load(name, code)
  H.states[name] = 'started'
  assert(load(code, '@' .. name, 't', H.environment(name)))()
end
function H.call(target, caller, method, ...)
  local proxy = H.environment(caller).exports[target]
  return proxy[method](proxy, ...)
end
function H.stop(name)
  H.emit('onResourceStop', name)
  H.states[name] = 'stopped'
  H.exports[name], H.nui[name], H.envs[name] = nil, nil, nil
  for event, handlers in pairs(H.events) do
    local keep = {}; for _, row in ipairs(handlers) do if row.owner ~= name then keep[#keep + 1] = row end end
    H.events[event] = keep
  end
end
H.states.ox_inventory = 'started'; H.states.qbx_core = 'started'
H.exports.qbx_core = { GetPlayer = function(source) return H.players[source] end }
H.exports.ox_inventory = {
  Search = function(mode, item) return H.itemCount end,
  Items = function(item) return { client = { image = item .. '.png' } } end,
  closeInventory = function() if H.focus == 'ox_inventory' then H.focus = nil end end,
  useItem = function(data, cb) cb(data) end,
}
'''

class Runtime:
  def __init__(self):
    self.lua = LuaRuntime(unpack_returned_tuples=True)
    def plain(value):
      if hasattr(value, 'items'):
        items = list(value.items())
        if items and all(isinstance(k, int) and k > 0 for k, _ in items):
          return [plain(value[i]) for i in range(1, len(items) + 1)]
        return {k: plain(v) for k, v in items}
      return value
    self.plain = plain
    def table(value):
      if isinstance(value, dict):
        result = self.lua.table()
        for key, item in value.items(): result[key] = table(item)
        return result
      if isinstance(value, list): return self.lua.table_from([table(v) for v in value])
      return value
    self.table = table
    self.lua.globals().json_encode = lambda v: json.dumps(plain(v), ensure_ascii=False)
    self.lua.globals().json_decode = lambda v: table(json.loads(v))
    def read(resource, filename):
      p = resource_path(resource) / filename
      return p.read_text(encoding='utf-8-sig') if p.is_file() else None
    self.lua.globals().read_file = read
    self.lua.execute(HARNESS)
    self.h = self.lua.globals().Harness
  def load(self, resource, server=False):
    folder = resource_path(resource)
    self.h.load(resource, (folder / 'config/config.lua').read_text(encoding='utf-8-sig'))
    if resource == CORE: self.h.load(resource, (folder / 'config/incidents.lua').read_text(encoding='utf-8-sig'))
    if server: files = ['main/server/main.lua'] + (['main/server/incidents.lua'] if resource == CORE else [])
    elif resource == BRIDGE: files = ['main/client/actions.lua', 'main/client/main.lua']
    else: files = ['main/client/main.lua']
    for file in files: self.h.load(resource, (folder / file).read_text(encoding='utf-8-sig'))
  def call(self, target, caller, method, *args):
    return self.h.call(target, caller, method, *[self.table(v) for v in args])
  def eval(self, code): return self.lua.execute(code)
  def step(self, count=3):
    for _ in range(count): self.h.step()
  def backend(self):
    self.load(CORE)
    self.h.states[LEGACY] = 'started'
    self.load(BRIDGE)
    self.step()
  def session(self):
    self.h.states[TABLET] = 'started'
    return self.call(CORE, TABLET, 'openSession')
  def request(self, route, payload=None, session=None):
    token = session or self.session()
    result = self.call(CORE, TABLET, 'beginRequest', route, payload or {}, token)
    return result[0] if isinstance(result, tuple) else result

class CoreSettingsTests(unittest.TestCase):
  def setUp(self):
    self.r = Runtime(); self.r.load(CORE, server=True)
  def snapshot(self, source=1): return self.r.h.callbacks[CORE + ':settings:get'](source)
  def register(self):
    self.r.h.states['future_progress'] = 'started'
    return self.r.call(CORE, 'future_progress', 'registerFeature', 'progress')
  def save(self, source=1, value='blue', revision=0):
    return self.r.h.callbacks[CORE + ':settings:set'](source, self.r.table({'feature':'progress','key':'theme','value':value,'revision':revision}))
  def test_defaults_exist_without_feature_or_tablet(self):
    snap=self.snapshot(); self.assertFalse(snap.features.progress.available)
    self.assertEqual(snap.features.progress.settings.theme.value,'mediora')
    self.assertEqual(self.r.call(CORE,'future_progress','getPreference',99,'progress','theme'),'mediora')
  def test_settings_are_per_character_and_durable(self):
    self.assertTrue(self.register()); self.assertTrue(self.save().ok)
    self.assertEqual(self.snapshot().features.progress.settings.theme.value,'blue')
    self.assertEqual(self.snapshot(2).features.progress.settings.theme.value,'mediora')
    self.r.h.stop(CORE);self.r.load(CORE,server=True);self.register()
    self.assertEqual(self.snapshot().features.progress.settings.theme.value,'blue')
  def test_unregistered_invalid_stale_and_unauthenticated_rejected(self):
    self.assertFalse(self.save().ok);self.register()
    self.assertFalse(self.save(value='arbitrary').ok)
    self.assertFalse(self.save(source=99).ok)
    self.assertTrue(self.save().ok)
    self.assertFalse(self.save(revision=0,value='lime').ok)
  def test_corrupt_storage_returns_error_without_overwriting(self):
    self.r.eval("Harness.kvp.ptech_mediora_core_v2={['mediora_v2:preferences:CHAR_A']='{\"revision\":0,\"values\":{\"progress\":false}}'}")
    self.assertFalse(self.snapshot().ok)

  def test_client_supplied_character_id_cannot_change_another_character(self):
    self.register()
    result=self.r.h.callbacks[CORE+':settings:set'](1,self.r.table({'feature':'progress','key':'theme','value':'blue','revision':0,'citizenid':'CHAR_B','source':2}))
    self.assertTrue(result.ok);self.assertEqual(self.snapshot(2).features.progress.settings.theme.value,'mediora')
    self.assertEqual(self.r.call(CORE,'future_progress','getFeatureDefaults','progress').settings.theme.default,'mediora')

  def test_owner_stop_hides_feature_but_retains_preference(self):
    self.register();self.save()
    self.assertFalse(self.r.call(CORE,'other','unregisterFeature','progress'))
    self.r.h.stop('future_progress');self.assertFalse(self.snapshot().features.progress.available)
    self.register();self.assertEqual(self.snapshot().features.progress.settings.theme.value,'blue')

class IncidentSettingsTests(unittest.TestCase):
  def setUp(self):
    self.r=Runtime();self.r.load(CORE,server=True)
    self.r.eval("Harness.players[1].PlayerData.job={name='ambulance',grade={level=5}};Harness.players[2].PlayerData.job={name='ambulance',grade={level=4}}")
  def view(self,source=1):return self.r.h.callbacks[CORE+':incidents:get'](source)
  def save(self,data,source=1):return self.r.h.callbacks[CORE+':incidents:set'](source,self.r.table(data))
  def payload(self):return {'first':3,'last':20,'names':{'3':'宝石店強盗'},'revision':0}
  def test_initial_range_and_police_names(self):
    value=self.view();self.assertEqual((value.first,value.last),(3,20))
    self.assertTrue(value.canManage);self.assertFalse(self.view(2).canManage)
    self.assertTrue(all(value.names[str(i)]=='警察' for i in range(3,21)))
  def test_grade_four_cannot_save_even_with_forged_permission(self):
    value=self.payload();value.update(canManage=True,grade=9,source=1)
    self.assertFalse(self.save(value,2).ok);self.assertEqual(self.view().revision,0)
  def test_other_job_high_grade_cannot_save(self):
    self.r.eval("Harness.players[1].PlayerData.job={name='police',grade={level=9}}")
    self.assertFalse(self.view().canManage);self.assertFalse(self.save(self.payload()).ok)
  def test_grade_five_save_is_shared_and_survives_core_reload(self):
    self.assertTrue(self.save(self.payload()).ok)
    self.assertEqual(self.view(2).names['3'],'宝石店強盗')
    self.r.h.stop(CORE);self.r.load(CORE,server=True)
    self.assertEqual(self.view(2).names['3'],'宝石店強盗');self.assertEqual(self.view().revision,1)
  def test_stale_revision_and_invalid_ranges_rejected(self):
    for first,last in [(20,3),(0,20),(3,21),(3.5,20)]:
      data=self.payload();data.update(first=first,last=last);self.assertFalse(self.save(data).ok)
    self.assertTrue(self.save(self.payload()).ok);self.assertFalse(self.save(self.payload()).ok)
  def test_names_validated_and_outside_labels_retained(self):
    for names in [{'3':''},{'3':'a'*41},{'3':'line\nline'},{'21':'警察'}]:
      data=self.payload();data['names']=names;self.assertFalse(self.save(data).ok)
    self.assertTrue(self.save(self.payload()).ok)
    self.assertTrue(self.save({'first':4,'last':5,'names':{'4':'警察'},'revision':1}).ok)
    self.assertEqual(self.view().names['3'],'宝石店強盗')
  def test_permission_is_rechecked_when_grade_changes(self):
    self.assertTrue(self.view().canManage)
    self.r.eval("Harness.players[1].PlayerData.job.grade.level=4")
    self.assertFalse(self.save(self.payload()).ok)

class ClientAndBridgeTests(unittest.TestCase):
  def setUp(self): self.r=Runtime();self.r.backend()
  def result(self, key): return self.r.call(CORE,TABLET,'getRequest',key)
  def test_provider_entry_and_identity_boundaries(self):
    self.assertEqual(self.r.call(CORE,TABLET,'getEntryPolicy').item,'pmediora_tablet')
    self.assertIsNone(self.r.call(CORE,'other','openSession'))
    self.assertFalse(self.r.call(BRIDGE,'other','dispatch','tabletHome',{},'x').ok)
    self.assertFalse(self.r.call(CORE,'other','registerProvider',{'export':'dispatch','routes':{'tabletHome':{}}}))
    self.assertIsNone(self.r.call(CORE,TABLET,'beginRequest','tabletHome',{},None)[0])
  def test_incident_settings_are_core_v2_builtin_routes(self):
    self.r.eval("Harness.callbacks['ptech_mediora_core_v2:incidents:get']=function() return {ok=true,canManage=true} end;Harness.callbacks['ptech_mediora_core_v2:incidents:set']=function(source,data) return {ok=true,revision=data.revision+1} end")
    key=self.r.request('tabletIncidentSettings');self.r.step();self.assertTrue(self.result(key).result.canManage)
    key=self.r.request('tabletIncidentSettingsSave',{'revision':0});self.r.step();self.assertEqual(self.result(key).result.revision,1)
    self.assertFalse(self.r.call(CORE,'other','registerProvider',{'export':'dispatch','routes':{'tabletIncidentSettings':{}}}))

  def test_existing_core_route_and_payload_are_forwarded(self):
    self.r.eval("Harness.callbacks['ptech_mediora_core:tabletHome']=function(source,data) return {ok=true, echoed=data.marker} end")
    key=self.r.request('tabletHome',{'marker':'unchanged'});self.r.step()
    self.assertEqual(self.result(key).result.echoed,'unchanged')
    self.assertTrue(self.r.call(CORE,TABLET,'acknowledgeRequest',key));self.assertIsNone(self.result(key))
  def test_mutation_survives_tablet_stop_without_resend(self):
    self.r.eval("Harness.sent=0;Harness.callbacks['ptech_mediora_core:tabletExpenseSave']=function(source,data) Harness.sent=Harness.sent+1;coroutine.yield(1000);return {ok=true,id=77} end")
    key=self.r.request('tabletExpenseSave',{'body':'a'});self.r.step(1)
    self.r.h.stop(TABLET);self.r.h.advance(1000);self.r.step()
    self.assertEqual(self.r.h.sent,1);self.assertEqual(self.result(key).result.id,77)
    self.assertEqual(len(self.r.call(CORE,TABLET,'getRecoveries')),1)
  def test_unacknowledged_mutation_blocks_duplicate(self):
    self.r.eval("Harness.callbacks['ptech_mediora_core:tabletExpenseSave']=function() return {ok=true} end")
    token=self.r.session();key=self.r.request('tabletExpenseSave',session=token);self.r.step()
    again=self.r.call(CORE,TABLET,'beginRequest','tabletExpenseSave',{},token)
    self.assertIsNone(again[0]);self.r.call(CORE,TABLET,'acknowledgeRequest',key)
    self.assertIsInstance(self.r.request('tabletExpenseSave',session=token),str)
  def test_timeout_is_uncertain_then_late_response_completes(self):
    self.r.eval("Harness.callbacks['ptech_mediora_core:tabletExpenseSave']=function() coroutine.yield(40000);return {ok=true} end")
    key=self.r.request('tabletExpenseSave');self.r.step(1);self.r.h.advance(26000);self.r.step()
    self.assertEqual(self.result(key).status,'uncertain')
    self.assertFalse(self.r.call(CORE,TABLET,'acknowledgeRequest',key))
    self.r.h.advance(15000);self.r.step();self.assertEqual(self.result(key).status,'complete')
  def test_provider_stop_returns_offline_without_touching_legacy_core(self):
    self.r.h.stop(BRIDGE);self.assertEqual(self.r.h.states[LEGACY],'started')
    self.assertIsNone(self.r.request('tabletHome'))
  def test_radio_uses_legacy_authorization_and_native_join(self):
    self.r.h.states['nova-radio']='started'
    self.r.eval("Harness.radioJoins=0;Harness.exports['nova-radio']={isInRadio=function() return false end};Harness.callbacks['nova-radio:join']=function(source,freq,password) Harness.radioJoins=Harness.radioJoins+1;return {ok=true} end;Harness.callbacks['ptech_mediora_core:tabletIncidentAccess']=function() return {ok=false,error='off duty'} end")
    key=self.r.request('tabletIncidentJoin',{'freq':3});self.r.step();self.assertFalse(self.result(key).result.ok);self.assertEqual(self.r.h.radioJoins,0)
    self.r.call(CORE,TABLET,'acknowledgeRequest',key)
    self.r.eval("Harness.callbacks['ptech_mediora_core:tabletIncidentAccess']=function() return {ok=true} end")
    key=self.r.request('tabletIncidentJoin',{'freq':3});self.r.step();self.assertTrue(self.result(key).result.ok);self.assertEqual(self.r.h.radioJoins,1)
  def test_core_v2_is_console_only_in_legacy_resource_manager(self):
    self.r.eval("Harness.callbacks['ptech_mediora_core:tabletResources']=function() return {ok=true,resources={{name='ptech_mediora_core_v2'}}} end")
    key=self.r.request('tabletResources');self.r.step();self.assertTrue(self.result(key).result.resources[1].consoleOnly)
    key=self.r.request('tabletResourceAction',{'name':CORE,'action':'restart'});self.r.step();self.assertEqual(self.result(key).result.error,'core_protected')
  def test_tablet_focus_and_cleanup_do_not_close_other_ui(self):
    self.r.load(TABLET)
    self.r.h.nui[TABLET].tabletReady(self.r.table({}),self.r.lua.eval('function() end'))
    self.r.h.focus='legacy_ui';self.assertFalse(self.r.call(TABLET,'caller','openTablet'));self.assertEqual(self.r.h.focus,'legacy_ui')
    self.r.h.focus=None;self.assertTrue(self.r.call(TABLET,'caller','openTablet'))
    token=self.r.h.messages[len(self.r.h.messages)].value.generation
    self.r.h.nui[TABLET].tabletOpened(self.r.table({'generation':token}),self.r.lua.eval('function() end'))
    self.assertEqual(self.r.h.focus,TABLET)
    self.r.h.stop(TABLET);self.assertIsNone(self.r.h.focus);self.assertEqual(self.r.h.states[LEGACY],'started')
  def test_medical_handoff_preserves_destination_focus(self):
    self.r.load(TABLET);self.r.h.nui[TABLET].tabletReady(self.r.table({}),self.r.lua.eval('function() end'))
    self.r.call(TABLET,'caller','openTablet');token=self.r.h.messages[len(self.r.h.messages)].value.generation
    self.r.h.nui[TABLET].tabletOpened(self.r.table({'generation':token}),self.r.lua.eval('function() end'))
    self.r.h.states['ptech_mediora_medical']='started'
    self.r.eval("Harness.exports.ptech_mediora_medical={openCharts=function() Harness.focus='medical';return true end}")
    key=self.r.request('tabletOpenChart',{'targetId':4,'chartId':'chart'},token);self.r.step()
    self.assertTrue(self.result(key).result.ok);self.assertFalse(self.r.call(TABLET,'caller','isOpen'));self.assertEqual(self.r.h.focus,'medical')
  def test_failed_medical_handoff_restores_tablet_focus(self):
    self.r.load(TABLET);self.r.h.nui[TABLET].tabletReady(self.r.table({}),self.r.lua.eval('function() end'))
    self.r.call(TABLET,'caller','openTablet');token=self.r.h.messages[len(self.r.h.messages)].value.generation
    self.r.h.nui[TABLET].tabletOpened(self.r.table({'generation':token}),self.r.lua.eval('function() end'))
    self.r.h.states['ptech_mediora_medical']='started'
    self.r.eval("Harness.exports.ptech_mediora_medical={openCharts=function() return nil end}")
    key=self.r.request('tabletOpenChart',{'targetId':4,'chartId':'chart'},token);self.r.step()
    self.assertFalse(self.result(key).result.ok);self.assertTrue(self.r.call(TABLET,'caller','isOpen'));self.assertEqual(self.r.h.focus,TABLET)
  def test_provider_reregister_does_not_close_open_tablet(self):
    self.r.load(TABLET);self.r.h.nui[TABLET].tabletReady(self.r.table({}),self.r.lua.eval('function() end'))
    self.r.call(TABLET,'caller','openTablet')
    self.r.h.emit('ptech_mediora_core_v2:registrationRequested')
    self.assertTrue(self.r.call(TABLET,'caller','isOpen'))
  def test_read_errors_can_be_acknowledged_without_leaking_capacity(self):
    key=self.r.request('tabletHome');self.r.step()
    self.assertEqual(self.result(key).status,'complete')
    self.assertTrue(self.r.call(CORE,TABLET,'acknowledgeRequest',key))

  def test_slow_medical_handoff_does_not_trigger_open_timeout(self):
    self.r.load(TABLET);self.r.h.nui[TABLET].tabletReady(self.r.table({}),self.r.lua.eval('function() end'))
    self.r.call(TABLET,'caller','openTablet');token=self.r.h.messages[len(self.r.h.messages)].value.generation
    self.r.h.nui[TABLET].tabletOpened(self.r.table({'generation':token}),self.r.lua.eval('function() end'))
    self.r.h.states['ptech_mediora_medical']='started'
    self.r.eval("Harness.exports.ptech_mediora_medical={openCharts=function() coroutine.yield(3000);Harness.focus='medical';return true end}")
    key=self.r.request('tabletOpenChart',{'targetId':4,'chartId':'chart'},token);self.r.step(1)
    self.r.h.advance(2100);self.r.step();self.assertTrue(self.r.call(TABLET,'caller','isOpen'))
    self.r.h.advance(1000);self.r.step();self.assertTrue(self.result(key).result.ok);self.assertEqual(self.r.h.focus,'medical')

  def test_character_unload_discards_old_replies(self):
    self.r.eval("Harness.callbacks['ptech_mediora_core:tabletExpenseSave']=function() coroutine.yield(1000);return {ok=true} end")
    key=self.r.request('tabletExpenseSave');self.r.step(1);self.r.h.emit('QBCore:Client:OnPlayerUnload');self.r.h.advance(1000);self.r.step()
    self.assertIsNone(self.result(key))

if __name__ == '__main__': unittest.main()
