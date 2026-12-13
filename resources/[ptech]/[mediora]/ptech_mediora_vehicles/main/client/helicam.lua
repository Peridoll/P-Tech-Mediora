local C, H = Config.Helicam, MedioraHelicam
local prefix = 'ptech_mediora_vehicles:helicam:'
local active, pending, generation = nil, false, 0
local revoked = {}
H.Client = {}

local function notify(message, kind)
  lib.notify({ title = 'ヘリカメラ', description = message, type = kind or 'inform' })
end
local function clamp(value, minimum, maximum) return math.max(minimum, math.min(maximum, value)) end
local function relativeAngle(value) return (value + 180) % 360 - 180 end

function H.Client.inHelicopter()
  local vehicle = GetVehiclePedIsIn(PlayerPedId(), false)
  return vehicle ~= 0 and DoesEntityExist(vehicle) and IsThisModelAHeli(GetEntityModel(vehicle))
end

local function correctSeat(vehicle)
  local ped = PlayerPedId()
  return GetPedInVehicleSeat(vehicle, -1) == ped or GetPedInVehicleSeat(vehicle, 0) == ped
end

local function vision(state, value)
  if value == 3 and not C.Scan.Enabled then value = 0 end
  if H.Scan then
    if value == 3 then H.Scan.activate('helicam', state.token)
    else H.Scan.deactivate('helicam', state.token) end
  end
  state.vision = value
  SetNightvision(value == 1)
  SetSeethrough(value == 2)
end

local function stop(reason)
  generation, pending = generation + 1, false
  local previous = active
  active = nil
  if previous then
    if H.Scan then H.Scan.deactivate('helicam', previous.token) end
    TriggerServerEvent(prefix .. 'stop', previous.token)
    if DoesCamExist(previous.camera) then
      -- 他リソースが視点を取得済みの場合、そのカメラを終了させない。
      if GetRenderingCam() == previous.camera then RenderScriptCams(false, false, 0, true, false) end
      DestroyCam(previous.camera, false)
    end
    SetNightvision(previous.nightvision)
    SetSeethrough(previous.thermal)
    SendNUIMessage({ action = 'helicam:hide' })
    if reason then notify(reason) end
  end
end
H.Client.stop = stop

local function updateConfig(state, config)
  local clean = H.validateCamera(config, C.Defaults)
  if not clean then stop('機体設定が不正なため終了しました'); return false end
  state.config = H.merge(C.Defaults, clean)
  state.pitch = clamp(state.pitch, config.pitchMin, config.pitchMax)
  state.fov = clamp(state.fov, config.fovMin, config.fovMax)
  state.targetFov = clamp(state.targetFov, config.fovMin, config.fovMax)
  return true
end

local function hud(state)
  local zoom = math.tan(math.rad(state.config.fovStart / 2)) / math.tan(math.rad(state.fov / 2))
  SendNUIMessage({ action = 'helicam:show', data = {
    device = 'helicam', vision = state.vision, zoom = zoom,
    heading = (360 - state.yaw) % 360,
    altitude = GetEntityHeightAboveGround(state.vehicle),
    mode = H.keyMode(), keys = H.keyLabels(),
  } })
end

local function start()
  if H.Helmet and H.Helmet.isActive() then H.Helmet.stop(); return end
  if active then stop(); return end
  if pending then stop(); return end
  if not C.Enabled then notify('ヘリカメラは設定で無効になっています', 'error'); return end
  if IsNuiFocused() or IsPauseMenuActive() then
    notify('メニューを閉じてから使用してください', 'error'); return
  end
  if not H.Client.inHelicopter() then
    notify('ヘリの運転席または助手席に乗ってから使用してください（初期対象: polmav）', 'error'); return
  end
  local vehicle = GetVehiclePedIsIn(PlayerPedId(), false)
  if not correctSeat(vehicle) then notify('運転席または助手席から使用してください', 'error'); return end
  local rendering = GetRenderingCam()
  if rendering ~= -1 and rendering ~= 0 then notify('別のカメラを使用中です', 'error'); return end
  if not NetworkGetEntityIsNetworked(vehicle) then notify('機体の同期を確認できません', 'error'); return end
  generation, pending = generation + 1, true
  local attempt = generation
  -- 応答が遅れても、キャンセル後に古いカメラを開かない。
  SetTimeout(C.LeaseMs, function()
    if generation == attempt and pending then
      generation, pending = generation + 1, false
      notify('カメラの利用確認がタイムアウトしました', 'error')
    end
  end)
  CreateThread(function()
    local ok, response = pcall(lib.callback.await, prefix .. 'start', false, NetworkGetNetworkIdFromEntity(vehicle))
    if attempt ~= generation then
      if ok and response and response.token then TriggerServerEvent(prefix .. 'stop', response.token) end
      return
    end
    pending = false
    if not ok or type(response) ~= 'table' or not response.ok then
      notify(type(response) == 'table' and response.error or 'カメラを開始できませんでした', 'error')
      return
    end
    if revoked[response.token] then
      revoked[response.token] = nil
      TriggerServerEvent(prefix .. 'stop', response.token)
      notify('利用許可が取り消されたためカメラを開始できませんでした', 'error')
      return
    end
    if GetVehiclePedIsIn(PlayerPedId(), false) ~= vehicle or not correctSeat(vehicle)
      or IsNuiFocused() or IsPauseMenuActive() or IsEntityDead(PlayerPedId()) then
      TriggerServerEvent(prefix .. 'stop', response.token)
      notify('搭乗状態またはメニューの状態が変わったため開始を中止しました', 'error')
      return
    end
    local camera = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
    if camera == 0 or not DoesCamExist(camera) then
      TriggerServerEvent(prefix .. 'stop', response.token)
      notify('カメラを生成できませんでした', 'error'); return
    end
    local config = response.config
    active = {
      camera = camera, vehicle = vehicle, token = response.token,
      pitch = config.initialPitch, yaw = GetEntityHeading(vehicle) + config.initialYaw,
      fov = config.fovStart, targetFov = config.fovStart,
      nightvision = GetUsingnightvision(), thermal = GetUsingseethrough(),
      leaseAt = GetGameTimer(), heartbeatAt = GetGameTimer(), hudAt = -1000,
    }
    if not updateConfig(active, config) then return end
    local position = GetOffsetFromEntityInWorldCoords(vehicle, config.offset.x, config.offset.y, config.offset.z)
    SetCamCoord(camera, position.x, position.y, position.z)
    SetCamRot(camera, active.pitch, 0.0, active.yaw, 2)
    SetCamFov(camera, active.fov)
    SetCamNearClip(camera, 0.1)
    vision(active, 0)
    RenderScriptCams(true, false, 0, true, false)
    hud(active)
  end)
