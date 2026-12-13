VehicleAssets = VehicleAssets or {}

MedioraVehicles = {
    -- 運転席で車載武器を無効化するモデル。鍵・GPS・係留の対象登録とは独立です。
    WeaponSafety = {
        Models = { 'blazer5' },
    },
    KeyAccess = {
        ambulance = { Job = 'ambulance', RequireDuty = true },
    },
    Callout = {
        TargetDistance = 2.0,
        ServerDistance = 5.0,
        SpawnClearance = 1.5,
    },
    GPS = {
        UpdateIntervalMs = 1500,
        VisibleDistance = 1500.0,
        Blips = {
            ambulance = { sprite = 56, color = 1, scale = 0.8, label = '救急車' },
        },
    },
}
