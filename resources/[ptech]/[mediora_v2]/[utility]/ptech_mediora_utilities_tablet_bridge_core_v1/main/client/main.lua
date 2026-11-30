local B = LegacyBridge
local own = GetCurrentResourceName()
local coreRoutes = {
  tabletAccess = false, tabletHome = false, tabletAnnouncementSave = true, tabletAnnouncementDelete = true,
  tabletPersonnel = false, tabletPersonnelAction = true, tabletResources = false, tabletResourceAction = true,
  tabletRescueSave = true, tabletExpenses = false, tabletExpenseSave = true, tabletExpenseAction = true,
  tabletReceive = true, tabletWork = false, tabletBonus = false, tabletBonusPreview = false,
  tabletBonusConfirm = true, tabletIncidents = false,
}
local otherRoutes = {
  tabletChartPatients = false, tabletCharts = false, tabletOpenChart = true,
  tabletShopCatalog = false, tabletShopPlace = true, tabletLogisticsState = false,
  tabletLogisticsDebug = true, tabletLogisticsList = true, tabletLogisticsPlace = true,
  tabletLogisticsLocker = true, tabletLogisticsSupplyMenus = true, tabletIncidentJoin = true,
}

local function dispatch(route, data, id)
  if type(data) ~= 'table' then return { ok = false, error = 'forbidden' } end
  if GetResourceState(Config.LegacyCore) ~= 'started' then return { ok = false, error = 'Core v1が停止しています。' } end
  if coreRoutes[route] ~= nil then
    if route == 'tabletResourceAction' and data.name == Config.Core then return { ok = false, error = 'core_protected' } end
    local delay = false
    if route == 'tabletAnnouncementSave' or route == 'tabletAnnouncementDelete' or route == 'tabletPersonnel'
        or route == 'tabletPersonnelAction' or route == 'tabletResources' or route == 'tabletResourceAction'
        or route == 'tabletRescueSave' then delay = 1000 end
    local result = lib.callback.await(Config.LegacyCore .. ':' .. route, delay, data)
    if type(result) == 'table' and result.ok then
      if route == 'tabletAccess' then result.guideUrl = Config.GuideUrl end
      if route == 'tabletResources' then
        for _, row in ipairs(result.resources or {}) do
          if row.name == Config.Core then row.consoleOnly = true end
        end
      end
    end
    return result
  end
  if otherRoutes[route] == nil then return { ok = false, error = '対応していない操作です。' } end
  if route:match('^tabletChart') or route == 'tabletOpenChart' then return B.medical(route, data, id) end
  if route == 'tabletIncidentJoin' then return B.joinRadio(data, id) end
  return B.logistics(route, data, id)
end

exports('dispatch', function(route, data, id)
  -- GetInvokingResourceはpcallの外、export入口で検査する。
  if GetInvokingResource() ~= Config.Core then return { ok = false, error = 'forbidden' } end
  local ok, result = pcall(dispatch, route, data, id)
  if ok and type(result) == 'table' then return result end
  print(('[%s] %s failed: %s'):format(own, tostring(route), tostring(result)))
  return { ok = false, uncertain = true, error = '旧システムの処理結果を確認できません。一覧を確認してください。' }
end)

local function register()
  if GetResourceState(Config.Core) ~= 'started' or GetResourceState(Config.LegacyCore) ~= 'started' then return end
  local config = B.readConfig()
  if not config then print(('[%s] 旧CoreのConfigを読み込めません。接続元を確認してください。'):format(own)); return end
  local routes = {}
  for route, mutation in pairs(coreRoutes) do routes[route] = { mutation = mutation } end
  for route, mutation in pairs(otherRoutes) do routes[route] = { mutation = mutation } end
  local ok = exports[Config.Core]:registerProvider({
    export = 'dispatch', routes = routes, entry = { item = config.Tablet.item },
  })
  if not ok then print(('[%s] 接続登録に失敗しました。既存の登録と重複していないか確認してください。'):format(own)) end
end

AddEventHandler('ptech_mediora_core_v2:registrationRequested', register)
AddEventHandler('onClientResourceStart', function(name)
  if name == own or name == Config.Core or name == Config.LegacyCore then register() end
end)
CreateThread(function() Wait(0); register() end)
