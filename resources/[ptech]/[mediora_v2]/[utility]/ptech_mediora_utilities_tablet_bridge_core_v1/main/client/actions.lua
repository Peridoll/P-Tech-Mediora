LegacyBridge = {}
local B = LegacyBridge
local function failure(message) return { ok = false, error = message } end
local function running(name) return GetResourceState(name) == 'started' end
local function current(id) return exports[Config.Core]:isRequestCurrent(id) end

-- Configだけを分離した環境で評価し、旧Coreの実際のアイテム名・無線設定を読む。
function B.readConfig()
  local environment = { Config = {} }
  for _, path in ipairs({ 'config/config.lua', 'config/operations.lua' }) do
    local text = LoadResourceFile(Config.LegacyCore, path)
    local chunk = text and load(text, '@' .. Config.LegacyCore .. '/' .. path, 't', environment)
    if not chunk or not pcall(chunk) then return nil end
  end
  local config = environment.Config
  if type(config.Tablet) ~= 'table' or type(config.Tablet.item) ~= 'string'
      or type(config.Operations) ~= 'table' or type(config.Operations.radioResource) ~= 'string' then return nil end
  return config
end

local function handoff(id, fn)
  if not current(id) or not exports[Config.Core]:handoff(id, 'begin') then return failure('画面を開き直してください。') end
  local ok, result = pcall(fn)
  local success = ok and result ~= false
  exports[Config.Core]:handoff(id, success and 'success' or 'failed')
  return success and { ok = true, handoffCompleted = true } or failure('画面を開けませんでした。勤務状態と権限を確認してください。')
end

function B.medical(route, data, id)
  if not running(Config.Medical) then return failure('Medicalが停止しています。') end
  if route == 'tabletChartPatients' then
    return lib.callback.await(Config.Medical .. ':managerAccess', false, true)
  end
  local target = tonumber(data.targetId)
  if data.targetId ~= nil and (not target or target % 1 ~= 0 or target <= 0) then return failure('患者を選択してください。') end
  if route == 'tabletCharts' then
    if not target then return failure('患者を選択してください。') end
    return lib.callback.await(Config.Medical .. ':getPatientCharts', 500, target)
  end
  if data.targetId ~= nil and (type(data.chartId) ~= 'string' or data.chartId == '') then return failure('カルテを選択してください。') end
  return handoff(id, function() return exports[Config.Medical]:openCharts(target, data.chartId) == true end)
end

local function encodedFilename(name)
  return name:gsub('([^%w_%.%-%~])', function(char) return ('%%%02X'):format(char:byte()) end)
end
local function imageUrl(item)
  local definition = exports.ox_inventory:Items(item.id)
  local client = definition and definition.client
  local filename = client and client.image or (definition and definition.image) or item.image or (item.id .. '.png')
  if type(filename) ~= 'string' then filename = item.id .. '.png' end
  if filename:sub(1, 8) == 'https://' then return filename end
  local directory = (filename == 'pmediora_supplybox.png' or filename == 'pmediora_specialbox.png')
    and 'ptech_mediora_logistics/install/images/' or 'ptech_mediora_medical/install/ox_inventory/images/'
  return Config.ImageBase .. directory .. encodedFilename(filename)
end

function B.logistics(route, data, id)
  if not running(Config.Logistics) then return failure('Logisticsが停止しています。') end
  if route == 'tabletShopCatalog' or route == 'tabletShopPlace' then
    local action = route == 'tabletShopCatalog' and 'catalog' or 'place'
    local result = lib.callback.await(Config.Logistics .. ':orders:' .. action, false, data)
    if type(result) == 'table' and result.ok and action == 'catalog' then
      for _, item in pairs(result.items or {}) do
        item.owned = exports.ox_inventory:Search('count', item.id) or 0
        item.image = imageUrl(item)
      end
    end
    return result
  end
  if route == 'tabletLogisticsState' then return lib.callback.await(Config.Logistics .. ':points:state', false, false) end
  if route == 'tabletLogisticsDebug' then
    local enabled = data.enabled == true
    local result = lib.callback.await(Config.Logistics .. ':points:state', false, enabled)
    if not result or not result.ok or not result.manager or not current(id) then return failure('地点管理の権限を確認できません。') end
    exports[Config.Logistics]:setCollectionDebug(enabled)
    return { ok = true }
  end
  local actions = {
    tabletLogisticsList = { callback = ':points:manageList', permission = 'ok', method = 'openCollectionPointMenu' },
    tabletLogisticsPlace = { callback = ':points:state', permission = 'manager', method = 'placeCollectionPoint' },
    tabletLogisticsLocker = { callback = ':lockers:state', permission = 'admin', method = 'openLockerManagement' },
    tabletLogisticsSupplyMenus = { callback = ':hospitals:state', permission = 'admin', method = 'openSupplyMenuManagement' },
  }
  local action = actions[route]
  if not action then return failure('対応していない操作です。') end
  local result = lib.callback.await(Config.Logistics .. action.callback, false, false)
  if not result or not result.ok or not result[action.permission] then return failure('管理権限とタブレットが必要です。') end
  return handoff(id, function()
    local target = exports[Config.Logistics]
    return target[action.method](target)
  end)
end

function B.joinRadio(data, id)
  local config = B.readConfig()
  local radio = config and config.Operations.radioResource
  if not radio or not running(radio) then return failure('無線を利用できません。') end
  local allowed = lib.callback.await(Config.LegacyCore .. ':tabletIncidentAccess', false, data)
  if not allowed or not allowed.ok then return allowed end
  if not current(id) then return failure('画面が閉じられました。') end
  local inRadio, frequency = exports[radio]:isInRadio()
  if inRadio and frequency == tonumber(data.freq) then return { ok = true } end
  local result = lib.callback.await(radio .. ':join', false, data.freq, data.password)
  if type(result) == 'table' and result.msg then result.error = result.msg end
  return result
end
