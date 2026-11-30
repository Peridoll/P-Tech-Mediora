Config = {
  -- 共通キー設定本体。Mediora連携は本体を前提に動作します。
  CoreResource = 'ptech_keyconfig_core',
  -- 接続できなかった機能の再接続間隔（ミリ秒）。
  RetryMs = 5000,
  -- 今回の対象はヘリカメラのみ。対象側にはキーコンの必須依存を追加しません。
  HericamResource = 'ptech_mediora_vehicle_hericam',
  -- 実リソース名と分離した画面上の表示名です。
  Title = 'Mediora / ヘリカメラ',
}
