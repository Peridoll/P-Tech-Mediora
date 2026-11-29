# Coreタブレットの導入

このフォルダー全体が ptech_mediora_core の内容です。
稼働側へは config・fxmanifest.lua・main・install/schema.sql をまとめて反映してください。

アイテム名は pmediora_tablet、呼び出し先は ptech_mediora_core.useTablet。
ox_inventory の data/items.lua には install/ox_inventory/items.lua の項目を統合します。
画像は install/ox_inventory/items.lua の client.image に指定した公開GitHub URLから読み込みます。
アイテム定義を導入先へ統合するときは、client.image のURLも反映してください。

Core差し替え後にサーバーコンソールで restart ptech_mediora_core を実行。
アイテム定義も変更した場合、開発サーバーで ox_inventory の再起動も必要です。

F8に次の2行が出ることを確認してください。

    [ptech_mediora_core] Tablet 0.2.3: useTablet registered (item=pmediora_tablet)
    [ptech_mediora_core] Tablet 0.2.3: UI ready

1行目がなければ修正版のクライアント処理が読み込まれていません。
1行目だけならNUIの読み込み・初期化を確認してください。
両方出て使用できない場合は、使用時の通知とF8ログを確認してください。

ゲーム内での起動は未検証です。

## CoreのDB初期化

Core起動時にMP・勤務時間・業務実績の9テーブルを自動作成し、必要な列を確認します。
既存テーブルとデータは削除しません。起動後、サーバーログの `Core database ready (9 tables)` を確認してください。
CREATE権限がない環境ではDB管理者が `install/schema.sql` を先に実行してください。既存テーブルは作成をスキップします。
初期化に失敗した場合は30秒後に再試行します。準備完了まではMP・実績APIは `database_not_ready` を返します。
勤務中の保存失敗分と、切断・退勤で終了した区間の未保存分は次の保存時に再試行します。Coreプロセス停止を跨ぐ保持は保証しません。
実DBでの作成・保存確認、FiveM実機検証は未実施です。

## 業務画面の反映

1. Core全体を配置し、`config/operations.lua` の病院口座名（`society`）を実DBの `okokbanking_societies.society` と一致させます。標準値は `ambulance`。接頭辞がある環境では接頭辞も指定してください。
2. 既存DBに列が不足する場合は起動時にALTERを実行します。CREATE・ALTER権限がない場合はDB管理者が `install/schema.sql` と `install/migrate_operations.sql` を実行します。
3. Medicalの `main/server/server.lua`・`main/server/wounds.lua`、Hospitalの `main/server/activities.lua` も今回の変更分を統合します。他のローカル差分を丸ごと上書きしないでください。
4. 今回の `resources/nova-radio` v1.5.4本体には、設定・勤務制限・EMSタブレット連携を反映済みです。このnova-radioを使用する場合、append_server.luaの追加適用は不要です。別環境の既存nova-radioへ統合する場合は、config.luaの帯域・requireDutyを合わせ、install/nova-radio/append_server.luaをserver/main.lua末尾へ1回だけ統合してください。別server_scriptとしての登録・二重追記は避けてください。
5. Core・Medical・Hospital・nova-radioを開発サーバーで再起動し、一般隊員・審査者・管理者で画面と残高を確認します。Core単体再起動で利用側パネルが消えた場合は利用側から再登録が必要です。

任意依存：okokBanking（精算）、nova-radioとpma-voice（事件対応）、Medical・Hospital（自動実績連携）。未導入時は対象機能が利用不可となり、Coreの他機能は維持します。導入中のokokBankingはUseQBManagement・UseQBBankingがともにfalseで、societiesテーブルを使用していることを確認しました。銀行実装を変更した場合は精算アダプターも見直してください。

### 送金結果が未確認の場合

資金引落・Qbox入金・履歴保存は異なるサービスを跨ぐため、Core停止や通信断の発生箇所によっては支払結果が未確認になります。その場合は `paying` と支払journal（payoutsテーブル）を残し、再送金を停止します。管理者が病院口座・個人口座・journalのprepared/debited/credited/settledを照合してください。照合せず状態を戻したりjournalを削除すると重複支払につながります。全体を一括した分散トランザクションの保証はありません。

ボーナスは固定額の配分対象の回答待ちです。現設定では計算・確定を停止し、未確定の対象者ルールで正式な配分を作れないようにしています。

無線の勤務条件（2026-11-27）: 上記config.luaとserver/main.luaを両方反映してください。2〜20番の警察・EMS帯は勤務必須です。管理者バイパスでも勤務条件は免除しません。退勤した参加者は既存の定期チェック（5秒）で切断されます。Core側のタブレット参加判定も勤務外を拒否します。

本体反映状況（2026-11-27）: `resources/nova-radio` には直接反映済みです。このリソースを稼働側へ配置してnova-radio・ptech_mediora_coreを再起動してください。`D:/FiveM/dev/Novill Resource/[voice]/nova-radio` の別コピーはこの作業では変更していません。
