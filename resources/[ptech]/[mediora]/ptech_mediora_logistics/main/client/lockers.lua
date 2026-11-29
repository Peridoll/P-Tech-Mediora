local prefix = 'ptech_mediora_logistics:lockers:'
local zone
local function notify(result, fallback)
  lib.notify({ description = result and result.error or fallback, type = result and result.ok and 'success' or 'error' })
end
local function refresh()
  if zone then exports.ox_target:removeZone(zone); zone = nil end
  local result = lib.callback.await(prefix .. 'state', false)
  if not result or not result.ok or not result.location then return end
  local coords = result.location
  local groups
  if next(Config.AllowedJobs or {}) then
    groups = {}; for job, enabled in pairs(Config.AllowedJobs) do if enabled then groups[job] = 0 end end
  end
  zone = exports.ox_target:addSphereZone({ coords = vector3(coords.x, coords.y, coords.z), radius = 0.8, options = {
    { name = 'mediora_personal_stash', label = 'スタッシュを開く', icon = 'fa-solid fa-box', distance = Config.PersonalLocker.interactDistance,
      groups = groups,
      onSelect = function()
        local opened = lib.callback.await(prefix .. 'stash', false)
        if not opened or not opened.ok then notify(opened, 'ロッカーを開けませんでした。'); return end
        exports.ox_inventory:openInventory('stash', { id = opened.stash, owner = opened.owner })
      end },
    { name = 'mediora_receive_supplies', label = '物資を受け取る', icon = 'fa-solid fa-truck', distance = Config.PersonalLocker.interactDistance, groups = groups,
      onSelect = function()
        local result = lib.callback.await('ptech_mediora_logistics:orders:receiveAll', false)
        notify(result, result and result.message or '物資を受け取れませんでした。')
      end },
  } })
end
RegisterNetEvent(prefix .. 'changed', refresh)
CreateThread(refresh)
AddEventHandler('onResourceStop', function(resource)
  if resource == GetCurrentResourceName() and zone then exports.ox_target:removeZone(zone) end
end)
exports('openLockerManagement', function()
  local result = lib.callback.await(prefix .. 'state', false)
  if not result or not result.admin then notify(nil, '管理者権限が必要です。'); return end
  lib.registerContext({ id = 'mediora-locker-management', title = '個人ロッカーの設定', options = {
    { title = '現在地に設定', description = '全EMSが利用する個人ロッカーのターゲットをこの場所へ設定します。', onSelect = function()
      local saved = lib.callback.await(prefix .. 'save', false, 'place')
      notify(saved, '個人ロッカーの場所を保存しました。')
    end },
    { title = '設置を解除', disabled = not result.location, description = '個人スタッシュの中身は保持します。', onSelect = function()
      if lib.alertDialog({ header = '設置を解除', content = '個人ロッカーのターゲットを解除しますか？', cancel = true }) ~= 'confirm' then return end
      local saved = lib.callback.await(prefix .. 'save', false, 'remove')
      notify(saved, '設置を解除しました。')
    end },
  } })
  lib.showContext('mediora-locker-management')
end)
