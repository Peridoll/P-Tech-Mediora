# Mediora Utility Tablet

Core v1と併設できるMediora v2のタブレットです。ホーム、カルテ、事件対応、経費、物資、人事等の画面から、ブリッジを介して既存の業務処理を利用します。旧CoreのDB・旧タブレット・進行バーは引き続き既存リソースが管理します。

## 構成と依存関係

| リソース | 配置（`resources/[ptech]/[mediora_v2]/`から） | 必須依存 |
|---|---|---|
| `ptech_mediora_core_v2` | `ptech_mediora_core_v2` | ox_lib、qbx_core |
| `ptech_mediora_utilities_tablet_bridge_core_v1` | `[utility]/ptech_mediora_utilities_tablet_bridge_core_v1` | Core v2、Core v1、ox_lib、ox_inventory |
| `ptech_mediora_utilities_tablet` | `[utility]/ptech_mediora_utilities_tablet` | Core v2、ox_lib、ox_inventory |

カルテには既存Medical、物資には既存Logistics、無線には旧Core設定の無線リソースが必要です。接続先はブリッジの`config/config.lua`で指定します。KeyConfigは今回の3リソースの必須依存ではありません。

## 導入・利用

既存Core v1の起動後、サーバーコンソールで実行します。

```cfg
refresh
ensure ptech_mediora_core_v2
ensure ptech_mediora_utilities_tablet_bridge_core_v1
ensure ptech_mediora_utilities_tablet
```

永続的な起動設定の追記例は`install/server.cfg`を参照してください。既存設定を自動編集する処理はありません。

旧Core設定のタブレット（現在は`pmediora_tablet`）を所持して、`/mediora_tablet_v2`で開きます。Esc、ホームボタン、`/mediora_tablet_v2_close`で閉じます。アイテムからの起動先も切り替える場合のみ、`install/ox_inventory_item.lua`を参照してください。

事件対応は使用中の無線を一覧、未使用を折りたたみで表示します。初期表示は3〜20番、設定名は「警察」。ambulanceのgrade5以上が無線設定を保存できます。初期値はCore v2の`config/incidents.lua`で変更します。ゲーム内で保存済みの共通設定が優先されます。

UIだけの更新はTablet単体を再起動できます。Core v2は通常運用中の再起動を前提としていません。詳細な仕様、確認結果と制限は[DEVELOPMENT.md](DEVELOPMENT.md)を参照してください。

FiveM実機未検証です。
