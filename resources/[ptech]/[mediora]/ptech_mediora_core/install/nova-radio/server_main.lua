-- 導入先: nova-radio/server/main.lua（外側v1.5.4）。現行ファイルとの変更点を確認して差し替え。
-- 勤務必須帯では管理者も勤務状態を確認し、末尾にEMSタブレット向け一覧取得exportを追加しています。
print('^3[nova-radio] server/main.lua 読み込み開始^7')
local QBCore = exports['qb-core']:GetCoreObject()

-- 起動時に必要なリソースを確認してログに出す
CreateThread(function()
    local missing = {}
    for _, res in ipairs({ 'qb-core', 'ox_lib', 'ox_inventory', 'oxmysql', 'pma-voice' }) do
        if GetResourceState(res) ~= 'started' then
            missing[#missing + 1] = ('%s（%s）'):format(res, GetResourceState(res))
        end
    end
    if #missing > 0 then
        print('^1[nova-radio] 起動していないリソースがあります: ' .. table.concat(missing, ', ') .. '^7')
    else
        print('^2[nova-radio] サーバー起動OK^7')
    end
end)

local Channels = {}      -- [key] = { freq, title, password, owner, range, members = { [src] = { name, dead } }, order = { src, ... } }
local PlayerChannel = {} -- [src] = key
local DeadPlayers = {}   -- [src] = true
local PlayerGain = {}    -- [src] = 自分の声の大きさ（%）

-- ===== ユーティリティ =====

local function round2(n)
    return math.floor(n * 100 + 0.5) / 100
end

local function keyOf(freq)
    return string.format('%.2f', freq)
end

local function fmtFreq(n)
    local s = string.format('%.2f', n):gsub('0+$', ''):gsub('%.$', '')
    return s
end

local function clip(str, max)
    if type(str) ~= 'string' then return nil end
    str = str:match('^%s*(.-)%s*$')
    if str == '' then return nil end
    local len = utf8.len(str)
    if not len then return nil end
    if len > max then
        str = str:sub(1, utf8.offset(str, max + 1) - 1)
    end
    return str
end

local function notify(src, msg, nType)
    TriggerClientEvent('ox_lib:notify', src, { title = '無線', description = msg, type = nType or 'inform' })
end

local function setVoiceRadio(src, freq)
    exports['pma-voice']:setPlayerRadio(src, freq)
end

-- ===== 権限 =====

local function isAdmin(src)
    for _, perm in ipairs(Config.AdminPermissions) do
        if QBCore.Functions.HasPermission(src, perm) then return true end
    end
    return false
end

local function getRange(freq)
    local whole = math.floor(freq)
    for _, r in ipairs(Config.Restricted) do
        if whole >= r.from and whole <= r.to then return r end
    end
    return nil
end

local function canUseRange(src, range)
    if not range then return true end
    local admin = isAdmin(src)
    if range.admin then return admin end
    if admin and Config.AdminBypass then return true end

    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then return false end
    local job = Player.PlayerData.job
    local minGrade = range.jobs and range.jobs[job.name]
    if minGrade == nil then return false end
    local grade = (job.grade and job.grade.level) or 0
    if grade < minGrade then return false end
    if range.requireDuty and not job.onduty then return false end
    return true
end

-- 名前を灰色で表示するジョブ（EMS）か
local function isGrayName(src)
    local jobs = Config.GrayNameJobs
    if not jobs then return false end
    local Player = QBCore.Functions.GetPlayer(src)
    local job = Player and Player.PlayerData.job
    return job ~= nil and jobs[job.name] == true
end

local function hasItem(src)
    if not Config.RequireItem then return true end
    local count = exports.ox_inventory:GetItemCount(src, Config.Item)
    return (count or 0) > 0
end

-- ===== 名前 =====

-- config.lua が古い場合の保険
Config.Names.AllowCustom = Config.Names.AllowCustom ~= false
Config.Names.MaxLength = Config.Names.MaxLength or 16

-- 自分で決めた無線の名前（キャラクターごとにサーバーの KVP に保存）
local function customNameKey(src)
    local Player = QBCore.Functions.GetPlayer(src)
    local cid = Player and Player.PlayerData.citizenid
    return cid and ('nova-radio:name:' .. cid) or nil
end

local function getCustomName(src)
    if not Config.Names.AllowCustom then return nil end
    local key = customNameKey(src)
    local name = key and GetResourceKvpString(key)
    if name and name ~= '' then return name end
    return nil
end

local nameQuery = ('SELECT `%s` FROM `%s` WHERE `identifier` IN (?, ?) LIMIT 1'):format(Config.Names.Column, Config.Names.Table)

-- 自分で決めた名前を使わない、元の名前（ニックネーム → キャラクター名）
local function getDefaultName(src)
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then return GetPlayerName(src) or ('ID ' .. src) end

    if Config.Names.UseCatsName and GetResourceState('cats-advanced-name') == 'started' then
        local ok, nick = pcall(MySQL.scalar.await, nameQuery, {
            Player.PlayerData.citizenid,
            Player.PlayerData.license,
        })
        if ok and type(nick) == 'string' and nick ~= '' then
            return nick
        end
    end

    local ci = Player.PlayerData.charinfo or {}
    local name = ((ci.firstname or '') .. ' ' .. (ci.lastname or '')):match('^%s*(.-)%s*$')
    if name == '' then name = GetPlayerName(src) or ('ID ' .. src) end
    return name
end

local function getRadioName(src)
    return getCustomName(src) or getDefaultName(src)
end

-- ===== チャンネル =====

local function snapshot(ch)
    local list = {}
    for _, id in ipairs(ch.order) do
        local m = ch.members[id]
        list[#list + 1] = { id = id, name = m.name, dead = m.dead, gray = m.gray == true, gain = PlayerGain[id] or 100 }
    end
    return {
        freq = ch.freq,
        title = ch.title,
        locked = ch.password ~= nil,
        owner = ch.owner,
        rangeLabel = ch.range and ch.range.label or nil,
        members = list,
    }
end

local function broadcast(ch)
    local data = snapshot(ch)
    for _, id in ipairs(ch.order) do
        TriggerClientEvent('nova-radio:client:sync', id, data)
    end
end

local function leave(src, reason, dropped)
    local key = PlayerChannel[src]
    if not key then return end
    PlayerChannel[src] = nil

    local ch = Channels[key]
    if ch then
        ch.members[src] = nil
        for i, id in ipairs(ch.order) do
            if id == src then table.remove(ch.order, i) break end
        end
        if #ch.order == 0 then
            Channels[key] = nil
        else
            if ch.owner == src then ch.owner = ch.order[1] end
            broadcast(ch)
        end
    end

    if not dropped then
        setVoiceRadio(src, 0)
        TriggerClientEvent('nova-radio:client:sync', src, nil)
        if reason then notify(src, reason, 'error') end
    end
end

-- ===== コールバック =====

lib.callback.register('nova-radio:join', function(src, freqIn, password, title)
    local freq = tonumber(freqIn)
    if not freq then return { ok = false, msg = '周波数を数字で入力してください' } end
    freq = round2(freq)
    if freq <= 0 or freq > Config.MaxFrequency then
        return { ok = false, msg = ('周波数は 0.01〜%s です'):format(fmtFreq(Config.MaxFrequency)) }
    end
    if not hasItem(src) then return { ok = false, msg = '無線機を持っていません' } end
    if DeadPlayers[src] then return { ok = false, msg = 'ダウン中は無線を使えません' } end

    local range = getRange(freq)
    if not canUseRange(src, range) then
        return { ok = false, msg = ('%s は%s専用の周波数です'):format(fmtFreq(freq), range.label) }
    end

    local key = keyOf(freq)
    if PlayerChannel[src] == key then return { ok = false, msg = 'すでにこの周波数に接続しています' } end

    local ch = Channels[key]
    if ch and ch.password then
        local bypass = Config.AdminBypass and isAdmin(src)
        if not bypass and ch.password ~= password then
            return { ok = false, msg = 'パスワードが違います', needPassword = true }
        end
    end

    leave(src)

    if not ch then
        ch = {
            freq = freq,
            title = clip(title, Config.TitleMaxLength) or (range and range.label) or nil,
            password = clip(password, Config.PasswordMaxLength),
            owner = src,
            range = range,
            members = {},
            order = {},
        }
        Channels[key] = ch
    end

    ch.members[src] = { name = getRadioName(src), dead = false, gray = isGrayName(src) }
    ch.order[#ch.order + 1] = src
    PlayerChannel[src] = key

    setVoiceRadio(src, freq)
    broadcast(ch)
    return { ok = true }
end)

-- 入る前に周波数の状況を確認（画面の案内表示用）
lib.callback.register('nova-radio:peek', function(src, freqIn)
    local freq = tonumber(freqIn)
    if not freq then return { valid = false } end
    freq = round2(freq)
    if freq <= 0 or freq > Config.MaxFrequency then
        return { valid = false, msg = ('周波数は 0.01〜%s です'):format(fmtFreq(Config.MaxFrequency)) }
    end

    local range = getRange(freq)
    local key = keyOf(freq)
    local ch = Channels[key]
    local bypass = Config.AdminBypass and isAdmin(src)
    local locked = ch ~= nil and ch.password ~= nil

    return {
        valid = true,
        freq = freq,
        exists = ch ~= nil,
        locked = locked,
        needPassword = locked and not bypass,
        -- 鍵付きの周波数はタイトルと人数を見せない
        title = (ch and not locked) and ch.title or nil,
        count = (ch and not locked) and #ch.order or nil,
        rangeLabel = range and range.label or nil,
        allowed = canUseRange(src, range),
        here = PlayerChannel[src] == key,
    }
end)

lib.callback.register('nova-radio:update', function(src, title, password)
    local key = PlayerChannel[src]
    local ch = key and Channels[key]
    if not ch then return { ok = false, msg = '無線に接続していません' } end
    if ch.owner ~= src and not isAdmin(src) then
        return { ok = false, msg = '設定を変えられるのは作成者だけです' }
    end

    ch.title = clip(title, Config.TitleMaxLength) or (ch.range and ch.range.label) or nil
    ch.password = clip(password, Config.PasswordMaxLength)
    broadcast(ch)
    return { ok = true }
end)

-- タイトルだけ変える（/radiotitle 用。パスワードはそのまま）
lib.callback.register('nova-radio:setTitle', function(src, title)
    local key = PlayerChannel[src]
    local ch = key and Channels[key]
    if not ch then return { ok = false, msg = '無線に接続していません' } end
    if ch.owner ~= src and not isAdmin(src) then
        return { ok = false, msg = 'タイトルを変えられるのは作成者だけです' }
    end

    ch.title = clip(title, Config.TitleMaxLength) or (ch.range and ch.range.label) or nil
    broadcast(ch)
    return { ok = true, title = ch.title }
end)

-- ===== 無線での名前 =====

-- 今の名前と、自分で決めた名前かどうか
lib.callback.register('nova-radio:getName', function(src)
    local custom = getCustomName(src)
    return {
        name = custom or getDefaultName(src),
        custom = custom ~= nil,
        allowed = Config.Names.AllowCustom,
        max = Config.Names.MaxLength,
    }
end)

-- 名前を変える（空欄なら元の名前に戻す）
lib.callback.register('nova-radio:setName', function(src, nameIn)
    if not Config.Names.AllowCustom then
        return { ok = false, msg = '名前の変更は無効になっています' }
    end
    local key = customNameKey(src)
    if not key then return { ok = false, msg = 'キャラクターが読み込まれていません' } end

    local name = nameIn
    if type(name) == 'string' then name = name:gsub('%c', '') end
    name = clip(name, Config.Names.MaxLength)

    if name then
        SetResourceKvp(key, name)
    else
        DeleteResourceKvp(key)
    end

    local newName = name or getDefaultName(src)
    local chKey = PlayerChannel[src]
    local ch = chKey and Channels[chKey]
    local m = ch and ch.members[src]
    if m and m.name ~= newName then
        m.name = newName
        broadcast(ch)
    end
    return { ok = true, name = newName, custom = name ~= nil }
end)

RegisterNetEvent('nova-radio:server:leave', function()
    leave(source)
end)

RegisterNetEvent('nova-radio:server:setDead', function(dead)
    local src = source
    dead = dead == true
    DeadPlayers[src] = dead or nil

    local key = PlayerChannel[src]
    local ch = key and Channels[key]
    local m = ch and ch.members[src]
    if not m or m.dead == dead then return end

    m.dead = dead
    -- ダウン中も音声無線には残す（仲間の声は聞こえる）。話すのはクライアント側で止める。名前は赤で表示
    broadcast(ch)
end)

-- ===== radio アイテムを使ったら無線を開く =====
-- items.lua に client.export を書いていない場合でも、ox_inventory の QBCore 互換機能で動く
QBCore.Functions.CreateUseableItem(Config.Item, function(source)
    TriggerClientEvent('nova-radio:client:open', source)
end)

-- ===== 自分の声の大きさ =====

RegisterNetEvent('nova-radio:server:setGain', function(gain)
    local src = source
    local mg = Config.MicGain or { min = 50, max = 150 }
    gain = math.floor(tonumber(gain) or 100)
    gain = math.max(mg.min, math.min(mg.max, gain))
    if PlayerGain[src] == gain then return end
    PlayerGain[src] = gain

    local key = PlayerChannel[src]
    local ch = key and Channels[key]
    if ch then broadcast(ch) end
end)

-- ===== pma-voice 側でも専用帯を保護（整数の周波数） =====

CreateThread(function()
    for _, r in ipairs(Config.Restricted) do
        for c = math.max(r.from, 1), r.to do
            pcall(function()
                exports['pma-voice']:addChannelCheck(c, function(src)
                    local key = PlayerChannel[src]
                    local ch = key and Channels[key]
                    return ch ~= nil and ch.freq == c
                end)
            end)
        end
    end
end)

-- ===== 定期チェック（所持・職業） =====

CreateThread(function()
    while true do
        Wait(Config.CheckInterval)
        for src, key in pairs(PlayerChannel) do
            local ch = Channels[key]
            if not ch then
                PlayerChannel[src] = nil
            elseif not hasItem(src) then
                leave(src, '無線機を持っていないため切断されました')
            elseif ch.range and not canUseRange(src, ch.range) then
                leave(src, ('%s専用の周波数から切断されました'):format(ch.range.label))
            end
        end
    end
end)

-- ===== 名前の定期更新 =====

CreateThread(function()
    while true do
        Wait(Config.Names.RefreshInterval * 1000)
        for _, ch in pairs(Channels) do
            local changed = false
            for _, id in ipairs(ch.order) do
                local m = ch.members[id]
                local name = getRadioName(id)
                if m and m.name ~= name then
                    m.name = name
                    changed = true
                end
                local gray = isGrayName(id)
                if m and m.gray ~= gray then
                    m.gray = gray
                    changed = true
                end
            end
            if changed then broadcast(ch) end
        end
    end
end)

-- ===== 切断系 =====

AddEventHandler('playerDropped', function()
    local src = source
    PlayerGain[src] = nil
    DeadPlayers[src] = nil
    leave(src, nil, true)
end)

AddEventHandler('QBCore:Server:OnPlayerUnload', function(src)
    DeadPlayers[src] = nil
    leave(src)
end)

AddEventHandler('QBCore:Server:OnJobUpdate', function(src)
    local key = PlayerChannel[src]
    local ch = key and Channels[key]
    if not ch then return end
    if ch.range and not canUseRange(src, ch.range) then
        leave(src, ('%s専用の周波数から切断されました'):format(ch.range.label))
        return
    end
    -- 職業が変わったら名前の色（EMS は灰色）も更新
    local m = ch.members[src]
    local gray = isGrayName(src)
    if m and m.gray ~= gray then
        m.gray = gray
        broadcast(ch)
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for src in pairs(PlayerChannel) do
        setVoiceRadio(src, 0)
    end
end)

-- 導入先: nova-radio/server/main.lua の末尾。
-- 手順: 別server_scriptとして登録せず、同じファイルの末尾へ1回だけ追記する。
-- Channels・snapshot・getRange・canUseRangeのlocal定義を利用する。
-- 1〜20の整数チャンネルと、その範囲内で使用中の小数チャンネルを返す。
-- 閲覧権限がない帯は制限表示のみ返し、タイトル・参加者・使用状況を公開しない。
-- 勤務条件は管理者のジョブ・パスワード免除より先に確認する。
local medioraOriginalCanUseRange = canUseRange
canUseRange = function(src, range)
    if range and range.requireDuty then
        local player = QBCore.Functions.GetPlayer(src)
        local job = player and player.PlayerData.job
        if not job or not job.onduty then return false end
    end
    return medioraOriginalCanUseRange(src, range)
end

exports('getMedioraChannels', function(source)
    local player=QBCore.Functions.GetPlayer(source)
    local job=player and player.PlayerData.job
    if not job or job.name~='ambulance' then return {} end
    local channels={}
    local function entry(freq)
        local range=getRange(freq)
        local allowed=canUseRange(source,range)
        local channel=allowed and Channels[keyOf(freq)] or nil
        local row=channel and snapshot(channel) or {
            freq=freq,title=range and range.label or nil,locked=false,members={},
        }
        row.allowed=allowed
        row.active=channel~=nil
        row.restricted=not allowed
        return row
    end
    for freq=1,20 do channels[#channels+1]=entry(freq) end
    for _,channel in pairs(Channels) do
        local freq=channel.freq
        if freq>=1 and freq<21 and freq%1~=0 and canUseRange(source,channel.range) then
            channels[#channels+1]=entry(freq)
        end
    end
    table.sort(channels,function(a,b)return a.freq<b.freq end)
    return channels
end)
