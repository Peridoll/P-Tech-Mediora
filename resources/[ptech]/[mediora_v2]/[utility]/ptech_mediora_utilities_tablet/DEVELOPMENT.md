# Mediora v2 — Utility Tablet 開発資料

更新日: 2026-11-30（日本時間）

## LocalWork本実装（2026-11-30）

- Cloud引き継ぎ`mediora_v2_tablet_resources.zip`をローカル開発用ファイルへ反映した。Tablet/Core v2は0.1.1、ブリッジは0.1.0。
- 配置は`resources/[ptech]/[mediora_v2]/ptech_mediora_core_v2`と、同階層`[utility]`内の`ptech_mediora_utilities_tablet`・`ptech_mediora_utilities_tablet_bridge_core_v1`。リソース名は引き継ぎの正式名（utilities）を維持した。ZIPが置かれた`ptech_mediora_utility_tablet`フォルダは導入ソースではない。
- 既存Core v1、Medical、Logistics、無線、KeyConfigのソースと起動設定は変更していない。新Tabletのアイテム起動への切り替えは導入用コメントだけを用意している。
- ローカルの旧Core設定（タブレット`pmediora_tablet`、無線`nova-radio`）を読み込むモック29件が通過。テストは`dev/tests/test_resources.py`に同梱し、ローカルの配置とUTF-8読込へ対応した。
- Lua 5.4構文確認14ファイル、NodeによるESモジュール構文確認16ファイルが通過。HTML内のインラインJS・イベント属性なし、参照するローカル画像・HTML・CSS・JSとモジュールimport先の存在を確認した。
- 現行Core v1のNUI経路の登録、Core v1の19コールバック（無線参加認可を含む）、Medical/Logisticsの接続先exportの存在を静的照合した。業務処理の実行結果を保証する試験ではない。
- 今回のローカル環境ではacorn/linkedom/postcssが利用できず、`dev/tests/check_ui.cjs`のUIモック・CSS構文検証は再実行していない。同ファイルは配置に合わせたパス修正を行った。
- **FiveM実機未検証**。起動、実DB・インベントリ・銀行、無線参加、各業務画面の操作、実ブラウザ描画とNUIフォーカスの結合確認を残す。
- サーバーへの起動・導入、Git管理操作は実施していない。

再実行はTabletフォルダで`python -m unittest discover -s dev/tests -v`。Python依存は`lupa`（Lua 5.4）、任意の依存配置先は`MEDIORA_TEST_DEPS`で指定できる。UIモックは`node --experimental-vm-modules dev/tests/check_ui.cjs`。acorn/linkedom/postcssの配置先は`MEDIORA_TEST_NODE_MODULES`で指定する。依存は開発環境だけに置く。

以下はCloud引き継ぎの仕様と検証記録を統合したもの。`resources/<リソース名>/`というパスは引き継ぎZIP内の表記であり、ローカルの配置は上記を参照する。

## 確定した範囲

- 新規の `ptech_mediora_utilities_tablet`、`ptech_mediora_core_v2`、`ptech_mediora_utilities_tablet_bridge_core_v1` の3リソースを作成する。
- Core v1が動いているサーバーへ併設する。既存Core・旧タブレット・旧プログレスバーのソースと起動口を上書きしない。
- Core v2は今回のUtility Tabletに必要な共通設定・機能登録・接続管理のみを担当する。Duty・ポイント・経費・請求・人事等の業務処理・DBはCore v1に残す。
- v1固有の接続処理はブリッジへ隔離する。TabletにCore v1・Medical v1・Logistics v1・nova-radioのリソース名や直接呼出しを持たせない。
- TabletにはCore v2が必須。Core v2からTabletへの依存は作らない。
- 今回は独立したv2プログレスバー本体を作成しない。共通設定の初期値・本人別保存・機能登録までを実装する。
- JavaScriptはHTMLから完全に分離し、HTML内のイベント属性も使わない。インデントはスペース2個。
- 各リソースのclient/serverは `main/client`・`main/server` に配置する。UI・config・installの配置は維持する。
- Tablet単体のリロードを可能にする。例示・提案をユーザーの採用済み仕様と混同しない。
- 事件対応画面は、使用中を一覧、未使用を右側の折りたたみへ分離する。
- 表示番号帯と各番号の設定名を変更できる設定画面は、対象所属のグレード5以上だけに表示・保存を許可する。初期表示は3〜20番、設定名は全番号「警察」。

