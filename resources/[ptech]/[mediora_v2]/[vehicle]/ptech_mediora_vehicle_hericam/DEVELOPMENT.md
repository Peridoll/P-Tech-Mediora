# HeriCam 開発記録

## 2026-11-30 独立リソースへの本実装

- 状態：ローカル開発用ファイルへ本実装。FiveM実機未検証。Git管理操作なし。
- 引き継ぎ：`mediora_helicam_draft_20261130.zip`。SOURCE.json記載の取得元は `Peridoll/P-Tech-Mediora`、`feature/dev`、`badbc99d19b314559eb1a3d23e07479b853e7af5`、基準 `v0.5.12`。
- ZIPはMedical向けの差分パッケージ。Medicalのmanifest・index.html・README・開発記録は上書きせず、必要なヘリカメラ用ファイルのみ移植した。
- 実装先：`resources/[ptech]/[mediora_v2]/[vehicle]/ptech_mediora_vehicle_hericam`。
- イベントprefixとexport呼び出し先を `ptech_mediora_vehicle_hericam` に変更し、共有テーブルを `MedioraHelicam` に変更。専用manifest・HUD HTML・資料を追加した。
- 元のZIPは移動・削除せず保持している。リソース起動には不要。

## 確定仕様と実装

- EMS勤務者の同乗をサーバー側で確認し、操縦席・助手席の利用者にカメラを許可する。後部座席のEMSも同乗条件に含む。
- 降車・勤務終了・乗員変更・切断・リソース停止・通信失効時にセッションを終了。機体の操縦キー・速度・エンジンには変更を加えない。
- 初期キーは起動・映像切替・拡大・縮小すべて未設定。標準表示名は `ヘリカメラ(調整中)`。独自キーコンとの接続exportを公開し、5秒の復帰猶予後に標準キーを登録する。
- モデル共通の汎用初期値を用意し、モデル別上書きと管理者限定の1台単位の設定を実装。永続IDは `qbx_vehicles:GetVehicleIdByPlate` / `GetPlayerVehicle` で照合する。
- 人物スキャンは250msごとにサーバー座標を配信。同じルーティングバケット、距離内、最大128人。ヘリ600m、ヘルメット100m。自分と同じヘリの乗員は除外。古い座標は1200msで非表示。
- 地形を実際に削除せず、NUIの不透明な暗色背景で世界を隠し、受信座標をぼんやりした光として投影する。対象はプレイヤー。NPCは対象外。
- ヘルメットは所持スロットとキャラクターをサーバーで継続確認。脱いだ場合・アイテム消失・死亡・失効で終了し、元の帽子と暗視状態を復元する。

## 依存関係・接続

- 必須：OneSync、ox_lib、qbx_core、ox_inventory。
- 任意：qbx_vehicles（個別設定の保存）、ptech_keyconfig_core / ptech_keyconfig_mediora（専用キー設定）。Medical・Vehicles・Coreは不要。
- 手動登録ファイル：`install/ox_inventory/helicam_helmet.lua`。
- ローカルの `D:/FiveM/dev/Novill Resource/ox_inventory/data/items.lua` にヘルメット項目を追加。既存アイテムを維持する。
- `install/helicam_keyconfig_mediora.lua` は接続例。キーコン側の画面・保存APIが未配置のため、本番キーコンへの組み込みは未検証。
- export：`helicamGetKeyConfig`、`helicamAttachKeyConfig(1)`、`helicamSetKeyConfig(request)`、`useScanHelmet(data, slot)`。Attach/Setは設定した連携リソースからの呼び出しのみ許可。
- イベント：`ptech_mediora_vehicle_hericam:helicam:keyconfigOffer` / `keysChanged`。

## 試験

- JavaScript構文：HUDスクリプト2ファイルの `node --check` を通過。
- ブラウザー表示：実HTML/CSS/JSをChromeで読み込み、720p/1080p、表示・終了、4モード、ヘルメット、スキャンの暗色背景、光の再利用・消去、不正座標除外、文字列のHTML非解釈を確認。ページエラーなし。
- manifestに列挙したローカルファイルと、新リソース名への呼び出し先を確認。
- Lua構文・Luaモック試験：この環境には起動可能なPython/Luaがなく、検証依存パッケージの取得もネットワークの名前解決エラーで失敗したため、未実施。
- 引き継ぎのPython/Lupa試験2本とDOM試験は新リソース名に合わせて保持。Python/Lupa、linkedom/postcssが利用できる環境での再実施が必要。Cloud側の記載結果をローカルで再実施済みとは扱わない。
- FiveM実機試験、サーバー上のアイテム使用、専用キーコン接続試験は未実施。

## 残課題・実機確認

- FiveMで操縦席・助手席・同乗EMS勤務条件、暗視・サーマル、マウス操作と飛行操作の併用を確認する。
- 別プレイヤーとの人物座標・屋内外・別バケット・同期外の投影を確認する。サーバーが最後に把握した座標を使うため、通信遅延の完全な補正ではない。
- 機体ごとの取付位置・可動域、永続ID保存、再起動後の復元、ACE権限を確認する。
- ヘルメットの装備番号・所持品登録・使用・脱着・死亡・再接続を確認する。
- 専用キーコン完成後に起動順・停止・復帰・5秒フォールバックを実機確認する。

## 2026-11-30 初期キーと対象機体の変更

- ユーザー確定：初期キーを未設定にし、標準キー設定へ「ヘリカメラ(調整中)」の操作項目を追加。初期の対象機体は `polmav`。
- 4操作を空文字の未割当に変更。未割当をキー検証で許可し、専用入力処理から空キーをネイティブへ渡さないようにした。
- 標準登録の初期値にはconfigを使用し、専用キーコンに保存された個人キーを流用しない。既にFiveMに保存されたプレイヤーの割当は維持する。
- 共通のカメラ有効値をfalseにし、polmavのモデル設定のみtrue。既存の管理者による個別機体設定は引き続き優先する。
- 変更：config/helicam.lua、main/shared/helicam.lua、main/client/helicam_keys.lua、README.md、本資料、関連試験の設定値。
- 静的に未割当時の分岐・登録名・polmav設定を確認。Lua構文・Luaモック・FiveM実機試験は実行環境がなく未実施。
