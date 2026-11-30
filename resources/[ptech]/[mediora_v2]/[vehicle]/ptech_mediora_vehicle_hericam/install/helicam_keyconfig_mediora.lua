-- 導入先: ptech_keyconfig_mediora のclientスクリプト。
-- 注意: キーコン本体のAPIは未確認。このファイルはHeriCamとの接続例です。
-- 現在のキーコン実装へ合わせて統合してから、そのリソースのmanifestに追加してください。
-- このファイルをHeriCamのmanifestへ追加しないでください。
-- ptech_keyconfig_coreは連携側の基盤。HeriCamからはdependency指定しません。
local hericam = 'ptech_mediora_vehicle_hericam'
local prefix = 'ptech_mediora_vehicle_hericam:helicam:'

local function attach()
  if GetResourceState(hericam) ~= 'started'
    or GetResourceState('ptech_keyconfig_core') ~= 'started' then return end
  local ok, descriptor = pcall(function() return exports[hericam]:helicamAttachKeyConfig(1) end)
  if not ok or not descriptor or descriptor.error then return end
  -- descriptorをキーコン画面の登録処理へ渡してください。
  -- 個人設定の変更:
  -- local result = exports[hericam]:helicamSetKeyConfig({
  --   revision = descriptor.revision,
  --   keys = { toggle={mapper='keyboard',key='G'}, vision={mapper='mouse_button',key='MOUSE_RIGHT'},
  --     zoomIn={mapper='mouse_wheel',key='IOM_WHEEL_UP'}, zoomOut={mapper='mouse_wheel',key='IOM_WHEEL_DOWN'} },
  -- })
  -- 結果にerrorがなければ、返されたdescriptorで表示を更新してください。
  -- 初期化: helicamSetKeyConfig({revision=descriptor.revision, reset=true})
end

AddEventHandler(prefix .. 'keyconfigOffer', attach)
AddEventHandler('onClientResourceStart', function(resource)
  if resource == GetCurrentResourceName() or resource == hericam or resource == 'ptech_keyconfig_core' then attach() end
end)
-- キーコン側の内部初期化が完了したときもattachを呼び直してください。
-- 機能リソースの停止時は、その設定項目を自分の画面から削除します。
-- 古いexport関数や関数参照を保持せず、その都度上記exportsを呼びます。