## 作業規則・ステータス

- Cloud作成時は取得した最新版を参照した**仮実装**。LocalWorkの現在の実装・検証状態は冒頭に記録する。運用サーバーへの導入・実機試験済みではない。
- Gitの初期化・ブランチ作成・切替・コミット・プッシュ・PR操作は行っていない。導入とGit管理はユーザーが担当する。
- 開発資料は本ファイルへ整理して統合し、会話ログの逐次追記や不要なMarkdown作成は行わない。
- 変更対象と必要な関連先を確認する。毎回全ファイルを読み直さない。
- 以下のexports名・登録形式は今回の仮実装の接口。将来のMediora v2全体の設計が確定済みであるとは扱わない。

## 参照ソース

- GitHub: `Peridoll/P-Tech-Mediora`、`feature/dev`。
- 今回改めて取得した基準commit: `badbc99d19b314559eb1a3d23e07479b853e7af5`。
- Core v1: `resources/[ptech]/[mediora]/ptech_mediora_core`。
- 確認対象: `fxmanifest.lua`、`config/config.lua`、`config/operations.lua`、`main/client/tablet.lua`、`main/client/progress.lua`、`main/server/server.lua`、`main/server/tablet_admin.lua`、`main/server/operations.lua`、`main/ui/tablet.js`。
- UIはCore CloudWorkの試作品を取り込み、不要な独立HUD・実プログレスバーを除去して分割したものを使用。既存UIの外部ガイドと画像参照等、試作品でサンプルへ差し替わっていた接続は実稼働経路へ戻す。
- Core v1の業務処理を新リソースへ複製しない。実サーバーにこの基準より新しい未公開差分がある場合、APIの有無・項目を実機で照合する。

## 構成・依存関係

| リソース | 担当 | 必須依存 |
|---|---|---|
| `ptech_mediora_utilities_tablet` | 分割UI、NUI起動・フォーカス、Core v2への依頼 | Core v2、ox_lib、ox_inventory |
| `ptech_mediora_core_v2` | 共通設定、機能登録、接続登録、依頼・セッション管理 | ox_lib、qbx_core |
| `ptech_mediora_utilities_tablet_bridge_core_v1` | v1のコールバック・Medical・Logistics・無線への接続 | Core v2、Core v1、ox_lib、ox_inventory |

P-Tech内の基本方向はTablet → Core v2。ブリッジ → Core v2・Core v1。Core v1から新3リソースへの依存は追加しない。ox系/Qboxは既存サーバーの基盤依存として明示する。

### ソースの場所

最新の作業ソースは `resources/` 配下の新3フォルダ。旧UIだけのZIPは過去の配布物として残し、今回の導入物と混同しない。

