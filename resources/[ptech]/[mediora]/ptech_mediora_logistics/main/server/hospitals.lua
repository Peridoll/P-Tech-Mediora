-- 医療物資メニューの設置情報。削除済み地点は旧箱の参照用に保持する。
LogisticsHospitals = { byId = {} }
local H = LogisticsHospitals
local key = 'medicalSupplyMenuLocations'
local function admin(source)
  return exports.ptech_mediora_core:canManageLogisticsLockers(source) == true
end
local function refresh()
  local active = {}
  for _, point in pairs(H.byId) do if not point.deleted then active[#active + 1] = point end end
  table.sort(active, function(a, b) return a.id < b.id end)
  Config.Hospitals = active
end
local raw = GetResourceKvpString(key)
local stored
if raw then
  local ok, value = pcall(json.decode, raw)
  if ok and type(value) == 'table' then stored = value end
end
if stored then
  for _, point in ipairs(stored) do
    H.byId[point.id] = { id = point.id, label = point.label, coords = vector3(point.x, point.y, point.z),
      canSellTools = point.canSellTools == true, deleted = point.deleted == true }
  end
else
  for _, point in ipairs(Config.Hospitals) do
    H.byId[point.id] = { id = point.id, label = point.label, coords = point.coords,
      canSellTools = point.id == Config.Economy.tradeHospitalId, deleted = false }
  end
end
refresh()
function H.active(id)
  local point = H.byId[id]
  return point and not point.deleted and point or nil
end
function H.boxDestination()
  if Config.Hospitals[1] then return Config.Hospitals[1] end
  for _, point in pairs(H.byId) do return point end
end
local function persist()
  local rows = {}
  for _, point in pairs(H.byId) do
    rows[#rows + 1] = { id = point.id, label = point.label, x = point.coords.x, y = point.coords.y, z = point.coords.z,
      canSellTools = point.canSellTools, deleted = point.deleted }
  end
  SetResourceKvp(key, json.encode(rows))
  refresh()
  TriggerEvent('ptech_mediora_logistics:hospitals:updated')
  TriggerClientEvent('ptech_mediora_logistics:hospitals:changed', -1)
end
lib.callback.register('ptech_mediora_logistics:hospitals:state', function(source)
  return { ok = true, points = Config.Hospitals, admin = admin(source) }
end)
lib.callback.register('ptech_mediora_logistics:hospitals:edit', function(source, request)
  if not admin(source) then return { ok = false, error = '管理者権限とタブレットが必要です。' } end
  if type(request) ~= 'table' then return { ok = false, error = '操作が正しくありません。' } end
  local point = type(request.id) == 'string' and H.active(request.id)
  if request.action == 'delete' then
    if not point then return { ok = false, error = 'この地点は削除されています。' } end
    point.deleted = true
  elseif request.action == 'create' or request.action == 'update' then
    if type(request.label) ~= 'string' or #request.label < 1 or #request.label > 100 or type(request.canSellTools) ~= 'boolean' then
      return { ok = false, error = '地点名と道具売却設定を確認してください。' }
    end
    if request.action == 'create' then
      local ped = GetPlayerPed(source)
      if ped == 0 then return { ok = false, error = '現在位置を取得できません。' } end
      local coords = GetEntityCoords(ped)
      local serial = GetResourceKvpInt('supplyMenuSerial') + 1
      SetResourceKvpInt('supplyMenuSerial', serial)
      local id = 'supply_menu_' .. serial
      point = { id = id, coords = coords, deleted = false }
      H.byId[id] = point
    elseif not point then return { ok = false, error = 'この地点は削除されています。' } end
    point.label, point.canSellTools = request.label, request.canSellTools
  else return { ok = false, error = '操作が正しくありません。' } end
  persist()
  return { ok = true }
end)
