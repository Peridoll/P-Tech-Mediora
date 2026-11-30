local H, C = MedioraHelicam, Config.Helicam
local prefix = 'ptech_mediora_vehicle_hericam:helicam:'
local helmets, scanners, throttles = {}, {}, {}
local sequence, sample = 0, 0
local run = tostring(os.time()) .. ':' .. tostring(math.random(1, 2147483647))

local function token()
  sequence = sequence + 1
  return 'scan:' .. run .. ':' .. sequence
end
local function throttle(src, action, ms)
  throttles[src] = throttles[src] or {}
  local stamp = GetGameTimer()
  if throttles[src][action] and stamp - throttles[src][action] < ms then return false end
  throttles[src][action] = stamp
  return true
end
local function hasHelmet(src, slot)
  if not H.number(slot, 1, 10000) or slot % 1 ~= 0 then return false end
  local ok, item = pcall(function() return exports.ox_inventory:GetSlot(src, slot) end)
  return ok and type(item) == 'table' and item.name == C.Helmet.Item and (item.count or 0) > 0
end
local function validHelmet(src, state)
  local player = exports.qbx_core:GetPlayer(src)
  local metadata = player and player.PlayerData.metadata or {}
  return C.Helmet.Enabled and player and state and player.PlayerData.citizenid == state.citizenid
    and GetPlayerPed(src) ~= 0 and not metadata.isdead
    and GetGameTimer() - state.lastClient <= C.LeaseMs and hasHelmet(src, state.slot)
end
local function endScan(src, reason)
  local state = scanners[src]
  if state then
    scanners[src] = nil
    TriggerClientEvent(prefix .. 'scanEnd', src, state.id, reason)
  end
end
local function endHelmet(src, reason)
  local state = helmets[src]
  if state then
    helmets[src] = nil
    if scanners[src] and scanners[src].kind == 'helmet' then endScan(src, reason) end
    TriggerClientEvent(prefix .. 'helmetEnd', src, state.token, reason)
  end
end

lib.callback.register(prefix .. 'helmetStart', function(src, slot)
  if not throttle(src, 'helmetStart', 500) then return { error = '少し待ってから使用してください' } end
  local player = exports.qbx_core:GetPlayer(src)
  if not C.Helmet.Enabled or not player or not hasHelmet(src, slot) then
    return { error = '暗視ヘルメットを所持している必要があります' }
  end
  local state = { token = token(), slot = slot, citizenid = player.PlayerData.citizenid,
    lastClient = GetGameTimer(), lastServer = GetGameTimer() }
  if not validHelmet(src, state) then return { error = 'ヘルメットを使用できません' } end
  endHelmet(src, 'ヘルメットの使用状態を更新しました')
  helmets[src] = state
  return { ok = true, token = state.token }
end)
RegisterNetEvent(prefix .. 'helmetStop', function(value)
  if helmets[source] and helmets[source].token == value then endHelmet(source) end
end)
RegisterNetEvent(prefix .. 'helmetHeartbeat', function(value)
  local state = helmets[source]
  if state and state.token == value then state.lastClient = GetGameTimer() end
end)

-- 位置はサーバーで一度だけ収集し、利用者ごとに距離・バケットを絞る。
local function world()
  local rows, duty, jobs = {}, {}, {}
  for _, job in ipairs(H.Server.jobs()) do jobs[job] = true end
  for _, value in ipairs(GetPlayers()) do
    local src = tonumber(value)
    local ped = GetPlayerPed(src)
    if ped ~= 0 and DoesEntityExist(ped) then
      local player = exports.qbx_core:GetPlayer(src)
      if player then
        local position = GetEntityCoords(ped)
        local vehicle = GetVehiclePedIsIn(ped, false)
        local bucket = GetPlayerRoutingBucket(src)
        rows[#rows + 1] = { id = src, position = { x = position.x, y = position.y, z = position.z + 0.9 },
          bucket = bucket, vehicle = vehicle }
        local job = player.PlayerData.job
        if vehicle ~= 0 and job and jobs[job.name] and job.onduty == true
          and GetEntityRoutingBucket(vehicle) == bucket then duty[vehicle] = true end
      end
    end
  end
  return rows, duty
end

