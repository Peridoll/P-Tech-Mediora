MedioraHelicam = {}
local H = MedioraHelicam

function H.copy(value)
  if type(value) ~= 'table' then return value end
  local result = {}
  for key, item in pairs(value) do result[key] = H.copy(item) end
  return result
end

function H.merge(base, patch)
  local result = H.copy(base)
  for key, value in pairs(patch or {}) do
    if type(value) == 'table' and type(result[key]) == 'table' then
      result[key] = H.merge(result[key], value)
    else
      result[key] = H.copy(value)
    end
  end
  return result
end

local numeric = {
  pitchMin = { -89, 45 }, pitchMax = { -89, 45 },
  yawMin = { -180, 180 }, yawMax = { -180, 180 },
  initialPitch = { -89, 45 }, initialYaw = { -180, 180 },
  fovMin = { 5, 120 }, fovMax = { 5, 120 }, fovStart = { 5, 120 },
  panSpeed = { 0.1, 20 }, zoomStep = { 0.1, 30 },
}

function H.number(value, minimum, maximum)
  return type(value) == 'number' and value == value
    and value >= minimum and value <= maximum
end

-- 部分上書きは未指定値を追加しない。不正な項目は黙って捨てず拒否する。
function H.validateCamera(patch, base)
  if type(patch) ~= 'table' then return nil, '機体設定の形式が不正です' end
  local clean = {}
  for key, value in pairs(patch) do
    if key == 'enabled' then
      if type(value) ~= 'boolean' then return nil, '搭載有無が不正です' end
      clean.enabled = value
    elseif key == 'offset' then
      if type(value) ~= 'table' then return nil, '取付位置が不正です' end
      clean.offset = {}
      for axis, amount in pairs(value) do
        if (axis ~= 'x' and axis ~= 'y' and axis ~= 'z') or not H.number(amount, -20, 20) then
          return nil, '取付位置は各軸-20～20mで指定してください'
        end
        clean.offset[axis] = amount
      end
    elseif numeric[key] then
      if not H.number(value, numeric[key][1], numeric[key][2]) then return nil, key .. 'の範囲が不正です' end
      clean[key] = value
    else
      return nil, '未対応の機体設定です: ' .. tostring(key)
    end
  end
  local merged = H.merge(base or Config.Helicam.Defaults, clean)
  if merged.pitchMin >= merged.pitchMax or merged.yawMin >= merged.yawMax
    or merged.fovMin >= merged.fovMax then return nil, '最小値は最大値より小さくしてください' end
  if not H.number(merged.initialPitch, merged.pitchMin, merged.pitchMax)
    or not H.number(merged.initialYaw, merged.yawMin, merged.yawMax)
    or not H.number(merged.fovStart, merged.fovMin, merged.fovMax) then
    return nil, '起動時の値は可動・ズーム範囲内にしてください'
  end
  return clean
end

function H.validateJobs(jobs)
  if type(jobs) ~= 'table' or #jobs < 1 or #jobs > 20 then return nil end
  local clean, seen, count = {}, {}, 0
  for key, value in pairs(jobs) do
    count = count + 1
    if type(key) ~= 'number' or key % 1 ~= 0 or key < 1 or key > #jobs
      or type(value) ~= 'string' or #value < 1 or #value > 48
      or not value:match('^[%w_%-]+$') or seen[value] then return nil end
    clean[key], seen[value] = value, true
  end
  return count == #jobs and clean or nil
end

