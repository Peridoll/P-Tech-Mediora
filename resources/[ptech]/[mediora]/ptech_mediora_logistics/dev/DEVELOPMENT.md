# Development notes

## 医療道具の購入価格（2026-11-27）

- ユーザー指定の12種類をConfig.PurchasePricesで設定。医療バッグはユーザー指示により購入対象外。Medicalのアイテム定義読込後にbuyPriceを適用し、通販・窓口・箱内容の購入価格換算で共通使用する。
- 救急キット30000、高級包帯（medicatedbandage／既存表示は薬品包帯）9000、医療用包帯（bandage）6000、冷却スプレー12000、冷却パック4000、保護ギプス15000、縫合キット15000、針と糸8000、摘出キット15000、ピンセット3000、火傷クリーム8000、点滴15000。
- 窓口購入の既存倍率1.2は維持。売却価格・Medicalの治療請求額・アイテム使用処理は変更しない。既存の購入額以上の道具売却を拒否する判定は維持。
- 検証：実際のMedical定義を読み込み、12種類の価格・バッグ除外・既存売却価格の維持をLuaで確認。変更Luaの構文とdiff --checkは正常。既存test_procurement.pyは回収・箱精算を通過後、off duty receiveでモックのinvがnilになり失敗。PurchasePricesを空にした比較実行でも同じ箇所で失敗したため、今回の価格設定による発生ではない。受取全体の回帰試験は未完了。
- FiveM実機未検証。

## Resource layout

```text
ptech_mediora_logistics/
├── config.lua                            # Framework, locations, economy, and progress settings
├── recipes.lua                           # Crafting and daily special-carton recipes
├── install/
│   ├── images/                           # Carton inventory icons
│   └── ox_inventory/items.lua            # Medical item catalog and effects metadata
├── main/
│   ├── client/client.lua                 # Markers, prompts, and menus
│   ├── server/server.lua                 # Inventory, carton state, economy, and crafting
│   └── ui/progress/logistics.svg          # Crate animation rendered by Core
├── dev/
│   ├── README.md
│   └── DEVELOPMENT.md
└── fxmanifest.lua
```

## 購入上限の撤廃・購入ボタン確認（2026-11-27）

- ユーザーから「購入上限不要、購入ボタンが押せない」との報告。Coreのカート追加・数量入力max・購入ボタン・送信判定からshopLimit依存を削除し、通販サーバーの100個判定も撤去しました。カタログにlimitがない場合も購入可能です。
- 現地購入の数量上限も撤去。Config.Economy.maxTransactionItemsは道具売却の上限として残します。非正数/小数/非有限値や価格改ざんは引き続き拒否します。
- 注文金額列をBIGINT UNSIGNEDへ拡張（起動時に既存列を確認して移行）。表示/決済で正確に扱える整数の範囲は技術的な検証として維持します。残高確認・bank決済・重複注文キーによる二重決済防止は維持。
- 大量のスタック可能商品に対し数量分の保管スロットを作らず、実際に必要なスタック数で注文保管庫を登録。ロッカー受取時の実所持容量チェックは維持します。
- dev/tests/test_shop_ui.cjsでCoreの実コードをDOM模擬で実行。limitなしのカタログ、150個追加、数量欄から30万個入力、購入ボタン有効化、30億円の送信、連打防止、決済失敗後のカート保持と操作復帰を確認。
- Lua模擬試験で100個超の購入、30億円の注文保存、スタック1枠保管、不正数量拒否、既存ロッカー一括受取・回収・地点管理を回帰確認。実機の購入不能の解消は未確認です。
- 変更ファイル: Core main/ui/tablet.js、Logistics main/server/orders.lua・main/server/server.lua・main/client/client.lua・config.lua・dev/tests/test_shop_ui.cjs（新規）・dev/tests/test_procurement.py・dev/README.md・dev/DEVELOPMENT.md。
- 構文・模擬試験・差分チェック通過。実DBの列型移行とFiveM購入は実機未検証。反映後はCoreとLogisticsを再起動。DBのALTER権限が必要です。Git管理操作は行っていません。

