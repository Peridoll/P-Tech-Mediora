-- 個人医専用の請求。EMSのカルテ請求とは独立。
Config.PrivateBilling = {
    Job = 'private_medic',
    RequireDuty = true,
    DefaultAmount = 0, -- 初期選択は「－」。追加金額は円単位。
    Presets = { none = 0, heal = 400000, revive = 1200000 }, -- 請求種別の固定料金
    NoCrutchFee = 2800000, -- 松葉杖なしの加算額
    Command = 'privatebill', -- キー設定から呼ぶ請求画面
    KeyLabel = '請求画面 ( 個人医 )', -- 初期キー未登録
    MaxAmount = 100000000,
    Bonus = 3600000,
    Distance = 3.0,
    PaymentPollMs = 15000,
}
