local panels = {}
local panelOrder = {}
local uiReady = false
local switchKey = 'Z'
local keybind

local function send(action, data)
    local currentKey = keybind and keybind.currentKey
    local message = { action = action, switchKey = currentKey and currentKey ~= '' and currentKey or switchKey }
    for key, value in pairs(data or {}) do message[key] = value end
    SendNUIMessage(message)
end

local function validId(id)
    return type(id) == 'string' and #id > 0 and #id <= 32 and id:match('^[a-z0-9_-]+$') ~= nil
end

local function setActionPanel(panel)
    if type(panel) ~= 'table' or not validId(panel.id)
        or type(panel.text) ~= 'string' or #panel.text > 240 then
        return false
    end

    local clean = {
        id = panel.id,
        title = type(panel.title) == 'string' and panel.title:sub(1, 48) or panel.id,
        icon = type(panel.icon) == 'string' and panel.icon:sub(1, 8) or nil,
        state = type(panel.state) == 'string' and panel.state:match('^[a-z0-9_-]+$') and panel.state or 'ready',
        text = panel.text,
        temporaryExpand = panel.temporaryExpand == true,
        startMinimized = panel.startMinimized == true,
        accent = type(panel.accent) == 'string' and panel.accent:match('^#%x%x%x%x%x%x$') and panel.accent or nil,
    }
    if type(panel.progress) == 'number' and panel.progress == panel.progress then
        clean.progress = math.max(0, math.min(100, panel.progress))
    end

    if not panels[clean.id] then panelOrder[#panelOrder + 1] = clean.id end
    panels[clean.id] = clean
    if uiReady then send('setPanel', { id = clean.id, panel = clean }) end
    return true
end

local function removeActionPanel(id)
    if not validId(id) then return false end
    panels[id] = nil
    for index, registered in ipairs(panelOrder) do
        if registered == id then table.remove(panelOrder, index); break end
    end
    if uiReady then send('removePanel', { id = id }) end
    return true
end

local function nextActionPanel()
    if not uiReady then return false end
    send('nextTab')
    return true
end


-- pma-voiceの範囲変更だけを表示する。起動時の値は比較用に保持し、通知しない。
-- 個人設定。未設定時は従来どおり表示し、切替結果を再接続後も保持する。
local voiceCheckEnabled = GetResourceKvpString('voiceCheckEnabled') ~= 'off'
RegisterCommand('voicecheck', function()
    voiceCheckEnabled = not voiceCheckEnabled
    SetResourceKvp('voiceCheckEnabled', voiceCheckEnabled and 'on' or 'off')
    if not voiceCheckEnabled then send('voiceRange', { clear = true }) end
    lib.notify({
        title = 'ボイス範囲表示',
        description = voiceCheckEnabled and '表示をONにしました。' or '表示をOFFにしました。',
        type = 'inform',
    })
end, false)

local voiceModes = {
    Whisper = 'ささやき', Normal = '通常', Shouting = '叫び',
    ['Super Shout'] = 'スーパーシャウト', Mute = 'ミュート', Custom = 'カスタム',
}
CreateThread(function()
    local previousDistance, previousMode, previousIndex
    while true do
        local proximity = GetResourceState('pma-voice') == 'started' and LocalPlayer.state.proximity
        local distance = type(proximity) == 'table' and proximity.distance
        if type(distance) == 'number' and distance == distance and distance >= 0 and distance < math.huge then
            local mode = type(proximity.mode) == 'string' and proximity.mode or ''
            local index = proximity.index
            if voiceCheckEnabled and previousDistance ~= nil and (distance ~= previousDistance or mode ~= previousMode or index ~= previousIndex) and uiReady then
                local meters = ('%.2f'):format(distance):gsub('0+$', ''):gsub('%.$', '')
                local label = voiceModes[mode] or 'ボイス'
                send('voiceRange', { text = ('%s（%s m）'):format(label, meters) })
            end
            previousDistance, previousMode, previousIndex = distance, mode, index
        else
            if previousDistance ~= nil and uiReady then send('voiceRange', { clear = true }) end
            previousDistance, previousMode, previousIndex = nil, nil, nil
        end
        Wait(100)
    end
end)

-- Medical publishes the expiry; the active flag follows the actual Wasabi crutch.
CreateThread(function()
    local visible = false
    while true do
        local expires = LocalPlayer.state.medioraCrutchUntil
        local remaining = type(expires) == 'number' and math.max(0, expires - GetCloudTimeAsInt()) or 0
        if GetResourceState('wasabi_crutch') == 'started'
            and LocalPlayer.state.medioraCrutch == true and remaining > 0 then
            setActionPanel({
                id = 'crutch', title = '松葉杖', icon = '🩼', state = 'recovering',
                text = ('残り %d:%02d'):format(math.floor(remaining / 60), remaining % 60),
            })
            visible = true
        elseif visible then
            removeActionPanel('crutch')
            visible = false
        end
        Wait(250)
    end
end)

local positionEditing = false
local inventoryPositionEditing = false
local deathPositionEditing = false
local inventoryReleaseX, inventoryReleaseY
local positionFocused = false
local positionKeepInput = false
local positionSession = 0
local position

local function validPosition(value)
    return type(value) == 'table' and type(value.right) == 'number' and type(value.top) == 'number'
        and value.right >= 0 and value.right <= 1 and value.top >= 0 and value.top <= 1
end

local storedPosition = GetResourceKvpString('actionPanelPosition')
if storedPosition then
    local ok, value = pcall(json.decode, storedPosition)
    if ok and validPosition(value) then position = value end
end

local function finishPositionEditing()
    positionSession = positionSession + 1
    if inventoryPositionEditing and positionFocused then
        inventoryReleaseX, inventoryReleaseY = GetNuiCursorPosition()
    end
    positionEditing = false
    inventoryPositionEditing = false
    deathPositionEditing = false
    if positionFocused then
        SetNuiFocus(false, false)
        SetNuiFocusKeepInput(positionKeepInput and LocalPlayer.state.invOpen == true)
    end
    positionFocused = false
    send('panelPosition', { position = position or false, editing = false })
end

local function editActionPanel(fromInventory, fromDeath)
    if not uiReady or positionEditing or IsPauseMenuActive() then return false end
    if IsNuiFocused() and LocalPlayer.state.invOpen ~= true then return false end
    positionEditing = true
    inventoryPositionEditing = fromInventory == true
    deathPositionEditing = fromDeath == true
    positionSession = positionSession + 1
    local session = positionSession
    send('panelPosition', { position = position or false, editing = true, inventory = inventoryPositionEditing, death = deathPositionEditing, session = session })
    SetTimeout(2000, function()
        if positionEditing and not positionFocused and positionSession == session then finishPositionEditing() end
    end)
    return true
end


local panelBounds
local inventoryHoverReady = true
local lastInventoryOpen

RegisterNUICallback('actionPanelBounds', function(data, cb)
    local bounds = type(data) == 'table' and data.bounds
    panelBounds = nil
    if type(bounds) == 'table' then
        local valid = true
        for _, key in ipairs({ 'left', 'top', 'right', 'bottom' }) do
            local value = bounds[key]
            if type(value) ~= 'number' or value < 0 or value > 1 or value ~= value then valid = false end
        end
        if valid and bounds.left < bounds.right and bounds.top < bounds.bottom then panelBounds = bounds end
    end
    cb({ ok = true })
end)

CreateThread(function()
    while true do
        local inventoryOpen = LocalPlayer.state.invOpen == true
        if inventoryOpen ~= lastInventoryOpen then
            lastInventoryOpen = inventoryOpen
            if uiReady then send('panelInventory', { open = inventoryOpen }) end
        end
        if inventoryPositionEditing and not inventoryOpen then finishPositionEditing() end
        if inventoryOpen and panelBounds and not positionEditing then
            local x, y = GetNuiCursorPosition()
            local width, height = GetActiveScreenResolution()
            local inside = width > 0 and height > 0
                and x / width >= panelBounds.left and x / width <= panelBounds.right
                and y / height >= panelBounds.top and y / height <= panelBounds.bottom
            if not inside then
                inventoryHoverReady = true
            elseif inventoryHoverReady and IsNuiFocused() and IsNuiFocusKeepingInput()
                and (not inventoryReleaseX or math.abs(x - inventoryReleaseX) + math.abs(y - inventoryReleaseY) > 3) then
                inventoryHoverReady = false
                editActionPanel(true)
            end
        elseif not inventoryOpen then
            inventoryHoverReady = true
            inventoryReleaseX, inventoryReleaseY = nil, nil
        end
        Wait(inventoryOpen and 25 or 200)
    end
end)


local function playerIsDown()
    local state = LocalPlayer.state.dead
    local data = exports.qbx_core:GetPlayerData()
    local metadata = data and data.metadata or {}
    return IsEntityDead(PlayerPedId()) or state == true or state == 1 or state == 2
        or state == 'dead' or state == 'laststand'
        or metadata.isdead == true or metadata.inlaststand == true
end

CreateThread(function()
    while true do
        local down = playerIsDown()
        if deathPositionEditing and not down then finishPositionEditing() end
        if down then
            DisableControlAction(0, 37, true)
            if IsDisabledControlJustPressed(0, 37) and not positionEditing and not IsNuiFocused() then
                editActionPanel(false, true)
            end
        end
        Wait(down and 0 or 200)
    end
end)

RegisterNUICallback('actionPanelReady', function(_, cb)
    uiReady = true
    finishPositionEditing()
    send('configure')
    send('panelInventory', { open = LocalPlayer.state.invOpen == true })
    -- exportsが受理したパネルを、CEFの準備完了・再読込時に登録順で復元する。
    for _, id in ipairs(panelOrder) do
        send('setPanel', { id = id, panel = panels[id] })
    end
    cb({ ok = true })
end)

RegisterNUICallback('actionPanelEditing', function(data, cb)
    if not positionEditing or data.session ~= positionSession or IsPauseMenuActive()
        or (IsNuiFocused() and LocalPlayer.state.invOpen ~= true) then
        cb({ ok = false })
        return
    end
    positionKeepInput = IsNuiFocusKeepingInput()
    SetNuiFocus(true, true)
    SetNuiFocusKeepInput(false)
    positionFocused = true
    cb({ ok = true })
end)

RegisterNUICallback('actionPanelPositionFinish', function(data, cb)
    if not positionEditing or data.session ~= positionSession then cb({ ok = false }); return end
    if data.save == true then
        if data.position ~= false and not validPosition(data.position) then cb({ ok = false }); return end
        position = data.position or nil
        if position then SetResourceKvp('actionPanelPosition', json.encode(position))
        else DeleteResourceKvp('actionPanelPosition') end
    end
    finishPositionEditing()
    cb({ ok = true })
end)

AddEventHandler('QBCore:Client:OnPlayerUnload', finishPositionEditing)

exports('setActionPanel', setActionPanel)
exports('removeActionPanel', removeActionPanel)
exports('nextActionPanel', nextActionPanel)

if lib.addKeybind then
    keybind = lib.addKeybind({
        name = 'ptech_mediora_core_action_panel_next',
        description = 'Medioraの右側表示を切り替える',
        defaultKey = switchKey,
        onPressed = function(self)
            switchKey = self.currentKey or switchKey
            nextActionPanel()
        end,
    })
end

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    finishPositionEditing()
    panels = {}
    send('clearPanels')
    panelOrder, uiReady = {}, false
end)
