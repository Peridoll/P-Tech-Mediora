-- EMSピック時の表示修復。PEDの再生成・蘇生・体力変更は行わない。
local prefix = GetCurrentResourceName() .. ':pickupRecovery:'
function IsEMSPickupActor()
  local ok, data = pcall(function() return exports.qbx_core:GetPlayerData() end)
  local job = ok and data and data.job
  return job and Config.PickupRecovery.Jobs[job.name] == true
    and (not Config.PickupRecovery.RequireDuty or job.onduty == true) or false
end
function RepairPickupPed(ped)
  if not ped or ped == 0 or not DoesEntityExist(ped) then return end
  ResetEntityAlpha(ped)
  SetEntityVisible(ped, true, false)
  if ped == PlayerPedId() then NetworkSetEntityInvisibleToNetwork(ped, false) end
end
RegisterNetEvent(prefix .. 'refresh', function(target)
  if type(target) ~= 'number' then return end
  -- 降車・接続・PEDのストリーミングより通知が先行する場合も短時間再取得する。
  for _, delay in ipairs({0, 250, 750, 1500}) do
    SetTimeout(delay, function()
      local index = GetPlayerFromServerId(target)
      if index ~= -1 then RepairPickupPed(GetPlayerPed(index)) end
    end)
  end
end)
