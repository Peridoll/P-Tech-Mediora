
--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
-- Medicalの導入用アイテム定義は、テーブル内へ貼り付ける形式。
local medicalItemsSource = LoadResourceFile('ptech_mediora_medical', 'install/ox_inventory/items.lua')
if medicalItemsSource then
  local readItems, parseError = load('return {\n' .. medicalItemsSource .. '\n}',
    '@mediora-medical-item-catalog', 't', {})
  if not readItems then error(parseError) end
  local medicalItems = readItems()
  for id, item in pairs(medicalItems) do
    if Config.Items[id] == nil then Config.Items[id] = item end
  end
else
  print('[mediora logistics] Medical item catalog is unavailable; check the installed resource path.')
end

-- Medical側の導入用定義を維持したまま、通販・窓口共通の購入価格を適用。
for id, price in pairs(Config.PurchasePrices or {}) do
  if Config.Items[id] then Config.Items[id].buyPrice = price end
end

local hospitalById, itemById = LogisticsHospitals.byId, Config.Items
local function canTrade(hospital, mode)
  return hospital and not hospital.deleted and ((mode == 'sell' and hospital.canSellTools == true)
    or (mode == 'buy' and hospital.id == Config.Economy.tradeHospitalId))
end

local function getGradeProfile(grade)
  local profiles = Config.Procurement.gradeProfiles or {}
  return profiles[tonumber(grade)] or profiles[1]
end


--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function notify(source, message)
  TriggerClientEvent('ptech_mediora_logistics:client:notify', source, message)
end



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function getPlayer(source)
  local ok, player = pcall(function()
    return exports.qbx_core:GetPlayer(source)
  end)
  return ok and player or nil
end



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function isAllowed(source)
  local player = getPlayer(source)
  local job = player and player.PlayerData and player.PlayerData.job
  if not job then return false end
  if Config.AllowedJobs and next(Config.AllowedJobs) ~= nil and Config.AllowedJobs[job.name] ~= true then
    return false
  end
  return not Config.RequireOnDuty or job.onduty == true
end



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function isNear(source, point, distance)
  local ped = GetPlayerPed(source)
  if ped == 0 then return false end
  return #(GetEntityCoords(ped) - point.coords) <= (distance or Config.Procurement.interactDistance) + 1.0
end



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
-- local function isNearAnyHospital(source)
--   for _, hospital in ipairs(Config.Hospitals) do
--     if isNear(source, hospital) then return true end
--   end
--   return false
-- end



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function playerKey(source)
  return GetPlayerIdentifierByType(source, 'license') or GetPlayerIdentifier(source, 0) or tostring(source)
end



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function ownerId(source)
  return tostring(GetHashKey(playerKey(source)))
end



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function getTodayDate()
  local timestamp = os.time() + Config.TimezoneOffsetHours * 3600
  return os.date('!%Y-%m-%d', timestamp)
end

-- 病院IDと日本時間の日付から、その日の倍率を決定する。
-- 同じ病院・同じ日付なら、再起動後も全プレイヤーで同じ倍率になる。
local function getHospitalMultiplier(hospitalId)
  local settings = Config.Economy.dailyHospitalMultiplier
  local min100 = math.floor(settings.min * 100 + 0.5)
  local max100 = math.floor(settings.max * 100 + 0.5)
  local step100 = math.max(1, math.floor(settings.step * 100 + 0.5))
  local variations = math.max(1, math.floor((max100 - min100) / step100) + 1)
  local key = ('%s:%s'):format(getTodayDate(), hospitalId)
  local hash = 0
  for i = 1, #key do
    hash = (hash * 131 + key:byte(i)) % 2147483647
  end
  -- 日付や病院IDが1文字違うだけでも倍率が偏りにくいよう混ぜる。
  hash = (hash * 48271 + 1) % 2147483647
  return (min100 + (hash % variations) * step100) / 100
end



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]




--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function normalStackKey(destinationId)
    return ('regular:%s'):format(destinationId)
end



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]




--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function queueKey(source, destinationId, stackKey)
  local player = getPlayer(source)
  local key = stackKey:sub(1, 3) == 'v2:' and player and player.PlayerData.citizenid or playerKey(source)
  return ('boxes:%s:%s:%s'):format(key, destinationId, stackKey)