| 編集対象 | 場所 |
|---|---|
| Tabletの起動・NUI・フォーカス | `resources/ptech_mediora_utilities_tablet/main/client/main.lua` |
| Tabletのコマンド・アイテム選択 | `resources/ptech_mediora_utilities_tablet/config/config.lua` |
| UI入口・HTML読込 | `resources/ptech_mediora_utilities_tablet/ui/index.html`、`ui/js/bootstrap.js` |
| 共通NUI通信・結果確認 | `ui/js/transport.js` |
| 外枠・ページ切替 | `ui/js/tablet.js` |
| 経費等の業務画面共通 | `ui/js/operations.js` |
| 事件対応 | `ui/pages/incidents.html`、`ui/js/pages/incidents.js`、`ui/styles/incidents.css` |
| ホーム・お知らせ | `ui/pages/home.html`、`ui/pages/notices.html`、`ui/js/pages/home.js`、`ui/styles/home.css` |
| カルテ | `ui/pages/charts.html`、`ui/js/pages/charts.js` |
| 経費・勤務・ボーナス | 各 `ui/pages/{expenses,work,bonus}.html`、`ui/js/pages/{expenses,work,bonus}.js` |
| 物資購入 | `ui/pages/shop.html`、`ui/js/pages/shop.js`、`ui/styles/shop.css` |
| 人事・外部ガイド・設定・リソース管理 | `ui/pages/` と `ui/js/pages/` の対応ファイル |
| 共通デザイン・補正 | `ui/styles/base.css`、`home.css`、`page-controls.css`、`operations.css` 等。`ui/style.css` のimport順を維持 |
| ブラウザ専用サンプル | `ui/js/preview.js`。FiveMでは読み込まない |
| 共通設定の定義 | `resources/ptech_mediora_core_v2/config/config.lua` |
| 事件対応の表示初期値・所属とグレード | `resources/ptech_mediora_core_v2/config/incidents.lua` |
| 事件対応の共通表示設定の保存・権限検証 | `resources/ptech_mediora_core_v2/main/server/incidents.lua` |
| 設定の本人識別・保存・機能登録 | `resources/ptech_mediora_core_v2/main/server/main.lua` |
| 接続登録・処理保持・セッション | `resources/ptech_mediora_core_v2/main/client/main.lua` |
| v1接続設定・実ルート | `resources/ptech_mediora_utilities_tablet_bridge_core_v1/config/config.lua`、`main/client/main.lua`、`main/client/actions.lua` |
| 導入用ファイル | `resources/ptech_mediora_utilities_tablet/install/` |
| 検証 | `dev/tests/test_resources.py`、`dev/tests/check_ui.cjs` |

CSSは分割前のルール順・値を保つ連続区間で分けたため、一部の共通ファイルには複数画面向け指定が残る。今回、CSSカスケード全体の再設計は行っていない。ロゴは元のPNGバイト列を `ui/assets/ems-watermark.png` に外部化した。

## v1機能の対応

既存Core v1クライアントのNUI経路32件について、新Tabletに登録漏れがないことを静的照合した。これは経路の照合であり、実サーバー上で32件すべてを操作済みという意味ではない。

| 機能 | 実際の処理先・互換方針 |
|---|---|
| ホーム、お知らせ保存・削除、人事、Rescue設定、経費・受取・勤務・ボーナス、事件一覧 | ブリッジから既存 `ptech_mediora_core:tablet...` コールバックへ転送。所属・階級・本人・アイテム・金額等のサーバー検証は既存Coreに任せる |
| カルテ候補・一覧・別画面表示 | 既存Medicalのコールバックと `openCharts`。画面を渡す前に新Tabletのフォーカスを解放する |
| 物資購入・地点管理・ロッカー等 | 既存Logisticsの認可済みコールバックとexports。購入や受取処理をCore v2へ複製しない |
| 無線参加・EMS無線復帰 | Core v1の `tabletIncidentAccess` の認可後、設定上の無線リソース自身のjoinを呼ぶ。周波数・勤務・パスワードの検証を迂回しない |
| リソース管理 | 既存Core v1の管理者検証・ACE・操作処理。Core v2も新TabletからはconsoleOnlyとして扱う |
| 外部ガイド | ブリッジが返すURLを使用。初期値は旧UIと同じNOVILL TOWN EMSガイド |
| 商品画像・所持数 | v1固有の画像配置はブリッジ内でURLへ解決。Tablet側に旧リソース名を置かない |
| 色テーマ | 新Tabletの設定はCore v2の登録機能向け。旧Coreの進行バーと旧KVPの色設定はそのまま残し、書き換えない |

ブリッジは旧Coreの `config/config.lua` と `config/operations.lua` を分離した環境で読み、実際のアイテム名・無線設定を取得する。現在の基準ソースの静的Configに対応。読み込みや必須項目の確認に失敗した場合は無理に既定値へ接続せず、接続失敗をログへ出す。

