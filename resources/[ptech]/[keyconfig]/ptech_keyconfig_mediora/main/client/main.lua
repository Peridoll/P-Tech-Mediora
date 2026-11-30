local core, target = Config.CoreResource, Config.HericamResource
local owner = GetCurrentResourceName()
local id = 'mediora.helicam'
local prefix = target .. ':helicam:'
local attached, lastError = false, nil
local labels = {
  toggle = 'カメラ起動・終了', vision = '映像モード切替', zoomIn = '拡大', zoomOut = '縮小',
}

local function available()
  return GetResourceState(core) == 'started' and GetResourceState(target) == 'started'
end

local function callTarget(method, request)
  if not available() then return { error = 'ヘリカメラまたはキー設定本体が停止しています。' } end
  local ok, data = pcall(function() return exports[target][method](nil, request) end)
  if not ok or type(data) ~= 'table' then return { error = 'ヘリカメラとの接続に失敗しました。' } end
  if not data.error then data.title, data.labels = Config.Title, labels end
  return data
end

local function detach()
  attached = false
  if GetResourceState(core) == 'started' then
    pcall(function() exports[core]:unregisterProvider(id) end)
  end
end

local function attach(force)
  if (attached and not force) or not available() then return end
  if not attached then
    local ok, result = pcall(function() return exports[core]:registerProvider(id, Config.Title) end)
    if not ok or type(result) ~= 'table' or result.ok ~= true then
      local message = type(result) == 'table' and result.error or '共通Coreへの登録に失敗しました。'
      if message ~= lastError then print('[P-Tech KeyConfig Mediora] ' .. message); lastError = message end
      return
    end
  end
  local data = callTarget('helicamAttachKeyConfig', 1)
  if data.error then
    if data.error ~= lastError then print('[P-Tech KeyConfig Mediora] ' .. data.error); lastError = data.error end
    detach()
    return
  end
  attached, lastError = true, nil
end

exports('getKeyConfig', function(requestId)
  if GetInvokingResource() ~= core or requestId ~= id or not attached then
    return { error = 'キー設定との接続がありません。' }
  end
  return callTarget('helicamGetKeyConfig')
end)

exports('setKeyConfig', function(requestId, request)
  if GetInvokingResource() ~= core or requestId ~= id or not attached then
    return { error = 'キー設定との接続がありません。' }
  end
  -- 保存先・入力検証・revision判定は機能側のAPIを使用します。
  return callTarget('helicamSetKeyConfig', request)
end)

-- 機能側が再接続を要求した場合は、接続済みでも再ハンドシェイクします。
AddEventHandler(prefix .. 'keyconfigOffer', function() attach(true) end)
AddEventHandler(prefix .. 'keysChanged', function()
  if attached and available() then exports[core]:notifyChanged(id) end
end)
AddEventHandler('onClientResourceStart', function(started)
  if started == owner or started == core or started == target then attach() end
end)
AddEventHandler('onClientResourceStop', function(stopped)
  if stopped == core or stopped == target then detach() end
end)

CreateThread(function()
  while true do
    attach()
    Wait(Config.RetryMs)
  end
end)
