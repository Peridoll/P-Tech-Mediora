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