end

function H.Client.action(name)
  if H.Helmet and H.Helmet.isActive() then
    if name == 'toggle' then H.Helmet.stop()
    end
    return
  end
  if name == 'toggle' then start()
  elseif active and name == 'vision' then vision(active, (active.vision + 1) % 4)
  elseif active and (name == 'zoomIn' or name == 'zoomOut') then
    local direction = name == 'zoomIn' and -1 or 1
    active.targetFov = clamp(active.targetFov + direction * active.config.zoomStep,
      active.config.fovMin, active.config.fovMax)
  end
end

RegisterCommand(C.Commands.Toggle, function()
  print(('[Mediora Vehicles] /%s を受信（リソース: %s）'):format(C.Commands.Toggle, GetCurrentResourceName()))
  notify('ヘリカメラの操作を受け付けました')
  start()
end, false)
print(('[Mediora Vehicles] ヘリカメラコマンド登録: /%s（リソース: %s）'):format(C.Commands.Toggle, GetCurrentResourceName()))
RegisterNetEvent(prefix .. 'revoke', function(token, reason)
  -- 利用確認の応答より先に失効通知が届いた場合も、後から開かない。
  if type(token) ~= 'string' then return end
  local stamp = GetGameTimer()
  for key, time in pairs(revoked) do if stamp - time > C.LeaseMs * 2 then revoked[key] = nil end end
  revoked[token] = stamp
  if active and active.token == token then stop(reason) end
end)
RegisterNetEvent(prefix .. 'lease', function(token, config)
  if active and active.token == token and updateConfig(active, config) then active.leaseAt = GetGameTimer() end
end)
AddEventHandler('QBCore:Client:OnPlayerUnload', function() stop() end)
AddEventHandler('onClientResourceStop', function(resource)
  if resource == GetCurrentResourceName() then stop() end
end)

CreateThread(function()
  while true do
    if not active then Wait(200)
    else
      Wait(0)
      local state = active
      -- Wait中に停止通知やE入力で閉じられることがある。
      if state then
        local vehicle, camera, ped = state.vehicle, state.camera, PlayerPedId()
        if not DoesEntityExist(vehicle) or GetVehiclePedIsIn(ped, false) ~= vehicle
          or not correctSeat(vehicle) or IsEntityDead(ped) or IsNuiFocused() or IsPauseMenuActive()
          or not DoesCamExist(camera) or GetRenderingCam() ~= camera
          or GetGameTimer() - state.leaseAt > C.LeaseMs then
          stop('カメラの利用状態が変わったため終了しました')
        else
          -- 操縦キー・エンジン・機体速度は変更しない。視点とカメラ操作の競合だけを抑止。
          DisableControlAction(0, 1, true)
          DisableControlAction(0, 2, true)
          DisableControlAction(0, 106, true)
          DisableControlAction(0, 25, true)
          DisableControlAction(0, 241, true)
          DisableControlAction(0, 242, true)
          local config = state.config
          local scale = config.panSpeed * (state.fov / config.fovMax)
          state.yaw = state.yaw - GetDisabledControlNormal(0, 1) * scale
          state.pitch = clamp(state.pitch - GetDisabledControlNormal(0, 2) * scale, config.pitchMin, config.pitchMax)
          if config.yawMax - config.yawMin < 360 then
            local heading = GetEntityHeading(vehicle)
            state.yaw = heading + clamp(relativeAngle(state.yaw - heading), config.yawMin, config.yawMax)
          end
          local position = GetOffsetFromEntityInWorldCoords(vehicle, config.offset.x, config.offset.y, config.offset.z)
          state.fov = state.fov + (state.targetFov - state.fov) * math.min(1, GetFrameTime() * 12)
          SetCamCoord(camera, position.x, position.y, position.z)
          SetCamRot(camera, state.pitch, 0.0, state.yaw, 2)
          SetCamFov(camera, state.fov)
          if state.vision == 3 and H.Scan then
            H.Scan.draw(position, { x = state.pitch, y = 0, z = state.yaw }, state.fov)
          end
          if GetGameTimer() - state.heartbeatAt >= C.HeartbeatMs then
            state.heartbeatAt = GetGameTimer()
            TriggerServerEvent(prefix .. 'heartbeat', state.token)
          end
          if GetGameTimer() - state.hudAt >= 150 then state.hudAt = GetGameTimer(); hud(state) end
        end
      end
    end
  end
end)