local keyboard = {
  BACK = 8, TAB = 9, RETURN = 13, SPACE = 32,
  PAGEUP = 33, PAGEDOWN = 34, END = 35, HOME = 36,
  LEFT = 37, UP = 38, RIGHT = 39, DOWN = 40, INSERT = 45, DELETE = 46,
  LSHIFT = 160, RSHIFT = 161, LCONTROL = 162, RCONTROL = 163,
  LMENU = 164, RMENU = 165,
}
for key = 48, 57 do keyboard[string.char(key)] = key end
for key = 65, 90 do keyboard[string.char(key)] = key end
for number = 1, 12 do keyboard['F' .. number] = 111 + number end
for number = 0, 9 do keyboard['NUMPAD' .. number] = 96 + number end
H.Keyboard = keyboard
H.MouseControls = { MOUSE_LEFT = 24, MOUSE_RIGHT = 25 }
H.WheelControls = { IOM_WHEEL_UP = 241, IOM_WHEEL_DOWN = 242 }
H.Actions = { 'toggle', 'vision', 'zoomIn', 'zoomOut' }
H.Labels = { toggle = 'カメラ起動・終了', vision = '映像モード切替', zoomIn = '拡大', zoomOut = '縮小' }

function H.validateKeys(value)
  if type(value) ~= 'table' then return nil, 'キー設定の形式が不正です' end
  local result, used = {}, {}
  for key in pairs(value) do
    if not H.Labels[key] then return nil, '未対応の操作です' end
  end
  for _, action in ipairs(H.Actions) do
    local item = value[action]
    if type(item) ~= 'table' or type(item.mapper) ~= 'string' or type(item.key) ~= 'string' then
      return nil, 'すべての操作にキーを指定してください'
    end
    for key in pairs(item) do
      if key ~= 'mapper' and key ~= 'key' then return nil, 'キー設定に未対応の項目があります' end
    end
    local mapper, key = item.mapper:lower(), item.key:upper()
    local unbound = key == '' and (mapper == 'keyboard' or mapper == 'mouse_button' or mapper == 'mouse_wheel')
    local supported = unbound or mapper == 'keyboard' and H.Keyboard[key]
      or mapper == 'mouse_button' and H.MouseControls[key]
      or mapper == 'mouse_wheel' and H.WheelControls[key]
    if not supported then return nil, 'このキー・マウス入力には対応していません' end
    local identity = mapper .. ':' .. key
    if not unbound and used[identity] then return nil, '同じキーを複数の操作へ割り当てることはできません' end
    if not unbound then used[identity] = true end
    result[action] = { mapper = mapper, key = key }
  end
  return result
end

-- 座標だけで投影する。クライアントに対象PEDが読み込まれていなくても利用できる。
function H.projectPoint(point, camera, rotation, fov, aspect)
  local pitch, yaw, roll = math.rad(rotation.x), math.rad(rotation.z), math.rad(rotation.y)
  local sp, cp, sy, cy = math.sin(pitch), math.cos(pitch), math.sin(yaw), math.cos(yaw)
  local dx, dy, dz = point.x - camera.x, point.y - camera.y, point.z - camera.z
  local depth = dx * -sy * cp + dy * cy * cp + dz * sp
  if depth <= 0.1 then return nil end
  local right = dx * cy + dy * sy
  local up = dx * sy * sp - dy * cy * sp + dz * cp
  local horizontal = right * math.cos(roll) + up * math.sin(roll)
  local vertical = up * math.cos(roll) - right * math.sin(roll)
  local tangent = math.tan(math.rad(fov / 2))
  local x, y = 0.5 + horizontal / (2 * depth * tangent * aspect), 0.5 - vertical / (2 * depth * tangent)
  if x < 0 or x > 1 or y < 0 or y > 1 then return nil end
  return { x = x, y = y, size = math.max(0.8, math.min(4.5, 55 / (depth * tangent))) }
end

-- 手編集する周期・件数の誤設定でサーバーを過負荷にしない。
do
  local scan = Config.Helicam.Scan
  if not H.number(scan.UpdateMs, 100, 5000) or not H.number(scan.MaxTargets, 1, 128)
    or scan.MaxTargets % 1 ~= 0 or not H.number(scan.HelicamRange, 1, 10000)
    or not H.number(scan.HelmetRange, 1, 10000) or not H.number(scan.StaleMs, 250, 10000) then
    print('[Mediora HeriCam] Scan設定が不正です。人物探索を無効化しました。')
    scan.Enabled, scan.UpdateMs, scan.MaxTargets = false, 1000, 0
  end
end
