-- 導入先: ox_inventory/data/items.lua の return { ... } の内側に貼り付けてください。
-- 同名アイテムがある場合は追加せず既存定義を更新してください。
-- このファイルをそのまま実行/ensureしてもアイテムは登録されません。
-- 反映後にサーバーを再起動してください（ox_inventoryへの依存リソースも再読込が必要です）。
['pmediora_supplybox'] = {
  label = '医療物資', weight = 500, stack = true, close = true, consume = 0,
  server = { export = 'ptech_mediora_logistics.openDeliveryBox' },
  client = { image = 'https://raw.githubusercontent.com/Peridoll/P-Tech-Mediora/feature/dev/resources/%5Bptech%5D/%5Bmediora%5D/ptech_mediora_logistics/install/images/pmediora_supplybox.png' },
},
['pmediora_specialbox'] = {
  label = '特注医療物資', weight = 500, stack = true, close = true, consume = 0,
  server = { export = 'ptech_mediora_logistics.openDeliveryBox' },
  client = { image = 'https://raw.githubusercontent.com/Peridoll/P-Tech-Mediora/feature/dev/resources/%5Bptech%5D/%5Bmediora%5D/ptech_mediora_logistics/install/images/pmediora_specialbox.png' },
},
