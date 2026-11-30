local C, H = Config.Helicam, MedioraHelicam
local prefix = 'ptech_mediora_vehicle_hericam:helicam:'
local storageKey = 'helicam:aircraft:v1'
local sessions, throttles, identityCache = {}, {}, {}
local sequence, run = 0, tostring(os.time()) .. ':' .. tostring(math.random(1, 2147483647))
local saved = { revision = 0, aircraft = {} }
local modelSettings = {}
local ready = false

local function log(message) print(('[Mediora HeriCam] %s'):format(message)) end
local function errorResult(message) return { error = message } end
local function settingsJobs() return saved.jobs or C.Jobs end
local function admin(src)
  for _, ace in ipairs(C.AdminAces) do if IsPlayerAceAllowed(src, ace) then return true end end
  return false
end

local function validRecord(record)
  return type(record) == 'table' and H.number(record.model, -4294967296, 4294967295)
    and record.model % 1 == 0
    and H.validateCamera(record.patch, H.merge(C.Defaults, modelSettings[record.model])) ~= nil
end

do
  local defaults, why = H.validateCamera(C.Defaults, C.Defaults)
  if not defaults or not H.validateJobs(C.Jobs) then
    log('初期設定が不正なためカメラを無効化: ' .. tostring(why or 'Jobs'))
  else
    ready = true
    for model, patch in pairs(C.Models) do
      local clean, problem = H.validateCamera(patch, C.Defaults)
      if type(model) ~= 'string' or not clean then
        ready = false
        log('モデル設定が不正: ' .. tostring(model) .. ' / ' .. tostring(problem))
      else modelSettings[joaat(model)] = clean end
    end
    local raw = GetResourceKvpString(storageKey)
    if raw then
      local ok, data = pcall(json.decode, raw)
      if not ok or type(data) ~= 'table' or type(data.aircraft) ~= 'table'
        or not H.number(data.revision, 0, 2147483647) or data.revision % 1 ~= 0
        or (data.jobs ~= nil and not H.validateJobs(data.jobs)) then
        ready = false
        log('保存データが破損しています。上書きせず無効化します。')
      else
        for id, record in pairs(data.aircraft) do
          if type(id) ~= 'string' or not id:match('^%d+$') or not validRecord(record) then
            ready = false
            log('保存された機体設定が不正です: ' .. tostring(id))
          end
        end
        if ready then saved = data end
      end
    end
  end
end

local function throttle(src, key, duration)
  local stamp = GetGameTimer()
  throttles[src] = throttles[src] or {}
  if throttles[src][key] and stamp - throttles[src][key] < duration then return false end
  throttles[src][key] = stamp
  return true
end

-- 個別設定はプレートそのものへ保存せず、qbx_vehiclesが返す永続IDへ保存する。
-- クライアントからvehicleid/モデル/所有者を受け取らない。
local function vehicleIdentity(vehicle)
  local model, plate = GetEntityModel(vehicle), GetVehicleNumberPlateText(vehicle)
  local previous = identityCache[vehicle]
  if previous and previous.model == model and previous.plate == plate
    and GetGameTimer() - previous.at < 5000 then return previous.id, true end
  if GetResourceState(C.VehicleIdentityResource) ~= 'started' then return nil, false end
  local ok, id, record = pcall(function()
    local value = exports[C.VehicleIdentityResource]:GetVehicleIdByPlate(plate:match('^%s*(.-)%s*$'))
    return value, value and exports[C.VehicleIdentityResource]:GetPlayerVehicle(value)
  end)
  if ok and id == nil then return nil, true end -- 非購入機体も汎用設定で使用可能。
  if not ok or not H.number(id, 1, 2147483647) or id % 1 ~= 0 or type(record) ~= 'table'
    or record.id ~= id or type(record.modelName) ~= 'string' or joaat(record.modelName) ~= model then return nil, false end
  if not DoesEntityExist(vehicle) or GetEntityModel(vehicle) ~= model
    or GetVehicleNumberPlateText(vehicle) ~= plate then return nil, false end
  identityCache[vehicle] = { id = tostring(id), model = model, plate = plate, at = GetGameTimer() }
  return tostring(id), true
end

local function aircraftSettings(vehicle)
  local model = GetEntityModel(vehicle)
  local base = H.merge(C.Defaults, modelSettings[model])
  local id, known = vehicleIdentity(vehicle)
  -- 個別の搭載OFF等を、ID照合不能時に汎用ONで迂回させない。
  if not known and next(saved.aircraft) then return nil, id end
  local record = id and saved.aircraft[id]
  if record and record.model == model then
    local patch = H.validateCamera(record.patch, base)
    if not patch then return nil, id end
    return H.merge(base, patch), id
  end
  return base, id
end

local function isHeli(vehicle)
  return vehicle ~= 0 and DoesEntityExist(vehicle) and GetEntityType(vehicle) == 2
    and GetVehicleType(vehicle) == 'heli'
end