## 事件対応画面の表示設定

- 設定先はCore v2の `config/incidents.lua`。未保存時の表示帯は整数3〜20番、個別設定のない番号の表示名は「警察」。`names` に各番号の初期値を指定できる。
- ゲーム内では「無線設定」から開始番号・終了番号・各番号の設定名を変更する。現在の選択範囲はConfigの `minFrequency=1`〜`maxFrequency=20`。これは表示設定であり、無線側の帯域・権限を拡張しない。
- 設定は全利用者で共通。Core v2のサーバーKVP `mediora_v2:tablet:incidentDisplay` へ保存し、Tablet再起動で消えない。ゲーム内の保存値があれば、ファイルの初期値より優先する。
- 設定画面を表示できるのは `Config.Incidents.jobs` に含まれる所属のgrade.level >= 5。初期の所属はambulance。一般の管理者ACEや人事管理権限で代用せず、保存のたびにサーバー側Qboxの現在の所属・gradeを確認する。
- 設定名は1〜40文字。番号範囲・整数・名前・revisionをサーバーで検証し、古いrevisionの保存は拒否する。クライアント申告のgrade/canManage/sourceは権限判定に使わない。
- 表示帯を狭めても、帯域外になった既存の設定名は保持する。
- `tabletIncidentSettings`・`tabletIncidentSettingsSave` はCore v2の組み込み経路。`ptech_mediora_core_v2:incidents:get/set` へ接続する。v1ブリッジや旧Coreのコードはこの設定を管理しない。
- 無線側の名前・人数・参加者は従来のCore v1→無線リソース経由で取得する。未使用は右側のdetailsメニューへ折りたたみ、使用中は中央へ番号順に表示する。未使用メニューの開閉状態は更新時に維持する。狭い画面ではメニューを一覧の下へ配置する。
- 無線の実名が「警察」・空文字・設定名と同じ場合は、設定名だけを表示する。それ以外は `実名 ( 設定名 )`。初期状態なら `ばんじぇ ( 警察 )`。設定名を「宝石店強盗」に変えれば `ばんじぇ ( 宝石店強盗 )` となる。この例の設定名を実際の初期値へ勝手に割り当ててはいない。
- 小数の使用中周波数は従来どおり別行にし、整数部分が表示帯に入るものを表示する。設定名は整数帯から取得する（3.10なら3番の設定名）。人数は混算しない。
- 制限付き無線は実名・参加者・人数を公開せず「利用制限あり」とする。空になった行は未使用へ移し、展開状態・入力中パスワードを破棄する。PD→EMSの順、参加ボタン、パスワード、EMS無線への復帰と既存の参加認可は維持する。
- 5秒更新で編集中の名前・保存時のrevisionを上書きしない。グレード低下等で権限がなくなれば、次の取得時に設定ボタンと画面を隠す。競合は上書きせずエラーとして表示する。

## 共通設定と機能登録

- 初期値はCore v2のConfigに置く。設定変更はConfigファイルそのものの書き換えではなく、サーバー側KVPにキャラクター別の上書き値として保存する。
- 本人の識別はサーバー側Qboxのcitizenid。クライアントから渡されたsourceやcitizenidは本人識別に使わない。
- 保存先はCore v2自身の `mediora_v2:preferences:<citizenid>`。Tabletの停止・入替では消えない。既存Core v1のKVPやDBには保存しない。
- revisionで古い設定の上書きを拒否する。未登録機能・不正な選択値・破損した保存データはエラーとし、任意のキーや他人の設定を書き換えない。
- `progress.theme` の初期値と選択肢は定義済み。ただし機能本体は未同梱なので、通常は設定欄を隠す。
- 「null → 0」は例として取り扱い、数値を状態・色の兼用にしない。今回の接口では初期値と登録有無を分け、`available` で表示可否を伝える。
- v1の進行バーの色を新UIから変更するためのAPIは、基準の旧Coreに存在しない。旧Coreを無改変で併設する今回のパッケージでは、その色設定を強制的に操作しない。旧タブレットでの変更機能は存続する。

