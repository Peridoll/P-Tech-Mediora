Config = {}

-- Coreのバー形状。standard / slim / segmented。
Config.ProgressBarStyle = 'segmented'

-- このリソース内のSVGを指定。省略するとCoreの汎用演出を使います。
Config.ProgressAnimations = {
  logistics = 'main/ui/progress/logistics.svg',
  boxOpening = 'main/ui/progress/logistics-open.svg',
}

--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

【 既存リソースとの連携設定 】
｜その他大型リソースとの連携の際の設定

Framework：どのフレームワークを使用するか
  現行実装は qbx_core に対応（文字列の変更のみで qb_core に切り替わるわけではない）
Inventory：どのインベントリシステムを使用するか
  現行実装は ox_inventory に対応（文字列の変更のみで qb_inventory に切り替わるわけではない）

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
Config.Framework = 'qbx_core'
Config.Inventory = 'ox_inventory'


--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【 EMSの利用権限 】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
-- 許可されたジョブの設定
Config.AllowedJobs = { ambulance = true }
Config.RequireOnDuty = true
Config.TimezoneOffsetHours = 9 -- 日付判定は日本時間

-- 全EMSが利用する個人ロッカー。場所はタブレットの管理者設定から保存します。
-- 中身はcitizenidごとに分離。注文品は「物資を受け取る」で直接所持品へ渡します。
Config.PersonalLocker = { slots = 50, maxWeight = 100000, interactDistance = 2.0 }

-- 医療道具の購入基準価格。通販はこの金額、窓口はcounterBuyMultiplierを適用。
-- 医療バッグは購入対象外。医療用包帯＝bandage、高級包帯＝medicatedbandage。
-- 売却価格・治療請求額は変更しません。
Config.PurchasePrices = {
  pmediora_firstaidkit = 30000,
  pmediora_medicatedbandage = 9000,
  pmediora_bandage = 6000,
  pmediora_coolingspray = 12000,
  pmediora_icepack = 4000,
  pmediora_protectivecast = 15000,
  pmediora_suturekit = 15000,
  pmediora_needleandthread = 8000,
  pmediora_bulletextractionkit = 15000,
  pmediora_surgicalforceps = 3000,
  pmediora_burncream = 8000,
  pmediora_ivdrip = 15000,
}


--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【 調達関連の設定 】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
-- 院長・副院長のQbox階級番号（0始まり）。実際のジョブ定義に合わせて変更。
Config.PointManagement = { minGrades = { ambulance = 6 }, tabletItem = 'pmediora_tablet' }

