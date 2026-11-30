local event = 'ptech_mediora_rescue:pickupTest:'
local sessions = {}
local downSince = {}

local function release(src, session, arrived)
    if sessions[src] ~= session then return false end
    sessions[src] = nil
    if GetPlayerRoutingBucket(src) ~= session.privateBucket then return false end
    local ped = GetPlayerPed(src)
    local player = exports.qbx_core:GetPlayer(src)
    local samePed = ped == session.ped and DoesEntityExist(ped)
        and player and player.PlayerData.citizenid == session.citizenid
    if samePed then
        local position = arrived and Config.Hospital.Entrance or session.origin
        SetEntityCoords(ped, position.x, position.y, position.z, false, false, false, false)
    end
    SetPlayerRoutingBucket(src, session.originBucket)
    local down = downSince[src]
    if arrived and samePed and down and down.ped == ped and down.citizenid == session.citizenid then
        down.reviveReady = session.automatic == true
        down.arrivalBucket = session.originBucket
        down.transported = true -- ダウンしたまま病院にいても自動で再搬送しない。手動搬送の成功も含む。
    end
    return samePed
end

local function isDown(src, ped, data)
    local dead = Player(src).state.dead
    local metadata = data and data.metadata or {}
    return GetEntityHealth(ped) <= 0 or dead == true or dead == 1 or dead == 2
        or dead == 'dead' or dead == 'laststand' or metadata.isdead == true or metadata.inlaststand == true
end

-- クライアントの要請時刻ではなく、サーバーが観測した継続ダウン時間を使う。
local function trackDown(src)
    local ped = GetPlayerPed(src)
    local player = exports.qbx_core:GetPlayer(src)
    local data = player and player.PlayerData
    if not data or ped == 0 or not DoesEntityExist(ped) or not isDown(src, ped, data) then
        downSince[src] = nil
        return nil
    end
    local now = GetGameTimer()
    local down = downSince[src]
    if not down or down.ped ~= ped or down.citizenid ~= data.citizenid then
        down = { ped = ped, citizenid = data.citizenid, started = now }
        downSince[src] = down
    end
    return down, data
end

local function status(src)
    local down, data = trackDown(src)
    if not down then return { enabled = false, autoReady = false } end
    local now = GetGameTimer()
    local isPd = false
    for _, job in ipairs(Config.AllowedJobs) do
        if data.job and data.job.name == job then isPd = true; break end
    end
    local enabled, duration = exports.ptech_mediora_core:getRescueSettings(isPd)
    local auto = Config.AutoRescue
    local autoRemaining = auto and auto.Enabled and math.max(0, auto.DelayMinutes * 60000 - (now - down.started)) or nil
    return {
        enabled = enabled, duration = duration, remaining = math.max(0, duration - (now - down.started)),
        autoRemaining = autoRemaining,
        autoReady = autoRemaining == 0 and not down.transported and not sessions[src]
            and now >= (down.nextAutoAt or 0),
    }
end

lib.callback.register(event .. 'status', status)

CreateThread(function()
    while true do
        for _, id in ipairs(GetPlayers()) do
            trackDown(tonumber(id)) -- 手動利用不可の市民も計測。蘇生・キャラ変更・ped変更はリセット。
        end
        Wait(250)
    end
end)

lib.callback.register(event .. 'begin', function(src, request, automatic)
    if type(request) ~= 'number' or sessions[src] then return false end
    local ped = GetPlayerPed(src)
    local eligibility = status(src)
    if automatic == true then
        if not eligibility.autoReady then return false end -- クライアントだけで40分制限を飛ばせない。
    elseif not eligibility.enabled or eligibility.remaining > 0 then
        return false
    end
    local originBucket = GetPlayerRoutingBucket(src)
    local privateBucket = Config.TransportBucketBase + src
    for _, id in ipairs(GetPlayers()) do
        if GetPlayerRoutingBucket(tonumber(id)) == privateBucket then return false end
    end
    local session = {
        request = request, ped = ped, origin = GetEntityCoords(ped),
        automatic = automatic == true,
        citizenid = downSince[src].citizenid,
        originBucket = originBucket, privateBucket = privateBucket,
    }
    sessions[src] = session
    if automatic == true then downSince[src].nextAutoAt = GetGameTimer() + Config.AutoRescue.RetrySeconds * 1000 end
    SetRoutingBucketPopulationEnabled(privateBucket, false)
    SetPlayerRoutingBucket(src, privateBucket)
    SetTimeout(Config.PreparationTimeout + math.ceil(Config.Helicopter.TestDuration * 1000), function()
        release(src, session, false)
    end)
    return true
end)

lib.callback.register(event .. 'finish', function(src, request)
    local session = sessions[src]
    local player = exports.qbx_core:GetPlayer(src)
    if not session or session.request ~= request or GetPlayerPed(src) ~= session.ped
        or not player or player.PlayerData.citizenid ~= session.citizenid
        or not isDown(src, session.ped, player.PlayerData) then return false end
    local arrived = release(src, session, true)
    if not arrived then return false end
    local isPd = false
    for _, job in ipairs(Config.AllowedJobs) do
        if player.PlayerData.job and player.PlayerData.job.name == job then isPd = true; break end
    end
    -- PDの到着時、同じワールドで勤務中のEMS全員に標準通知する。
    if isPd then
        for _, id in ipairs(GetPlayers()) do
            local target = tonumber(id)
            local ems = exports.qbx_core:GetPlayer(target)
            local job = ems and ems.PlayerData.job
            if job and job.name == Config.EMSJob and job.onduty == true
                and GetPlayerRoutingBucket(target) == session.originBucket then
                TriggerClientEvent(event .. 'arrivalNotice', target)
            end
        end
    end
    return true
end)

-- 自動搬送で到着した本人だけが、その場で無料蘇生できる。
local function reviveCandidate(src)
    local down = trackDown(src)
    if not down or not down.reviveReady or down.reviving or sessions[src]
        or GetPlayerRoutingBucket(src) ~= down.arrivalBucket then return nil end
    local here, arrival = GetEntityCoords(down.ped), Config.Hospital.Entrance
    if #(here - vector3(arrival.x, arrival.y, arrival.z)) > 5.0 then return nil end
    return down
end

lib.callback.register(event .. 'revive', function(src)
    local down = reviveCandidate(src)
    if not down then return false end
    if GetResourceState('wasabi_ambulance') ~= 'started' then return false end
    down.reviving, down.reviveReady = true, false
    local ok, result = pcall(function() return exports.wasabi_ambulance:RevivePlayer(src) end)
    if not ok or result == false then
        down.reviving, down.reviveReady = nil, true
        return false
    end
    return true
end)

RegisterNetEvent(event .. 'cleanup', function(request)
    local src = source
    local session = sessions[src]
    if session and session.request == request then release(src, session, false) end
end)

AddEventHandler('playerDropped', function()
    sessions[source] = nil
    downSince[source] = nil
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for src, session in pairs(sessions) do release(src, session, false) end
end)

print('[rescue_pickup] SERVER_READY build=local-transport-v1')
