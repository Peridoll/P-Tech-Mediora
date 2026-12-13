Config = Config or {}

-- ヘリカメラの初期値。ゲーム内で保存した項目は、この値より優先されます。
-- Vehicles内のヘリカメラ・人物探知の設定です。キーコンは必須依存にしません。
Config.Helicam = {
  Enabled = true,
  -- このJOBで勤務中の人が1人以上搭乗していると、運転席・助手席の誰でも使用可能。
  Jobs = { 'ambulance' },
  -- ゲーム内設定を変更できる既存ACE。権限そのものは本リソースから追加しません。
  AdminAces = { 'mediora.admin', 'admin', 'god' },
  Commands = { Toggle = 'mediora_helicam', Settings = 'mediora_helicam_config' },
  -- FiveM標準キー設定と専用キーコンに表示する名称。
  KeyMappingTitle = 'ヘリカメラ(調整中)',
  -- 個人キー設定の初期値。専用キーコンがない場合はFiveM標準へ登録します。
  Keys = {
    -- 空文字は未設定。各プレイヤーがFiveMのキー設定から割り当てます。
    toggle = { mapper = 'keyboard', key = '' },
    vision = { mapper = 'keyboard', key = '' },
    zoomIn = { mapper = 'keyboard', key = '' },
    zoomOut = { mapper = 'keyboard', key = '' },
  },
  KeyConfig = {
    CoreResource = 'ptech_keyconfig_core',
    BridgeResource = 'ptech_keyconfig_mediora',
    -- 起動時・停止時に専用キーコンの準備完了を待つ時間。
    RecoveryMs = 5000,
  },
  -- 全ヘリ共通の汎用設定。Modelsに記載がないヘリにもこの値が適用されます。
  Defaults = {
    -- 初期状態ではpolmavのみ有効。機体ごとの上書きはModelsに記載します。
    enabled = false,
    -- 機体中心からの相対位置。x=右、y=前、z=上（m）。機体内部なら個別調整。
    offset = { x = 0.0, y = 1.0, z = -1.5 },
    -- 上下は地平線基準、左右は機首基準。左右-180～180は全周旋回。
    pitchMin = -85.0, pitchMax = 20.0,
    yawMin = -180.0, yawMax = 180.0,
    initialPitch = -35.0, initialYaw = 0.0,
    -- FOVは小さいほど拡大。起動時60°、10～80°の範囲。
    fovMin = 10.0, fovMax = 80.0, fovStart = 60.0,
    panSpeed = 5.0, -- 視点操作の感度。
    zoomStep = 5.0, -- ホイール1段あたりのFOV変化量。
  },
  -- モデル名（スポーン名）単位の上書き。必要な機体だけ項目を追加してください。
  Models = {
    polmav = { enabled = true },
    -- maverick = { offset = { z = -1.8 }, fovMin = 15.0 },
  },
  -- 購入機体の永続IDを取得するQbox標準リソース。個別保存時だけ必要。
  VehicleIdentityResource = 'qbx_vehicles',
  -- 稼働中の利用条件の再検証間隔。サーバー通信はカメラ使用者だけ。
  CheckIntervalMs = 500,
  HeartbeatMs = 1500,
  LeaseMs = 6000,
  AdminDistance = 8.0,
  -- 4番目の透過スキャン。サーバーが把握する同一バケットのプレイヤーだけを送信。
  Scan = {
    Enabled = true,
    UpdateMs = 250, -- 検索・配信間隔。使用中だけ動作します。
    MaxTargets = 128, -- 範囲内の近い人からこの人数まで。
    HelicamRange = 600.0, -- ヘリ用の検出距離（m）。
    HelmetRange = 100.0, -- ヘルメット用の検出距離（m）。
    HideSameAircraft = true, -- ヘリ自身の乗員を映り込みから除外。
    StaleMs = 1200, -- 古い位置は描かず、再受信を待ちます。
  },
  Helmet = {
    Enabled = true,
    Item = 'pmediora_scanhelmet',
    -- 使用中の人物探知をマップ・ミニマップへ表示。視点上には透過マーカーも表示します。
    Blip = {
      Sprite = 1, -- 人物反応の丸いアイコン。
      Color = 1, -- 赤色。
      Scale = 0.65, -- マップ上のアイコンサイズ。
      Label = '人物反応', -- 名前や職業は表示しません。
    },
    -- 使用条件はアイテムの所持・装着。ヘリ用のEMS同乗条件は適用しません。
    PropSlot = 0,
    -- 標準フリーモード用の初期値。追加衣装・独自PEDでは調整してください。
    Props = {
      mp_m_freemode_01 = { drawable = 116, texture = 0 },
      mp_f_freemode_01 = { drawable = 115, texture = 0 },
    },
  },
}
