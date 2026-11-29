-- 地点と日替わり抽選はDBで共有し、回収済みはキャラクター単位で保存する。
LogisticsPoints = { ready = false, points = {}, active = {}, day = nil }
local P = LogisticsPoints
local qbx = exports.qbx_core
local busy, attempts = {}, {}
local function date()
  return os.date('!%Y-%m-%d', os.time()
    + (Config.TimezoneOffsetHours - Config.Procurement.resetHour) * 3600)
end
local function player(source)
  local p = qbx:GetPlayer(source)
  return p and p.PlayerData
end
function P.manager(source)
  local data = player(source)
  local job = data and data.job
  local minimum = job and Config.PointManagement.minGrades[job.name]
  return minimum ~= nil and tonumber(job.grade and job.grade.level) ~= nil
    and job.grade.level >= minimum
    and (exports.ox_inventory:GetItemCount(source, Config.PointManagement.tabletItem) or 0) > 0
end
exports('canManageCollectionPoints', P.manager)
local function allowed(source)
  local data = player(source)
  local job = data and data.job
  return job and (not next(Config.AllowedJobs) or Config.AllowedJobs[job.name])
    and (not Config.RequireOnDuty or job.onduty)
end
local function near(source, point)
  local ped = GetPlayerPed(source)
  return ped ~= 0 and #(GetEntityCoords(ped) - point.coords) <= Config.Procurement.interactDistance + 1
end
local function loadPoints()
  local rows = MySQL.query.await('SELECT * FROM mediora_logistics_points WHERE deleted = 0 ORDER BY id')
  local points = {}
  for _, row in ipairs(rows) do
    points[row.id] = { id = row.id, label = row.label, grade = row.grade,
      coords = vector3(row.x, row.y, row.z), heading = row.heading,
      weight = tonumber(row.weight) or Config.Procurement.initialPointWeight }
  end
  P.points = points
