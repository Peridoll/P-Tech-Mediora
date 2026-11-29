local currentResource = GetCurrentResourceName()
local locks = {}
local dutySessions = {}

local function log(message)
    print(('[%s] %s'):format(currentResource, message))
end

-- DB準備完了までは既存APIからの読み書きを止める。初期化失敗時は30秒後に再試行する。
local databaseReady = false
local function initializeDatabase()
    local ok, err = pcall(function()
        local schema = assert(LoadResourceFile(currentResource, 'install/schema.sql'), 'install/schema.sql missing')
        schema = schema:gsub('%-%-[^\n]*', '')
        local statements = 0
        for statement in schema:gmatch('([^;]+);') do
            local tableName = assert(statement:match('CREATE TABLE IF NOT EXISTS `([a-z_]+)`'), 'unexpected schema statement')
            local exists = MySQL.scalar.await(
                'SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = DATABASE() AND table_name = ?',
                { tableName }
            )
            if tonumber(exists) == 0 then MySQL.query.await(statement) end
            statements = statements + 1
        end
        assert(statements == 9, 'expected nine Core tables')
        local jobColumn = MySQL.scalar.await(
            "SELECT COUNT(*) FROM information_schema.columns WHERE table_schema = DATABASE() AND table_name = 'ptech_mediora_core_activity_log' AND column_name = 'job'")
        if tonumber(jobColumn) == 0 then
            MySQL.query.await("ALTER TABLE ptech_mediora_core_activity_log ADD COLUMN job VARCHAR(50) NOT NULL DEFAULT ''")
        end
        local metricColumn=MySQL.scalar.await("SELECT COUNT(*) FROM information_schema.columns WHERE table_schema=DATABASE() AND table_name='ptech_mediora_core_expenses' AND column_name='metric'")
        if tonumber(metricColumn)==0 then
            MySQL.query.await("ALTER TABLE ptech_mediora_core_expenses ADD COLUMN metric VARCHAR(64) NOT NULL DEFAULT ''")
        end
        -- 既存テーブルも、現在の保存・参照で使用する列を持つことを確認する。
        MySQL.query.await('SELECT citizenid, mp_balance, mp_earned, duty_seconds FROM ptech_mediora_core_accounts LIMIT 0')
        MySQL.query.await('SELECT id, citizenid, delta, balance_after, action, source_resource, reason, actor_citizenid, created_at FROM ptech_mediora_core_point_log LIMIT 0')
        MySQL.query.await('SELECT citizenid, metric_key, total FROM ptech_mediora_core_activity_stats LIMIT 0')
        MySQL.query.await('SELECT id, citizenid, job, metric_key, amount, source_resource, reason, created_at FROM ptech_mediora_core_activity_log LIMIT 0')
        MySQL.query.await('SELECT id,citizenid,job,amount,state,revision,history,metric FROM ptech_mediora_core_expenses LIMIT 0')
        MySQL.query.await('SELECT citizenid,job,started_at,ended_at,seconds FROM ptech_mediora_core_duty_log LIMIT 0')
        MySQL.query.await('SELECT id,job,started_at,ended_at,fixed_amount,pool,actor FROM ptech_mediora_core_bonus_batches LIMIT 0')
        MySQL.query.await('SELECT id,batch,citizenid,job,amount,state,points,fixed_amount,share,carry FROM ptech_mediora_core_bonus_awards LIMIT 0')
        MySQL.query.await('SELECT reference,citizenid,job,amount,stage FROM ptech_mediora_core_payouts LIMIT 0')
    end)
    databaseReady = ok
    if ok then
        log('Core database ready (9 tables)')
    else
        log(('Core database initialization failed; retrying in 30 seconds: %s'):format(tostring(err)))
        SetTimeout(30000, initializeDatabase)
    end
end
MySQL.ready(initializeDatabase)

local function notify(source, message, notifyType)
    if source == 0 then
        log(message)
        return
    end

    TriggerClientEvent('ox_lib:notify', source, {
        type = notifyType,
        description = message,
    })
end

local function getPlayer(source)
    if type(source) ~= 'number' or source < 1 then return nil end
    local ok, player = pcall(function()
        return exports.qbx_core:GetPlayer(source)
    end)
    return ok and player or nil
end

local function getCitizenId(source)
    local player = getPlayer(source)
    local data = player and player.PlayerData
    return data and data.citizenid or nil
