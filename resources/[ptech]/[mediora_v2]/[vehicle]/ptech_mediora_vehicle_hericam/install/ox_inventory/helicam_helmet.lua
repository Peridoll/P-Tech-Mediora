-- 導入先: ox_inventory/data/items.lua の return { ... } 内へ、この項目を追加。
-- 既存ファイル全体を置き換えないでください。ox_inventory再読込後に使用可能。
-- ショップ・配布先・価格はサーバー運営側で設定。専用画像は同梱していません。
-- リソース名を変更した場合はclient.exportの先頭も合わせてください。
['pmediora_scanhelmet'] = {
  label = 'レスキューヘルメット',
  weight = 1500,
  stack = false,
  close = true,
  consume = 0,
  client = { export = 'ptech_mediora_vehicle_hericam.useScanHelmet' },
},