local function authorize(src, state, duty)
  if not C.Scan.Enabled then return nil end
  local player = exports.qbx_core:GetPlayer(src)
  local ped = GetPlayerPed(src)
  if not player or ped == 0 or not DoesEntityExist(ped)
    or player.PlayerData.citizenid ~= state.citizenid then return nil end
  if state.kind == 'helicam' then
    local vehicle = H.Server.authorizeScan(src, state.token, duty)
    if not vehicle then return nil end
    return GetEntityCoords(vehicle), C.Scan.HelicamRange, vehicle
  end
  if state.kind == 'helmet' and helmets[src] and helmets[src].token == state.token
    and validHelmet(src, helmets[src]) then return GetEntityCoords(ped), C.Scan.HelmetRange, 0 end
end

lib.callback.register(prefix .. 'scanSubscribe', function(src, kind, value)
  if not throttle(src, 'scanSubscribe', C.Scan.UpdateMs) then return { error = '少し待ってから切り替えてください' } end
  if (kind ~= 'helicam' and kind ~= 'helmet') or type(value) ~= 'string' then return { error = 'スキャンの指定が不正です' } end
  local player = exports.qbx_core:GetPlayer(src)
  local state = { id = token(), kind = kind, token = value, lastClient = GetGameTimer(),
    citizenid = player and player.PlayerData.citizenid }
  local _, duty = world()
  if not authorize(src, state, duty) then return { error = 'スキャンの利用条件を満たしていません' } end
  scanners[src] = state
  return { ok = true, id = state.id, serverTime = GetGameTimer() }
end)
RegisterNetEvent(prefix .. 'scanStop', function(id)
  if scanners[source] and scanners[source].id == id then scanners[source] = nil end
end)
RegisterNetEvent(prefix .. 'scanHeartbeat', function(id)
  local state = scanners[source]
  if state and state.id == id then state.lastClient = GetGameTimer() end
end)

local function publish()
  local stamp = GetGameTimer()
  for src, state in pairs(helmets) do
    if not validHelmet(src, state) then endHelmet(src, 'ヘルメットの所持・使用状態が変わりました')
    elseif stamp - state.lastServer >= C.HeartbeatMs then
      state.lastServer = stamp
      TriggerClientEvent(prefix .. 'helmetLease', src, state.token)
    end
  end
  if not next(scanners) then return end
  local rows, duty = world()
  sample = sample + 1
  for src, state in pairs(scanners) do
    local origin, range, aircraft = authorize(src, state, duty)
    if not origin or stamp - state.lastClient > C.LeaseMs then endScan(src, 'スキャンの利用条件を確認できません')
    else
      local targets, bucket = {}, GetPlayerRoutingBucket(src)
      for _, row in ipairs(rows) do
        if row.id ~= src and row.bucket == bucket
          and not (aircraft ~= 0 and C.Scan.HideSameAircraft and row.vehicle == aircraft) then
          local dx, dy, dz = row.position.x - origin.x, row.position.y - origin.y, row.position.z - origin.z
          local distance = dx * dx + dy * dy + dz * dz
          if distance <= range * range then
            targets[#targets + 1] = { id = row.id, x = row.position.x, y = row.position.y, z = row.position.z, distance = distance }
          end
        end
      end
      table.sort(targets, function(a, b) return a.distance < b.distance end)
      while #targets > C.Scan.MaxTargets do table.remove(targets) end
      for _, target in ipairs(targets) do target.distance = nil end
      TriggerClientEvent(prefix .. 'scanFrame', src, { id = state.id, sequence = sample, sampledAt = stamp, targets = targets })
    end
  end
end

CreateThread(function()
  while true do
    Wait(C.Scan.UpdateMs)
    local ok, why = pcall(publish)
    if not ok then
      print('[Mediora HeriCam] スキャンを中断: ' .. tostring(why))
      for src in pairs(scanners) do endScan(src, '位置情報を確認できません') end
      for src in pairs(helmets) do endHelmet(src, 'ヘルメットの使用状態を確認できません') end
    end
  end
end)
AddEventHandler('playerDropped', function()
  helmets[source], scanners[source], throttles[source] = nil, nil, nil
end)
AddEventHandler('onResourceStop', function(resource)
  if resource == GetCurrentResourceName() or resource == 'ox_inventory' then
    for src in pairs(scanners) do endScan(src, '位置スキャンを終了しました') end
    for src in pairs(helmets) do endHelmet(src, 'ヘルメットを終了しました') end
  end
end)
