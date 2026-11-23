# workdeck

チャットや会議に割り込まれながら開発する人のための、Mac用の作業支援アプリです。
ショートカット1つで呼び出せるパネルと、画面の隅の小窓から、「今やること」に集中できるようにします。

> 開発中です。仕様は [docs/spec.md](docs/spec.md) を参照してください。

## できること（予定）

- **受け箱**：ショートカットでパネルを開き、タイトルを打ってEnterで保存。直前にコピーしたチャットのリンクは自動で添付
- **タイマー**：今のタスクを1つだけ計測し、作業時間をデイリーノートに記録
- **モード**：通常・集中・会議・締めを切り替えると、通知と表示するタスクが変わる
- **確認枠**：チャットの返信確認を、決まった時刻にまとめて表示
- **1日のタイムライン**：会議と確認枠の間にタスクを配置し、入りきるか確認
- **終業前の締め**：受け箱の仕分け、残ったタスクの行き先、作業時間の確認

## 特徴

- **ローカルファースト**：データはObsidianのVaultにあるMarkdownだけ。外部サービスへは送信しません
- **Obsidian Tasks互換**：TaskForgeなど、Obsidian Tasksの書式を読めるアプリと同じファイルを使えます

## 動作環境

- macOS 14（Sonoma）以降
- Xcode 16以降（ビルドする場合）
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)

## ビルドとインストール

```bash
git clone https://github.com/<your-account>/workdeck.git
cd workdeck
make install
```

自分のMacでビルドしたアプリは、署名なしで起動できます。更新は `git pull && make install` です。

## 使い方

1. 起動するとメニューバーにアイコンが出ます（Dockには出ません）
2. ⌥Space（設定で変更可）で受け箱パネルを開きます。初回はVaultのフォルダを選びます
3. タイトルを入力してEnterで保存します。Tabで移動、←→で種類と確認枠を選び、Escで閉じます

1分以内にコピーしたTeams・Slackのリンクは自動で添付されます。確認枠は Vault 内の `.workdeck/state.json` に保存します。

## 開発

| コマンド | 内容 |
| --- | --- |
| `make test` | `WorkdeckCore` のテスト（`swift test`） |
| `make generate` | XcodeGen で `Workdeck.xcodeproj` を生成 |
| `make build` | アプリをビルド（`build/` に出力） |
| `make install` | ビルドして `/Applications` にコピー |

- テストには Swift Testing を使うため、Xcode が必要です。`xcode-select` でコマンドラインツールが選ばれていても、`/Applications` にある Xcode を自動で使います
- テストは `Fixtures/TestVault/` を一時フォルダにコピーして実行します。本物のVaultは使いません

## ライセンス

未定