## 物資箱の説明に売却先を表示（2026-11-27）

- 回収したランク物資箱のmetadata.descriptionへ「売却先: 拠点名一覧」を表示。全医療物資メニューで売却できる仕様を維持し、1地点への行先固定は行っていません。
- 拠点名は現在の有効な医療物資メニュー一覧から生成。道具売却OFFの拠点も箱は売却可能なので一覧に含めます。裏ランク・基準価格・中身は公開しません。
- 所持中の既存箱は起動時・プレイヤー読込時・箱使用時に更新。管理者がメニューを追加/改名/削除したときもオンライン所持箱の説明を更新します。倉庫内の箱は次の所持読込/使用時に反映。旧形式の宛先固定箱は従来の説明を維持します。
- 変更ファイル: main/server/server.lua、main/server/hospitals.lua、dev/tests/test_procurement.py、dev/DEVELOPMENT.md。
- Lua構文・模擬試験・差分チェック通過。新規箱の行先一覧、既存箱、追加/改名/削除、所有者/キュー情報の維持、ランク非公開を確認。実機未検証。反映後はLogisticsを再起動してください。Git管理操作は行っていません。

## 医療物資メニューの設置管理（2026-11-27・追加仕様）

- 管理者のEMSタブレット「設定 → 医療物資メニューを設定」から、現在地への設置、既存地点の一覧、地点名・道具売却可否の変更、確認付き削除に対応。
- 新設時は道具売却OFFが初期値。既存Config.Hospitalsは初期配置として引き継ぎ、従来の道具売却地点（pillbox）のみ初期ON。設置・変更・削除はKVPへ保存し、全クライアントへ再起動なしで同期します。
- 物資箱売却は全有効地点で従来どおり可能。地点IDごとの倍率計算・日替わり更新式は変更せず、名前や道具売却設定の変更でも地点IDを維持します。道具売却OFFは箱売却を止めません。
- 道具売却のカタログ取得・実取引の両方をサーバー側で地点設定と照合。現地購入は既存のtradeHospitalIdに限定したままです。管理権限はロッカー設置と同じCoreの管理者ACE＋タブレット所持です。
- 医療物資メニューの入口は従来どおり現地Eキー。個人ロッカーのターゲットと管理場所は独立しています。メニュー削除で通販購入・注文保管が停止しないよう、注文保管の固定病院地点への依存を解消しました。
- 削除地点は非表示・操作不可ですが、旧箱の宛先参照用に記録を保持します。既存の箱や受取品を削除しません。再起動時に削除済みの初期配置を復活させません。
- 変更ファイル: Logistics main/server/hospitals.lua（新規）・main/server/server.lua・main/server/orders.lua・main/client/client.lua・config.lua・fxmanifest.lua・dev/tests/test_procurement.py・dev/README.md・dev/DEVELOPMENT.md、Core main/client/tablet.lua・main/ui/progress.html・main/ui/tablet.js。
- 模擬試験: 管理者/非管理者、設置、道具売却ON/OFF、OFF地点での箱売却と倍率精算、設定変更時の倍率維持、削除後の拒否、古い編集要求の拒否、KVP再読込後の削除維持、pillboxメニュー削除後の通販継続と既存回帰を確認。
- Lua/JavaScript構文・HTML ID/NUI接続・差分チェックを実施。実機のメニュー表示・全クライアント同期・再起動保存は実機未検証。新規hospitals.luaとmanifest、Core接続を一緒に反映して両リソースを再起動してください。Git管理操作は行っていません。

## クラフト廃止と個人ロッカー受取（2026-11-27・現在の仕様）

