-- 認可済みのピック成功処理からのみ呼ぶ。クライアントの再表示要求イベントは公開しない。
local prefix = GetCurrentResourceName() .. ':pickupRecovery:'
function IsEMSPickupActor(src)
  local ok, player = pcall(function() return exports.qbx_core:GetPlayer(src) end)
  local job = ok and player and player.PlayerData and player.PlayerData.job
  return job and Config.PickupRecovery.Jobs[job.name] == true
    and (not Config.PickupRecovery.RequireDuty or job.onduty == true) or false
end
function RefreshPickupTarget(actor, target)
  if not IsEMSPickupActor(actor) then return false end
  local actorPed, targetPed = GetPlayerPed(actor), GetPlayerPed(target)
  if actorPed == 0 or targetPed == 0 then return false end
  local bucket = GetPlayerRoutingBucket(actor)
  if bucket ~= GetPlayerRoutingBucket(target) then return false end
  local origin, destination = GetEntityCoords(actorPed), GetEntityCoords(targetPed)
  for _, value in ipairs(GetPlayers()) do
    local viewer = tonumber(value)
    if viewer and GetPlayerRoutingBucket(viewer) == bucket then
      local ped = GetPlayerPed(viewer)
      if ped ~= 0 then
        local position = GetEntityCoords(ped)
        if viewer == actor or viewer == target
          or #(position - origin) <= Config.PickupRecovery.ObserverRange
          or #(position - destination) <= Config.PickupRecovery.ObserverRange then
          TriggerClientEvent(prefix .. 'refresh', viewer, target)
        end
      end
    end
  end
  return true
end