local function playerInAircraft(src, vehicle)
  local ped = GetPlayerPed(src)
  return ped ~= 0 and GetVehiclePedIsIn(ped, false) == vehicle
    and GetEntityRoutingBucket(vehicle) == GetPlayerRoutingBucket(src)
    and (GetPedInVehicleSeat(vehicle, -1) == ped or GetPedInVehicleSeat(vehicle, 0) == ped)
end

local function dutyAircraft(wanted)
  local found, jobs = {}, {}
  for _, job in ipairs(settingsJobs()) do jobs[job] = true end
  for _, value in ipairs(GetPlayers()) do
    local src, ped = tonumber(value), GetPlayerPed(tonumber(value))
    if ped ~= 0 then
      local vehicle = GetVehiclePedIsIn(ped, false)
      if wanted[vehicle] and GetEntityRoutingBucket(vehicle) == GetPlayerRoutingBucket(src) then
        local player = exports.qbx_core:GetPlayer(src)
        local job = player and player.PlayerData.job
        if job and jobs[job.name] and job.onduty == true then found[vehicle] = true end
      end
    end
  end
  return found
end

local function resolveVehicle(netId)
  if not H.number(netId, 1, 2147483647) or netId % 1 ~= 0 then return 0 end
  return NetworkGetEntityFromNetworkId(netId)
end

lib.callback.register(prefix .. 'start', function(src, netId)
  if not ready or not C.Enabled then return errorResult('ヘリカメラは現在利用できません') end
  if not throttle(src, 'start', 500) then return errorResult('少し待ってから操作してください') end
  local vehicle = resolveVehicle(netId)
  if not isHeli(vehicle) or not playerInAircraft(src, vehicle) then
    return errorResult('ヘリの運転席または助手席から使用してください')
  end
  local actor = exports.qbx_core:GetPlayer(src)
  local citizenid, model = actor and actor.PlayerData.citizenid, GetEntityModel(vehicle)
  local config = aircraftSettings(vehicle)
  -- 車両IDの照合がyieldした間の降車・入替も再確認する。
  if not config or not config.enabled or not isHeli(vehicle) or GetEntityModel(vehicle) ~= model
    or not playerInAircraft(src, vehicle) then
    return errorResult('この機体ではカメラを使用できません')
  end
  if not dutyAircraft({ [vehicle] = true })[vehicle] then
    return errorResult('勤務中のEMSが搭乗している必要があります')
  end
  local player = exports.qbx_core:GetPlayer(src)
  if not player or not citizenid or player.PlayerData.citizenid ~= citizenid then
    return errorResult('プレイヤー情報が変更されました')
  end
  sequence = sequence + 1
  local token = run .. ':' .. sequence
  sessions[src] = {
    vehicle = vehicle, netId = netId, token = token, citizenid = player.PlayerData.citizenid,
    lastClient = GetGameTimer(), lastServer = GetGameTimer(), revision = saved.revision,
  }
  return { ok = true, token = token, config = config, revision = saved.revision }
end)

RegisterNetEvent(prefix .. 'stop', function(token)
  local session = sessions[source]
  if session and session.token == token then sessions[source] = nil end
end)

RegisterNetEvent(prefix .. 'heartbeat', function(token)
  local session = sessions[source]
  if session and session.token == token then session.lastClient = GetGameTimer() end
end)

local function revoke(src, reason)
  local session = sessions[src]
  if session then
    sessions[src] = nil
    TriggerClientEvent(prefix .. 'revoke', src, session.token, reason)
  end
end

local function checkSessions()
  if not next(sessions) then return end
  local wanted = {}
  for _, session in pairs(sessions) do if isHeli(session.vehicle) then wanted[session.vehicle] = true end end
  local duty = dutyAircraft(wanted)
  for src, session in pairs(sessions) do
    local player = exports.qbx_core:GetPlayer(src)
    local valid = ready and C.Enabled and player and player.PlayerData.citizenid == session.citizenid
      and isHeli(session.vehicle) and NetworkGetNetworkIdFromEntity(session.vehicle) == session.netId
      and playerInAircraft(src, session.vehicle) and duty[session.vehicle]
      and GetGameTimer() - session.lastClient <= C.LeaseMs
    if not valid then revoke(src, '搭乗者・勤務状態が変わったためカメラを終了しました')
    elseif GetGameTimer() - session.lastServer >= C.HeartbeatMs or session.revision ~= saved.revision then
      local config = aircraftSettings(session.vehicle)
      if sessions[src] == session then
        if not config or not config.enabled then revoke(src, 'この機体のカメラ設定が無効になりました')
        else
          session.lastServer, session.revision = GetGameTimer(), saved.revision
          TriggerClientEvent(prefix .. 'lease', src, session.token, config, saved.revision)
        end
      end
    end
  end
end

CreateThread(function()
  while true do
    Wait(C.CheckIntervalMs)
    local ok, why = pcall(checkSessions)
    if not ok then
      log('利用条件の確認に失敗: ' .. tostring(why))
      for src in pairs(sessions) do revoke(src, '利用条件を確認できないため終了しました') end
    end
  end
end)