- 特注医療物資の作成と医療道具クラフトを削除。病院メニュー・クライアント操作・サーバーイベント/カタログ・recipes.luaとmanifest読込を撤去しました。既に所持している旧箱の開封/精算は残し、所持品は消しません。
- 日付計算の日本時間設定をConfig.TimezoneOffsetHoursへ移動し、日替わり抽選や旧箱の日時判定は維持します。
- Coreタブレット「設定 → 個人ロッカーを設定」から「現在地に設定」「設置を解除」が可能。設置権限はCoreと同じ管理者ACEとタブレット所持で毎回検証し、EMS階級での地点管理権限とは別にしています。
- 設置場所はLogisticsのKVPへ保存。解除/移設でもスタッシュの中身は削除しません。全EMSが利用する1つの入口で、中身はcitizenidごとに分離します。
- ox_targetの球ゾーンに「スタッシュを開く」「物資を受け取る」を表示。個人スタッシュは設定したスロット・重量上限で登録。注文品はこのスタッシュに混ぜません。
- 通販は従来どおりbank即時引落し・無期限保管。旧注文の未受取残数も含め「物資を受け取る」で全注文をまとめて所持品へ渡します。固定病院窓口からの受取/注文スタッシュ直接開放は撤去しました。DBのhospital_idは既存互換用にpillboxのままですが、実際の受取場所は管理者が設置したロッカーです。
- 受取時にEMSジョブ・場所・所有者を再検証。勤務外受取を維持し、個人別ロックで二重処理を防ぎます。全注文の重量・スロット・アイテム登録を確認し、持てない場合は未受取のまま保持します。
- 配送用の内部注文スタッシュから取り出して所持品へ追加。途中失敗時は移動済み分を戻します。復元失敗や受取状態保存失敗はログに記録するため、管理者による照合が必要です。DBとox_inventoryを跨ぐ実サーバークラッシュ耐性は実機未検証です。
- ox_targetを依存に追加。新ファイルmain/client/lockers.lua・main/server/lockers.luaをmanifestと一緒に配置し、Coreの管理者判定exportとNUI接続/ボタンも併せて反映してください。
- 変更ファイル: Logistics config.lua・fxmanifest.lua・main/client/client.lua・main/client/lockers.lua・main/server/server.lua・main/server/orders.lua・main/server/points.lua・main/server/lockers.lua・dev/tests/test_procurement.py・dev/README.md・dev/DEVELOPMENT.md、Core main/server/tablet_admin.lua・main/client/tablet.lua・main/ui/progress.html・main/ui/tablet.js。recipes.luaは削除。
- 模擬試験: 管理者による設置/解除・非管理者拒否・本人のスタッシュ/別人拒否・勤務外受取・遠隔拒否・50件超一括・容量不足で保持・途中付与失敗の復元・再受取で二重付与しない動作・クラフトイベント撤去と従来の回収試験を確認。
- Lua/JavaScript構文・HTML ID/NUI接続・差分を確認。ターゲット表示・実インベントリ移動・KVP/スタッシュの実際の再起動永続化は実機未検証。CoreとLogisticsを再起動して確認してください。Git管理操作は行っていません。

## 箱取得失敗の調査・エラー表示修正（2026-11-27）