Config.Procurement = {
  dailyCounts = { [1] = 10, [2] = 9, [3] = 6, [4] = 3, [5] = 2 }, -- 日30枠の調整用初期値。候補不足時はその難易度の全地点を使用
  resetHour = 17, -- 日本時間17時に回収日・共通出現地点を更新。同日再起動では抽選を維持
  initialPointWeight = 100, -- 新規地点の抽選重み。既存地点には初回移行時だけ適用
  discoveryWeightPenalty = 20, -- その日の最初の発見時に減らす重み（全員共通・地点ごと1日1回）
  minimumPointWeight = 1, -- 重みの下限。減少後の重みは翌日以降も引き継ぐ
  discoveryDistance = 100.0, -- 通常プレイヤーに箱のブリップを表示する距離（m）
  defaultProp = 'prop_cardbordbox_04a', -- 日替わり地点の段ボール
  openingValueMultiplier = 1.3, -- 道具の購入価格合計／箱の基準売却額
  -- 裏ランク別の基準売却額。falseを指定したランクは排出対象外。
  boxRanks = { C = { baseValue = 100000 }, UC = { baseValue = 125000 }, R = { baseValue = 150000 },
    SR = { baseValue = 175000 }, E = { baseValue = 200000 } },
  maxDeliveries    = 300,                             -- 最大配達回数
  collectDurationMs = 5000,                           -- 物資回収の所要時間（ミリ秒）
  boxOpenDurationMs = 5000,                           -- 段ボールの開封所要時間（ミリ秒）
  boxItem          = 'pmediora_supplybox',      -- 通常段ボールのアイテム名
  specialBoxItem   = 'pmediora_specialbox',     -- 特注段ボールのアイテム名
  interactDistance = 2.0,                             -- インタラクト可能距離
  markerDistance   = 20.0,                            -- マーカーの描画距離
  propDisplayDistance = 10.0,                         -- 回収オブジェクトが見える距離（m）
  markerType       = 2,                               -- マーカーの種類
  markerScale      = vector3(0.35, 0.35, 0.35),       -- マーカーの大きさ
  scanIntervalMs   = 750,                             -- 収集地点・病院の再探索間隔（ミリ秒）。マーカーは毎フレーム描画
  -- 出現率は％。倍率と確率は運用開始前の仮置きなので、運用しながら調整する。
  -- rarityChance は C / UC / R / SR / E の合計を100にする。
  gradeProfiles = { -- 地点の難易度別ランク抽選。確率は従来値を引き継いだ調整用の仮値。
    [1] = {
      itemCountMultiplier = 1.00, -- 旧特注箱向け互換設定（新しいランク箱の個数には使わない）
      sellMultiplier      = 1.00, -- 旧特注箱の売却倍率（新しいランク箱には使わない）
      rarityChance        = { C = 75, UC = 20, R = 4,  SR = 1,  E = 0 },
    },
    [2] = {
      itemCountMultiplier = 1.15,
      sellMultiplier      = 1.15,
      rarityChance        = { C = 65, UC = 24, R = 8,  SR = 2,  E = 1 },
    },
    [3] = {
      itemCountMultiplier = 1.30,
      sellMultiplier      = 1.30,
      rarityChance        = { C = 50, UC = 28, R = 14, SR = 6,  E = 2 },
    },
    [4] = {
      itemCountMultiplier = 1.50,
      sellMultiplier      = 1.50,
      rarityChance        = { C = 38, UC = 30, R = 20, SR = 9,  E = 3 },
    },
    [5] = {
      itemCountMultiplier = 1.75,
      sellMultiplier      = 1.75,
      rarityChance        = { C = 25, UC = 30, R = 25, SR = 15, E = 5 },
    },
  },
}


--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【 経済関連の設定 】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
Config.Economy = {
  moneyType                 = 'cash', -- 使用する通貨の種類（'cash' または 'bank'）
  maxTransactionItems       = 100,    -- 1回の道具売却で扱える最大数（購入には適用しない）
  counterBuyMultiplier       = 1.20,   -- 窓口販売価格。タブレット注文は基準価格
  unopenedBoxSellMultiplier  = 0.20,   -- 未開封の通常回収箱。中身の道具の売値合計に掛ける
  specialBoxBaseMultiplier   = 1.20,   -- 特注段ボールの従来の基準倍率
  specialBoxSellMultiplier  = 1.50,   -- 作成当日・指定納品先での特注ボーナス倍率（翌日は失効）
  orderPickupHospitalId     = 'pillbox', -- 通販物資の受取はピルボックスのみ。その場受取は利用しない。
  tradeHospitalId           = 'pillbox', -- 医療道具を現地購入できる地点ID。道具売却はタブレットの地点別設定で制御
  dailyHospitalMultiplier   = {      -- 病院別・日替わり納品倍率（特注段ボールに適用）
    min  = 0.75,                     -- 倍率の最低値（仮の初期値。運営で変更可）
    max  = 3.00,                     -- 倍率の最高値（仮の初期値。運営で変更可）
    step = 0.05,                     -- 倍率の変化刻み幅
  },
}