end



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function getQueue(source, destinationId, stackKey)
  local raw = GetResourceKvpString(queueKey(source, destinationId, stackKey))
  if not raw then return {} end
  local ok, queue = pcall(json.decode, raw)
  if ok and type(queue) == 'table' then return queue end
  return {}
end



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function setQueue(source, destinationId, stackKey, queue)
  SetResourceKvp(queueKey(source, destinationId, stackKey), json.encode(queue))
end



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function nextSerial()
  local serial = GetResourceKvpInt('serial') + 1
  SetResourceKvpInt('serial', serial)
  return serial
end



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function contentsSellValue(contents)
  local value = 0
  for _, entry in ipairs(contents) do
    local item = itemById[entry.item]
    if item and item.sellPrice then
      value = value + item.sellPrice * entry.count
    end
  end
  return value
end




--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function supplyBoxDescription()
  local labels = {}
  for _, point in ipairs(Config.Hospitals) do labels[#labels + 1] = point.label end
  table.sort(labels)
  local destination = #labels > 0 and table.concat(labels, ' ／ ') or '現在、売却拠点が設置されていません'
  return '売却先: ' .. destination .. '\nどの拠点でも売却できます。開封すると医療道具を入手できます。'
end

local function refreshBoxDescription(source, slot)
  if slot.name ~= Config.Procurement.boxItem or not slot.metadata or slot.metadata.boxKind ~= 'ranked' then return end
  local description = supplyBoxDescription()
  if slot.metadata.description == description then return end
  local metadata = {}
  for key, value in pairs(slot.metadata) do metadata[key] = value end
  metadata.description = description
  exports.ox_inventory:SetMetadata(source, slot.slot, metadata)
end

-- 旧回収品の物流用メタデータを除き、通常品と同じスタック条件へ戻す。
local function cleanItemRarityLabels(source)
  for _, slot in pairs(exports.ox_inventory:GetInventoryItems(source) or {}) do
    local item = itemById[slot.name]
    local metadata = slot.metadata
    if item and metadata and (metadata.medioraRarity or metadata.medioraSourceGrade) then
      local updated = {}
      for key, value in pairs(metadata) do updated[key] = value end
      updated.medioraRarity = nil
      updated.medioraSourceGrade = nil
      if updated.label == item.label
        or (metadata.medioraRarity and updated.label == ('%s [%s]'):format(item.label, metadata.medioraRarity)) then
        updated.label = nil
      end
      if updated.description == item.description
        or (type(updated.description) == 'string'
          and (updated.description:find('\nランク ', 1, true) or updated.description:find('\n回収グレード ', 1, true))) then
        updated.description = nil
      end
      exports.ox_inventory:SetMetadata(source, slot.slot, updated)
    end
    refreshBoxDescription(source, slot)
  end
end

CreateThread(function()
  Wait(1000)
  for _, playerId in ipairs(GetPlayers()) do
    cleanItemRarityLabels(tonumber(playerId))
  end
end)

AddEventHandler('QBCore:Server:OnPlayerLoaded', function(player)
  local playerId = player and player.PlayerData and player.PlayerData.source
  if playerId then cleanItemRarityLabels(playerId) end
end)

AddEventHandler('ptech_mediora_logistics:hospitals:updated', function()
  for _, playerId in ipairs(GetPlayers()) do cleanItemRarityLabels(tonumber(playerId)) end
end)

local function boxMetadata(hospital, source, stackKey, kind, extra)
  local metadata = {
    destinationId = hospital.id,
    destinationLabel = hospital.label,
    ownerId = ownerId(source),
    stackKey = stackKey,
    boxKind = kind,
    label = kind == 'special' and '特注医療物資' or '医療物資',
    description = ('納品先: %s'):format(hospital.label),
  }
  for key, value in pairs(extra or {}) do metadata[key] = value end
  return metadata
end



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]