- ユーザーの症状は回収バー完了後に箱が増えない状態。読み取り可能なD:/FiveM/dev/Novill Resource/ox_inventory/data/items.luaを確認し、pmediora_supplyboxとpmediora_specialboxの登録がないことを確認しました。稼働中サーバーの実際の定義は未確認です。
- 通常箱未登録は回収枠を確保する前に明示して停止。中身に使える道具がない場合、AddItemが容量不足・アイテム未登録・インベントリ未読込で失敗した場合も理由を表示し、サーバーログへ記録します。
- 付与失敗時は個人回収枠を戻す既存動作を維持。再試行で一度だけ付与できることを模擬確認。
- 手動導入用のinstall/ox_inventory/supply_boxes.luaを追加。ox_inventory/data/items.luaのreturnテーブル内へ定義を貼り付ける形式です。従来のinstall/ox_inventory/items.luaはConfig.Items代入を含むため、ファイル全体を貼り付けないでください。
- 外部ox_inventoryフォルダーは書き込み許可範囲外なので変更していません。ユーザーによる定義追加とサーバー再起動が必要です。未導入状態のまま実機復旧済みとは扱いません。
- 変更ファイル: main/server/server.lua、main/server/points.lua、install/ox_inventory/supply_boxes.lua、dev/tests/test_procurement.py、dev/README.md、dev/DEVELOPMENT.md。
- Lua構文、導入用定義の構文、未登録時表示・容量不足理由・枠の復元・再試行・既存回帰試験を確認。実機未検証。Git管理操作は行っていません。

## 地点数表の配列インデックスずれを修正（2026-11-27）

- Luaの難易度1〜5の連番テーブルがNUIへJSON配列として渡ったとき、JavaScriptが難易度番号をそのまま配列添字に使っていた不具合を修正。
- 配列はgrade-1、キー付きオブジェクトはgradeで読むよう、登録数・抽選枠の両方に適用。難易度5が未登録のときのオブジェクト形式と、全難易度登録後の配列形式が切り替わっても対応します。
- 設定の10/9/6/3/2は変更していません。ずれて9/6/3/2/0・合計20と表示されていたケースを回帰試験に追加。
- dev/tests/test_point_counts.cjsで実際のCore取得/描画関数を実行し、登録数39→40、難易度5の0→1、抽選枠合計30、再取得、古い応答の破棄を確認。node dev/tests/test_point_counts.cjsで実行可能です。
- 変更ファイル: Core main/ui/tablet.js、Logistics dev/tests/test_point_counts.cjs・dev/DEVELOPMENT.md。JavaScript構文・模擬試験・差分チェック通過。実機未検証。反映後はCoreを再起動。Git管理操作は行っていません。

## 地点数の表と再取得（2026-11-27）

- Coreタブレットの物資回収地点管理に、難易度1〜5の登録数・1日の抽選枠・合計の表を追加。
- タブレットを開くたび、および設定画面へ移動するたびに既存のtabletLogisticsStateから最新数を再取得。ホームを表示中でも開いた時の取得結果を反映できるようにしました。
- 再取得時は古い表を消して取得中を表示。同じタブレット表示中の要求が前後しても、古い応答が新しい数を上書きしません。閲覧権限は院長・副院長のままです。
- 変更ファイル: Core main/ui/progress.html・main/ui/tablet.js・main/ui/tablet.css、Logistics dev/DEVELOPMENT.md。
- JavaScript構文・差分チェック、実際の取得/描画関数をNode VMで動かす確認を実施。19→20の更新、合計、0件、古い応答の破棄を確認。実機未検証。反映後はCoreを再起動。Git管理操作は行っていません。

## 地点の新規登録失敗を修正（2026-11-27）

- 確認済みの不具合: 新規地点INSERTの列とパラメーターは8個だが、SQLのプレースホルダーだけ9個になっていました。8個へ修正しました。
- キャラクターPed未取得時のエラー文を追加。既存地点・DB構造・抽選仕様は変更していません。
- dev/tests/test_procurement.pyのDB模擬処理で全INSERTのプレースホルダー数とパラメーター数を照合。管理者による新規登録・座標/難易度/初期重みの保存・一覧への即時反映も追加検証しました。旧不一致を見逃していた試験を補っています。
- 変更ファイル: main/server/points.lua、dev/tests/test_procurement.py、dev/DEVELOPMENT.md。構文確認・模擬試験・差分チェックを実施。実DB/FiveM実機未検証。反映後はLogisticsを再起動してください。Git管理操作は行っていません。

## 地点一覧メニューの本実装（2026-11-27）