--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【 物資回収地点 】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
-- 初回DB登録用の地点。以後の編集・削除はタブレットで行う。DB上の同じIDは上書きしない。
-- 地点はいくつでも追加できる。各IDは重複させない。
-- 地点に prop を追加すると、マーカーの代わりにオブジェクトを表示します。
-- 例: prop = { model = 'prop_cardbordbox_04a', offset = vector3(0.0, 0.0, 0.0), heading = 90.0 },
-- offset は coords からの位置差、heading は向き（度）。どちらも省略できます。
Config.CollectPoints = {
  
-- ピルボックス
  { id = 'pillbox_01',                grade = 1, coords = vector3(  311.28,  -583.42, 42.27 ), label = 'ピルボックス 01' },

-- スーパーマーケット
  { id = 'devis_mega_mall_01',        grade = 1, coords = vector3(   63.4 ,  -1728.65,  28.64 ), label = 'Devis MEGA MALL 01' }, -- 9110
  { id = 'devis_mega_mall_02',        grade = 1, coords = vector3(   55.04,  -1739.15,  28.59 ), label = 'Devis MEGA MALL 02' },
  { id = 'devis_mega_mall_03',        grade = 1, coords = vector3(   46.02,  -1749.07,  28.63 ), label = 'Devis MEGA MALL 03' },
  { id = 'devis_mega_mall_04',        grade = 1, coords = vector3(   29.06,  -1770.15,  28.61 ), label = 'Devis MEGA MALL 04' },
  { id = 'conson_self_storage_01',    grade = 2, coords = vector3(  109.13,  -1797.95,  26.08 ), label = 'Conson Self Storage 01' },

-- グレイプシード
  { id = 'grape_seed_01',             grade = 3, coords = vector3( 1927.68,   4635.52,  39.42 ), label = 'グレイプシード 01' }, -- 2019
  { id = 'grape_seed_02',             grade = 3, coords = vector3( 1673.0 ,   4958.01,  41.34 ), label = 'グレイプシード 02' }, -- 2006

-- チリアド山
  { id = 'chiliad_mountain_01', label = 'チリアド山 01', grade = 5, -- 1087
    coords = vector3( 424.27, 5613.92, 765.62 ),
    prop = { model = 'prop_cardbordbox_04a', offset = vector3(0.0, 0.0, 0.0), heading = 90.0 }
  },

-- トングバ・バレー
  { id = 'tongva_valley_01',          grade = 4, coords = vector3( -1513.64,  1523.04, 110.63 ), label = 'トングバ・バレー 01' }, -- 5017

-- ロスサントス国際空港
  { id = 'los_santos_airport_01',     grade = 2, coords = vector3(  -677.15, -2240.14,   4.81 ), label = 'ロスサントス国際空港 01' }, --10003

-- パニング
  { id = 'panning_01',                grade = 2, coords = vector3(   167.73, -2222.39,   6.24 ), label = 'パニング 01' }, -- 9023

-- エル・ブロ・ハイツ
  { id = 'el_bro_heights_01',         grade = 3, coords = vector3(  1735.6 , -1614.28, 111.44 ), label = 'エル・ブロ・ハイツ 01' }, -- 9386

-- ムリエタ・ハイツ
  { id = 'murrieta_heights_01',       grade = 5, coords = vector3( 1235.47,  -1090.27,  30.16 ), label = 'ムリエタ・ハイツ 01' }, -- XXXX

-- バートン
  { id = 'burton_01',                 grade = 3, coords = vector3( -175.0 ,   -271.07,  80.64 ), label = 'バートン 01' }, -- 7245

-- ラ・メサ
  { id = 'la_mesa_01',                grade = 3, coords = vector3(  751.22, -1259.97, 25.33 ), label = 'ラ・メサ 01' }, -- 9245


  { id = 'los_santos_theater', label = 'ロスサントスシアター', grade = 2,
    coords = vector3( 308.87, -906.93, 28.29 ),
    prop = { model = 'prop_cardbordbox_04a', offset = vector3(0.0, 0.0, 0.0), heading = 90.0 }
  },

-- その他の回収地点
  { id = 'mamas_grocery',             grade = 2, coords = vector3(   388.35,  -732.18,  28.29 ), label = 'ママズグロサリー' },
  { id = 'puerto_del_sol_yacht_club', grade = 2, coords = vector3(  -867.49, -1275.09,   4.15 ), label = 'プエルト・デル・ソル・ヨットクラブ' }
}

