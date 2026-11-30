# P-Tech KeyConfig 開発資料

## 状態・今回の範囲

2026-11-30、LocalWorkで本実装。Cloudの確定方針とローカルのHeriCam公開APIを照合して作成しました。キーコン専用のCloud仮実装成果物は確認できていないため、仮実装ファイルの移植ではありません。

- `ptech_keyconfig_core`: 共通NUI、連携登録、設定の取得・保存依頼。
- `ptech_keyconfig_mediora`: HeriCam APIへの接続。Coreへの必須依存はこの連携側だけに指定。
- 対象機能は既存HeriCamの `toggle` / `vision` / `zoomIn` / `zoomOut`。他のMediora機能や他リソースの既存キーを自動収集しません。
- HeriCam本体・他の既存リソース・server.cfgは変更していません。
- Git管理操作、運用サーバーへの導入、FiveM実機試験は未実施です。

## 構成

| リソース | リポジトリ内配置 | 必須依存 |
|---|---|---|
| ptech_keyconfig_core | resources/[ptech]/[keyconfig]/ptech_keyconfig_core | なし |
| ptech_keyconfig_mediora | resources/[ptech]/[mediora_v2]/[utility]/ptech_keyconfig_mediora | ptech_keyconfig_core |

Coreの `main/client/main.lua` は登録・NUI通信・フォーカスを担当します。UIは `main/ui/index.html`・`app.js`・`style.css` に分離しています。Mediora連携は `main/client/main.lua`、対象名・表示名・再接続間隔は `config/config.lua` です。

## 設定と入力の所有者

Coreに個人設定を重複保存しません。現行HeriCamのクライアントKVP `helicam:personalKeys:v1` に保存し、同じクライアントのHeriCam個人設定を使用します。キャラクター別のサーバー保存ではありません。

連携先の `helicamAttachKeyConfig(1)`・`helicamGetKeyConfig()`・`helicamSetKeyConfig(request)` を呼びます。キーの対応範囲・同じ機能内の重複禁止・保存成功判定・revision競合検出は現行HeriCamで検証されます。初期値はHeriCamの `Config.Helicam.Keys` を使用します。現行ファイルでは4操作とも未設定のため、キーコン導入後に利用者が割り当てます。

独自モードの入力処理はHeriCam本体が持ちます。キーコン側は入力検知スレッドを追加せず、カメラ起動権限・EMS条件・ヘルメットの利用条件を変更しません。

## リロード・起動順

- Core → Mediora連携 → HeriCamの順を推奨します。HeriCamが先に起動していても接続を試みます。
- 対象機能停止時はCoreの該当項目のみ解除し、Core・他の連携は停止しません。
- Mediora連携自身の停止はCoreが検知し、その所有項目だけ解除します。再起動後に登録・接続します。
- 接続失敗時の再試行は `RetryMs = 5000`。同じエラーの繰り返しログは抑制します。
- HeriCamの接続要求イベントには接続済みでも再ハンドシェイクを返します。起動イベントの順番により、接続成功後の標準設定への切り替えタイマーが残ることを避けるためです。
- キーコン停止後の5秒待機・標準設定追加・独自側復帰時の標準入力無効化は、既存HeriCamの `main/client/helicam_keys.lua` が担当します。`RecoveryMs = 5000` はHeriCam側の設定です。
- 一度追加された標準設定項目は復帰後も画面に残ります。HeriCamリソース再起動時の登録判断に従います。今回、標準項目の強制削除は追加していません。
- Core停止時は自身のNUIフォーカスを解放します。Core停止による必須依存側の停止・再起動挙動を含め、FiveM実機での結合確認は残っています。

## 共通Coreのclient exports

| export | 呼出し内容 |
|---|---|
| registerProvider(id, title) | 呼出し元を所有者に固定して登録。別所有者の同じIDは拒否。登録ごとにtoken更新 |
| unregisterProvider(id) | 自分が所有する項目だけ解除 |
| notifyChanged(id) | 自分が所有する項目の変更通知。編集中の値は上書きしない |

連携側は `getKeyConfig(id)` と `setKeyConfig(id, request)` のclient exportsを提供します。呼出し元がCoreであることとIDを確認してください。共通Coreは毎回その時点のexportを呼び、exportの関数参照を保持しません。

取得結果の形式:

```lua
{
  revision = 0,
  actions = { 'toggle' },
  labels = { toggle = '起動・終了' },
  keys = { toggle = { mapper = 'keyboard', key = 'G' } },
}
```

保存依頼は `{ revision, keys, reset }`。成功時は最新の取得形式、失敗時は `{ error = '説明' }` を返します。共通UIの対応キー選択肢は今回のHeriCamの対応範囲です。将来、範囲の異なる機能を登録する際はUIの選択肢も見直してください。

NUIから任意リソース名・export名は受け取りません。保存時は登録IDとtokenを照合し、停止・再登録前の画面から新しい連携へ保存することを拒否します。機能側のrevision照合も併用します。

## 確認結果

- `node --check`: UI本体・ブラウザ試験スクリプト通過。
- ChromeヘッドレスのNUI通信モック試験通過。初期非表示、4操作表示、保存、最新revisionでの連続保存、競合エラー表示、変更通知時の入力保持、初期化、再取得、Esc終了、空一覧、640px幅、表示名をHTMLとして扱わないことを確認。
- 新規ファイルの差分・manifest参照先を静的確認。
- **Lua構文・Lua実行モックは未検証**。環境にLua実行系がなく、lupa追加取得はネットワークの名前解決制限で失敗しました。
- **FiveM実機未検証**。exportsの実接続、入力、KVP保存、連携のみのrestart、機能リロード、5秒の復帰待機、標準入力との二重発火防止、既存NUIとのフォーカス競合は実機確認が必要です。

ブラウザ試験の再実行:

```powershell
node dev/tests/check_ui.cjs
```

Codex同梱のPlaywrightと標準インストール先のChromeを使用します。別のブラウザを使う場合は `KEYCONFIG_BROWSER` に実行ファイルの絶対パスを指定してください。サーバーに試験用依存の追加は不要です。