- 院長・副院長のCoreタブレット「設定 → 物資回収地点の管理 → 登録地点の一覧」から、全登録地点を名前順のox_libメニューで表示します。デバッグONや現地への移動は不要です。
- 地点名を選ぶと「地点名・難易度を変更」「この地点へテレポート」「地点を削除」を表示。一覧には難易度・重み・識別用IDも表示し、同名地点を区別できます。
- 編集・削除は遠隔操作に対応。削除は確認ダイアログを経由し、実行後は一覧を取り直します。編集後も一覧へ戻ります。
- 操作ごとにサーバー側で院長・副院長の階級とタブレット所持を検証。削除済みID・無効IDは拒否します。
- テレポートはサーバーの登録座標の1m上へ本人だけを移動。クライアントから任意座標を受け取りません。乗車中は降車を案内して移動を拒否し、車両や同乗者を動かしません。
- Coreはタブレットのフォーカスを解放してから地点メニューを開きます。既存の現地Eキー編集も維持します。
- 変更ファイル: Logisticsのmain/server/points.lua・main/client/client.lua・dev/tests/test_procurement.py・dev/README.md・dev/DEVELOPMENT.md、Coreのmain/client/tablet.lua・main/ui/progress.html・main/ui/tablet.js。
- 模擬試験: 全候補一覧・名前順・一般隊員の拒否・遠隔編集/削除・難易度の範囲・登録座標への移動・乗車中拒否・権限の再検証・削除済み地点の拒否を確認。既存の回収・通販試験も通過。
- Lua/JavaScript構文とHTML ID/NUIルート接続、差分の空白を確認。FiveM実機のメニュー表示・テレポート・地形読込は実機未検証。
- 導入はCoreとLogisticsの変更ファイルを併せて反映して両方を再起動。DB構造の追加変更はありません。Git管理操作は行っていません。

## 追加設計の本実装（2026-11-26・現在の仕様）

- 日30枠の調整用初期配分を難易度1〜5＝10・9・6・3・2に変更。30という総数はCloudWorkでの仮置きをそのまま設定値として引き継いでいます。現在は候補19地点のため実出現19地点。候補不足を重複抽選や架空座標で補充しません。
- 裏ランクの採用価格C/UC/R/SR/E＝10/12.5/15/17.5/20万円を反映。全ランクが既存の難易度別抽選テーブルの対象になります。確率は従来からの調整用初期値です。
- 回収日の切替は日本時間17時。16:59:59までは前の回収日、17:00:00から新しい回収日。地点抽選と個人回収枠に同じ日付キーを使用し、同じ回収日の再起動では再抽選しません。サーバー停止中に17時を過ぎた場合は次の起動時に新しい回収日を読み込みます。
- 地点の抽選重みは追加時100。難易度ごとに重みの合計から選び、選択済み候補を外して次を抽選します。同日の同一地点の重複選出はありません。
- 通常プレイヤーがブリップ表示距離へ入ったことをサーバー側で距離・Duty・有効地点と照合し、その地点の最初の発見で重みを20減らします。全員共通・地点ごと回収日1回。条件付きUPDATEで同時発見による二重減算を防ぎます。
- 重みは下限1で永続保存し、翌日以降も持ち越します。回収毎-1と最初の回収-10は撤回された途中案のため実装しません。連日選出は禁止せず、発見後の重み低下で選ばれにくくします。
- デバッグ表示だけでは発見として減算しません。デバッグの現地編集メニューには現在の重みを表示します。回収開始時にも同じ発見処理を通すため、クライアントの発見通知欠落で減算が抜けません。
- 地点DBへweightとlast_discovered_dayを自動追加。既存候補は初回移行時100、既に設定済みの重み・削除フラグ・地点編集・個人回収履歴を上書きしません。
- 今回の変更ファイル: config.lua、main/server/points.lua、main/client/client.lua、dev/tests/test_procurement.py、dev/README.md、dev/DEVELOPMENT.md。Coreなど他作業の差分には変更を加えていません。

