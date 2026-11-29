local ready = false
print(('[mediora orders] build=20261125-bank-pickup path=%s'):format(GetResourcePath(GetCurrentResourceName())))
local preparePickup
local ox = exports.ox_inventory
local qbx = exports.qbx_core
local locks = {}
local prefix = 'ptech_mediora_logistics:orders:'
local pickupHospitalId = Config.Economy.orderPickupHospitalId or 'pillbox'

local function failure(message)
  return { ok = false, error = message }
end

local function character(source, access)
  local player = qbx:GetPlayer(source)
  local data = player and player.PlayerData
  if not data then return end
  if access then
    local job = data.job
    if not job or (next(Config.AllowedJobs or {}) and not Config.AllowedJobs[job.name]) then return end
  end
  return data
end

local function locked(citizen, work)
  if locks[citizen] then return failure('注文を処理中です。') end
  locks[citizen] = true
  local ok, result = pcall(work)
  locks[citizen] = nil
  if not ok then
    print(('[mediora orders] %s: %s'):format(citizen, result))
    return failure('処理結果を確認できません。注文履歴を確認してください。')
  end
  return result
end

local function transition(id, from, to)
  return MySQL.update.await('UPDATE mediora_logistics_orders SET status = ? WHERE id = ? AND status = ?',
    { to, id, from }) == 1
end

local function saveBalance(source, citizen, account, expected)
  qbx:Save(source)
  for _ = 1, 20 do
    local raw = MySQL.scalar.await('SELECT money FROM players WHERE citizenid = ?', { citizen })
    local money = raw and json.decode(raw)
    if money and tonumber(money[account]) == expected then return true end
    Wait(250)
  end
  return false
end

local function refund(source, citizen)
  local rows = MySQL.query.await([[
    SELECT id, total, account FROM mediora_logistics_orders
    WHERE citizenid = ? AND status = 'refund_due' ORDER BY id LIMIT 10
  ]], { citizen })
  for _, row in ipairs(rows) do
    local data = character(source)
    local balance = data and data.citizenid == citizen and data.money[row.account]
    if type(balance) ~= 'number' then return end
    if transition(row.id, 'refund_due', 'refunding') then
      data = character(source)
      if not data or data.citizenid ~= citizen then
        transition(row.id, 'refunding', 'refund_due')
        return
      end
      balance = data.money[row.account]
      if not qbx:AddMoney(source, row.account, row.total, 'mediora-order-refund-' .. row.id) then
        transition(row.id, 'refunding', 'refund_due')
        return
      end
      if not saveBalance(source, citizen, row.account, balance + row.total) then
        print(('[mediora orders] refund #%s requires reconciliation'):format(row.id))
        return
      end
      transition(row.id, 'refunding', 'refunded')
    end
  end
end