--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【 病院の設定 】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
-- 医療物資メニューの初期配置。タブレットで編集後は保存済み配置を優先。
-- 物資箱は全設置地点で売却可能。倍率は地点IDごとに従来の式で決定。
Config.Hospitals = {
  { id = 'pillbox',         coords = vector3(  308.62,  -586.9 , 42.27), label = 'ピルボックスヒル医療センター' },
  { id = 'eclipse',         coords = vector3( -676.98,   310.68, 83.08), label = 'エクリプス医療センター' },
  { id = 'mount_zonah',     coords = vector3( -449.7 ,  -340.8 , 34.5 ), label = 'マウント・ゾナ医療センター' },
  { id = 'central_ls',      coords = vector3(  295.83, -1446.94, 29.97), label = 'セントラル医療センター' },
  { id = 'st_fiacre',       coords = vector3( 1151.21, -1529.62, 35.37), label = 'セント・フィアクレ病院' },
  { id = 'portola_trinity', coords = vector3( -874.64,  -307.71, 39.58), label = 'ポートラ・トリニティ医療センター' },
  { id = 'sandy_shores',    coords = vector3( 1839.6 ,  3672.9 , 34.3 ), label = 'サンディ・ショアーズ医療センター' },
  { id = 'paleto_bay',      coords = vector3( -247.4 ,  6331.2 , 32.4 ), label = 'パレト・ベイ医療センター' },
}


--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【 段ボールに封入される道具 】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
-- 各段ボールに封入される可能性のある医療道具の設定
-- weight: 同一ランク内での出現比重（数値が大きいほど出現しやすい）
Config.BoxContents = {
  { item = 'pmediora_firstaidkit',         weight = 1 }, -- 救急キット
  { item = 'pmediora_bandage',               weight = 2 }, -- 包帯
  { item = 'pmediora_protectivecast',        weight = 1 }, -- 保護ギプス
  { item = 'pmediora_icepack',              weight = 2 }, -- 冷却パック
  { item = 'pmediora_bulletextractionkit', weight = 1 }, -- 弾丸除去キット
  { item = 'pmediora_surgicalforceps',      weight = 2 }, -- ピンセット
  { item = 'pmediora_suturekit',            weight = 1 }, -- 縫合キット
  { item = 'pmediora_needleandthread',     weight = 2 }, -- 針と糸
  { item = 'pmediora_burncream',            weight = 3 }, -- 火傷用クリーム
}


--[[_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/

  【 表示文言 】

_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/]]
-- ゲーム内で表示する文言を設定
Config.Text = {
    collect = '物資を回収',

    deliver = '物資箱を売却',
    cooldown = 'この調達地点はクールタイム中です。',
    inventoryFull = 'インベントリに空きがありません。',
    collectionFailed = '物資を回収できませんでした。インベントリの空き容量と、ox_inventory/data/items.lua に pmediora_supplybox が登録されているか確認してください。',
    noDestinationBoxes = 'この病院に納品できる箱を持っていません。',
    deliveryCountLabel = '納品する段ボール数',
    deliveryCountDescription = 'この病院が納品先の段ボールだけを納品します。',
    deliveryCountInvalid = '納品数が所持数を超えているか、指定が正しくありません。',
    delivered = '医療物資を病院へ納品しました。',
    boxOpened = '段ボール #%s を開封しました。',
    boxMenu = '医療物資段ボール',
    boxNavigate = '配送先をマップに表示',
    boxOpen = '箱を開封',
    boxOpening = '医療物資段ボールを開封中...',
    boxOpenCancelled = '開封を中止しました。',
    noItemsToSell = '売却できる医療道具を持っていません。',
    noItemsForSale = '現在購入できる医療道具はありません。',
    tradeInvalid = '取引内容が正しくありません。',
    purchaseDone = '医療道具を購入しました。',
    saleDone = '医療道具を売却しました。',
    specialExpired = '特注ボーナスの有効日を過ぎたため、特注ボーナスなしで精算します。',
    specialPremiumPaid = '本日限定の特注納品ボーナスが適用されました。',
    insufficientFunds = '所持金が足りません。',

    openHospitalMenu   = '病院物資メニューを開く',
    hospitalMenu       = '病院物資メニュー',
    menuDeliver        = '物資を納品',
    menuDeliverDesc    = '未開封の物資箱を病院の倍率で売却する',
    menuBuy            = '医療物資をその場で購入',
    menuBuyDesc        = '現地価格で購入し、その場でインベントリに受け取る',
    menuSell           = '医療道具を売却',
    menuSellDesc       = '所持している医療道具を売却する',
}