### 今回の検証

- Python＋Lupa（Lua 5.4）による模擬試験をdev/tests/test_procurement.pyへ保存。実行例: `python dev/tests/test_procurement.py`。試験環境にlupaが必要です。
- 難易度別枠と候補不足、共通抽選、個人回収・キャラ分離、時間・距離・権限、箱開封と病院売却、通販の銀行決済・受取・二重決済防止・50件超の注文一覧を回帰確認。
- 発見減算の同日・複数人での一回制限、遠距離・勤務外拒否、デバッグ参照の非減算、17時直前/直後の日付切替、日付再読込後の継続、E箱20万円・開封26万円相当を確認。
- 実際の日次抽選を1000回反復し、重み1の地点が重み100の地点より選ばれにくいこと、重複なし・下限1を確認。
- Lua構文・JavaScript構文・差分の空白チェックを実施。実DBのALTER/保存、FiveMの表示・操作・サーバー再起動は実機未検証です。
- 反映時は新規テストを含むLogisticsの差分と、前回追加のpoints.luaとmanifestを確認してください。SQLの自動移行にCREATE/ALTER権限が必要です。Git管理操作は行っていません。

## 前回の本実装記録（2026-11-25・数値や抽選方式は上記へ更新済み）

### 日替わり回収

- 難易度1〜5の一日枠は7・6・4・2・1（合計20）。30箱は未確定なので採用していません。
- 全19候補からの初回抽選は17地点です。難易度1が2候補、4が1候補不足しています。足りない枠を他難易度から補充しません。
- 日本時間の日付で抽選し、結果をDB保存。同日の再起動や候補編集で再抽選しません。新設地点は翌日の候補です。削除は即時反映。
- DB: `mediora_logistics_points`（候補・削除済みフラグ）、`mediora_logistics_days`（日別出現ID）、`mediora_logistics_claims`（日付・citizenid・地点ごとの回収状態）。
- Configの19地点は初回移行用。INSERT IGNOREで移し、DB上の編集・削除を再起動で上書きしません。
- 回収開始と完了をサーバーで分け、所要時間・距離・ジョブ・Duty・当日の対象・回収済みを確認します。付与直前にDBで回収枠を確保し、通常の付与失敗なら枠を戻します。
- 付与中の停止等で `granting` が残った場合は自動で再付与しません。管理者がインベントリとログを照合してから回収状態を修復してください。
- 通常時のブリップは設定距離内の未回収箱だけ。デバッグ時は全候補のブリップと近距離マーカーを表示。
- 管理権限は `Config.PointManagement`。現行8階級に合わせambulanceの6以上（副院長・院長）と端末所持を要求し、サーバーで各操作を再検証します。

### ランク箱

- 難易度はC/UC/R/SR/Eの抽選率だけに作用します。旧確率をEへ読み替えて引き継いでおり、確率自体は経済調整前の仮値です。
- Cの基準売却額は10万円。UC/R/SR/Eの額は未確定のため `baseValue=false` とし、排出対象外です。有効ランクだけで重みを再配分するため現状はCのみ出現します。
- 新箱は任意の病院で「基準売却額×病院倍率」で精算。倍率範囲は0.75〜3.0。更新間隔は既存の日替わりを維持し、新たな間隔は決めていません。
- 開封用の道具を購入価格の合計が基準額×1.3へ達するまで抽選します。端数は最安品1個未満の超過になります。ランク設定にcontentsを指定すれば専用の道具プールを設定できます。未指定時はBoxContentsを使用。
- 裏ランク・基準額・内容はサーバーKVPへ保存し、クライアントのアイテムmetadataには公開しません。新箱はシリアル固有で、所有・キューはcitizenid単位。
- 旧箱は既存のライセンス単位キューと価格処理を維持し、曖昧なキャラクター移行は行いません。特注箱も従来の作成・宛先・ボーナスを維持。
- 回収・開封はXまたはBackspaceで中断できます。