end

local function getActorCitizenId(source)
    if type(source) ~= 'number' or source < 1 then return nil end
    return getCitizenId(source)
end

local function invokingResource(fallback)
    local resource = GetInvokingResource()
    if type(resource) == 'string' and resource ~= '' then return resource end
    return fallback or 'unknown'
end

local function validText(value, maxLength, allowEmpty)
    if type(value) ~= 'string' then return false end
    if not allowEmpty and value:match('^%s*$') then return false end
    return #value <= maxLength
end

local function acquireLock(key)
    local lock = locks[key]
    if not lock then
        locks[key] = { busy = true, queue = {} }
        return
    end

    local waiter = promise.new()
    lock.queue[#lock.queue + 1] = waiter
    Citizen.Await(waiter)
end

local function releaseLock(key)
    local lock = locks[key]
    if not lock then return end

    local nextWaiter = table.remove(lock.queue, 1)
    if nextWaiter then
        nextWaiter:resolve(true)
    else
        locks[key] = nil
    end
end

local function withCitizenLock(citizenid, callback)
    acquireLock(citizenid)
    local ok, first, second = xpcall(callback, debug.traceback)
    releaseLock(citizenid)
    if not ok then
        if type(first)=='table' and first.userMessage then return false,first.userMessage end
        log(('database operation failed for %s: %s'):format(citizenid, tostring(first)))
        return false, 'database_error'
    end
    return first, second
end

local function isInteger(value)
    return type(value) == 'number' and value == math.floor(value)
end

local function changePoints(source, amount, action, reason, actorSource, sourceResource)
    if not databaseReady then return false, 'database_not_ready' end
    if not isInteger(source) or source < 1 or not isInteger(amount) or amount == 0
        or math.abs(amount) > Config.Points.maxChangePerTransaction then
        return false, 'invalid_arguments'
    end
    if action ~= 'grant' and action ~= 'spend' then return false, 'invalid_action' end
    if action == 'grant' and amount < 0 then return false, 'invalid_amount' end
    if action == 'spend' and amount < 0 then return false, 'invalid_amount' end
    if not validText(reason, 255, false) then return false, 'invalid_reason' end

    local citizenid = getCitizenId(source)
    if not citizenid then return false, 'player_not_found' end

    local delta = action == 'grant' and amount or -amount
    local resourceName = sourceResource or invokingResource(action == 'grant' and 'work' or 'unknown')
    if not validText(resourceName, 64, false) then resourceName = 'unknown' end
    local actorCitizenid = getActorCitizenId(actorSource)

    return withCitizenLock(citizenid, function()
        local row = MySQL.single.await(
            'SELECT `mp_balance` FROM `ptech_mediora_core_accounts` WHERE `citizenid` = ?',
            { citizenid }
        )
        local currentBalance = row and tonumber(row.mp_balance) or 0
        if action == 'spend' and currentBalance < amount then
            return false, 'insufficient_points'
        end

        local newBalance = currentBalance + delta
        local earnedDelta = action == 'grant' and amount or 0
        local success = MySQL.transaction.await({
            {
                query = [[
                    INSERT INTO `ptech_mediora_core_accounts`
                        (`citizenid`, `mp_balance`, `mp_earned`)
                    VALUES (?, ?, ?)
                    ON DUPLICATE KEY UPDATE
                        `mp_balance` = `mp_balance` + VALUES(`mp_balance`),
                        `mp_earned` = `mp_earned` + VALUES(`mp_earned`)
                ]],
                values = { citizenid, delta, earnedDelta },
            },
            {
                query = [[
                    INSERT INTO `ptech_mediora_core_point_log`
                        (`citizenid`, `delta`, `balance_after`, `action`, `source_resource`, `reason`, `actor_citizenid`)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                ]],
                values = { citizenid, delta, newBalance, action, resourceName, reason, actorCitizenid },
            },
        })

        if not success then return false, 'database_error' end
        return true, newBalance
    end)
end

local function addPoints(source, amount, reason, actorSource)
    return changePoints(source, amount, 'grant', reason, actorSource, invokingResource('work'))
end

local function spendPoints(source, amount, reason)
    return changePoints(source, amount, 'spend', reason, nil, invokingResource('unknown'))
end

local function getPoints(source)
    if not databaseReady then return nil, 'database_not_ready' end
    local citizenid = getCitizenId(source)
    if not citizenid then return nil end
    local row = MySQL.single.await([[
        SELECT `mp_balance`, `mp_earned`
        FROM `ptech_mediora_core_accounts`
        WHERE `citizenid` = ?
    ]], { citizenid })

    local balance = row and tonumber(row.mp_balance) or 0
    local totalEarned = row and tonumber(row.mp_earned) or 0
    return {
        id = Config.Points.identifier,
        balance = balance,
        totalEarned = totalEarned,
        totalSpent = math.max(0, totalEarned - balance),
    }
end

local function getProfile(source)
    if not databaseReady then return nil, 'database_not_ready' end
    local citizenid = getCitizenId(source)
    if not citizenid then return nil end

    local account = MySQL.single.await([[
        SELECT `mp_balance`, `mp_earned`, `duty_seconds`
        FROM `ptech_mediora_core_accounts`
        WHERE `citizenid` = ?
    ]], { citizenid })
    local rows = MySQL.query.await([[
        SELECT `metric_key`, `total`
        FROM `ptech_mediora_core_activity_stats`
        WHERE `citizenid` = ?
    ]], { citizenid }) or {}

    local activities = {}
    for i = 1, #rows do
        activities[rows[i].metric_key] = tonumber(rows[i].total) or 0
    end

    local balance = account and tonumber(account.mp_balance) or 0
    local totalEarned = account and tonumber(account.mp_earned) or 0
    return {
        citizenid = citizenid,
        points = {
            id = Config.Points.identifier,
            balance = balance,
            totalEarned = totalEarned,
            totalSpent = math.max(0, totalEarned - balance),
        },
        dutySeconds = account and tonumber(account.duty_seconds) or 0,
        activities = activities,
    }
end

local function recordActivity(source, metricKey, amount, reason)
    if not databaseReady then return false, 'database_not_ready' end
    if not isInteger(source) or source < 1 then return false, 'invalid_source' end
    if type(metricKey) ~= 'string' or #metricKey < 1 or #metricKey > Config.ActivityTracking.maxKeyLength then
        return false, 'invalid_metric_key'
    end
    if not metricKey:match('^[a-z0-9_%-]+$') then return false, 'invalid_metric_key' end
    if type(amount) ~= 'number' or amount <= 0 or amount > Config.ActivityTracking.maxAmount then
        return false, 'invalid_amount'
    end
    if not validText(reason or '', 255, true) then return false, 'invalid_reason' end

    local citizenid = getCitizenId(source)
    if not citizenid then return false, 'player_not_found' end
    local resourceName = invokingResource('unknown')

    local success = MySQL.transaction.await({
        {
            query = [[
                INSERT INTO `ptech_mediora_core_activity_stats` (`citizenid`, `metric_key`, `total`)
                VALUES (?, ?, ?)
                ON DUPLICATE KEY UPDATE `total` = `total` + VALUES(`total`)
            ]],
            values = { citizenid, metricKey, amount },
        },
        {
            query = [[
                INSERT INTO `ptech_mediora_core_activity_log`
                    (`citizenid`, `metric_key`, `amount`, `source_resource`, `reason`, `job`)
                VALUES (?, ?, ?, ?, ?, ?)
            ]],
            values = { citizenid, metricKey, amount, resourceName, reason or '', (getPlayer(source).PlayerData.job or {}).name or '' },
        },
    })

    if not success then return false, 'database_error' end
    return true
end

local function getActivityTotal(source, metricKey)
    if not databaseReady then return nil, 'database_not_ready' end
    local citizenid = getCitizenId(source)
    if not citizenid or type(metricKey) ~= 'string' then return nil end
    local total = MySQL.scalar.await([[
        SELECT `total` FROM `ptech_mediora_core_activity_stats`
        WHERE `citizenid` = ? AND `metric_key` = ?
    ]], { citizenid, metricKey })
    return tonumber(total) or 0
end

local function getLeaderboard(metricKey, limit)
    if not databaseReady then return nil, 'database_not_ready' end
    if type(metricKey) ~= 'string' or #metricKey < 1 or #metricKey > Config.ActivityTracking.maxKeyLength
        or not metricKey:match('^[a-z0-9_%-]+$') then
        return nil, 'invalid_metric_key'
    end
    limit = tonumber(limit) or 10
    if not isInteger(limit) then return nil, 'invalid_limit' end
    limit = math.max(1, math.min(limit, 50))

    local rows
    if metricKey == 'duty_seconds' or metricKey == 'mp_earned' then
        rows = MySQL.query.await(([[
            SELECT `citizenid`, `%s` AS `total`
            FROM `ptech_mediora_core_accounts`
            WHERE `%s` > 0
            ORDER BY `%s` DESC, `citizenid` ASC
            LIMIT %d
        ]]):format(metricKey, metricKey, metricKey, limit))
    else
        rows = MySQL.query.await(([[
            SELECT `citizenid`, `total`
            FROM `ptech_mediora_core_activity_stats`
            WHERE `metric_key` = ?
            ORDER BY `total` DESC, `citizenid` ASC
            LIMIT %d
        ]]):format(limit), { metricKey })
    end

    return rows or {}
end

-- 勤務区間・累計・10分ごとのMPを同じトランザクションで保存する。
local function addDutySeconds(citizenid, seconds, job, startedAt, endedAt)
    if not citizenid or seconds <= 0 then return true end
    if not databaseReady then return false end
    return withCitizenLock(citizenid, function()
        local account = MySQL.single.await('SELECT duty_seconds, mp_balance FROM ptech_mediora_core_accounts WHERE citizenid = ?', { citizenid })
        local previous = account and tonumber(account.duty_seconds) or 0
        local points = math.floor((previous + seconds) / 600) - math.floor(previous / 600)
        local queries = {
            { query = [[INSERT INTO ptech_mediora_core_accounts (citizenid,duty_seconds,mp_balance,mp_earned) VALUES (?,?,?,?)
                ON DUPLICATE KEY UPDATE duty_seconds=duty_seconds+VALUES(duty_seconds),mp_balance=mp_balance+VALUES(mp_balance),mp_earned=mp_earned+VALUES(mp_earned)]],
                values = { citizenid, seconds, points, points } },
            { query = 'INSERT INTO ptech_mediora_core_duty_log (citizenid,job,started_at,ended_at,seconds) VALUES (?,?,?,?,?)',
                values = { citizenid, job, startedAt, endedAt, seconds } },
        }
        if points > 0 then queries[#queries+1] = {
            query = 'INSERT INTO ptech_mediora_core_point_log (citizenid,delta,balance_after,action,source_resource,reason) VALUES (?,?,?,?,?,?)',
            values = { citizenid, points, (account and tonumber(account.mp_balance) or 0)+points, 'grant', currentResource, '勤務10分ごとのMP' },
        } end
        return MySQL.transaction.await(queries) == true
    end)
end

local pendingDuty = {}
local function flushDuty(source, now)
    local session = dutySessions[source]
    if not session or session.saving then return end
    now = now or os.time()
    local seconds = math.max(0, now-session.lastSavedAt)
    session.saving = true
    if addDutySeconds(session.citizenid, seconds, session.jobName, session.lastSavedAt, now) then session.lastSavedAt = now end
    session.saving = false
end
local function closeDuty(source)
    local session = dutySessions[source]
    if not session then return end
    dutySessions[source] = nil
    -- 終了した区間も保存成功まで保持する（Coreプロセス停止を跨ぐ保証はない）。
    pendingDuty[#pendingDuty+1] = { session = session, endedAt = os.time() }
end

local function isTrackedDuty(job)
    return type(job) == 'table'
        and type(job.name) == 'string'
        and Config.DutyTracking.jobs[job.name] == true
        and job.onduty == true
end

local function syncDuty(source, jobOverride)
    local player = getPlayer(source)
    if not player or not player.PlayerData then
        closeDuty(source)
        return
    end

    local data = player.PlayerData
    local job = jobOverride or data.job
    local citizenid = data.citizenid
    local activeSession = dutySessions[source]
    local shouldTrack = citizenid and isTrackedDuty(job)

    if activeSession and (not shouldTrack or activeSession.citizenid ~= citizenid or activeSession.jobName ~= job.name) then
        closeDuty(source)
        activeSession = nil
    end

    if shouldTrack and not activeSession then
        dutySessions[source] = {
            citizenid = citizenid,
            jobName = job.name,
            lastSavedAt = os.time(),
        }
    end
end

local function saveDutyAll()
    local now = os.time()
    for source in pairs(dutySessions) do flushDuty(source, now) end
    for index = #pendingDuty, 1, -1 do
        local entry = pendingDuty[index]
        local session = entry.session
        if not session.saving then
            session.saving = true
            local saved = addDutySeconds(session.citizenid, math.max(0,entry.endedAt-session.lastSavedAt), session.jobName, session.lastSavedAt, entry.endedAt)
            session.saving = false
            if saved then table.remove(pendingDuty,index) end
        end
    end
end

exports('AddPoints', addPoints)
exports('SpendPoints', spendPoints)
exports('GetPoints', getPoints)
exports('GetProfile', getProfile)
exports('RecordActivity', recordActivity)
exports('GetActivityTotal', getActivityTotal)
exports('GetLeaderboard', getLeaderboard)

AddEventHandler('QBCore:Server:SetDuty', function(source, onDuty)
    local player = getPlayer(source)
    local job = player and player.PlayerData and player.PlayerData.job
    if job and type(onDuty) == 'boolean' then
        local updatedJob = {}
        for key, value in pairs(job) do updatedJob[key] = value end
        updatedJob.onduty = onDuty
        syncDuty(source, updatedJob)
        return
    end
    syncDuty(source)
end)

AddEventHandler('QBCore:Server:OnJobUpdate', function(source, job)
    syncDuty(source, job)
end)

AddEventHandler('qbx_core:server:onGroupUpdate', function(source, group, grade)
    if grade == nil and Config.DutyTracking.jobs[group] then syncDuty(source) end
end)

AddEventHandler('QBCore:Server:OnPlayerUnload', function(source)
    closeDuty(source)
end)

AddEventHandler('playerDropped', function()
    local source = source
    closeDuty(source)
end)

AddEventHandler('QBCore:Server:OnPlayerLoaded', function()
    syncDuty(source)
end)

AddEventHandler('onResourceStart', function(resourceName)
    if resourceName ~= currentResource then return end

    SetTimeout(1000, function()
        local logistics = 'ptech_mediora_logistics'
        local deadline = GetGameTimer() + 5000
        while GetResourceState(logistics) == 'stopping' and GetGameTimer() < deadline do
            Wait(100)
        end
        if GetResourceState(currentResource) ~= 'started' then return end
        local state = GetResourceState(logistics)
        if state == 'started' or state == 'starting' then return end
        if state ~= 'stopped' then
            log(('Logistics auto-start skipped (state=%s)'):format(state))
            return
        end
        if StartResource(logistics) then
            log('Logistics auto-started')
        else
            log('Logistics auto-start failed; check the server log')
        end
    end)
    CreateThread(function()
        Wait(1000)
        for _, source in ipairs(GetPlayers()) do
            syncDuty(tonumber(source))
        end
    end)
end)

AddEventHandler('onResourceStop', function(resourceName)
    if resourceName == currentResource then saveDutyAll() end
end)

CreateThread(function()
    while true do
        Wait(math.max(30, Config.DutyTracking.saveIntervalSeconds) * 1000)
        saveDutyAll()
    end
end)

RegisterCommand(Config.Points.manualGrantCommand, function(source, args)
    local targetSource = tonumber(args[1])
    local amount = tonumber(args[2])
    local reason = table.concat(args, ' ', 3)

    if not targetSource or not isInteger(targetSource) or not amount or not isInteger(amount) or amount <= 0
        or not validText(reason, 255, false) then
        local usage = ('使い方: /%s [プレイヤーID] [MP数] [理由]'):format(Config.Points.manualGrantCommand)
        notify(source, usage, 'error')
        return
    end

    local actorSource = source > 0 and source or nil
    local ok, balance = changePoints(targetSource, amount, 'grant', reason, actorSource, 'manual')
    if not ok then
        local message = ('MP付与に失敗しました: %s'):format(tostring(balance))
        notify(source, message, 'error')
        return
    end

    local targetName = GetPlayerName(targetSource) or tostring(targetSource)
    local message = ('%s に %d MP を付与しました（現在: %d MP）'):format(targetName, amount, balance)
    notify(source, message, 'success')
    log(('%s: %s'):format(source > 0 and (getCitizenId(source) or 'unknown') or 'console', message))
end, true)

log(('共有%s・業務実績・勤務時間記録を起動しました。'):format(Config.Points.label))

-- 業務画面から共通のDB準備状態・排他制御を利用する（ネットワーク公開しない）。
MedioraCoreServer = {
    ready = function() return databaseReady end,
    lock = withCitizenLock,
    flushDuty = saveDutyAll,
}