将来の機能リソースが利用する接口（今回そのリソース自体は作成しない）:

```lua
-- 機能リソースのserver側。自身の起動時とCore v2再起動時に登録する。
exports.ptech_mediora_core_v2:registerFeature('progress')
-- 自分が登録した機能だけを解除できる。停止時はCoreが自動で解除する。
exports.ptech_mediora_core_v2:unregisterFeature('progress')

-- 機能リソースのclient側。登録前・Tablet不在でも初期値を取得できる。
local theme = exports.ptech_mediora_core_v2:getPreference('progress', 'theme')
-- 変更通知は ptech_mediora_core_v2:settingsChanged。リソース自身が再描画を行う。
```

設定以外の接続先はclient側 `registerProvider` で登録する。所有リソースをGetInvokingResourceで固定し、同じ経路・entryの重複登録を拒否する。呼出し時に稼働状態を確認し、古い関数参照を保持せず、その時点のexportを参照する。停止したproviderは登録解除する。

## リロード・競合対策

- 起動・終了のセッションはCore v2が発行し、再読込したTabletと古い操作を混同しない。
- NUIの処理はCore v2のスレッドで開始・保持する。Tabletの応答待ちスレッドが停止しても、受け付け済みのサーバー処理を自動再送しない。
- 副作用のある操作は未確認の同一路線を再送させない。ブラウザが結果を受け取った後にだけ完了確認を返す。
- タイムアウトは「失敗したから再試行してよい」と扱わない。結果未確認の状態を保持し、後から返った応答で完了状態へ更新する。
- Tabletを開き直すと未確認操作の有無を表示する。完了済みの通知を受け取ったものは確認済みにし、処理を再実行しない。一覧で結果を確認する。
- Tablet停止時は自分の画面・フォーカス・セッションを解除。別NUIを開いているときは新Tabletからフォーカスを奪わない。
- Medical等へのハンドオフは、対象セッションが有効な場合だけ開始。成功時は渡し先のフォーカスを解除しない。失敗時は他NUIの有無を確認して復帰する。
- キャラクター切替時はCore v2のクライアントキャッシュ・セッション・依頼情報を破棄し、旧キャラの遅延応答を表示しない。

### 保証範囲の限界

- 依頼情報はCore v2のクライアントメモリ。Core v2自体の停止・クライアント切断・ゲーム再起動をまたぐ永続トランザクション台帳ではない。
- v1の処理後に通信が失われた場合、v1側に照合API・冪等キーがない処理の確定結果を新Coreだけで断定できない。未確認として残し、旧DB・一覧・管理者の確認が必要になる。
- ブリッジ停止中や、基準ソースにないコールバック・exportsしかない旧Coreでは、利用できない処理をエラーとして返す。欠落したv1機能を新Tabletへ複製して補うものではない。
- このため「旧機能すべての実機動作保証」は現時点では未達。実装経路とモックを確認済みで、運用環境の結合試験を残す。

## 導入手順

1. 新3フォルダをサーバーのresourcesへ配置する。旧 `ptech_mediora_core` 等を上書きしない。
2. サーバーコンソールで `refresh` し、既存Core v1起動済みの状態で以下の順に新3本を起動する。

```cfg
ensure ptech_mediora_core_v2
ensure ptech_mediora_utilities_tablet_bridge_core_v1
ensure ptech_mediora_utilities_tablet
```

3. 既存Coreの設定にあるタブレットを所持し、ゲーム内で `/mediora_tablet_v2` を使う。閉じるのはEsc・ホームボタン・`/mediora_tablet_v2_close`。
4. server.cfgへの追記用は `resources/ptech_mediora_utilities_tablet/install/server.cfg`。既存Core v1より後に追記する。既存リソースのrestartや新たなSQLは不要。
5. アイテム使用先を新Tabletに変更したい場合だけ `install/ox_inventory_item.lua` のコメントを参照し、既存itemのclient.export値を手動で切り替える。既存のアイテム起動も残す場合は変更しない。

