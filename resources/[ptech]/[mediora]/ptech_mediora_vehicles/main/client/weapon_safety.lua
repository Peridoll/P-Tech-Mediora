local vehicleConfigs = {}
local weaponSafetyModels = {}
local weapon = joaat('VEHICLE_WEAPON_CANNON_BLAZER')
local disabled

for _, modelName in ipairs((MedioraVehicles.WeaponSafety or {}).Models or {}) do
    weaponSafetyModels[joaat(modelName)] = true
end

for _, vehicleConfig in pairs(VehicleAssets) do
    for _, modelName in ipairs(vehicleConfig.Models or {}) do
        vehicleConfigs[joaat(modelName)] = vehicleConfig
        AddTextEntry(vehicleConfig.GameName or ('PTECH_' .. modelName:upper()), vehicleConfig.DisplayName or modelName)
    end
end

local function releaseWeapon()
    if disabled and DoesEntityExist(disabled.vehicle) and DoesEntityExist(disabled.ped) then
        DisableVehicleWeapon(false, weapon, disabled.vehicle, disabled.ped)
    end
    disabled = nil
end

CreateThread(function()
    while true do
        local ped = PlayerPedId()
        local vehicle = GetVehiclePedIsIn(ped, false)
        local vehicleConfig = vehicle ~= 0 and vehicleConfigs[GetEntityModel(vehicle)] or nil
        local active = vehicle ~= 0
            and (weaponSafetyModels[GetEntityModel(vehicle)] or (vehicleConfig and vehicleConfig.DisableVehicleWeapon))
            and GetPedInVehicleSeat(vehicle, -1) == ped

        if disabled and (not active or disabled.vehicle ~= vehicle or disabled.ped ~= ped) then
            releaseWeapon()
        end

        if active then
            -- 登録モデルの運転席に適用する。水陸切替の入力は抑止しない。
            DisableVehicleWeapon(true, weapon, vehicle, ped)
            disabled = { vehicle = vehicle, ped = ped }
            DisableControlAction(0, 69, true) -- INPUT_VEH_ATTACK
            DisableControlAction(0, 70, true) -- INPUT_VEH_ATTACK2
        end

        Wait(0)
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource == GetCurrentResourceName() then
        releaseWeapon()
    end
end)
