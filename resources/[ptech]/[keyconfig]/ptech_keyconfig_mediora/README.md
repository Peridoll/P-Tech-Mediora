# P-Tech KeyConfig Mediora

共通キー設定 `ptech_keyconfig_core` とMedioraのヘリカメラを接続します。Coreを維持したまま、この連携リソースだけをリロードできます。

## 導入・利用

```cfg
ensure ptech_keyconfig_core
ensure ptech_keyconfig_mediora
ensure ptech_mediora_vehicle_hericam
```

キー設定画面は `/ptech_keys`。カメラ起動・終了、映像モード切替、拡大、縮小を設定します。初期値は現行HeriCamの設定に従い、現在は未設定です。画面の表示名は `config/config.lua` の `Title` から変更できます。

必須依存は `ptech_keyconfig_core`。HeriCamにはキーコンを必須依存として追加しません。HeriCamが停止している間は項目を外し、再起動時に接続します。連携の再接続試行は5秒間隔です。

設定はHeriCam側に保存し、実入力もHeriCamが処理します。EMS勤務・搭乗条件などはHeriCamの既存仕様に従います。導入用server.cfgの例と正式な開発資料は、共通Coreの `install/server.cfg`・`DEVELOPMENT.md` を参照してください。

本実装済み、ブラウザのNUIモック試験済み。Lua・FiveM実機未検証です。
