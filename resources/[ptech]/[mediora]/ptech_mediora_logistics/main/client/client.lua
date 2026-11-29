local function isAllowed()
  local player = exports.qbx_core:GetPlayerData()
  local job = player and player.job
  if not job then return false end
  if Config.AllowedJobs and next(Config.AllowedJobs) ~= nil and Config.AllowedJobs[job.name] ~= true then
    return false
  end
  return not Config.RequireOnDuty or job.onduty == true
end

--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【 ヘルプ表示関数 】
  引数 >> (text)
    text：表示するヘルプメッセージ

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local logisticsProgress
local collectionProps = {}
local propDisplayDistance = Config.Procurement.propDisplayDistance or 10.0

local function removeCollectionProp(entry)
  if entry.entity then
    DeleteEntity(entry.entity)
    entry.entity = nil
  end
  if entry.requested then
    SetModelAsNoLongerNeeded(entry.model)
    entry.requested = nil
  end
end

local function hideLogisticsProgress(operation)
  pcall(function() exports.ptech_mediora_core:hideProgress(operation.progressId) end)
end

local function runLogisticsProgress(options)
  if logisticsProgress then return false end
  local ped = PlayerPedId()
  if IsEntityDead(ped) or IsPedInAnyVehicle(ped, false) then return false end
  local templates = Config.ProgressAnimations or {}
  local ok, shown, progressId = pcall(function()
    return exports.ptech_mediora_core:showProgress({
      duration = options.duration,
      style = Config.ProgressBarStyle,
      template = templates[options.progressAnimation or 'logistics'],
      label = options.label or '物資を回収中',
    })
  end)
  if not ok or not shown or not progressId then
    lib.notify({ description = 'Coreのプログレスバーを表示できません。少し待ってから再試行してください。', type = 'error' })
    return false
  end

  local animation = options.anim
  local operation = { ped = ped, animation = animation, progressId = progressId }
  logisticsProgress = operation
  RequestAnimDict(animation.dict)
  local deadline = GetGameTimer() + options.duration
  local finished = false
  while logisticsProgress == operation and PlayerPedId() == ped and not IsEntityDead(ped) and isAllowed() do
    DisableAllControlActions(0)
    EnableControlAction(0, 1, true)
    EnableControlAction(0, 2, true)
    if IsDisabledControlJustPressed(0, 73) or IsDisabledControlJustPressed(0, 177) then break end
    if GetGameTimer() >= deadline then
      finished = true
      break
    end
    if HasAnimDictLoaded(animation.dict) and not operation.playing then
      TaskPlayAnim(ped, animation.dict, animation.clip, 3.0, -3.0, -1, animation.flag or 1, 0.0, false, false, false)
      operation.playing = true
    end
    Wait(0)
  end
  StopAnimTask(ped, animation.dict, animation.clip, 1.0)
  RemoveAnimDict(animation.dict)
  hideLogisticsProgress(operation)
  logisticsProgress = nil
  return finished
end

AddEventHandler('onResourceStop', function(resource)
  if resource ~= GetCurrentResourceName() then return end
  for _, entry in pairs(collectionProps) do removeCollectionProp(entry) end
  if not logisticsProgress then return end
  local operation = logisticsProgress
  logisticsProgress = nil
  StopAnimTask(operation.ped, operation.animation.dict, operation.animation.clip, 1.0)
  RemoveAnimDict(operation.animation.dict)
  hideLogisticsProgress(operation)
end)

local function showHelp(text)
  BeginTextCommandDisplayHelp('STRING')
  AddTextComponentSubstringPlayerName(text)
  EndTextCommandDisplayHelp(0, false, true, -1)
end -- showHelp



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【 通知を表示する関数 】

  引数 >> (message, kind)
    message：表示するメッセージ
    kind   ：通知の種類 ( 指定がない場合は、"inform" を設定 )

  _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function notify(message, kind)
  lib.notify(
    {
      description = message,
      type        = kind or 'inform'
    }
  )