既存の0.1.0から今回の0.1.1へ更新する場合、Tabletに加えてCore v2も更新対象。新しいConfig・サーバー処理・manifestを反映するため、Core v2は未確認処理が残っていないタイミングで計画して再起動する。Core v1の再起動・変更は不要。

Core v1のリソース管理で必要なcommand.start/stop/restart ACEは、従来と同じ設定が前提。新リソースから勝手に権限を追加しない。UIだけの更新は新Tablet単体をrestartする。Core v2の通常運用中リロードは前提にしない。

### ブラウザ確認

`resources/ptech_mediora_utilities_tablet/ui` をルートにローカルHTTPサーバーを起動し、index.htmlを開く。`file://` 直接起動には対応しない。通常のブラウザではサンプル応答を読み込み、FiveMではプレビューコードを読み込まず自分のNUIコールバックへ接続する。npm等のビルドは稼働に不要。

## Cloud側の確認結果（引き継ぎ記録）

- Lua 5.4のloadによる構文確認: 14ファイル。
- JS/HTML/CSSのモック検証: 16 ESモジュールの構文、CSS構文、HTML内JS・イベント属性なし、全HTML取得後の初期化、取得失敗時の中断を確認。
- 元のNUI経路32件が新Tabletにすべて登録されていることを静的照合。
- Tablet側にv1のMedical・Logistics・nova-radioのリソース名・直接呼出しが残っていないことを確認。
- Lua/Qbox/FiveMモック29件が通過。初期値、本人別・再読込後の設定、未登録/不正/古い値の拒否、他人指定の無視、破損データ、provider所有権、旧コールバック転送、Tablet停止後の継続、二重送信防止、タイムアウト後の遅延応答、無線の旧認可、別NUIとの競合、Medicalへの成功/失敗/遅延ハンドオフ、キャラ切替を確認。
- 事件設定の追加検証: 3〜20番・警察初期値、grade4の偽装保存拒否、対象外所属のgrade9拒否、grade5の共有保存・Core再読込後の保持、不正帯域・名前・古いrevision拒否、設定帯を狭めたときの名前保持、権限変更の再判定、Core v2組み込み経路への接続を確認。
- 事件UIのモックで使用中/未使用の振り分け、折りたたみ維持、通常名/独自名と設定名の合成、入力維持、連続保存時のrevision更新、別上官との競合、小数番号、制限付き実名の非表示、権限を失った際の設定画面の非表示を確認。
- UIのモックでNUI/previewの分離、勝手に開かないこと、自リソース宛通信、32経路のうち代表画面の切替、設定の登録有無・revision送信、結果確認応答、保護されたリソースの操作ボタン非表示、閉じるを確認。
- ローカルHTTPでUI全42ファイルの取得・内容一致・JS MIMEを確認。
- **FiveM実機未検証**。実DB・銀行・実インベントリ・実Medical・Logistics・無線・権限・実際のフォーカス処理との結合試験は未実施。
- ブラウザ実表示・CSS描画・実マウス操作・アニメーションは未検証。モックを実ブラウザ確認済みとは扱わない。
- Git管理操作と運用サーバーへの導入は未実施。

テスト再実行用（開発環境だけの依存。サーバーには入れない）:

```sh
python -m pip install lupa
python -m unittest discover -s dev/tests -v
npm install --prefix /tmp/mediora-v2-node acorn linkedom postcss
MEDIORA_TEST_NODE_MODULES=/tmp/mediora-v2-node/node_modules node --experimental-vm-modules dev/tests/check_ui.cjs
```

今回の環境ではテスト依存をプロジェクト外の一時ディレクトリへ入れ、`MEDIORA_TEST_DEPS` と `MEDIORA_TEST_NODE_MODULES` で参照した。旧CoreのSQL・Duty処理・既存ファイルは変更していない。
