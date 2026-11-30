local opened, focused, ready, usingItem, handoff = false, false, false, false, false
local own, session = GetCurrentResourceName(), nil
local mouseControls = { 1, 2, 3, 4, 5, 6, 12, 13, 14, 15, 16, 17, 37, 24, 25, 257, 140, 141, 142, 143, 263, 264, 68, 69, 70, 91, 92, 114 }

local function notify(message) lib.notify({ type = 'error', description = message }) end
local function coreStarted() return GetResourceState(Config.Core) == 'started' end
local function itemName()
  if Config.Item then return Config.Item end
  if not coreStarted() then return nil end
  local policy = exports[Config.Core]:getEntryPolicy()
  return policy and policy.item
end

local function closeTablet(keepFocus)
  local previous = session
  opened, handoff, session = false, false, nil
  if focused and keepFocus ~= true then SetNuiFocus(false, false) end
  focused = false
  if previous and coreStarted() then pcall(function() exports[Config.Core]:closeSession(previous) end) end
  if ready then SendNUIMessage({ action = 'tablet:close' }) end
end

local function openTablet()
  if opened then return false end
  if not ready or not coreStarted() then notify('タブレットの準備ができていません。'); return false end
  if IsPauseMenuActive() then return false end
  -- 他のNUIを開いたままフォーカスを奪わない。インベントリだけは通常の使用経路として閉じる。
  if IsNuiFocused() and not (LocalPlayer and LocalPlayer.state.invOpen) then notify('開いている画面を閉じてから使用してください。'); return false end
  local item = itemName()
  if not item then notify('接続先が見つかりません。ブリッジの稼働を確認してください。'); return false end
  if (exports.ox_inventory:Search('count', item) or 0) < 1 then notify('タブレットを所持していません。'); return false end
  exports.ox_inventory:closeInventory()
  session = exports[Config.Core]:openSession()
  if not session then return false end
  local token = session
  opened = true
  SendNUIMessage({ action = 'tablet:open', generation = token })
  CreateThread(function()
    while opened and session == token do
      if not handoff then
        for _, control in ipairs(mouseControls) do DisableControlAction(0, control, true) end
        DisablePlayerFiring(PlayerId(), true)
      end
      Wait(0)
    end
  end)
  SetTimeout(2000, function()
    if opened and session == token and not focused and not handoff then closeTablet(); notify('タブレットを開けませんでした。もう一度お試しください。') end
  end)
  return true
end

exports('openTablet', openTablet)
exports('closeTablet', closeTablet)
exports('isOpen', function() return opened end)
exports('useTablet', function(data)
  if opened or usingItem then return end
  if type(data) ~= 'table' or data.name ~= itemName() or not ready or IsPauseMenuActive() then notify('現在タブレットを使用できません。'); return end
  usingItem = true
  local ok = pcall(function()
    exports.ox_inventory:useItem(data, function(used) if used then openTablet() end end)
  end)
  usingItem = false
  if not ok then notify('タブレットの使用に失敗しました。') end
end)
if Config.OpenCommand and Config.OpenCommand ~= '' then RegisterCommand(Config.OpenCommand, openTablet, false) end
if Config.CloseCommand and Config.CloseCommand ~= '' then RegisterCommand(Config.CloseCommand, closeTablet, false) end

RegisterNUICallback('tabletReady', function(_, cb)
  ready = true
  cb({ ok = true })
  if coreStarted() then SendNUIMessage({ action = 'tablet:capabilities', capabilities = exports[Config.Core]:getSettings() }) end
end)
RegisterNUICallback('tabletOpened', function(data, cb)
  local token = type(data) == 'table' and data.generation
  while opened and session == token and not focused do
    if not IsNuiFocused() and not IsPauseMenuActive() then SetNuiFocus(true, true); focused = true; break end
    Wait(25)
  end
  cb({ ok = opened and session == token and focused })
end)
RegisterNUICallback('tabletClose', function(data, cb)
  if type(data) == 'table' and data.generation == session then closeTablet() end
  cb({ ok = true })
end)
RegisterNUICallback('tabletRequestAck', function(data, cb)
  local ok = coreStarted() and type(data) == 'table' and exports[Config.Core]:acknowledgeRequest(data.id)
  cb({ ok = ok == true })
end)
RegisterNUICallback('tabletRecoveries', function(_, cb)
  cb({ ok = true, recoveries = coreStarted() and exports[Config.Core]:getRecoveries() or {} })
end)

local routes = {
  'tabletCapabilities', 'tabletProgressTheme', 'tabletIncidentSettings', 'tabletIncidentSettingsSave',
  'tabletAccess', 'tabletHome', 'tabletAnnouncementSave', 'tabletAnnouncementDelete',
  'tabletPersonnel', 'tabletPersonnelAction', 'tabletResources', 'tabletResourceAction', 'tabletRescueSave',
  'tabletExpenses', 'tabletExpenseSave', 'tabletExpenseAction', 'tabletReceive', 'tabletWork', 'tabletBonus',
  'tabletBonusPreview', 'tabletBonusConfirm', 'tabletIncidents', 'tabletChartPatients', 'tabletCharts', 'tabletOpenChart',
  'tabletShopCatalog', 'tabletShopPlace', 'tabletLogisticsState', 'tabletLogisticsDebug', 'tabletLogisticsList',
  'tabletLogisticsPlace', 'tabletIncidentJoin', 'tabletLogisticsLocker', 'tabletLogisticsSupplyMenus',
}
for _, route in ipairs(routes) do
  local name = route
  RegisterNUICallback(name, function(data, cb)
    if not opened or not coreStarted() then cb({ ok = false, error = 'タブレットを開き直してください。' }); return end
    local token = session
    local id, err = exports[Config.Core]:beginRequest(name, type(data) == 'table' and data or {}, token)
    if not id then cb({ ok = false, error = err or '操作を開始できません。' }); return end
    while coreStarted() do
      local record = exports[Config.Core]:getRequest(id)
      if not record then cb({ ok = false, error = '操作結果を確認できません。' }); return end
      if record.status ~= 'pending' then
        local result = record.result or { ok = false, error = '操作結果を確認できません。' }
        result.requestId = id
        result.requestStatus = record.status
        cb(result)
        return
      end
      Wait(25)
    end
    cb({ ok = false, error = '共通システムが停止しました。' })
  end)
end

AddEventHandler('ptech_mediora_core_v2:handoff', function(owner, token, phase)
  if owner ~= own or not opened or token ~= session then return end
  if phase == 'begin' then
    handoff = true
    if focused then SetNuiFocus(false, false) end
    focused = false
  elseif phase == 'success' then closeTablet(true)
  elseif phase == 'failed' then
    handoff = false
    if not IsNuiFocused() then SetNuiFocus(true, true); focused = true else closeTablet(true) end
  end
end)
AddEventHandler('ptech_mediora_core_v2:settingsChanged', function(value)
  if ready then SendNUIMessage({ action = 'tablet:capabilities', capabilities = value }) end
end)
AddEventHandler('ptech_mediora_core_v2:providersChanged', function()
  if opened and coreStarted() and not exports[Config.Core]:getEntryPolicy() then closeTablet() end
end)
AddEventHandler('ox_inventory:itemCount', function(item, count)
  if opened and item == itemName() and count < 1 then closeTablet() end
  if opened then SendNUIMessage({ action = 'shop:owned', id = item, count = count }) end
end)
AddEventHandler('QBCore:Client:OnPlayerUnload', closeTablet)
AddEventHandler('onResourceStop', function(name)
  if name == own or name == Config.Core then closeTablet() end
end)
