-- Core業務設定。金額・配点はサーバー側のこの定義を正規値として使用する。
Config.Operations = {
    jobs = { ambulance = true }, -- 業務画面を利用できる所属先。
    reviewMinGrade = 5, -- 第6階級（医師長）以上が経費を審査。自分の申請は審査不可。
    bonusMinGrade = 6, -- 第7階級（副院長）以上がボーナスを確定。
    bonusRecipients = false, -- 固定額の配分対象はユーザー確認待ち。確定まではボーナス計算・確定を停止する。
    society = 'ambulance', -- okokbanking_societies.societyの病院口座名。接頭辞込みで実DBと一致させる。
    bankingResource = 'okokBanking', -- このリソースの稼働を確認してから精算する。
    maxAmount = 2147483647, -- 1回の申請・配分・受取で扱える金額の上限。
    radioResource = 'nova-radio', -- 任意連携。install/nova-radioの連携コードが必要。
    emsFrequency = 2, -- 共通EMS無線。導入中のnova-radio設定に合わせる。
    policeMinFrequency = 3, -- 警察帯の整数部分の下限。
    policeMaxFrequency = 20, -- 警察帯の整数部分の上限（20.99まで）。
    scales = {
        small = { label = '小型', amount = 300000, points = 20 },
        semi_medium = { label = '準中型', amount = 600000, points = 60 },
        medium = { label = '中型', amount = 1200000, points = 100 },
        semi_large = { label = '準大型', amount = 2400000, points = 140 },
        large = { label = '大型', amount = 3600000, points = 180 },
        extra_large = { label = '超大型', amount = 4800000, points = 220 },
        special_large = { label = '特殊大型', amount = 6000000, points = 240 },
    },
    -- 犯罪名と規模の確定対応表。1申請は対応隊員本人1人分。
    crimes = {
        { id = 'store', label = 'コンビニ（店舗強盗）', scale = 'small' },
        { id = 'atm', label = 'ATM', scale = 'small' },
        { id = 'burglary', label = '空き巣', scale = 'small' },
        { id = 'grave', label = '墓場荒らし', scale = 'small' },
        { id = 'boost_d', label = 'ブースティング（D）', scale = 'small' },
        { id = 'boost_dp', label = 'ブースティング（D+）', scale = 'small' },
        { id = 'boost_c', label = 'ブースティング（C）', scale = 'small' },
        { id = 'fleeca', label = 'フリーカ', scale = 'semi_medium' },
        { id = 'cash_transport', label = '現金輸送', scale = 'semi_medium' },
        { id = 'drug_transport', label = '薬物輸送', scale = 'semi_medium' },
        { id = 'boost_b', label = 'ブースティング（B）', scale = 'semi_medium' },
        { id = 'boost_bp', label = 'ブースティング（+B）', scale = 'semi_medium' },
        { id = 'boost_a', label = 'ブースティング（A）', scale = 'semi_medium' },
        { id = 'boost_ap', label = 'ブースティング（+A）', scale = 'semi_medium' },
        { id = 'boost_s', label = 'ブースティング（S）', scale = 'semi_medium' },
        { id = 'jewels', label = 'バンジェ（宝石店強盗）', scale = 'medium' },
        { id = 'ambulance', label = '救急車強盗', scale = 'medium' },
        { id = 'vault', label = '金庫（ワイスピ）', scale = 'medium' },
        { id = 'nightclub', label = 'ナイトクラブ強盗', scale = 'medium' },
        { id = 'plane', label = '飛行機墜落', scale = 'medium' },
        { id = 'yacht', label = '客船', scale = 'semi_large' },
        { id = 'container', label = 'コンテナ強盗', scale = 'semi_large' },
        { id = 'dam', label = 'ダム強盗', scale = 'semi_large' },
        { id = 'thermite', label = 'サーマイト', scale = 'semi_large' },
        { id = 'artifact', label = 'アーティファクト', scale = 'large' },
        { id = 'pacific', label = 'パシフィック', scale = 'large' },
        { id = 'airfield', label = '飛行場（デラックスカー強盗）', scale = 'large' },
        { id = 'cayo', label = 'カヨぺリコ', scale = 'extra_large' },
        { id = 'carrier', label = '母艦', scale = 'extra_large' },
        { id = 'casino', label = 'カジノ', scale = 'special_large' },
    },
    -- ボーナス按分の業務配点。Dutyは600秒ごとに1pt、他は記録数×配点。
    points = { treatment = 2, revive = 3, maintenance = 15, refuel = 5, hospital = 1 },
}