### 通販

- 新規通販はbank固定。病院受取は基準価格、その場受取は既存窓口と同じ初期倍率1.20を設定として引き継ぎます。
- UI右カートに受取方式、病院選択、商品代、追加料金、合計と口座支払いボタンを追加。サーバー側で方式・病院・全価格・数量を再検証します。
- 病院受取は決済後に注文ごとの個人スタッシュへ格納。格納と注文状態更新はDBトランザクションで一括処理し、失敗時は窓口から再処理できます。
- 受取期限・新たな期限切れ返金は廃止。旧版ですでに返金待ちになった注文の精算と決済照合コマンドは維持しています。
- 新列hospital_id / delivery_methodを自動追加。旧注文はpillbox / hospitalとして引き継ぎます。
- 受取一覧は最新50件の制限を撤廃し、選択病院の未受取注文をすべて対象にします。空になったボックスは表示しません。購入履歴は引き続き最新50件です。
- その場受取は購入前に全体の重量・スロットと品目別の収容可否を確認。引落し済みで付与結果が不明な場合はdelivering / delivery_reviewで保持し、自動再付与・自動返金をせずログと注文履歴で照合します。
- `mediora_resolve_order` はサーバーコンソール限定の照合用です。paying→waiting/declined、refunding→refunded/refund_due、delivering→delivery_review、delivery_review→direct_doneに対応します。部分付与の補完は実在庫とログを確認したうえで管理者が行います。
- 個人医権限・病院口座と倉庫連携・未価格品の供給追加は今回実装していません。

### 検証結果

- Lua 5.4のloadによるLogistics全LuaとCore接続Luaの構文確認を実施。
- Lua上でQbox・ox_inventory・DBを模した試験を実施。共通抽選、候補不足、個人回収、キャラ分離、権限制御、回収所要時間、C箱価格と1.3倍内容、他病院売却、銀行決済、無期限・即時格納、注文重複、勤務外受取、受取場所・所有者、価格不一致、数量上限、直接付与と失敗記録・再送を確認。日付抽選状態を読み直した際の継続、箱開封、50件を超える未受取一覧と空ボックス除外も模擬確認。
- JavaScript構文とHTMLのID・NUIルート接続を静的確認。ローカルブラウザー接続が拒否されたため画面目視は未実施。
- 実DBでのDDL・移行・保存、ox_inventoryのスタッシュ永続化、FiveMの箱位置・UI表示・キー操作は実機未検証。模擬試験と実機試験は別です。

### 変更ファイル・反映時の注意

- Logistics: config.lua、fxmanifest.lua、main/server/points.lua（新規）、main/server/server.lua、main/server/orders.lua、main/client/client.lua、dev/README.md、dev/DEVELOPMENT.md。
- Core: main/client/tablet.lua、main/ui/progress.html、main/ui/tablet.js、main/ui/tablet.css。Coreには本作業前からの変更があり、今回の差分と合わせて内容を確認してください。
- 新しいpoints.luaとmanifestの読込行を必ず一緒に配置してください。Git管理操作は実行していません。

## 物流の経済試案（クラウドから引き継ぎ）

