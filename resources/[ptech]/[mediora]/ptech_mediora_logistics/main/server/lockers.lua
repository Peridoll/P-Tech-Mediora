LogisticsLockers = {}
local L = LogisticsLockers
local key, stash = 'personalLockerLocation', 'mediora_personal_locker'
local location
local raw = GetResourceKvpString(key)
if raw then
  local ok, value = pcall(json.decode, raw)
  if ok and type(value) == 'table' and type(value.x) == 'number' and type(value.y) == 'number' and type(value.z) == 'number' then
    location = value
  end
end
function L.admin(source)
  return exports.ptech_mediora_core:canManageLogisticsLockers(source) == true
end
local function character(source)
  local player = exports.qbx_core:GetPlayer(source)
  local data = player and player.PlayerData
  local job = data and data.job
  if job and (not next(Config.AllowedJobs) or Config.AllowedJobs[job.name]) then return data end
end
function L.near(source)
  local ped = GetPlayerPed(source)
  if not location or ped == 0 then return false end
  return #(GetEntityCoords(ped) - vector3(location.x, location.y, location.z)) <= Config.PersonalLocker.interactDistance + 0.5
end
function L.coords()
  if location then return vector3(location.x, location.y, location.z) end
end
local prefix = 'ptech_mediora_logistics:lockers:'
lib.callback.register(prefix .. 'state', function(source)
  return { ok = true, location = location or false, admin = L.admin(source), allowed = character(source) ~= nil }
end)
lib.callback.register(prefix .. 'save', function(source, action)
  if not L.admin(source) then return { ok = false, error = '管理者権限とタブレットが必要です。' } end
  if action == 'place' then
    local ped = GetPlayerPed(source)
    if ped == 0 then return { ok = false, error = '現在位置を取得できません。' } end
    local coords = GetEntityCoords(ped)
    location = { x = coords.x, y = coords.y, z = coords.z }
    SetResourceKvp(key, json.encode(location))
  elseif action == 'remove' then
    location = nil
    DeleteResourceKvp(key) -- スタッシュの中身は削除しない。
  else return { ok = false, error = '操作が正しくありません。' } end
  TriggerClientEvent(prefix .. 'changed', -1)
  return { ok = true }
end)
lib.callback.register(prefix .. 'stash', function(source)
  local data = character(source)
  if not data or not L.near(source) then return { ok = false, error = '個人ロッカーの前で操作してください。' } end
  exports.ox_inventory:RegisterStash(stash, 'EMS個人ロッカー', Config.PersonalLocker.slots,
    Config.PersonalLocker.maxWeight, true, nil, L.coords())
  return { ok = true, stash = stash, owner = data.citizenid }
end)
exports.ox_inventory:registerHook('openInventory', function(payload)
  local id = tostring(payload.inventoryId)
  if id:sub(1, #stash) ~= stash then return end
  local data = character(payload.source)
  if not data or not L.near(payload.source) or id ~= stash .. ':' .. data.citizenid then return false end
end)
