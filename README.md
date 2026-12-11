# PulseBar

![macOS 14.0+](https://img.shields.io/badge/macOS-14.0%2B-007AFF?logo=apple&logoColor=white)
![Swift 5](https://img.shields.io/badge/Swift-5-F05138?logo=swift&logoColor=white)
![Zero Dependencies](https://img.shields.io/badge/Dependencies-Zero-34C759)
![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)

**PulseBar** は、macOS のメニューバーに常駐する超軽量・ネイティブ（AppKit + SwiftUI）のシステムモニター＆ユーティリティアプリです。

リソース監視、開発者向けキャッシュ掃除、ポモドーロ集中タイマー、スリープ防止を 1 つのポップオーバーに凝縮しています。外部ライブラリや Xcode プロジェクトは一切不要で、Xcode Command Line Tools のみでビルドできます。

## スクリーンショット

| モニター | 掃除（キャッシュ削除） | 集中（ポモドーロ） |
| :---: | :---: | :---: |
| ![モニター画面](docs/screenshots/monitor.png) | ![掃除画面](docs/screenshots/cleaner.png) | ![集中画面](docs/screenshots/focus.png) |

---

## 主な機能

### 1. メニューバー常駐ステータス
- ディスク空き容量・メモリ使用率・CPU 使用率・集中タイマーの残り時間をメニューバーにリアルタイム表示。
- ディスク空き容量が設定しきい値（10 / 15 / 20 / 30 GB）を下回ると警告アイコン＋オレンジ色で通知。
- **左クリック**でダッシュボード（Popover）を開閉、**右クリック**でクイックメニュー（スリープ防止切替・情報更新・終了）を表示。
- Dock には表示されないメニューバー専用設計（`LSUIElement = true`）。

### 2. モニター（System Monitor）
- **ストレージ**: `Macintosh HD` の使用量・空き容量を表示（空き容量低下の警告バッジ・掃除タブへのショートカット付き）。
- **メモリ**: Mach API（`host_statistics64`）によりアクティビティモニタ相当の使用量（App + Wired + Compressed）を算出。
- **CPU**: Mach API（`host_processor_info`）によるリアルタイム使用率と直近 30 サンプルのスパークライングラフ。
- **ネットワーク**: BSD `getifaddrs` によるダウンロード / アップロード速度表示。
- **重いプロセス Top 6**: メモリ順 / CPU 順で上位 6 プロセスを表示し、2 段階確認付きで終了シグナル（`SIGTERM`）を送信可能。

### 3. 掃除（Cache Cleaner）
再生成可能な安全なキャッシュのみを対象に、サイズのスキャンとワンクリック削除を行います。

| カテゴリ | 主な対象パス |
|---|---|
| VS Code 更新 & 拡張キャッシュ | `~/Library/Caches/com.microsoft.VSCode.ShipIt`, `Code/CachedExtensionVSIXs`, `Code/CachedData` |
| VS Code 古い重複拡張機能 | `~/.vscode/extensions` 内の旧バージョン拡張フォルダのみを自動検出 |
| Chrome / Google キャッシュ | `~/Library/Caches/Google`, `crx_cache`（ログイン情報・履歴は保持） |
| Go ビルド & モジュールキャッシュ | `~/Library/Caches/go-build`, `~/go/pkg/mod` |
| Homebrew / npm / Python キャッシュ | `Homebrew`, `~/.npm/_cacache`, `pip`, `uv` |
| アプリ一時キャッシュ | Spotify / Codex / TypeScript キャッシュ |
| アプリ実行ログ（デフォルト未選択） | `~/Library/Logs` |

- Go モジュール等の読み取り専用ファイル（`0444`）も削除前に権限を自動調整。
- 使用中ファイルは安全にスキップし、ゴミ箱・macOS ストレージ設定へのクイックリンクも用意。

### 4. 集中（Focus Timer & スリープ防止）
- **ポモドーロタイマー**: 25分集中 / 50分集中 / 5分休憩 / 15分休憩のプリセット、円形プログレス表示、完了時サウンド＆macOS 通知。
- **今日の集中記録**: 完了セッション数と合計時間を日別に `UserDefaults` へ自動保存。
- **スリープ防止**: `IOKit`（`IOPMAssertionCreateWithName`）によるディスプレイ・システムスリープ防止。集中モード開始時に自動で ON、完了時に自動で OFF にする連携も可能。

### 5. 設定（Settings）
- メニューバー表示項目（ディスク / メモリ / CPU）の個別 ON/OFF。
- ディスク空き容量の警告しきい値設定。
- **ログイン時自動起動**: `~/Library/LaunchAgents/com.pulsebar.app.plist` の生成・削除で管理。

---

## 動作要件

- **OS**: macOS 14.0 (Sonoma) 以降
- **アーキテクチャ**: Apple Silicon (`arm64`) / Intel Mac (`x86_64`)
- **ビルドツール**: Xcode Command Line Tools（`xcode-select --install`）

---

## ビルド & インストール

```bash
# リポジトリをクローン
git clone https://github.com/<your-username>/PulseBar.git
cd PulseBar

# ビルド（build/PulseBar.app を生成）
./build.sh

# 起動して確認
open build/PulseBar.app
```

`/Applications` へインストールする場合は `--install` オプションを付けます。

```bash
./build.sh --install
open /Applications/PulseBar.app
```

> **Note**: `build.sh` はアドホック署名（`codesign --sign -`）を行います。初回起動時に macOS の警告が出た場合は、Finder で `PulseBar.app` を右クリック →「開く」を選択してください。

---

## プロジェクト構成

```text
PulseBar/
├── build.sh                     # swiftc 直叩きビルド＆.appバンドル生成スクリプト
├── Resources/
│   └── Info.plist               # アプリメタデータ（LSUIElement = true）
├── scripts/
│   └── make_icon.swift          # CoreGraphics で AppIcon.icns を直接生成
└── Sources/
    ├── PulseBarApp.swift        # エントリーポイント・AppDelegate・NSStatusItem・NSPopover
    ├── DashboardView.swift      # 4タブの SwiftUI UI・SparklineView
    ├── SystemMonitor.swift      # Mach API / getifaddrs / ps によるシステム監視
    ├── CacheCleaner.swift       # キャッシュスキャン・重複拡張検出・安全削除
    ├── FocusManager.swift       # 集中タイマー・IOKit スリープ防止・通知
    └── LaunchAtLogin.swift      # AppSettings・LaunchAgent 管理
```

---

## プライバシーと安全性

- **完全ローカル動作**: 外部サーバーへの通信やテレメトリ送信は一切行いません。
- **外部依存ゼロ**: Apple 標準フレームワーク（AppKit / SwiftUI / Combine / IOKit / Darwin）のみを使用しています。
- **安全なキャッシュ削除**: ユーザーデータ・認証情報・ブラウザ履歴には触れず、再生成可能なキャッシュ領域のみを対象としています。

---

## アンインストール

1. メニューバーの PulseBar から「設定」タブ →「Mac ログイン時に PulseBar を自動起動」を OFF にする（または `~/Library/LaunchAgents/com.pulsebar.app.plist` を削除）。
2. PulseBar を終了し、`/Applications/PulseBar.app` をゴミ箱へ移動。
3. 必要に応じて設定を削除：
   ```bash
   defaults delete com.pulsebar.app
   ```

---

## コントリビューション

バグ報告・機能提案・プルリクエストは歓迎します。詳細は [CONTRIBUTING.md](CONTRIBUTING.md) をご覧ください。

## ライセンス

[MIT License](LICENSE)