end
local function daily()
  local today = date()
  if P.day == today then return end
  -- 一日の抽選結果を保存。管理画面で候補を追加しても当日の再抽選はしない。
  local raw = MySQL.scalar.await('SELECT points FROM mediora_logistics_days WHERE day = ?', { today })
  if not raw then
    local selected = {}
    for grade = 1, 5 do
      local candidates = {}
      for id, point in pairs(P.points) do if point.grade == grade then candidates[#candidates + 1] = id end end
      table.sort(candidates)
      local count = Config.Procurement.dailyCounts[grade] or 0
      -- 重み付き・重複なし抽選。連日選出を禁止せず、発見で重みが減ることで偏りを抑える。
      for _ = 1, math.min(count, #candidates) do
        local total = 0
        for _, id in ipairs(candidates) do total = total + math.max(Config.Procurement.minimumPointWeight, P.points[id].weight) end
        local roll = math.random(total)
        for index, id in ipairs(candidates) do
          roll = roll - math.max(Config.Procurement.minimumPointWeight, P.points[id].weight)
          if roll <= 0 then
            selected[#selected + 1] = id; table.remove(candidates, index); break
          end
        end
      end
    end
    raw = json.encode(selected)
    MySQL.insert.await('INSERT IGNORE INTO mediora_logistics_days (day, points) VALUES (?, ?)', { today, raw })
    raw = MySQL.scalar.await('SELECT points FROM mediora_logistics_days WHERE day = ?', { today })
  end
  local active = {}
  for _, id in ipairs(json.decode(raw)) do active[id] = true end
  P.active, P.day = active, today
end
MySQL.ready(function()
  local ok, err = pcall(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS mediora_logistics_points (
      id VARCHAR(64) PRIMARY KEY, label VARCHAR(100) NOT NULL, grade TINYINT NOT NULL,
      x DOUBLE NOT NULL, y DOUBLE NOT NULL, z DOUBLE NOT NULL, heading FLOAT NOT NULL DEFAULT 0,
      deleted TINYINT NOT NULL DEFAULT 0,
      weight INT NOT NULL DEFAULT 100, last_discovered_day CHAR(10) NULL) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    -- 前版の地点DBを保ったまま重み情報を追加する。
    for _, column in ipairs({
      { name = 'weight', sql = 'INT NOT NULL DEFAULT ' .. math.floor(Config.Procurement.initialPointWeight) },
      { name = 'last_discovered_day', sql = 'CHAR(10) NULL' },
    }) do
      local exists = MySQL.scalar.await([[SELECT COUNT(*) FROM information_schema.COLUMNS
        WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND COLUMN_NAME = ?]], { 'mediora_logistics_points', column.name })
      if exists == 0 then MySQL.query.await('ALTER TABLE mediora_logistics_points ADD COLUMN ' .. column.name .. ' ' .. column.sql) end
    end
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS mediora_logistics_days (
      day CHAR(10) PRIMARY KEY, points LONGTEXT NOT NULL) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS mediora_logistics_claims (
      day CHAR(10) NOT NULL, citizenid VARCHAR(50) NOT NULL, point_id VARCHAR(64) NOT NULL,
      status VARCHAR(16) NOT NULL, PRIMARY KEY(day, citizenid, point_id)) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    for _, point in ipairs(Config.CollectPoints) do
      MySQL.insert.await([[INSERT IGNORE INTO mediora_logistics_points (id,label,grade,x,y,z,heading,weight)
        VALUES (?,?,?,?,?,?,?,?)]], { point.id, point.label, point.grade, point.coords.x, point.coords.y, point.coords.z,
          point.prop and point.prop.heading or 0, Config.Procurement.initialPointWeight })
    end
    loadPoints(); daily(); P.ready = true
  end)
  if not ok then print('[mediora logistics] point database unavailable: ' .. tostring(err)) end
end)
local prefix = 'ptech_mediora_logistics:points:'
lib.callback.register(prefix .. 'manageList', function(source)
  if not P.ready or not P.manager(source) then return { ok = false, error = '地点管理権限が必要です。' } end
  local points = {}
  for _, point in pairs(P.points) do
    points[#points + 1] = { id = point.id, label = point.label, grade = point.grade, weight = point.weight }
  end
  table.sort(points, function(a, b)
    if a.label == b.label then return a.id < b.id end
    return a.label < b.label
  end)
  return { ok = true, points = points }
end)
lib.callback.register(prefix .. 'teleport', function(source, id)
  if not P.ready or not P.manager(source) then return { ok = false, error = '地点管理権限が必要です。' } end
  local point = type(id) == 'string' and P.points[id]
  local ped = GetPlayerPed(source)
  if not point or ped == 0 then return { ok = false, error = '地点が削除されたか、移動できない状態です。' } end
  if GetVehiclePedIsIn(ped, false) ~= 0 then return { ok = false, error = '車両から降りてから移動してください。' } end
  -- クライアント指定の座標ではなく、登録済み地点へ本人だけを移動。
  local coords = point.coords
  SetEntityCoords(ped, coords.x, coords.y, coords.z + 1.0, false, false, false, false)
  return { ok = true, label = point.label, x = coords.x, y = coords.y, z = coords.z + 1.0 }
end)
lib.callback.register(prefix .. 'state', function(source, debug)
  if not P.ready then return { ok = false, error = '回収地点DBの準備中です。' } end
  daily()
  local data = player(source)
  if not data then return { ok = false } end
  local manager = P.manager(source)
  local day = P.day
  local rows = MySQL.query.await('SELECT point_id FROM mediora_logistics_claims WHERE day = ? AND citizenid = ?', { day, data.citizenid })
  if P.day ~= day or date() ~= day then return { ok = false, error = '回収日の更新中です。もう一度操作してください。' } end
  local claimed, points, counts = {}, {}, {}
  for _, row in ipairs(rows) do claimed[row.point_id] = true end
  for id, point in pairs(P.points) do
    counts[point.grade] = (counts[point.grade] or 0) + 1
    if (debug == true and manager) or (allowed(source) and P.active[id] and not claimed[id]) then
      -- 通常プレイヤーには抽選重みを公開しない。
      points[#points + 1] = { id = point.id, label = point.label, grade = point.grade,
        coords = point.coords, heading = point.heading, weight = manager and debug == true and point.weight or nil }
    end
  end
  return { ok = true, day = P.day, points = points, manager = manager, debug = debug == true and manager,
    counts = manager and counts or nil, dailyCounts = manager and Config.Procurement.dailyCounts or nil }
end)
local function discoverPoint(point, day)
  -- 条件付きUPDATEで同時発見も1日1回だけ減算する。未発見地点は減らさない。
  local changed = MySQL.update.await([[UPDATE mediora_logistics_points
    SET weight = GREATEST(?, weight - ?), last_discovered_day = ?
    WHERE id = ? AND deleted = 0 AND (last_discovered_day IS NULL OR last_discovered_day < ?)]],
    { Config.Procurement.minimumPointWeight, Config.Procurement.discoveryWeightPenalty, day, point.id, day })
  if changed == 1 then
    point.weight = tonumber(MySQL.scalar.await('SELECT weight FROM mediora_logistics_points WHERE id = ?', { point.id })) or point.weight
  end
end
lib.callback.register(prefix .. 'discover', function(source, ids)
  if not P.ready or not allowed(source) or type(ids) ~= 'table' or #ids > 50 then return { ok = false } end
  daily()
  local day, ped = P.day, GetPlayerPed(source)
  if ped == 0 then return { ok = false } end
  local coords, accepted = GetEntityCoords(ped), {}
  for _, id in ipairs(ids) do
    local point = type(id) == 'string' and P.points[id]
    if point and P.active[id] and #(coords - point.coords) <= Config.Procurement.discoveryDistance then
      discoverPoint(point, day)
      accepted[#accepted + 1] = id
    end
  end
  return { ok = true, day = day, accepted = accepted }
end)
lib.callback.register(prefix .. 'edit', function(source, request)
  if not P.ready or not P.manager(source) or type(request) ~= 'table' then return { ok = false, error = '地点管理権限が必要です。' } end
  local point = type(request.id) == 'string' and P.points[request.id]
  if request.action ~= 'create' and not point then return { ok = false, error = 'この地点は削除されています。一覧を開き直してください。' } end
  if request.action == 'delete' then
    MySQL.update.await('UPDATE mediora_logistics_points SET deleted = 1 WHERE id = ?', { point.id })
  elseif request.action == 'create' or request.action == 'update' then
    local grade, label = request.grade, request.label
    if type(grade) ~= 'number' or grade % 1 ~= 0 or grade < 1 or grade > 5
      or type(label) ~= 'string' or #label < 1 or #label > 100 then return { ok = false, error = '地点名と難易度を確認してください。' } end
    if request.action == 'create' then
      local ped = GetPlayerPed(source)
      if ped == 0 then return { ok = false, error = '現在位置を取得できません。キャラクターの読込後に再試行してください。' } end
      local coords = GetEntityCoords(ped)
      local id = ('placed_%s_%s_%s'):format(os.time(), source, math.random(100000, 999999))
      MySQL.insert.await('INSERT INTO mediora_logistics_points (id,label,grade,x,y,z,heading,weight) VALUES (?,?,?,?,?,?,?,?)',
        { id, label, grade, coords.x, coords.y, coords.z - 1.0, GetEntityHeading(ped), Config.Procurement.initialPointWeight })
    else
      MySQL.update.await('UPDATE mediora_logistics_points SET label = ?, grade = ? WHERE id = ?', { label, grade, point.id })
    end
  else return { ok = false } end
  loadPoints()
  TriggerClientEvent(prefix .. 'changed', -1)
  return { ok = true }
end)
lib.callback.register(prefix .. 'begin', function(source, id)
  if not P.ready or not allowed(source) or type(id) ~= 'string' then return { ok = false } end
  daily()
  local point = P.points[id]
  local data = player(source)
  if not point or not P.active[id] or not near(source, point) then return { ok = false } end
  local day = P.day
  discoverPoint(point, day)
  if MySQL.scalar.await('SELECT status FROM mediora_logistics_claims WHERE day=? AND citizenid=? AND point_id=?', { day, data.citizenid, id }) then
    return { ok = false, error = '本日回収済みです。' }
  end
  local current = player(source)
  if date() ~= day or not current or current.citizenid ~= data.citizenid or not allowed(source) or not near(source, point) then return { ok = false } end
  attempts[source] = { id = id, citizen = data.citizenid, day = day, started = GetGameTimer() }
  return { ok = true }
end)
function P.collect(source, id, grant)
  if not P.ready or not allowed(source) then return { ok = false } end
  daily()
  local data, attempt, point = player(source), attempts[source], P.points[id]
  if not attempt or not point or attempt.id ~= id or attempt.day ~= P.day or attempt.citizen ~= data.citizenid
    or not P.active[id] or not near(source, point) or GetGameTimer() - attempt.started < Config.Procurement.collectDurationMs - 150 then
    return { ok = false, error = '回収をやり直してください。' }
  end
  if busy[data.citizenid] then return { ok = false } end
  local claimDay = P.day
  busy[data.citizenid], attempts[source] = true, nil
  local ok, result = pcall(function()
    local inserted = MySQL.update.await([[INSERT IGNORE INTO mediora_logistics_claims (day,citizenid,point_id,status)
      VALUES (?,?,?,'granting')]], { claimDay, data.citizenid, id })
    if inserted ~= 1 then return { ok = false, error = '本日回収済みです。' } end
    local current = player(source)
    if not current or current.citizenid ~= data.citizenid then return { ok = false } end
    local granted, grantError = grant(point.grade)
    if not granted then
      MySQL.update.await('DELETE FROM mediora_logistics_claims WHERE day=? AND citizenid=? AND point_id=?', { claimDay, data.citizenid, id })
      return { ok = false, error = grantError or '箱を取得できません。設定またはインベントリの空きを確認してください。' }
    end
    MySQL.update.await("UPDATE mediora_logistics_claims SET status='claimed' WHERE day=? AND citizenid=? AND point_id=?", { claimDay, data.citizenid, id })
    return { ok = true }
  end)
  busy[data.citizenid] = nil
  if not ok then print('[mediora logistics] claim requires review: ' .. tostring(result)) end
  return ok and result or { ok = false, error = '回収結果を確認できません。管理者へ連絡してください。' }
end
AddEventHandler('playerDropped', function() attempts[source] = nil end)
