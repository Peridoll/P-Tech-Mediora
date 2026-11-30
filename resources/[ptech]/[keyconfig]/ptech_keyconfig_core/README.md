# P-Tech KeyConfig Core

P-Tech共通の個人キー設定画面です。機能ごとの設定取得・保存は連携リソースへ委譲します。今回はMedioraのヘリカメラ連携を同時に追加しています。

## 導入・利用

1. `ptech_keyconfig_core` と `ptech_keyconfig_mediora` をresourcesへ配置します。
2. `install/server.cfg` の2行をserver.cfgに追加します。既存のヘリカメラのensureより前に置いてください。
3. サーバーコンソールで `refresh` 後、次の順で起動します。

```cfg
ensure ptech_keyconfig_core
ensure ptech_keyconfig_mediora
```

ゲーム内で `/ptech_keys` を実行し、操作ごとのキーを選択して保存します。閉じるボタンまたはEscで終了します。コマンドは `config/config.lua` で変更できます。画面を開くための標準キー割り当ては追加していません。

Core自身の必須依存はありません。Mediora連携側にはこのCoreが必須です。ヘリカメラは任意接続で、導入済みの `ptech_mediora_vehicle_hericam` を使用します。

## 設定

- キーボード、マウス左右、ホイール上下、未設定を選択できます。
- キー保存・初期化は機能側のAPIを使用します。保存失敗や競合時はエラーを表示します。
- 「再取得」は編集中の内容を破棄して現在の設定を読み直します。
- 連携停止・再接続の通知だけでは入力中の内容を上書きしません。
- 稼働中の連携を再起動する場合は、サーバーコンソールから `restart ptech_keyconfig_mediora` を実行します。Coreを再起動する必要はありません。

実装範囲・API・確認結果は [DEVELOPMENT.md](DEVELOPMENT.md) を参照してください。FiveM実機未検証です。
