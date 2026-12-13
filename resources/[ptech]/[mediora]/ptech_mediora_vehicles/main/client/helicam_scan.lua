local H, C = MedioraHelicam, Config.Helicam
local prefix = 'ptech_mediora_vehicles:helicam:'
local current, generation = nil, 0
H.Scan = {}

local function clearBlips(state)
  for _, blip in pairs(state and state.blips or {}) do RemoveBlip(blip) end
  if state then state.blips = {} end
end

local function updateBlips(state, targets)
  local seen, style = {}, C.Helmet.Blip
  for _, target in ipairs(targets) do
    local id = target.id
    if H.number(id, 1, 2147483647) and id % 1 == 0 then
      seen[id] = true
      local blip = state.blips[id]
      if not blip then
        blip = AddBlipForCoord(target.x, target.y, target.z)
        state.blips[id] = blip
        SetBlipSprite(blip, style.Sprite)
        SetBlipColour(blip, style.Color)
        SetBlipScale(blip, style.Scale)
        SetBlipDisplay(blip, 4) -- マップ・ミニマップの両方へ表示。
        SetBlipAsShortRange(blip, false)
        BeginTextCommandSetBlipName('STRING')
        AddTextComponentString(style.Label)
        EndTextCommandSetBlipName(blip)
      end
      SetBlipCoords(blip, target.x, target.y, target.z)
    end
  end
  for id, blip in pairs(state.blips) do
    if not seen[id] then RemoveBlip(blip); state.blips[id] = nil end
  end
end

function H.Scan.deactivate(kind, token)
  if current and kind and (current.kind ~= kind or current.token ~= token) then return end
  generation = generation + 1
  if current and current.id then TriggerServerEvent(prefix .. 'scanStop', current.id) end
  clearBlips(current)
  current = nil
  SendNUIMessage({ action = 'helicam:scan', active = false })
end

function H.Scan.activate(kind, token)
  H.Scan.deactivate()
  if not C.Scan.Enabled then return end
  local attempt = generation
  local state = { kind = kind, token = token, targets = {}, blips = {}, sequence = -1,
    heartbeatAt = GetGameTimer(), drawAt = -1000 }
  current = state
  SetTimeout(C.LeaseMs, function()
    if current == state and not state.id then
      state.expired, state.error = true, '位置情報の利用確認がタイムアウトしました'
    end
  end)
  CreateThread(function()
    local before = GetGameTimer()
    local ok, response = pcall(lib.callback.await, prefix .. 'scanSubscribe', false, kind, token)
    if attempt ~= generation or current ~= state or state.expired then
      if ok and type(response) == 'table' and response.id then TriggerServerEvent(prefix .. 'scanStop', response.id) end
      return
    end
    if not ok or type(response) ~= 'table' or not response.ok then
      state.error = type(response) == 'table' and response.error or '位置情報を取得できません'
      return
    end
    state.id = response.id
    -- 往復時間の中点から時刻差を推定。遅延を完全に除去する補正ではない。
    state.offset = response.serverTime - (before + GetGameTimer()) / 2
  end)
end

RegisterNetEvent(prefix .. 'scanFrame', function(frame)
  local state = current
  if not state or type(frame) ~= 'table' or frame.id ~= state.id
    or type(frame.sequence) ~= 'number' or frame.sequence <= state.sequence
    or type(frame.sampledAt) ~= 'number' or type(frame.targets) ~= 'table' then return end
  state.sequence, state.sampledAt, state.receivedAt = frame.sequence, frame.sampledAt, GetGameTimer()
  state.targets = frame.targets
end)
RegisterNetEvent(prefix .. 'scanEnd', function(id, reason)
  if current and current.id == id then
    clearBlips(current)
    current.targets, current.error, current.id = {}, reason or '位置情報を確認できません', nil
    SendNUIMessage({ action = 'helicam:scan', active = false })
  end
end)

function H.Scan.draw(position, rotation, fov, hidden)
  local state = current
  if not state then return end
  -- 利用拒否・終了・確認タイムアウト時は、黒背景を再表示しない。
  if state.error then
    clearBlips(state)
    SendNUIMessage({ action = 'helicam:scan', active = false })
    if state.kind == 'helmet' and H.Helmet then H.Helmet.stop(state.error) end
    return
  end
  local stamp = GetGameTimer()
  if state.id and stamp - state.heartbeatAt >= C.HeartbeatMs then
    state.heartbeatAt = stamp
    TriggerServerEvent(prefix .. 'scanHeartbeat', state.id)
  end
  if stamp - state.drawAt < 33 then return end
  state.drawAt = stamp
  local width, height = GetActiveScreenResolution()
  local points, validTargets = {}, {}
  local fresh = state.receivedAt and state.offset and state.sampledAt
    and stamp - state.receivedAt <= C.Scan.StaleMs
    and stamp + state.offset - state.sampledAt <= C.Scan.StaleMs
    and stamp + state.offset - state.sampledAt >= -C.Scan.StaleMs
  if fresh then
    for _, target in ipairs(state.targets) do
      if type(target) == 'table' and H.number(target.x, -100000, 100000) and H.number(target.y, -100000, 100000)
        and H.number(target.z, -100000, 100000) then
        validTargets[#validTargets + 1] = target
        local point = H.projectPoint(target, position, rotation, fov, width / math.max(1, height))
        if point then points[#points + 1] = point end
      end
    end
  end
  -- 地図を開いている間もブリップは更新し、視点上のマーカーだけを隠す。
  if state.kind == 'helmet' then updateBlips(state, validTargets) end
  if hidden then SendNUIMessage({ action = 'helicam:scan', active = false }); return end
  SendNUIMessage({ action = 'helicam:scan', active = true, points = points,
    overlay = state.kind == 'helmet',
    status = state.error or (fresh and ('検出 ' .. #points .. ' 人') or '位置情報を受信中') })
end

AddEventHandler('onClientResourceStop', function(resource)
  if resource == GetCurrentResourceName() then H.Scan.deactivate() end
end)
