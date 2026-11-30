local C, H = Config.Helicam, MedioraHelicam
local prefix = 'ptech_mediora_vehicle_hericam:helicam:'
local owner = GetCurrentResourceName()
local kvp = 'helicam:personalKeys:v1'
local keys, revision = H.copy(C.Keys), 0
local mode, registered, generation = 'initializing', false, 0
local down = {}
local adapter = C.KeyConfig

local function suppressHeldKeys()
  down = {}
  for _, name in ipairs(H.Actions) do down[name] = true end
end

do
  local raw = GetResourceKvpString(kvp)
  if raw then
    local ok, data = pcall(json.decode, raw)
    local clean = ok and type(data) == 'table' and H.validateKeys(data.keys)
    if clean and H.number(data.revision, 0, 2147483647) then keys, revision = clean, data.revision
    else print('[Mediora HeriCam] 個人キー設定が不正です。初期値で操作します。') end
  end
end

local function resourcesAvailable()
  return GetResourceState(adapter.CoreResource) == 'started'
    and GetResourceState(adapter.BridgeResource) == 'started'
end

local function permitted()
  return GetInvokingResource() == adapter.BridgeResource and resourcesAvailable()
end

local function usableInput()
  return not IsPauseMenuActive() and not IsNuiFocused() and not IsPlayerSwitchInProgress()
end

local function action(name)
  if usableInput() and H.Client then H.Client.action(name) end
end

local function standard()
  mode, down = 'standard', {}
  if registered or not (C.Enabled or C.Helmet.Enabled) then return end
  registered = true
  for _, name in ipairs(H.Actions) do
    local command = '+mediora_helicam_' .. name
    RegisterCommand(command, function()
      if mode == 'standard' then action(name) end
    end, false)
    RegisterCommand('-mediora_helicam_' .. name, function() end, false)
    -- 標準キーの初期値はconfigを使用。専用キーコンの保存値を初期割当に流用しない。
    RegisterKeyMapping(command, C.KeyMappingTitle .. ': ' .. H.Labels[name], C.Keys[name].mapper, C.Keys[name].key)
  end
end

local function descriptor()
  return {
    protocol = 1, resource = owner, feature = 'helicam', title = C.KeyMappingTitle,
    revision = revision, mode = mode, keys = H.copy(keys), defaults = H.copy(C.Keys),
    actions = H.copy(H.Actions), labels = H.copy(H.Labels),
  }
end

-- これはHeriCam側が公開する接口。キーコン側の未確認exportを仮定して呼ばない。
exports('helicamGetKeyConfig', function() return descriptor() end)
exports('helicamAttachKeyConfig', function(protocol)
  if not permitted() or protocol ~= 1 then return { error = '連携元かプロトコルが不正です' } end
  if type(IsRawKeyDown) ~= 'function' or not pcall(IsRawKeyDown, 69) then
    return { error = 'このFiveMクライアントは独自キー入力に必要なIsRawKeyDownに対応していません' }
  end
  generation, mode, down = generation + 1, 'dedicated', {}
  suppressHeldKeys()
  return descriptor()
end)

exports('helicamSetKeyConfig', function(request)
  if not permitted() or mode ~= 'dedicated' then return { error = '専用キーコンとの接続がありません' } end
  if type(request) ~= 'table' or request.revision ~= revision then
    return { error = 'キー設定が更新されています。再取得してください' }
  end
  local clean, why = H.validateKeys(request.reset and C.Keys or request.keys)
  if not clean then return { error = why } end
  local encoded = json.encode({ revision = revision + 1, keys = clean })
  local ok = pcall(function()
    SetResourceKvp(kvp, encoded)
    if GetResourceKvpString(kvp) ~= encoded then error('キー設定を保存できません') end
  end)
  if not ok then return { error = 'キー設定を保存できませんでした' } end
  keys, revision, down = clean, revision + 1, {}
  suppressHeldKeys()
  TriggerEvent(prefix .. 'keysChanged', descriptor())
  return descriptor()
end)

local function offer()
  if resourcesAvailable() then
    TriggerEvent(prefix .. 'keyconfigOffer', descriptor())
  end
end

local function awaitProvider()
  generation = generation + 1
  local attempt = generation
  -- リロード中も既存の入力方式と個人設定を維持する。
  offer()
  SetTimeout(250, function() if attempt == generation then offer() end end)
  SetTimeout(1000, function() if attempt == generation then offer() end end)
  SetTimeout(adapter.RecoveryMs, function()
    if attempt ~= generation then return end
    offer()
    if attempt == generation then standard() end
  end)
end

AddEventHandler('onClientResourceStart', function(resource)
  if resource == owner then
    if not (C.Enabled or C.Helmet.Enabled) then return end
    if GetResourceState(adapter.CoreResource) == 'missing'
      or GetResourceState(adapter.BridgeResource) == 'missing' then standard()
    else awaitProvider() end
  elseif resource == adapter.CoreResource or resource == adapter.BridgeResource then awaitProvider() end
end)
AddEventHandler('onClientResourceStop', function(resource)
  if resource == adapter.CoreResource or resource == adapter.BridgeResource then awaitProvider() end
end)

function H.keyMode() return mode end
function H.keyLabels()
  local result = {}
  for _, name in ipairs(H.Actions) do
    if mode == 'standard' then
      -- 標準画面の現在の割当はエンジンが管理するため、固定キー名で誤案内しない。
      result[name] = 'FiveM設定'
    else result[name] = keys[name].key ~= '' and keys[name].key or '未設定' end
  end
  return result
end

-- 専用モードでも入力処理の所有者はHeriCam。キーコン停止で操作が途切れない。
CreateThread(function()
  while true do
    if (mode == 'dedicated') and H.Client and (H.Client.inHelicopter() or (H.Helmet and H.Helmet.isActive())) then
      Wait(0)
      -- Wait中のフォールバック後は、このフレームの独自入力を実行しない。
      if mode ~= 'dedicated' then down = {}
      elseif usableInput() then
        for _, name in ipairs(H.Actions) do
          local binding, pressed = keys[name], false
          if binding.key == '' then pressed = false
          elseif binding.mapper == 'keyboard' then pressed = IsRawKeyDown(H.Keyboard[binding.key])
          elseif binding.mapper == 'mouse_button' then
            pressed = IsDisabledControlPressed(0, H.MouseControls[binding.key])
          else pressed = IsDisabledControlJustPressed(0, H.WheelControls[binding.key]) end
          if pressed and (binding.mapper == 'mouse_wheel' or not down[name]) then action(name) end
          down[name] = pressed
        end
      else
        -- フォーカス中に押したキーを閉じた瞬間に誤発火させない。
        for _, name in ipairs(H.Actions) do
          local binding = keys[name]
          if binding.key == '' then down[name] = false
          elseif binding.mapper == 'keyboard' then down[name] = IsRawKeyDown(H.Keyboard[binding.key])
          elseif binding.mapper == 'mouse_button' then
            down[name] = IsDisabledControlPressed(0, H.MouseControls[binding.key])
          else down[name] = true end
        end
      end
    else down = {}; Wait(200) end
  end
end)
