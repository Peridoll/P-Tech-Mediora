-- キャラクター専用の追加収納。バッグを渡しても、元の持ち主の収納へアクセスさせない。
MedicalBags = {}
local function personalId(source)
    source = tonumber(source)
    if not source then return end
    local player = exports.qbx_core:GetPlayer(source)
    local citizenId = player and player.PlayerData and player.PlayerData.citizenid
    if type(citizenId) == 'string' and citizenId ~= '' then
        return 'mediora_personal_bag_' .. citizenId
    end
end

function MedicalBags.ensure(source, slotId)
    local id = personalId(source)
    if not id then return end
    local slot = exports.ox_inventory:GetSlot(source, slotId)
    if not slot or slot.name ~= 'pmediora_medicalbag' or slot.count ~= 1 then return end
    local metadata = slot.metadata or {}
    if metadata.container ~= id then
        local inventory = exports.ox_inventory:GetInventory(source)
        if inventory and inventory.open then inventory:closeInventory() end
        local updated = {}
        for key, value in pairs(metadata) do updated[key] = value end
        -- 旧収納は削除も複製もしない。必要な手動復旧のため元のIDを記録。
        updated.medicalBagLegacyContainer = metadata.medicalBagLegacyContainer or metadata.container
        updated.container = id
        updated.size = { type(metadata.size) == 'table' and metadata.size[1] or Config.MedicalBag.Slots,
            Config.MedicalBag.MaxWeight }
        updated.weight = 0
        exports.ox_inventory:SetMetadata(source, slotId, updated)
    end
    local container = exports.ox_inventory:GetContainerFromSlot(source, slotId)
    -- DB読込の待機中にキャラクターや所持スロットが変わった場合は中断。
    local current = exports.ox_inventory:GetSlot(source, slotId)
    if personalId(source) ~= id or not current or current.name ~= 'pmediora_medicalbag'
        or current.metadata.container ~= id or not container then return end
    if current.metadata.weight ~= (container.weight or 0) then
        local updated = {}
        for key, value in pairs(current.metadata) do updated[key] = value end
        updated.weight = container.weight or 0
        exports.ox_inventory:SetMetadata(source, slotId, updated)
    end
    return id
end

local registration = 0
local appearanceHook
local capacityHook
local images = {}
local function localImage(variant)
    return ('nui://ptech_mediora_medical/install/ox_inventory/images/pmediora_bag%d.png'):format(variant)
end

local function bagAppearance(payload)
    -- 呼出元が同じメタデータを使い回しても、他のバッグへ変更を伝播させない。
    local metadata = {}
    for key, value in pairs(payload.metadata or {}) do metadata[key] = value end
    local id = payload.inventoryId and personalId(payload.inventoryId)
    if id then
        metadata.container = id
        metadata.size = { Config.MedicalBag.Slots, Config.MedicalBag.MaxWeight }
        -- 新しい持ち主の収納重量を使う。渡す前のバッグ重量を引き継がない。
        local container = exports.ox_inventory:GetInventory(id)
        metadata.weight = container and container.weight or 0
    end
    local variant = metadata.medicalBagVariant
    if type(variant) ~= 'number' or variant % 1 ~= 0 or variant < 1 or variant > 4 then
        variant = math.random(1, 4)
        metadata.medicalBagVariant = variant
    end
    -- 外観は引き継ぎ、収納先は使用するキャラクターに合わせる。
    metadata.imageurl = images[variant]
    return metadata
end

-- 旧バッグを開く際も所有キャラクターを確認し、容量設定を反映する。
local function upgradeCapacity(payload)
    local slot=exports.ox_inventory:GetSlot(payload.source,payload.slot)
    if not slot or slot.name~='pmediora_medicalbag' then
        if tostring(payload.inventoryId):find('mediora_personal_bag_', 1, true) == 1 then return false end
        return
    end
    local id = MedicalBags.ensure(payload.source, payload.slot)
    if not id then return false end
    if tostring(payload.inventoryId) ~= id then
        -- oxはフック前に旧収納を解決するため、この要求を拒否して個人用で開き直す。
        TriggerClientEvent('ptech_mediora_medical:reopenPersonalBag', payload.source, payload.slot)
        return false
    end
    slot = exports.ox_inventory:GetSlot(payload.source, payload.slot)
    local metadata=slot.metadata
    if type(metadata)~='table' or not metadata.container
        or tostring(metadata.container)~=tostring(payload.inventoryId) then return end
    local settings=Config.MedicalBag
    local size=type(metadata.size)=='table' and metadata.size or {}
    if size[2]~=settings.MaxWeight then
        local updated={}
        for key,value in pairs(metadata)do updated[key]=value end
        updated.size={size[1] or settings.Slots,settings.MaxWeight}
        exports.ox_inventory:SetMetadata(payload.source,payload.slot,updated)
    end
    exports.ox_inventory:SetMaxWeight(payload.inventoryId,settings.MaxWeight)
end

local function loadRemoteImages()
    local base = Config.MedicalBag.ImageBase
    if type(base) ~= 'string' or base == '' then return end
    -- With inventory webhook logging enabled, image URLs need an allowed host.
    if GetConvar('inventory:webhook', '') ~= '' then
        local ok, hosts = pcall(json.decode, GetConvar('inventory:validhosts', '{}'))
        local host = base:match('^https?://([^/]+)')
        if not ok or type(hosts) ~= 'table' or hosts[host] ~= true then return end
    end
    local request = registration
    for variant = 1, 4 do
        local selected = variant
        local url = base .. ('pmediora_bag%d.png'):format(selected)
        PerformHttpRequest(url, function(status, body, headers)
            if request ~= registration or status ~= 200 then return end
            local contentType = headers and (headers['content-type'] or headers['Content-Type']) or ''
            if contentType:lower():find('image/png', 1, true) then images[selected] = url end
        end, 'HEAD')
    end
end
local function registerBag()
    local settings = Config.MedicalBag
    local whitelist = {}
    for name in pairs(Config.Wounds.Items) do whitelist[name] = true end
    for _, name in ipairs(settings.ExtraItems or {}) do whitelist[name] = true end
    whitelist.pmediora_medicalbag = nil
    exports.ox_inventory:setContainerProperties('pmediora_medicalbag', {
        slots = settings.Slots, maxWeight = settings.MaxWeight, whitelist = whitelist,
    })
    if appearanceHook then exports.ox_inventory:removeHooks(appearanceHook) end
    appearanceHook = exports.ox_inventory:registerHook('createItem', bagAppearance, {
        itemFilter = { pmediora_medicalbag = true },
    })
    if capacityHook then exports.ox_inventory:removeHooks(capacityHook) end
    capacityHook=exports.ox_inventory:registerHook('openInventory',upgradeCapacity,{
        typeFilter={container=true},
    })
end

local function scheduleRegistration()
    registration = registration + 1
    for variant = 1, 4 do images[variant] = localImage(variant) end
    local request = registration
    CreateThread(function()
        local lastError
        for attempt = 1, 10 do
            if request ~= registration or GetResourceState('ox_inventory') ~= 'started' then return end
            local ok, error = pcall(registerBag)
            if ok then loadRemoteImages(); return end
            lastError = error
            Wait(250)
        end
        print('[ptech_mediora_medical] 医療バッグを登録できませんでした: '..tostring(lastError))
    end)
end

-- Initial start and inventory-only restarts both need registration.
CreateThread(scheduleRegistration)
AddEventHandler('onResourceStart', function(name)
    if name == 'ox_inventory' then scheduleRegistration() end
end)
