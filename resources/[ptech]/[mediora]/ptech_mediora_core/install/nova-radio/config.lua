-- 導入先: D:/FiveM/dev/Novill Resource/[voice]/nova-radio/config.lua
-- 手順: 導入先の現行設定を確認して差し替え、nova-radioを再起動する。
-- 警察・EMS共用の警察帯だけを3.00〜20.99へ拡張。内側の旧版nova-radioフォルダーへは適用しない。
Config = {}

-- ===== 基本 =====
Config.Item = 'radio'            -- ox_inventory のアイテム名
Config.RequireItem = true        -- 無線機を持っていないと使えない / 手放すと自動切断
Config.Command = 'radio'         -- 無線を開くコマンド（false で無効）
Config.ListCommand = 'radiolist' -- 画面のメンバー表示ON/OFFコマンド（false で無効）
Config.Animation = true          -- 無線を開いている間、手に無線機を持つ

Config.MaxFrequency = 999.99     -- 周波数の上限（小数第2位まで）
Config.TitleMaxLength = 20       -- タイトルの最大文字数
Config.PasswordMaxLength = 16    -- パスワードの最大文字数

Config.CheckInterval = 5000      -- 所持・職業チェックの間隔（ミリ秒）

-- ===== 管理者 =====
-- QBCore.Functions.HasPermission で判定（qb-adminmenu と同じ仕組み）
Config.AdminPermissions = { 'god', 'admin' }
-- true: 管理者は警察・EMS帯にも入れて、パスワードも無視できる
Config.AdminBypass = true

-- ===== 専用周波数 =====
-- from〜to は整数部分で判定（例: 3〜20 → 3.00〜20.99）
-- jobs = { ジョブ名 = 必要な最低グレード }
Config.Restricted = {
    { from = 0,  to = 1,  label = '管理者', admin = true },
    -- 警察とEMSは勤務中のみ、お互いの周波数に入れる（退勤後は定期チェックで切断）。
    { from = 2,  to = 2,  label = 'EMS',    jobs = { ambulance = 0, police = 0 }, requireDuty = true },
    { from = 3,  to = 20, label = '警察',   jobs = { police = 0, ambulance = 0 }, requireDuty = true },
}

-- ===== 名前（cats-advanced-name 対応） =====
Config.Names = {
    UseCatsName = true,                    -- cats-advanced-name のニックネームを使う
    Table = 'player_current_nickname',     -- 現在のニックネームを保存しているテーブル
    Column = 'nickname',                   -- ニックネームの列名（install.sql で確認してください）
    RefreshInterval = 60,                  -- 名前を更新する間隔（秒）
    AllowCustom = true,                    -- 無線で表示する名前を各自で変えられる（画面・コマンド）
    MaxLength = 16,                        -- 自分で決める名前の最大文字数
    Command = 'radioname',                 -- /radioname 名前 で変更（false で無効）
}

Config.TitleCommand = 'radiotitle' -- /radiotitle タイトル で今の周波数のタイトルを変更（作成者のみ・false で無効）

-- ===== EMS の名前の色 =====
-- ここに書いたジョブの人は、無線のメンバー一覧で名前が灰色になる
Config.GrayNameJobs = { ambulance = true }

-- ===== 死亡判定 =====
Config.Death = {
    UseWasabi = true,      -- wasabi_ambulance の isPlayerDead を使う
    CheckInterval = 500,   -- 判定間隔（ミリ秒）
}

-- ===== 音量 =====
Config.Volume = {
    default = 50,          -- 初期音量（0〜100）
    step = 10,             -- キーで変える量
    command = 'radiovol',  -- /radiovol 60 で直接指定（false で無効）
    keyUp = 'PAGEUP',      -- 音量を上げるキー（FiveM のキー設定で各自変更可）
    keyDown = 'PAGEDOWN',  -- 音量を下げるキー
}

-- ===== 自分の声の大きさ（相手に届く無線の声） =====
Config.MicGain = {
    default = 100,        -- 初期値（%）
    min = 50,             -- 最小（%）
    max = 150,            -- 最大（%）
    step = 10,            -- ＋−で変わる量
    command = 'radiomic', -- /radiomic 120 で直接指定（false で無効）
}

-- ===== 画面のメンバー表示 =====
Config.Overlay = {
    side = 'right',   -- 'right' または 'left'
    top = '34%',      -- 画面上からの位置
}