end -- notify



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【 最も近いポイントを探す関数 】

  引数 >> (points, coords, maxDistance)
    points         ：ポイントのリスト
    coords         ：現在の座標
    maxDistance    ：最大距離

  戻り値 >> (nearest, nearestDistance)
    nearest        ：最も近いポイント
    nearestDistance：最も近いポイントまでの距離

    _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function findNearest(points, coords, maxDistance)

  local nearest;         -- 最も近いポイント
  local nearestDistance; -- 最も近いポイントまでの距離

  for _, point in ipairs(points) do
    local distance = #(coords - point.coords)
    if distance <= maxDistance and (not nearestDistance or distance < nearestDistance) then
      nearest = point
      nearestDistance = distance
    end
  end
  return nearest, nearestDistance
end -- findNearest



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【 物資を納品する 】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function requestDelivery(hospital)

  -- 最大納品可能数を取得
  local maximum = lib.callback.await('ptech_mediora_logistics:server:getDeliverableCount', false, hospital.id) or 0

  -- 最大納品可能数が1未満の場合は処理を中断
  if maximum < 1 then
    notify(Config.Text.noDestinationBoxes, 'error')
    return
  end

  -- 納品数を入力
  local input = lib.inputDialog(
    hospital.label,
    {
      {
        type        = 'number',
        label       = Config.Text.deliveryCountLabel,
        description = Config.Text.deliveryCountDescription,
        default     = maximum,
        min         = 1,
        max         = maximum,
        step        = 1,
        required    = true,
      },
    }
  )

  -- 入力がある場合はサーバーに納品リクエストを送信
  if input and input[1] then
    TriggerServerEvent('ptech_mediora_logistics:server:deliver', hospital.id, input[1])
  end