local function adminVehicle(src, netId)
  local vehicle, ped = resolveVehicle(netId), GetPlayerPed(src)
  if not isHeli(vehicle) or ped == 0 or GetEntityRoutingBucket(vehicle) ~= GetPlayerRoutingBucket(src)
    or #(GetEntityCoords(ped) - GetEntityCoords(vehicle)) > C.AdminDistance then return nil end
  return vehicle
end

lib.callback.register(prefix .. 'adminRead', function(src, netId)
  if not admin(src) then return errorResult('管理者のみ変更できます') end
  if not ready then return errorResult('設定データを確認してください。現在は変更できません') end
  if not throttle(src, 'read', 250) then return errorResult('少し待ってから操作してください') end
  local result = { revision = saved.revision, jobs = H.copy(settingsJobs()) }
  local vehicle = adminVehicle(src, netId)
  if vehicle then
    local config, id = aircraftSettings(vehicle)
    if not admin(src) or not adminVehicle(src, netId) then return errorResult('機体か権限が変わりました') end
    result.aircraft = {
      netId = netId, id = id, model = GetEntityModel(vehicle), plate = GetVehicleNumberPlateText(vehicle),
      config = config, override = id and H.copy(saved.aircraft[id]),
      inherited = H.merge(C.Defaults, modelSettings[GetEntityModel(vehicle)]),
    }
  end
  return result
end)

local function persist(candidate)
  local encoded = json.encode(candidate)
  local ok, why = pcall(function()
    SetResourceKvp(storageKey, encoded)
    if GetResourceKvpString(storageKey) ~= encoded then error('保存内容を確認できません') end
  end)
  if not ok then log('設定保存失敗: ' .. tostring(why)); return false end
  saved = candidate
  return true
end

lib.callback.register(prefix .. 'adminSave', function(src, request)
  if not ready or not admin(src) then return errorResult('管理者のみ変更できます') end
  if not throttle(src, 'save', 500) then return errorResult('少し待ってから操作してください') end
  if type(request) ~= 'table' or request.revision ~= saved.revision then
    return errorResult('設定が更新されています。画面を開き直してください')
  end
  if request.reset ~= nil and type(request.reset) ~= 'boolean' then return errorResult('解除指定が不正です') end
  local patch, id, model
  if request.scope == 'jobs' then
    if not request.reset then patch = H.validateJobs(request.jobs) end
    if not request.reset and not patch then return errorResult('JOB名の指定が不正です') end
  elseif request.scope == 'aircraft' then
    local vehicle = adminVehicle(src, request.netId)
    if not vehicle then return errorResult('設定対象のヘリに近づいてください') end
    id, model = vehicleIdentity(vehicle), GetEntityModel(vehicle)
    if not id then return errorResult('購入機体の永続IDを取得できません。qbx_vehiclesを確認してください') end
    if not request.reset then
      local why
      patch, why = H.validateCamera(request.patch, H.merge(C.Defaults, modelSettings[model]))
      if not patch then return errorResult(why) end
    end
    if not adminVehicle(src, request.netId) or resolveVehicle(request.netId) ~= vehicle then
      return errorResult('機体が変更されたため保存を中止しました')
    end
  else return errorResult('変更対象が不正です') end
  -- exportでのID照合後にrevision・権限を再検証する。
  if not admin(src) or request.revision ~= saved.revision then return errorResult('権限か設定が変更されました') end
  local candidate = H.copy(saved)
  if request.scope == 'jobs' then candidate.jobs = patch
  else candidate.aircraft[id] = not request.reset and { model = model, patch = patch } or nil end
  candidate.revision = candidate.revision + 1
  if not persist(candidate) then return errorResult('保存できませんでした。変更は反映していません') end
  -- 次の定期検証を待たず、使用者へ変更を反映する。
  checkSessions()
  return { ok = true, revision = saved.revision }
end)

AddEventHandler('playerDropped', function()
  sessions[source], throttles[source] = nil, nil
end)
AddEventHandler('entityRemoved', function(entity) identityCache[entity] = nil end)
AddEventHandler('onResourceStop', function(resource)
  if resource == GetCurrentResourceName() then
    for src in pairs(sessions) do revoke(src, 'Medicalを停止したためカメラを終了しました') end
  elseif resource == C.VehicleIdentityResource then identityCache = {} end
end)

-- 同じMedical内のスキャン処理にだけ使う内部API。外部exportにはしない。
H.Server = {
  jobs = settingsJobs,
  authorizeScan = function(src, token, dutyVehicles)
    local session = sessions[src]
    local player = exports.qbx_core:GetPlayer(src)
    if not ready or not C.Enabled or not session or session.token ~= token or not player
      or player.PlayerData.citizenid ~= session.citizenid or not isHeli(session.vehicle)
      or not playerInAircraft(src, session.vehicle)
      or NetworkGetNetworkIdFromEntity(session.vehicle) ~= session.netId
      or GetGameTimer() - session.lastClient > C.LeaseMs or not dutyVehicles[session.vehicle] then return nil end
    return session.vehicle
  end,
}