--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function getBoxGroups(source, hospital)
  local groups = {}
  local slots = exports.ox_inventory:GetInventoryItems(source) or {}
  for _, slot in pairs(slots) do
    local metadata = slot.metadata or {}
    local isBox = slot.name == Config.Procurement.boxItem or slot.name == Config.Procurement.specialBoxItem
    local ranked = metadata.boxKind == 'ranked'
    local character = getPlayer(source)
    local owns = ranked and character and metadata.characterId == character.PlayerData.citizenid
      or not ranked and metadata.ownerId == ownerId(source)
    if isBox and (ranked or metadata.destinationId == hospital.id) and owns then
      local key = metadata.stackKey
      if key then
        local group = groups[key]
        if not group then
          group = {
            stackKey = key,
            itemName = slot.name,
            kind = metadata.boxKind or 'regular',
            metadata = metadata,
            inventoryCount = 0,
            queue = getQueue(source, metadata.destinationId, key),
          }
          groups[key] = group
        end
        group.inventoryCount = group.inventoryCount + slot.count
      end
    end
  end

  local result, total = {}, 0
  for key, group in pairs(groups) do
    group.available = math.min(group.inventoryCount, #group.queue)
    if group.available > 0 then
      result[#result + 1] = group
      total = total + group.available
    end
  end
  table.sort(result, function(a, b) return a.stackKey < b.stackKey end)
  return result, total
end



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function getSellValueForParcel(parcel, hospital)
  if parcel.kind == 'ranked' then return math.floor(parcel.baseValue * getHospitalMultiplier(hospital.id)), false, false end
  local value = contentsSellValue(parcel.contents)
  if parcel.kind ~= 'special' then
    return math.floor(value * Config.Economy.unopenedBoxSellMultiplier), false, false
  end
  local multiplier = Config.Economy.specialBoxBaseMultiplier
  local gradeProfile = getGradeProfile(parcel.sourceGrade or 1)
  multiplier = multiplier * (gradeProfile and gradeProfile.sellMultiplier or 1.0)
  local premium = parcel.kind == 'special' and parcel.date == getTodayDate() and hospital.id == parcel.bonusHospital
  if premium then multiplier = multiplier * Config.Economy.specialBoxSellMultiplier end
  local expiredSpecial = parcel.kind == 'special' and not premium
  -- 特注段ボールは病院の日替わり倍率と当日ボーナスを適用する。
  local hospitalRate = getHospitalMultiplier(hospital.id)
  return math.floor(value * multiplier * hospitalRate), premium, expiredSpecial
end



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
-- 日替わり回収。所要時間・距離・個人ごとの回収済み判定はサーバーで検証。
lib.callback.register('ptech_mediora_logistics:server:collect', function(source, pointId)
  if type(pointId) ~= 'string' then return { ok = false } end
  if not exports.ox_inventory:Items(Config.Procurement.boxItem) then
    print(('[mediora logistics] collection blocked: item %s is missing from ox_inventory/data/items.lua'):format(Config.Procurement.boxItem))
    return { ok = false, error = '物資箱のアイテムが未登録です。管理者にox_inventoryの箱定義を確認してもらってください。' }
  end
  return LogisticsPoints.collect(source, pointId, function(grade)
    local ranks, total = {}, 0
    local chances = getGradeProfile(grade).rarityChance
    for _, rank in ipairs({ 'C', 'UC', 'R', 'SR', 'E' }) do
      local settings = Config.Procurement.boxRanks[rank]
      if settings and type(settings.baseValue) == 'number' and settings.baseValue > 0 then
        total = total + (chances[rank] or 0)
        ranks[#ranks + 1] = { rank = rank, ceiling = total, base = settings.baseValue }
      end
    end
    if total <= 0 then return false end
    local roll, chosen = math.random(total)
    for _, entry in ipairs(ranks) do if roll <= entry.ceiling then chosen = entry; break end end
    if not chosen then return false end
    local target = math.floor(chosen.base * Config.Procurement.openingValueMultiplier)
    local counts, value, pool = {}, 0, {}
    -- ランクに専用contentsを設定した場合はその抽選テーブルを使用。
    local settings = Config.Procurement.boxRanks[chosen.rank]
    for _, entry in ipairs(settings.contents or Config.BoxContents) do
      local item = itemById[entry.item]
      if item and type(item.buyPrice) == 'number' and item.buyPrice > 0 and exports.ox_inventory:Items(entry.item) then
        pool[#pool + 1] = { item = entry.item, price = item.buyPrice, weight = entry.weight or 1 }
      end
    end
      if #pool == 0 then
        print('[mediora logistics] collection blocked: no registered medical tools with buyPrice in the box contents pool')
        return false, '箱の中身に使える医療道具がありません。道具の登録と価格設定を確認してください。'
      end
    local draws = 0
    while value < target do
      local weight, candidates = 0, {}
      for _, entry in ipairs(pool) do
        if entry.price <= target - value then
          weight = weight + entry.weight; candidates[#candidates + 1] = { entry = entry, ceiling = weight }
        end
      end
      local selected
      if weight > 0 then
        local draw = math.random(weight)
        for _, candidate in ipairs(candidates) do if draw <= candidate.ceiling then selected = candidate.entry; break end end
      else
        for _, entry in ipairs(pool) do if not selected or entry.price < selected.price then selected = entry end end
      end
      counts[selected.item] = (counts[selected.item] or 0) + 1; value = value + selected.price
      draws = draws + 1
      if draws > 1000 then return false end
    end
    local contents = {}
    for item, count in pairs(counts) do contents[#contents + 1] = { item = item, count = count } end
    local hospital = LogisticsHospitals.boxDestination()
    if not hospital then return false, '物資メニューの地点設定を確認してください。' end
    local serial = nextSerial()
    local stackKey = 'v2:' .. serial
    local metadata = boxMetadata(hospital, source, stackKey, 'ranked')
    local player = getPlayer(source)
    metadata.characterId = player.PlayerData.citizenid
    metadata.description = supplyBoxDescription()
    local parcel = { serial = serial, kind = 'ranked', rank = chosen.rank, baseValue = chosen.base, contents = contents }
    setQueue(source, hospital.id, stackKey, { parcel })
      local added, reason = exports.ox_inventory:AddItem(source, Config.Procurement.boxItem, 1, metadata)
      if not added then
        setQueue(source, hospital.id, stackKey, {})
        print(('[mediora logistics] collection AddItem failed: source=%s item=%s reason=%s'):format(source, Config.Procurement.boxItem, tostring(reason)))
        local errors = {
          inventory_full = 'インベントリに箱を入れる空き容量またはスロットがありません。',
          invalid_item = '物資箱のアイテムが未登録です。管理者に確認してください。',
          invalid_inventory = 'インベントリの読込が完了していません。少し待ってから再試行してください。',
        }
        return false, errors[reason] or '物資箱を渡せませんでした。サーバーログのcollection AddItem failedを確認してください。'
    end
    notify(source, ('医療物資箱 #%s を回収しました。'):format(serial))
    return true
  end)
end)

-- 現地にいるEMSだけが、病院メニュー表示用の当日倍率を取得できる。
lib.callback.register('ptech_mediora_logistics:server:getHospitalMultiplier',
  function(source, hospitalId)
    local hospital = LogisticsHospitals.active(hospitalId)
    if not hospital or not isAllowed(source) or not isNear(source, hospital) then return nil end
    return getHospitalMultiplier(hospital.id)
  end
)


lib.callback.register('ptech_mediora_logistics:server:getDeliverableCount',
  function(source, hospitalId)
    local hospital = LogisticsHospitals.active(hospitalId)
    if not hospital or not isAllowed(source) or not isNear(source, hospital) then return 0 end
    local _, count = getBoxGroups(source, hospital)
    return math.min(count, Config.Procurement.maxDeliveries)
  end
)



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
RegisterNetEvent('ptech_mediora_logistics:server:deliver',
  function(hospitalId, requestedCount)
    local source = source
    local hospital = LogisticsHospitals.active(hospitalId)
    if not hospital or not isAllowed(source) or not isNear(source, hospital) then return end

    local groups, availableCount = getBoxGroups(source, hospital)
    if availableCount < 1 then
      notify(source, Config.Text.noDestinationBoxes)
      return
    end
    if type(requestedCount) ~= 'number' or requestedCount % 1 ~= 0
      or requestedCount < 1 or requestedCount > math.min(availableCount, Config.Procurement.maxDeliveries) then
      notify(source, Config.Text.deliveryCountInvalid)
      return
    end

    local operations, remaining, payout, gotPremium, gotExpiredSpecial = {}, requestedCount, 0, false, false
    for _, group in ipairs(groups) do
      if remaining <= 0 then break end
      local amount = math.min(group.available, remaining)
      local queue = group.queue
      for index = 1, amount do
        local value, premium, expiredSpecial = getSellValueForParcel(queue[index], hospital)
        payout = payout + value
        gotPremium = gotPremium or premium
        gotExpiredSpecial = gotExpiredSpecial or expiredSpecial
      end
      operations[#operations + 1] = { group = group, count = amount }
      remaining = remaining - amount
    end
    if remaining ~= 0 then
      notify(source, Config.Text.deliveryCountInvalid)
      return
    end

    local removed = {}
    for _, operation in ipairs(operations) do
      local group = operation.group
      local success = exports.ox_inventory:RemoveItem(
        source, group.itemName, operation.count, group.metadata, nil, false, true
      )
      if not success then
        for _, rollback in ipairs(removed) do
          exports.ox_inventory:AddItem(source, rollback.itemName, rollback.count, rollback.metadata)
        end
        notify(source, Config.Text.deliveryCountInvalid)
        return
      end
      removed[#removed + 1] = {
        itemName = group.itemName,
        count = operation.count,
        metadata = group.metadata,
      }
    end

    if payout > 0 and not exports.qbx_core:AddMoney(source, Config.Economy.moneyType, payout, 'mediora-logistics-delivery') then
      for _, rollback in ipairs(removed) do
        exports.ox_inventory:AddItem(source, rollback.itemName, rollback.count, rollback.metadata)
      end
      notify(source, Config.Text.tradeInvalid)
      return
    end

    for _, operation in ipairs(operations) do
      local group = operation.group
      local queue = getQueue(source, group.metadata.destinationId, group.stackKey)
      for _ = 1, operation.count do table.remove(queue, 1) end
      setQueue(source, group.metadata.destinationId, group.stackKey, queue)
    end

    if gotPremium then notify(source, Config.Text.specialPremiumPaid) end
    if gotExpiredSpecial then notify(source, Config.Text.specialExpired) end
    notify(source, ('%s 向けの段ボールを %s 個納品し、$%s を受け取りました。'):format(hospital.label, requestedCount, payout))

  end -- RegisterNetEvent('ptech_mediora_logistics:server:deliver')
)



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
local function counterBuyPrice(item)
  local price = item.buyPrice
  if not price or price <= 0 then return end
  return math.floor(price * (Config.Economy.counterBuyMultiplier or 1.20) + 0.5)
end

lib.callback.register('ptech_mediora_logistics:server:getTradeCatalog',
  function(source, hospitalId, mode)
    local hospital = LogisticsHospitals.active(hospitalId)
    if not canTrade(hospital, mode) or not isAllowed(source) or not isNear(source, hospital) then return {} end
    if mode ~= 'buy' and mode ~= 'sell' then return {} end

    local catalog = {}
    if mode == 'buy' then
      for itemId, item in pairs(Config.Items) do
        local price = counterBuyPrice(item)
        if price and price > 0 and exports.ox_inventory:Items(itemId) then
          catalog[#catalog + 1] = {
            key = itemId,
            id = itemId,
            label = item.label,
            price = price,
            count = 0,
            grade = 0,
          }
        end
      end
    else
      local byItemAndGrade = {}
      for _, slot in pairs(exports.ox_inventory:GetInventoryItems(source) or {}) do
        local item = itemById[slot.name]
        if item and item.sellPrice and item.sellPrice > 0 and (not item.buyPrice or item.sellPrice < item.buyPrice) then
          local grade = 0
          local key = ('%s:%s'):format(slot.name, grade)
          local entry = byItemAndGrade[key]
          if not entry then
            local profile = grade > 0 and getGradeProfile(grade) or nil
            local multiplier = profile and profile.sellMultiplier or 1.0
            entry = {
              key = key,
              id = slot.name,
              label = item.label,
              price = math.floor(item.sellPrice * multiplier + 0.5),
              count = 0,
              grade = grade,
            }
            byItemAndGrade[key] = entry
          end
          entry.count = entry.count + (slot.count or 0)
        end
      end
      for _, entry in pairs(byItemAndGrade) do
        if entry.count > 0 then catalog[#catalog + 1] = entry end
      end
    end
    table.sort(catalog, function(a, b) return a.label < b.label end)
    return catalog
  end
)



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
RegisterNetEvent('ptech_mediora_logistics:server:tradeItem',
  function(hospitalId, mode, itemId, count, sourceGrade)
    local source = source
    local hospital = LogisticsHospitals.active(hospitalId)
    local item = itemById[itemId]
    if not canTrade(hospital, mode) or not item or not isAllowed(source) or not isNear(source, hospital) then return end
    if type(count) ~= 'number' or count % 1 ~= 0 or count < 1 or (mode ~= 'buy' and count > Config.Economy.maxTransactionItems) then
      notify(source, Config.Text.tradeInvalid)
      return
    end

    if mode == 'buy' then
      local unitPrice = counterBuyPrice(item)
      if not unitPrice or unitPrice <= 0 or not exports.ox_inventory:Items(itemId) then
        notify(source, 'この商品は現在取り扱っていません。')
        return
      end
      local total = unitPrice * count
      if not exports.ox_inventory:CanCarryItem(source, itemId, count) then
        notify(source, Config.Text.inventoryFull)
        return
      end
      if not exports.qbx_core:RemoveMoney(source, Config.Economy.moneyType, total, 'mediora-logistics-purchase') then
        notify(source, Config.Text.insufficientFunds)
        return
      end
      local success, reason = exports.ox_inventory:AddItem(source, itemId, count)
      if not success then
        local refunded = exports.qbx_core:AddMoney(source, Config.Economy.moneyType, total, 'mediora-logistics-refund')
        print(('[mediora logistics] counter purchase failed: source=%s item=%s count=%s amount=%s reason=%s refunded=%s')
          :format(source, itemId, count, total, tostring(reason), tostring(refunded)))
        if refunded then
          notify(source, ('商品を渡せなかったため、$%s を返金しました。'):format(total))
        else
          notify(source, '商品の受け渡しと返金に失敗しました。再購入する前に管理者へ連絡してください。')
        end
        return
      end
      notify(source, ('%s を %s 個購入しました。$%s'):format(item.label, count, total))
    elseif mode == 'sell' then
      local grade = 0

      local matchingSlots, availableCount, total = {}, 0, 0
      for _, slot in pairs(exports.ox_inventory:GetInventoryItems(source) or {}) do
        if slot.name == itemId then
          matchingSlots[#matchingSlots + 1] = slot
          availableCount = availableCount + (slot.count or 0)
        end
      end
      table.sort(matchingSlots, function(a, b) return (a.slot or 0) < (b.slot or 0) end)
      if count > availableCount then
        notify(source, Config.Text.tradeInvalid)
        return
      end

      local profile = grade > 0 and getGradeProfile(grade) or nil
      local multiplier = profile and profile.sellMultiplier or 1.0
      if not item.sellPrice or item.sellPrice <= 0 or (item.buyPrice and item.sellPrice >= item.buyPrice) then
        notify(source, Config.Text.tradeInvalid)
        return
      end
      local unitPrice = math.floor(item.sellPrice * multiplier + 0.5)
      total = unitPrice * count

      local remaining, removed = count, {}
      for _, slot in ipairs(matchingSlots) do
        if remaining <= 0 then break end
        local amount = math.min(slot.count or 0, remaining)
        local metadata = slot.metadata or {}
        if amount > 0 and not exports.ox_inventory:RemoveItem(source, itemId, amount, metadata, slot.slot, false, true) then
          for _, entry in ipairs(removed) do
            exports.ox_inventory:AddItem(source, itemId, entry.count, entry.metadata)
          end
          notify(source, Config.Text.tradeInvalid)
          return
        end
        if amount > 0 then
          removed[#removed + 1] = { count = amount, metadata = metadata }
          remaining = remaining - amount
        end
      end

      if remaining > 0 then
        for _, entry in ipairs(removed) do
          exports.ox_inventory:AddItem(source, itemId, entry.count, entry.metadata)
        end
        notify(source, Config.Text.tradeInvalid)
        return
      end

      if not exports.qbx_core:AddMoney(source, Config.Economy.moneyType, total, 'mediora-logistics-sale') then
        for _, entry in ipairs(removed) do
          exports.ox_inventory:AddItem(source, itemId, entry.count, entry.metadata)
        end
        notify(source, Config.Text.tradeInvalid)
        return
      end
      notify(source, ('%s を %s 個売却しました。$%s'):format(item.label, count, total))
    else
      notify(source, Config.Text.tradeInvalid)
    end
  end
)



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【  】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
exports( 'openDeliveryBox',
  function(event, item, inventory, slot)

    -- 取得したイベントが 'usingItem' でない場合は処理を中断
    if ( event ~= 'usingItem' ) then return end

    -- イベントが発生したプレイヤーのIDを取得
    local source = inventory.id

    -- 許可されていないプレイヤーの場合は処理を中断
    if ( not isAllowed(source) ) then return false end

    -- スロット情報を取得
    local slotData      = exports.ox_inventory:GetSlot(source, slot)
    local metadata = slotData and slotData.metadata
    local destinationId = metadata and metadata.destinationId
    local hospital = destinationId and hospitalById[destinationId]
    if not slotData or (slotData.name ~= Config.Procurement.boxItem and slotData.name ~= Config.Procurement.specialBoxItem)
      or not hospital or (metadata.boxKind == 'ranked' and metadata.characterId ~= (getPlayer(source).PlayerData.citizenid)
        or metadata.boxKind ~= 'ranked' and metadata.ownerId ~= ownerId(source)) or not metadata.stackKey then return false end

    refreshBoxDescription(source, slotData)
    TriggerClientEvent('ptech_mediora_logistics:client:showBoxMenu', source, slot, hospital.label,
      hospital.coords.x, hospital.coords.y, metadata.boxKind == 'ranked')
    return false -- 使用時は選択メニューを開き、選択後にサーバーで開封する
  end
) -- openDeliveryBox

RegisterNetEvent('ptech_mediora_logistics:server:openDeliveryBox', function(slot)
  local source = source
  if not isAllowed(source) or type(slot) ~= 'number' then return end
  local slotData = exports.ox_inventory:GetSlot(source, slot)
  local metadata = slotData and slotData.metadata
  local destinationId = metadata and metadata.destinationId
  local hospital = destinationId and hospitalById[destinationId]
  if not slotData or (slotData.name ~= Config.Procurement.boxItem and slotData.name ~= Config.Procurement.specialBoxItem)
    or not hospital or (metadata.boxKind == 'ranked' and metadata.characterId ~= (getPlayer(source).PlayerData.citizenid)
        or metadata.boxKind ~= 'ranked' and metadata.ownerId ~= ownerId(source)) or not metadata.stackKey then return end

  local queue = getQueue(source, destinationId, metadata.stackKey)
  local parcel = queue[1]
  if not parcel then return end
  for _, entry in ipairs(parcel.contents or {}) do
    local itemMetadata = {}
    if not exports.ox_inventory:CanCarryItem(source, entry.item, entry.count, itemMetadata) then
      notify(source, Config.Text.inventoryFull)
      return
    end
  end

  if not exports.ox_inventory:RemoveItem(source, slotData.name, 1, metadata, slot, false, true) then return end
  table.remove(queue, 1)
  setQueue(source, destinationId, metadata.stackKey, queue)
  local added = {}
  for _, entry in ipairs(parcel.contents) do
    local itemMetadata = {}
    if not exports.ox_inventory:AddItem(source, entry.item, entry.count, itemMetadata) then
      for _, addedEntry in ipairs(added) do
        exports.ox_inventory:RemoveItem(source, addedEntry.item, addedEntry.count, addedEntry.metadata)
      end
      table.insert(queue, 1, parcel)
      setQueue(source, destinationId, metadata.stackKey, queue)
      exports.ox_inventory:AddItem(source, slotData.name, 1, metadata)
      notify(source, Config.Text.inventoryFull)
      return
    end
    added[#added + 1] = { item = entry.item, count = entry.count, metadata = itemMetadata }
  end
  notify(source, Config.Text.boxOpened:format(parcel.serial))
end)



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【 箱アイテムの移動制限 】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
exports.ox_inventory:registerHook( 'swapItems',
  function(payload)

    -- 元のスロットのアイテム名を取得
    local sourceName = payload.fromSlot and payload.fromSlot.name

    -- 元のスロットのアイテムが箱アイテムかどうかを確認
    if ( sourceName == Config.Procurement.boxItem or sourceName == Config.Procurement.specialBoxItem ) then

      -- 箱アイテムの場合、'give' または 'drop' アクションを禁止
      if (payload.action == 'give' or payload.toType == 'drop') then
        return false
      end -- if (payload.action == 'give' or payload.toType == 'drop') then

    end -- if ( sourceName == Config.Procurement.boxItem or sourceName == Config.Procurement.specialBoxItem ) then

  end,
  {
    itemFilter = {
      [Config.Procurement.boxItem]        = true,
      [Config.Procurement.specialBoxItem] = true,
    }
  }
) -- swapItems



--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【 ランダムシードの初期化 】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
CreateThread(
  function()
    -- ランダムシード発生器
    math.randomseed( os.time() + GetGameTimer() )
  end
) -- CreateThread
