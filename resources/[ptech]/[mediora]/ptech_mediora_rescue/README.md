# Mediora Rescue

ダウン中のプレイヤーをヘリで病院へ搬送します。体力・死亡状態・Medioraの傷は変更しません。

## 利用条件

- 手動搬送: CoreタブレットのPD／その他の有効・無効設定と待機時間を使用します。待機終了後、設定キー（初期R）を3秒長押しします。今回の変更で手動利用条件は変更していません。
- 自動搬送: 全プレイヤー対象。職業・勤務状態・手動利用の可否に関係なく、サーバーが30分間の継続ダウンを確認するとキー操作なしで搬送を開始します。
- 途中で蘇生した場合は時間をリセット。キャラクター変更・ped変更・切断・Rescue再起動でも計測をリセットします。起動前のダウン時間は遡って加算しません。
- 同じダウンで病院への搬送に成功した場合、自動で再搬送しません。手動搬送の成功も対象です。失敗時は60秒以上の間隔で再試行します。

## 搬送動作

フェードアウト後に専用バケットへ移し、ローカル生成のヘリと操縦士NPCに搭乗します。最大60秒飛行し、病院上空に到達すると、または上限時間で再度フェードアウトして病院入口へ配置します。元のバケットへ戻して機体を削除します。蘇生は行わず、ダウンしたまま医療へ引き渡します。

搬送先はRescueで指定済みのConfig.Hospital.Helipad／Entranceを使用します。今回の自動搬送追加では座標を変更していません。

## 設定と依存関係

依存: ox_lib、ptech_mediora_core、qbx_core、OneSync。

| 設定 | 現在値 | 用途 |
|---|---|---|
| Config.AutoRescue.Enabled | true | 全員への自動搬送を有効化 |
| Config.AutoRescue.DelayMinutes | 30 | 継続ダウンから自動搬送まで（分） |
| Config.AutoRescue.RetrySeconds | 60 | 自動搬送の再試行間隔（秒） |
| Config.Key | R | 手動要請の初期キー |
| Config.HoldDuration | 3.0 | 手動要請の長押し時間（秒） |
| Config.Helicopter.TestDuration | 60.0 | 飛行上限（秒） |
| Config.Hospital.Helipad／Entrance | 従来のPillbox座標 | 目標上空／搬送後の配置先 |

手動待機時間はCoreのgetRescueSettingsを使用します。Config.Countdownは現在の有効な搬送処理では使用しません。

## 反映と確認

変更ファイルはconfig.lua、main/client/client.lua、main/server/pickup_test.luaです。fxmanifest.luaが読み込む現行経路だけを変更しており、旧実装は起動しません。

依存リソース起動後、サーバーコンソールで以下を実行します。

```text
ensure ptech_mediora_rescue
restart ptech_mediora_rescue
```

自動搬送・手動搬送は既存のCoreサイドバーで搬送状況を表示します。F8の[rescue_pickup]ログでDOWN／START／BOARD_OK／TRANSPORT_ARRIVAL／CLEANUPを確認できます。

Lua 5.4構文確認と、自動搬送・既存Core接続の模擬試験を実施済みです。FiveMで30分待機した自動発動、機体物理、通信遅延、設定された到着地点への搬送は実機未検証です。試験の詳細はdev/DEVELOPMENT.mdを参照してください。

## 自動搬送後の無料蘇生・到着通知

- ダウン後30分の自動搬送に限り、到着・降機・画面復帰後に操作なしでその場で無料蘇生します。
- PDが手動で呼び出した搬送では蘇生しません。
- PD到着時、同じルーティングバケットで勤務中のEMS全員へ「PDが緊急搬送されました」を標準通知し、短い操作音を鳴らします。独自HTMLの変更はありません。
- 無料蘇生には wasabi_ambulance のサーバー側 RevivePlayer export が必要です。停止中は蘇生できません。
- 到着後の自動蘇生・通知音のFiveM実機動作は未検証です。