end -- requestDelivery



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【 医療道具を売買する 】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function requestTrade(hospital, mode)

  -- トレードカタログを取得
  local catalog = lib.callback.await('ptech_mediora_logistics:server:getTradeCatalog', false, hospital.id, mode) or {}

  -- カタログが空の場合はエラー通知して終了
  if (#catalog == 0) then
    notify(mode == 'buy' and Config.Text.noItemsForSale or Config.Text.noItemsToSell, 'error')
    return
  end

  -- トレードオプションを作成
  local options = {}

  -- カタログからトレードオプションを作成
  for _, item in ipairs(catalog) do

    -- トレードオプションのサフィックスを作成（購入時は価格、販売時は価格と所持数）
    local suffix = mode == 'buy' and ('$%s'):format(item.price) or ('$%s / 所持 %s'):format(item.price, item.count)

    -- トレードオプションを追加
    options[#options + 1] = {
      label = ('%s (%s)'):format(item.label, suffix),
      value = item.key or item.id,
    }

  end -- for catalog

  -- トレードオプションを選択
  local selection = lib.inputDialog(
    mode == 'buy' and Config.Text.menuBuy or Config.Text.menuSell,
    {
      {
          type = 'select',
          label = '医療道具',
          options = options,
          required = true,
      },
    }
  )

  -- 選択がない場合は処理を終了
  if not selection or not selection[1] then return end

  -- 選択されたアイテムを取得
  local selected

  -- 選択されたアイテムがカタログに存在しない場合は処理を終了
  for _, item in ipairs(catalog) do
    if (item.key or item.id) == selection[1] then
      selected = item
      break
    end
  end

  -- 選択されたアイテムが存在しない場合は処理を終了
  if not selected then return end

  -- 購入可能な最大数を計算
  local maximum
  if mode == 'sell' then maximum = math.min(selected.count, Config.Economy.maxTransactionItems) end

  -- 個数入力ダイアログを表示
  local amountInput = lib.inputDialog(
    selected.label,
    {
      {
        type = 'number',
        label = '個数',
        description = ('$%s / 個'):format(selected.price),
        default = 1,
        min = 1,
        max = maximum,
        step = 1,
        required = true,
      },
    }
  )

  -- 入力がある場合はサーバーにトレードリクエストを送信
  if ( amountInput and amountInput[1] ) then
    TriggerServerEvent(
        'ptech_mediora_logistics:server:tradeItem',
        hospital.id,
        mode,
        selected.id,
        amountInput[1],
        selected.grade
    )
  end

end -- requestTrade



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function openHospitalMenu(hospital)

  -- 病院メニューのコンテキストIDを生成
  local id = ('mediora_hospital_%s'):format(hospital.id)

  -- 本日の納品倍率を取得。倍率は全員共通で、サーバーが計算する。
  local dailyMultiplier = lib.callback.await('ptech_mediora_logistics:server:getHospitalMultiplier', false, hospital.id)
  local deliverDescription = Config.Text.menuDeliverDesc
  if dailyMultiplier then
    deliverDescription = ('%s / 本日の納品倍率 ×%.2f'):format(deliverDescription, dailyMultiplier)
  end

  -- 物資箱売却は全地点。道具売却は地点別設定、現地購入は既存の購入地点に限定。
  local options = {
    {
      title       = Config.Text.menuDeliver,
      description = deliverDescription,
      icon        = 'truck-medical',
      onSelect    = function() requestDelivery(hospital) end,
    },
  }

  if hospital.id == Config.Economy.tradeHospitalId then
    options[#options + 1] = {
      title       = Config.Text.menuBuy,
      description = Config.Text.menuBuyDesc,
      icon        = 'cart-shopping',
      onSelect    = function() requestTrade(hospital, 'buy') end,
    }
  end
  if hospital.canSellTools == true then
    options[#options + 1] = {
      title       = Config.Text.menuSell,
      description = Config.Text.menuSellDesc,
      icon        = 'hand-holding-dollar',
      onSelect    = function() requestTrade(hospital, 'sell') end,
    }
  end

  -- 病院メニューのコンテキストを登録
  lib.registerContext({
    id      = id,
    title   = Config.Text.hospitalMenu,
    options = options,
  })
  lib.showContext(id) -- 設定した病院のコンテキストメニューを表示
end -- openHospitalMenu

local function refreshSupplyMenus()
  local result = lib.callback.await('ptech_mediora_logistics:hospitals:state', false)
  if not result or not result.ok then return end
  local points = {}
  for _, point in ipairs(result.points or {}) do
    point.coords = vector3(point.coords.x, point.coords.y, point.coords.z)
    points[#points + 1] = point
  end
  Config.Hospitals = points
end
RegisterNetEvent('ptech_mediora_logistics:hospitals:changed', refreshSupplyMenus)
CreateThread(refreshSupplyMenus)
exports('openSupplyMenuManagement', function()
  local function input(point)
    local values = lib.inputDialog(point and '医療物資メニューを編集' or '現在地に医療物資メニューを設置', {
      { type = 'input', label = '地点名', default = point and point.label, required = true, max = 30 },
      { type = 'checkbox', label = '道具売却を許可', checked = point and point.canSellTools or false },
    })
    if not values then return end
    local result = lib.callback.await('ptech_mediora_logistics:hospitals:edit', false,
      { action = point and 'update' or 'create', id = point and point.id, label = values[1], canSellTools = values[2] == true })
    notify(result and result.ok and '保存しました。' or result and result.error or '保存できませんでした。')
  end
  local result = lib.callback.await('ptech_mediora_logistics:hospitals:state', false)
  if not result or not result.admin then notify('管理者権限が必要です。', 'error'); return end
  local options = { { title = '現在地に設置', icon = 'plus', onSelect = function() input() end } }
  for _, point in ipairs(result.points or {}) do
    options[#options + 1] = { title = point.label, description = '道具売却: ' .. (point.canSellTools and '許可' or '不可'),
      onSelect = function()
        lib.registerContext({ id = 'mediora-supply-menu-edit', menu = 'mediora-supply-menu-list', title = point.label, options = {
          { title = '地点名・道具売却設定を変更', onSelect = function() input(point) end },
          { title = 'このメニューを削除', onSelect = function()
            if lib.alertDialog({ header = 'メニューを削除', content = point.label .. 'を削除しますか？', cancel = true }) ~= 'confirm' then return end
            local deleted = lib.callback.await('ptech_mediora_logistics:hospitals:edit', false, { action = 'delete', id = point.id })
            notify(deleted and deleted.ok and '削除しました。' or deleted and deleted.error or '削除できませんでした。')
          end },
        } })
        lib.showContext('mediora-supply-menu-edit')
      end }
  end
  lib.registerContext({ id = 'mediora-supply-menu-list', title = '医療物資メニューの管理', options = options })
  lib.showContext('mediora-supply-menu-list')
end)



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【 操作ポイントの設定 】

  | 収集ポイント
  |   Eキーを押して物資を収集
  |
  | 病院ポイント
  |   Eキーを押して病院メニューを開く

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local pointState = { points = {}, debug = false }
local debugMode = false
local collectionBlips = {}
local discoveredPoints = {}
local refreshRequested = true
local function clearPoints()
  for _, blip in pairs(collectionBlips) do RemoveBlip(blip) end
  collectionBlips = {}
  for _, entry in pairs(collectionProps) do removeCollectionProp(entry) end
  collectionProps = {}
end
local function refreshPoints()
  local result = lib.callback.await('ptech_mediora_logistics:points:state', false, debugMode)
  clearPoints()
  if result and result.ok then
    if result.day ~= pointState.day then discoveredPoints = {} end
    debugMode = result.debug == true
    pointState = result
    for _, point in ipairs(result.points) do point.coords = vector3(point.coords.x, point.coords.y, point.coords.z) end
  else pointState = { points = {}, debug = false } end
end
RegisterNetEvent('ptech_mediora_logistics:points:changed', function() refreshRequested = true end)
AddEventHandler('QBCore:Client:OnPlayerUnload', function() debugMode = false; discoveredPoints = {}; clearPoints(); pointState.points = {}; refreshRequested = true end)
exports('setCollectionDebug', function(enabled)
  debugMode = enabled == true; refreshRequested = true
end)
local function pointInput(point)
  local input = lib.inputDialog(point and '回収地点を編集' or '現在地に回収地点を設置', {
    { type = 'input', label = '地点名', default = point and point.label, required = true, max = 30 },
    { type = 'number', label = '難易度（1〜5）', default = point and point.grade or 1, min = 1, max = 5, step = 1, required = true },
  })
  if not input then return end
  local result = lib.callback.await('ptech_mediora_logistics:points:edit', false,
    { action = point and 'update' or 'create', id = point and point.id, label = input[1], grade = input[2] })
  notify(result and result.ok and '保存しました。新設地点は次の17時更新から抽選対象になります。' or result and result.error or '保存できませんでした。')
  refreshRequested = true
end
exports('placeCollectionPoint', function() pointInput() end)
local openPointList
local function editPoint(point, fromList)
  lib.registerContext({ id = 'mediora-point-edit', menu = fromList and 'mediora-point-list' or nil,
    title = point.label .. ' / 難易度 ' .. point.grade .. ' / 重み ' .. (point.weight or '—'), options = {
    { title = '地点名・難易度を変更', onSelect = function()
      pointInput(point)
      if fromList then openPointList() end
    end },
    { title = 'この地点へテレポート', icon = 'location-dot', onSelect = function()
      local result = lib.callback.await('ptech_mediora_logistics:points:teleport', false, point.id)
      if result and result.ok then
        RequestCollisionAtCoord(result.x, result.y, result.z)
        notify(result.label .. 'へ移動しました。')
      else notify(result and result.error or '移動できませんでした。', 'error') end
    end },
    { title = '地点を削除', onSelect = function()
      if lib.alertDialog({ header = '地点を削除', content = point.label .. 'を削除しますか？', cancel = true }) ~= 'confirm' then return end
      local result = lib.callback.await('ptech_mediora_logistics:points:edit', false, { action = 'delete', id = point.id })
      notify(result and result.ok and '削除しました。' or result and result.error or '削除できませんでした。')
      refreshRequested = true
      if fromList then openPointList() end
    end },
  } })
  lib.showContext('mediora-point-edit')
end
openPointList = function()
  local result = lib.callback.await('ptech_mediora_logistics:points:manageList', false)
  if not result or not result.ok then notify(result and result.error or '地点一覧を取得できませんでした。', 'error'); return end
  local options = {}
  for _, point in ipairs(result.points or {}) do
    options[#options + 1] = { title = point.label,
      description = ('難易度 %s / 重み %s / %s'):format(point.grade, point.weight, point.id),
      icon = 'box', onSelect = function() editPoint(point, true) end }
  end
  if #options == 0 then options[1] = { title = '登録地点はありません。', disabled = true } end
  lib.registerContext({ id = 'mediora-point-list', title = '物資回収地点の一覧', options = options })
  lib.showContext('mediora-point-list')
end
exports('openCollectionPointMenu', function() openPointList() end)
CreateThread(function()
  local nextSync, nextDiscovery = 0, 0
  while true do
    if refreshRequested or GetGameTimer() >= nextSync then
      refreshRequested = false; refreshPoints(); nextSync = GetGameTimer() + 15000
    end
    local allowed, coords = isAllowed(), GetEntityCoords(PlayerPedId())
    local discoveries = {}
    for _, point in ipairs(pointState.points) do
      local distance = #(coords - point.coords)
      local visible = pointState.debug or allowed and distance <= Config.Procurement.discoveryDistance
      if visible and not pointState.debug and not discoveredPoints[point.id] and #discoveries < 50 then
        discoveries[#discoveries + 1] = point.id
      end
      if visible and not collectionBlips[point.id] then
        local blip = AddBlipForCoord(point.coords.x, point.coords.y, point.coords.z)
        SetBlipSprite(blip, 478); SetBlipScale(blip, 0.7); SetBlipColour(blip, pointState.debug and 5 or 2)
        SetBlipAsShortRange(blip, false)
        BeginTextCommandSetBlipName('STRING'); AddTextComponentString(pointState.debug and point.label .. ' / 難易度 ' .. point.grade or '医療物資箱'); EndTextCommandSetBlipName(blip)
        collectionBlips[point.id] = blip
      elseif not visible and collectionBlips[point.id] then
        RemoveBlip(collectionBlips[point.id]); collectionBlips[point.id] = nil
      end
      local entry = collectionProps[point.id]
      if allowed and distance <= propDisplayDistance and not pointState.debug then
        if not entry then
          entry = { model = joaat(Config.Procurement.defaultProp), coords = point.coords, heading = point.heading or 0 }
          collectionProps[point.id] = entry
        end
        if not entry.entity then
          if HasModelLoaded(entry.model) then
            entry.entity = CreateObjectNoOffset(entry.model, point.coords.x, point.coords.y, point.coords.z, false, false, false)
            SetEntityHeading(entry.entity, entry.heading); FreezeEntityPosition(entry.entity, true)
            SetEntityCollision(entry.entity, false, false); SetModelAsNoLongerNeeded(entry.model)
          else RequestModel(entry.model); entry.requested = true end
        end
      elseif entry then removeCollectionProp(entry) end
    end
    if #discoveries > 0 and GetGameTimer() >= nextDiscovery then
      nextDiscovery = GetGameTimer() + 5000
      local ok, result = pcall(lib.callback.await, 'ptech_mediora_logistics:points:discover', false, discoveries)
      if ok and result and result.ok and result.day == pointState.day then
        for _, id in ipairs(result.accepted or {}) do discoveredPoints[id] = true end
      end
    end
    Wait(250)
  end
end)
CreateThread(function()
  while true do
    local sleep, coords, allowed = 250, GetEntityCoords(PlayerPedId()), isAllowed()
    for _, point in ipairs(pointState.points) do
      local distance = #(coords - point.coords)
      if (allowed or pointState.debug) and distance <= Config.Procurement.markerDistance then
        sleep = 0
        if pointState.debug then
          DrawMarker(2, point.coords.x, point.coords.y, point.coords.z + 0.5, 0.0,0.0,0.0,0.0,0.0,0.0,0.35,0.35,0.35,255,190,60,180,false,true,2,false,nil,nil,false)
        end
        if distance <= Config.Procurement.interactDistance then
          showHelp((pointState.debug and '回収地点を編集' or Config.Text.collect) .. ' [E]')
          if IsControlJustReleased(0,38) then
            if pointState.debug then editPoint(point)
            else
              local start = lib.callback.await('ptech_mediora_logistics:points:begin', false, point.id)
              if start and start.ok then
                local completed = runLogisticsProgress({ duration = Config.Procurement.collectDurationMs, label = '物資を回収中... [Xで中止]',
                  anim = { dict = 'amb@prop_human_bum_bin@base', clip = 'base', flag = 1 } })
                if completed then
                  local result = lib.callback.await('ptech_mediora_logistics:server:collect', false, point.id)
                  if not result or not result.ok then notify(result and result.error or '回収できませんでした。', 'error') end
                end
              else notify(start and start.error or '回収できませんでした。', 'error') end
              refreshRequested = true
            end
            break
          end
        end
      end
    end
    -- 受取は勤務外にも利用可能。他の窓口操作の権限はサーバーでも検証。
    local hospital = findNearest(Config.Hospitals, coords, Config.Procurement.markerDistance)
    if hospital then
      sleep = 0
      DrawMarker(2,hospital.coords.x,hospital.coords.y,hospital.coords.z-0.9,0.0,0.0,0.0,0.0,0.0,0.0,0.35,0.35,0.35,70,190,120,150,false,true,2,false,nil,nil,false)
      if #(coords-hospital.coords) <= Config.Procurement.interactDistance then
        showHelp(Config.Text.openHospitalMenu .. ' [E]')
        if IsControlJustReleased(0,38) then openHospitalMenu(hospital) end
      end
    end
    Wait(sleep)
  end
end)
AddEventHandler('onResourceStop', function(resource) if resource == GetCurrentResourceName() then clearPoints() end end)

RegisterNetEvent(
  'ptech_mediora_logistics:client:notify',
  function(message)
    notify(message)
  end -- function(message)
) -- RegisterNetEvent

RegisterNetEvent('ptech_mediora_logistics:client:showBoxMenu', function(slot, destinationLabel, x, y, ranked)
  local contextId = ('mediora_box_%s'):format(slot)
  lib.registerContext({
    id = contextId,
    title = Config.Text.boxMenu,
    options = {
      {
        title = ranked and '売却先の病院をマップに表示' or Config.Text.boxNavigate,
        description = ranked and '各病院で売却できます（最寄りの病院へ案内）' or destinationLabel,
        icon = 'location-dot',
        onSelect = function()
          if ranked then
            local nearest = findNearest(Config.Hospitals, GetEntityCoords(PlayerPedId()), 100000)
            if nearest then x, y, destinationLabel = nearest.coords.x, nearest.coords.y, nearest.label end
          end
          SetNewWaypoint(x + 0.0, y + 0.0)
          notify(('%sをマップに設定しました。'):format(destinationLabel))
        end,
      },
      {
        title = Config.Text.boxOpen,
        description = ranked and '開封すると医療道具を入手できます。' or destinationLabel,
        icon = 'box-open',
        onSelect = function()
          local completed = runLogisticsProgress({
            duration = Config.Procurement.boxOpenDurationMs,
            label = Config.Text.boxOpening,
            progressAnimation = 'boxOpening',
            position = 'bottom',
            useWhileDead = false,
            disable = { move = true, car = true, combat = true },
            anim = {
              dict = 'anim@amb@business@coc@coc_unpack_cut@',
              clip = 'fullcut_cycle_v1_cokepacker',
              flag = 1,
            },
          })

          if completed then
            TriggerServerEvent('ptech_mediora_logistics:server:openDeliveryBox', slot)
          else
            notify(Config.Text.boxOpenCancelled, 'inform')
          end
        end,
      },
    },
  })
  lib.showContext(contextId)
end)