- タブレットは道具ごとの基準販売価格。ピルボックス窓口は基準価格の120%。窓口の表示と決済は同じ価格を使う。
- 旧未開封回収箱は内容物の買い取り単価合計の20%。新ランク箱は上記の基準額×病院倍率。特注段ボールは別計算。
- 道具の買い取り単価は道具ごとに調整する。最安の購入経路であるタブレット価格以上の買い取りを許さない。
- 白個人医の窓口売上は病院資金に全額入れ、病院がプレイヤーから買い取った物品は倉庫に入れる方針。売るときは倉庫在庫を先に使い、不足分だけ病院資金で仕入れる。病院資金で行う仕入れは病院の売上として計上しない。
- 現地の販売単価はEMS・白個人医・黒個人医で共通にする方針。個人医の権限と窓口、病院口座・倉庫との連携は未実装。
- 不足分の仕入れ単価は半額案。半額の基準と品目ごとの日次上限は未確定。倉庫優先で、在庫と当日の残り仕入れ枠を超える数量は供給しない案。
- 治療で請求する道具代は、現地購入した道具を使っても赤字にならない額を検討する。道具ごとの治療請求額は未確定。
- 道具ごとに基準価格・窓口価格・買い取り額・仕入れ単価・治療時の道具代を並べ、プレイヤーの売り戻し差額と、倉庫在庫・外部仕入れそれぞれの病院粗利を比較する。供給量は回収箱から出た個数と日次仕入れ数で別に集計する。集計画面は未実装。

## Values needed from the target server

1. **Pickup points:** register and edit locations from the director/deputy tablet settings; Config.CollectPoints is the initial migration seed.
2. **External material item IDs:** confirm the real ox_inventory IDs currently written as `cloth`, `plastic`, `aluminum`, and `glass` in `recipes.lua`.
3. **Hospital map locations:** check the default coordinates against the server's map and MLOs.
4. **EMS job/duty rules:** confirm `ambulance` and `Config.RequireOnDuty`.
5. **Balance:** tune item prices, carton multipliers, grade profiles, rarity odds, and within-rank item weights after server-side play.

These values can remain placeholders while the project structure and code are organized.

## Deferred implementation

- Apply item effects through the server's ambulance/injury resource.
- Add the agreed revival choices, charges, and temporary crutch behavior.
- Implement purified-water production using the chosen fire source and add any finalized burn-cream-plus-cloth product.
- Verify new box ownership, hidden rank, legacy carton compatibility, and stash persistence in the live server.
- Run end-to-end server checks after the target coordinates and external item IDs are known.


## 物資受取先の限定（2026-11-27）

通販物資の受取はピルボックスのみ。その場受取は廃止。Coreでは受取先を1箇所のみ表示し、Logisticsの注文作成・受取一覧・受取開始・スタッシュ開放の各入口でも病院IDと現地距離を検証する。ほかの病院に注文品受取メニューは出さない。病院一覧そのものは残し、回収箱の売却・納品先には影響させない。
既存注文のwaiting・handed_overは起動時に受取先だけピルボックスへ統一し、格納済み内容・注文ID・支払額は変更しない。配送結果不明のdelivering・delivery_reviewなどは自動移行しない。実機未検証。

変更ファイル：Logisticsの `config.lua`・`main/server/orders.lua`・`main/client/client.lua`、Coreの `main/ui/progress.html`、関連資料。新仕様に合わせ `dev/tests/test_procurement.py` を更新し `dev/tests/test_order_pickup.py` を追加。Lua 5.4構文・既存の調達／注文試験・受取先制限と旧スタッシュ保全のモック試験は通過。既存試験はエクリプス・その場受取を期待して初回失敗したため、新仕様に合わせて更新後に通過。FiveM実機・実DBでの旧注文移行は未検証。


## 物資受け取りの修正（2026-11-27）

- 注文用スタッシュの取り出し・復元は、GetInventoryの戻り値の表ではなくinventory.idで指定する。リソース間で渡した表はox_inventory内部のメタテーブルを保持せず、所有者付きスタッシュの参照に失敗するため。
- 一括受け取り・途中失敗時の復元・容量不足時の注文保持をモックで検証。FiveM実機は未検証。
- 検証：Lua 5.4構文確認、モックによる受け取り成功・再受取の重複防止・取り出し失敗時と付与失敗時の復元・容量不足・空注文の5ケースが通過。
- FiveM実機未検証。既存の注文内容・支払額は変更しない。