MySQL.ready(function()
  MySQL.query.await([[
    CREATE TABLE IF NOT EXISTS mediora_logistics_orders (
      id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
      citizenid VARCHAR(50) NOT NULL,
      request_key VARCHAR(64) NOT NULL,
      items LONGTEXT NOT NULL,
      total BIGINT UNSIGNED NOT NULL,
      account VARCHAR(20) NOT NULL,
      expires_at BIGINT UNSIGNED NOT NULL,
      status VARCHAR(20) NOT NULL,
      UNIQUE KEY mediora_order_request (citizenid, request_key),
      KEY mediora_order_expiry (status, expires_at)
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
  ]])

  -- 既存テーブルへ受取先と方式を追加。旧注文はピルボックス受取として維持。
  for _, column in ipairs({ { name = 'hospital_id', sql = "VARCHAR(50) NOT NULL DEFAULT 'pillbox'" },
    { name = 'delivery_method', sql = "VARCHAR(20) NOT NULL DEFAULT 'hospital'" } }) do
    local exists = MySQL.scalar.await('SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND COLUMN_NAME = ?', { 'mediora_logistics_orders', column.name })
    if exists == 0 then MySQL.query.await('ALTER TABLE mediora_logistics_orders ADD COLUMN ' .. column.name .. ' ' .. column.sql) end
  end
  -- 数量上限撤廃に伴い、既存注文を保ったまま金額列を拡張する。
  local totalType = MySQL.scalar.await([[SELECT DATA_TYPE FROM information_schema.COLUMNS
    WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'mediora_logistics_orders' AND COLUMN_NAME = 'total']])
  if totalType ~= 'bigint' then MySQL.query.await('ALTER TABLE mediora_logistics_orders MODIFY COLUMN total BIGINT UNSIGNED NOT NULL') end
  MySQL.update.await("UPDATE mediora_logistics_orders SET expires_at = 0 WHERE status = 'waiting'")
  MySQL.update.await("UPDATE mediora_logistics_orders SET status = 'waiting' WHERE status = 'handing_over'")
  -- 受取待ち注文の格納済み内容は維持し、受取先だけを統一する。配送結果不明の注文は対象外。
  MySQL.update.await("UPDATE mediora_logistics_orders SET hospital_id = ?, delivery_method = 'hospital' WHERE status IN ('waiting', 'handed_over')", { pickupHospitalId })
  local pending = MySQL.query.await("SELECT id, status FROM mediora_logistics_orders WHERE status IN ('paying', 'refunding', 'delivering', 'delivery_review')")
  for _, row in ipairs(pending) do
    print(('[mediora orders] order #%s requires reconciliation (%s)'):format(row.id, row.status))
  end
  -- 旧バージョンで既に返金待ちになった注文だけは精算を継続する。新たな期限切れは発生しない。
  ready = true
  print('[mediora orders] build=20261125-bank-pickup database ready')
  CreateThread(function()
    while true do
      local ok, err = pcall(function()
        for source, player in pairs(qbx:GetQBPlayers()) do
          local citizen = player.PlayerData.citizenid
          if not locks[citizen] then locked(citizen, function() refund(source, citizen) end) end
        end
      end)
      if not ok then print('[mediora orders] ' .. tostring(err)) end
      Wait(30000)
    end
  end)
end)

RegisterCommand('mediora_resolve_order', function(source, args)
  if source ~= 0 or not ready then return end
  local id, target = tonumber(args[1]), args[2]
  local states = { waiting = 'paying', declined = 'paying', refunded = 'refunding', refund_due = 'refunding',
    delivery_review = 'delivering', direct_done = 'delivery_review' }
  if not id or id < 1 or id % 1 ~= 0 or not states[target] then
    print('Usage: mediora_resolve_order <id> <waiting|declined|refunded|refund_due|delivery_review|direct_done>')
    return
  end
  local row = MySQL.single.await('SELECT citizenid FROM mediora_logistics_orders WHERE id = ?', { id })
  if not row then return end
  local result = locked(row.citizenid, function()
    return { ok = transition(id, states[target], target) }
  end)
  print(('[mediora orders] #%d -> %s: %s'):format(id, target, result.ok and 'ok' or 'unchanged'))
end, true)

local function history(citizen, pickupOnly)
  local filter = pickupOnly and " AND status IN ('waiting', 'handed_over')" or ''
  local rows = MySQL.query.await(
    'SELECT id, items, total, status, hospital_id AS hospitalId, delivery_method AS deliveryMethod FROM mediora_logistics_orders WHERE citizenid = ?'
      .. filter .. ' ORDER BY id DESC' .. (pickupOnly and '' or ' LIMIT 50'), { citizen })
  for _, row in ipairs(rows) do
    row.items = json.decode(row.items)
  end
  return rows
end

local injuryLabels = {
  fracture = '骨折',
  beat = '打撲',
  shot = '銃創',
  stabbed = '刺し傷',
  burned = '火傷',
}

lib.callback.register(prefix .. 'catalog', function(source)
  if not ready then return failure('注文データベースの準備ができていません。') end
  local data = character(source, 'tablet')
  if not data then return failure('救急職で利用できます。') end
  local pickupHospital = { id = pickupHospitalId, label = '個人ロッカー' }
  local catalog = {}
  for id, item in pairs(Config.Items) do
    if item.buyPrice and item.buyPrice > 0 then
      local available = type(ox:Items(id)) == 'table'
      local effect = item.effect or {}
      local treatment = item.treatment or injuryLabels[effect.injury]
      if effect.type == 'heal' then
        treatment = effect.clearBleeding and '出血・体力回復' or '体力回復'
      end
      catalog[#catalog + 1] = {
        id = id,
        label = item.label,
        description = item.description,
        image = item.client and item.client.image or item.image,
        treatment = treatment,
        price = item.buyPrice,
        available = available,
        owned = available and (ox:GetItemCount(source, id) or 0) or 0,
      }
    end
  end
  table.sort(catalog, function(a, b) return a.label < b.label end)
  local ok, orders = pcall(history, data.citizenid)
  if not ok then print(('[mediora orders] history unavailable: %s'):format(orders)) end
  return { ok = true, items = catalog, orders = ok and orders or {}, historyUnavailable = not ok,
    hospitals = { { id = pickupHospital.id, label = '個人ロッカー' } },
    instantMultiplier = 1, account = 'bank' }
end)

lib.callback.register(prefix .. 'place', function(source, payload)
  local data = ready and character(source, 'tablet')
  if not data then return failure('現在、注文できません。') end
  if type(payload) ~= 'table' or type(payload.key) ~= 'string' or #payload.key > 64
      or not payload.key:match('^[%w-]+$') or type(payload.cart) ~= 'table' then
    return failure('注文内容を確認してください。')
  end
  local citizen = data.citizenid
  return locked(citizen, function()
    local previous = MySQL.single.await(
      'SELECT id, status FROM mediora_logistics_orders WHERE citizenid = ? AND request_key = ?', { citizen, payload.key })
    if previous then
      if previous.status == 'declined' then
        return { ok = false, error = '前回の決済は不成立でした。もう一度購入できます。', retryWithNewKey = true }
      end
      if previous.status == 'paying' or previous.status == 'delivering' or previous.status == 'delivery_review' then
        return failure('この注文の決済状況を履歴で確認してください。')
      end
      return { ok = true, id = previous.id }
    end
    local method = payload.method or 'hospital'
    if method ~= 'hospital' then return failure('物資の受取はピルボックスのみです。') end
    local hospitalId = payload.hospitalId or pickupHospitalId
    if hospitalId ~= pickupHospitalId then return failure('物資の受取はピルボックスのみです。') end
    local items, total = {}, 0
    for id, count in pairs(payload.cart) do
      local item = Config.Items[id]
      if not item or not item.buyPrice or item.buyPrice <= 0 or not ox:Items(id)
          or type(count) ~= 'number' or count < 1 or count % 1 ~= 0 or count > 9007199254740991 then
        return failure('注文内容を確認してください。')
      end
      total = total + item.buyPrice * count
      items[#items + 1] = { name = id, count = count, label = item.label }
    end
    if #items == 0 or total % 1 ~= 0 or total > 9007199254740991 then return failure('注文内容を確認してください。') end
    if total > 9007199254740991 or payload.total ~= total then return failure('価格が変わりました。ストアを開き直してください。') end
    local account = 'bank'
    if (data.money[account] or 0) < total then return failure('口座残高が不足しています。') end
    local id = MySQL.insert.await([[
      INSERT INTO mediora_logistics_orders (citizenid, request_key, items, total, account, expires_at, hospital_id, delivery_method, status)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'paying')
    ]], { citizen, payload.key, json.encode(items), total, account, 0, hospitalId, method })
    if not id then return failure('注文を保存できませんでした。') end
    local current = character(source, 'tablet')
    local balance = current and current.citizenid == citizen and current.money[account]
    if not balance or balance < total or not qbx:RemoveMoney(source, account, total, 'mediora-order-' .. id) then
      assert(transition(id, 'paying', 'declined'))
      print(('[mediora orders] payment declined: order=%s account=%s amount=%s'):format(id, account, total))
      return { ok = false, error = '支払いが成立しませんでした。残高を確認してください。', retryWithNewKey = true }
    end
    if not saveBalance(source, citizen, account, balance - total) then
      print(('[mediora orders] payment #%s requires reconciliation'):format(id))
      return failure('決済結果を確認中です。再注文する前に履歴を確認してください。')
    end
    assert(transition(id, 'paying', 'waiting'))
    local prepared = preparePickup(source, citizen, id, hospitalId)
    return { ok = true, id = id, pending = not prepared.ok }
  end)
end)

-- 注文ごとの旧受取スタッシュは配送用の内部保管として維持。直接開放しない。
ox:registerHook('openInventory', function(payload)
  if tostring(payload.inventoryId):match('^mediora_order_%d+') then return false end
end)

ox:registerHook('swapItems', function(payload)
  if tostring(payload.toInventory):match('^mediora_order_%d+') then return false end
end)

-- 格納は決済直後に行い、受取時も同じ関数で未格納注文を再処理する。
preparePickup = function(source, citizen, id, hospitalId)
  if hospitalId ~= pickupHospitalId then return failure('物資の受取はピルボックスのみです。') end
  local order = MySQL.single.await('SELECT items, status, hospital_id FROM mediora_logistics_orders WHERE id = ? AND citizenid = ?', { id, citizen })
  if not order or order.hospital_id ~= hospitalId then return failure('この病院の注文ではありません。') end
  local stash = ('mediora_order_%d'):format(id)
  local items, slots = json.decode(order.items), {}
  for _, item in ipairs(items) do
    local definition = ox:Items(item.name)
    if not definition then return failure('現在渡せない商品があります。') end
    local stacks = definition.stack == false and item.count or 1
    for _ = 1, stacks do slots[#slots + 1] = { slot = #slots + 1, name = item.name, count = item.count / stacks } end
  end
  if order.status == 'waiting' then
    if not transition(id, 'waiting', 'handing_over') then return failure('注文を処理中です。') end
    local committed = MySQL.transaction.await({
      { query = 'INSERT INTO ox_inventory (owner, name, data) VALUES (?, ?, ?)', values = { citizen, stash, json.encode(slots) } },
      { query = "UPDATE mediora_logistics_orders SET status = 'handed_over' WHERE id = ? AND status = 'handing_over'", values = { id } },
    })
    if not committed then transition(id, 'handing_over', 'waiting'); return failure('格納待ちです。病院窓口で再試行してください。') end
  elseif order.status ~= 'handed_over' then return failure('この注文は受取対象ではありません。') end
  ox:RegisterStash(stash, ('個人ロッカー 注文 #%d'):format(id), math.max(1, #slots), 1000000, citizen, nil, nil)
  return { ok = true, stash = stash, owner = citizen }
end

local function sameMetadata(a, b)
  if type(a) ~= type(b) then return false end
  if type(a) ~= 'table' then return a == b end
  for key, value in pairs(a) do if not sameMetadata(value, b[key]) then return false end end
  for key in pairs(b) do if a[key] == nil then return false end end
  return true
end

lib.callback.register(prefix .. 'receiveAll', function(source)
  local data = ready and character(source, 'pickup')
  if not data or not LogisticsLockers.near(source) then return failure('個人ロッカーの前で操作してください。') end
  local citizen = data.citizenid
  return locked(citizen, function()
    local plan, completed, totalCount = {}, {}, 0
    for _, order in ipairs(history(citizen, true)) do
      local prepared = preparePickup(source, citizen, order.id, pickupHospitalId)
      if not prepared.ok then return prepared end
      local inventory = ox:GetInventory(prepared.stash, citizen)
      if not inventory then return failure('注文の保管データを読み込めません。再度操作してください。') end
      for _, slot in pairs(inventory.items or {}) do
        if slot.count and slot.count > 0 then
          -- export越しの表はメタテーブルを保持しないため、取り出し・復元は実体のIDを使う。
          plan[#plan + 1] = { inventory = inventory.id, name = slot.name, count = slot.count,
            metadata = slot.metadata or {}, slot = slot.slot, weight = slot.weight }
          totalCount = totalCount + slot.count
        end
      end
      completed[#completed + 1] = order.id
    end
    if #plan == 0 then return { ok = true, message = '受け取れる物資はありません。' } end
    local current = character(source, 'pickup')
    if not current or current.citizenid ~= citizen or not LogisticsLockers.near(source) then return failure('個人ロッカーの前で操作してください。') end
    local inventory = ox:GetInventory(source)
    if not inventory then return failure('所持品を読み込めません。') end
    local virtual, used, extraWeight = {}, 0, 0
    for _, slot in pairs(inventory.items or {}) do
      used = used + 1
      virtual[#virtual + 1] = { name = slot.name, metadata = slot.metadata or {} }
    end
    for _, entry in ipairs(plan) do
      local definition = ox:Items(entry.name)
      if not definition then return failure('受取物資に未登録のアイテムがあります。管理者へ確認してください。') end
      extraWeight = extraWeight + (entry.weight or (definition.weight or 0) * entry.count)
      if not ox:CanCarryItem(source, entry.name, entry.count, entry.metadata) then return failure('全物資を入れる空き容量がありません。所持品を整理してください。') end
      if definition.stack == false then used = used + entry.count
      else
        local found = false
        for _, slot in ipairs(virtual) do
          if slot.name == entry.name and sameMetadata(slot.metadata, entry.metadata) then found = true; break end
        end
        if not found then
          used = used + 1; virtual[#virtual + 1] = { name = entry.name, metadata = entry.metadata }
        end
      end
    end
    if used > inventory.slots or inventory.weight + extraWeight > inventory.maxWeight then
      return failure('全物資を入れる空き容量がありません。所持品を整理してください。')
    end
    local moved = {}
    local function rollback()
      local restored = true
      for index = #moved, 1, -1 do
        local entry = moved[index]
        if ox:RemoveItem(source, entry.name, entry.count, entry.metadata, nil, false, true) then
          if not ox:AddItem(entry.inventory, entry.name, entry.count, entry.metadata, entry.slot) then restored = false end
        else restored = false end
      end
      if not restored then
        print(('[mediora orders] locker rollback needs review citizen=%s'):format(citizen))
      end
      return restored
    end
    -- 旧注文スタッシュは開放しないため、利用者の手動出庫と競合しない。
    -- 移動中はDB awaitを挟まず、同一キャラの注文処理もロックする。
    for _, entry in ipairs(plan) do
      if not ox:RemoveItem(entry.inventory, entry.name, entry.count, entry.metadata, entry.slot, false, true) then
        local restored = rollback()
        return failure(restored and '物資を移せませんでした。注文は残っています。再度操作してください。' or '受取を復元できませんでした。再操作せず管理者へ連絡してください。')
      end
      if not ox:AddItem(source, entry.name, entry.count, entry.metadata) then
        local restored = ox:AddItem(entry.inventory, entry.name, entry.count, entry.metadata, entry.slot)
        restored = rollback() and restored
        return failure(restored and '所持品に物資を渡せませんでした。注文は残っています。' or '受取を復元できませんでした。再操作せず管理者へ連絡してください。')
      end
      moved[#moved + 1] = entry
    end
    local statements = {}
    for _, id in ipairs(completed) do
      statements[#statements + 1] = { query = "UPDATE mediora_logistics_orders SET status = 'direct_done' WHERE id = ? AND citizenid = ? AND status = 'handed_over'", values = { id, citizen } }
    end
    if not MySQL.transaction.await(statements) then
      -- 商品は移動済み。空の内部保管を補充しないため再実行でも二重付与しない。
      print(('[mediora orders] locker received but status save failed citizen=%s orders=%s'):format(citizen, json.encode(completed)))
    end
    return { ok = true, message = ('物資を合計%d個受け取りました。'):format(totalCount) }
  end)
end)
