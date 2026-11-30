local H, C = MedioraHelicam, Config.Helicam
local prefix = 'ptech_mediora_vehicle_hericam:helicam:'
local active, pending, generation, revoked = nil, false, 0, {}
H.Helmet = {}
local function notify(message)
  lib.notify({ title = '暗視ヘルメット', description = message, type = 'inform' })
end
function H.Helmet.isActive() return active ~= nil or pending end
local function wearing(state)
  return PlayerPedId() == state.ped and GetEntityModel(state.ped) == state.model
    and GetPedPropIndex(state.ped, C.Helmet.PropSlot) == state.prop.drawable
    and GetPedPropTextureIndex(state.ped, C.Helmet.PropSlot) == state.prop.texture
end
function H.Helmet.stop(reason)
  generation, pending = generation + 1, false
  local previous = active
  active = nil
  if not previous then return end
  H.Scan.deactivate('helmet', previous.token)
  TriggerServerEvent(prefix .. 'helmetStop', previous.token)
  -- 着替え等で別の帽子に変わっていた場合は、その変更を上書きしない。
  if wearing(previous) then
    if previous.previousDrawable == -1 then ClearPedProp(previous.ped, C.Helmet.PropSlot)
    else SetPedPropIndex(previous.ped, C.Helmet.PropSlot, previous.previousDrawable, previous.previousTexture, true) end
  end
  SetNightvision(previous.nightvision)
  SetSeethrough(previous.thermal)
  SendNUIMessage({ action = 'helicam:hide' })
  if reason then notify(reason) end
end
local function vision(state, value)
  if value == 3 and not C.Scan.Enabled then value = 0 end
  state.vision = value
  SetNightvision(value == 1)
  SetSeethrough(value == 2)
  if value == 3 then H.Scan.activate('helmet', state.token)
  else H.Scan.deactivate('helmet', state.token) end
end
function H.Helmet.cycle()
  if active then vision(active, (active.vision + 1) % 4) end
end
local function equip(slot)
  if H.Helmet.isActive() then H.Helmet.stop(); return end
  if not C.Helmet.Enabled or IsEntityDead(PlayerPedId()) then return end
  H.Client.stop()
  generation, pending = generation + 1, true
  local attempt = generation
  SetTimeout(C.LeaseMs, function()
    if generation == attempt and pending then H.Helmet.stop(); notify('使用確認がタイムアウトしました') end
  end)
  CreateThread(function()
    local ok, response = pcall(lib.callback.await, prefix .. 'helmetStart', false, slot)
    if generation ~= attempt then
      if ok and type(response) == 'table' and response.token then TriggerServerEvent(prefix .. 'helmetStop', response.token) end
      return
    end
    pending = false
    if not ok or type(response) ~= 'table' or not response.ok then
      notify(type(response) == 'table' and response.error or 'ヘルメットを使用できません'); return
    end
    if revoked[response.token] or IsEntityDead(PlayerPedId()) then
      TriggerServerEvent(prefix .. 'helmetStop', response.token); return
    end
    local ped, prop = PlayerPedId(), nil
    local model = GetEntityModel(ped)
    for name, value in pairs(C.Helmet.Props) do if joaat(name) == model then prop = value; break end end
    if not prop or prop.drawable < 0 or prop.drawable >= GetNumberOfPedPropDrawableVariations(ped, C.Helmet.PropSlot)
      or prop.texture < 0 or prop.texture >= GetNumberOfPedPropTextureVariations(ped, C.Helmet.PropSlot, prop.drawable) then
      TriggerServerEvent(prefix .. 'helmetStop', response.token)
      notify('このPEDのヘルメット設定がありません。configを確認してください'); return
    end
    active = { ped = ped, model = model, prop = prop, token = response.token,
      previousDrawable = GetPedPropIndex(ped, C.Helmet.PropSlot),
      previousTexture = GetPedPropTextureIndex(ped, C.Helmet.PropSlot),
      nightvision = GetUsingnightvision(), thermal = GetUsingseethrough(),
      leaseAt = GetGameTimer(), heartbeatAt = GetGameTimer(), hudAt = -1000 }
    SetPedPropIndex(ped, C.Helmet.PropSlot, prop.drawable, prop.texture, true)
    if not wearing(active) then H.Helmet.stop('ヘルメットを装着できませんでした'); return end
    vision(active, 1)
  end)
end

-- ox_inventoryの使用処理を経由する。サーバーでもスロット・所持を継続確認。
exports('useScanHelmet', function(data, slot)
  if H.Helmet.isActive() then H.Helmet.stop(); return end
  exports.ox_inventory:useItem(data, function(result)
    if not result then return end
    local index = type(result) == 'table' and result.slot or nil
    index = index or (type(data) == 'table' and data.slot)
      or (type(slot) == 'table' and slot.slot) or (type(slot) == 'number' and slot)
    if type(index) == 'number' then equip(index) else notify('アイテムのスロットを確認できません') end
  end)
end)
RegisterNetEvent(prefix .. 'helmetLease', function(token)
  if active and active.token == token then active.leaseAt = GetGameTimer() end
end)
RegisterNetEvent(prefix .. 'helmetEnd', function(token, reason)
  if type(token) ~= 'string' then return end
  local stamp = GetGameTimer()
  for key, time in pairs(revoked) do if stamp - time > C.LeaseMs * 2 then revoked[key] = nil end end
  revoked[token] = stamp
  if active and active.token == token then H.Helmet.stop(reason) end
end)
AddEventHandler('QBCore:Client:OnPlayerUnload', function() H.Helmet.stop() end)
AddEventHandler('onClientResourceStop', function(resource)
  if resource == GetCurrentResourceName() or resource == 'ox_inventory' then H.Helmet.stop() end
end)

CreateThread(function()
  while true do
    if not active then Wait(200)
    else
      Wait(0)
      local state = active
      if state then
        if not wearing(state) or IsEntityDead(state.ped) or GetGameTimer() - state.leaseAt > C.LeaseMs then
          H.Helmet.stop('ヘルメットの使用状態が変わったため終了しました')
        else
          DisableControlAction(0, 25, true)
          local stamp = GetGameTimer()
          if stamp - state.heartbeatAt >= C.HeartbeatMs then
            state.heartbeatAt = stamp
            TriggerServerEvent(prefix .. 'helmetHeartbeat', state.token)
          end
          local hidden = IsNuiFocused() or IsPauseMenuActive()
          if state.vision == 3 then
            H.Scan.draw(GetGameplayCamCoord(), GetGameplayCamRot(2), GetGameplayCamFov(), hidden)
          end
          if stamp - state.hudAt >= 150 then
            state.hudAt = stamp
            if hidden then SendNUIMessage({ action = 'helicam:hide' })
            else
              SendNUIMessage({ action = 'helicam:show', data = { device = 'helmet', vision = state.vision,
                heading = (360 - GetGameplayCamRot(2).z) % 360, altitude = GetEntityHeightAboveGround(state.ped),
                zoom = 1, mode = H.keyMode(), keys = H.keyLabels() } })
            end
          end
        end
      end
    end
  end
end)
