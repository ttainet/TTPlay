<div align="center">
  <img src="../images/logo.png" alt="TTPlay Logo" width="96" />
  <h1>TTPlay</h1>
  <p>
    <strong>クロスプラットフォーム対応スマートメディアライブラリ＆ネイティブプレイヤー</strong><br />
    <sub>Plex、Jellyfin、Emby、9大クラウドストレージ、WebDAV、SMB/NAS、ローカルライブラリを統合 — Flutter、Rust、Go で構築された <a href="https://github.com/edde746/plezy">Plezy</a> ベースの派生プロジェクト。</sub>
  </p>

  <p>
    <a href="https://github.com/ttainet/TTPlay/releases/latest">
      <img src="https://img.shields.io/github/v/release/ttainet/TTPlay?style=flat-square&color=ff7e57" alt="Latest Release" />
    </a>
    <a href="../../LICENSE">
      <img src="https://img.shields.io/github/license/ttainet/TTPlay?style=flat-square&color=3b82f6" alt="License" />
    </a>
    <a href="https://github.com/ttainet/TTPlay/stargazers">
      <img src="https://img.shields.io/github/stars/ttainet/TTPlay?style=flat-square&color=f59e0b" alt="GitHub Stars" />
    </a>
    <img src="https://img.shields.io/badge/Platforms-Windows%20%7C%20macOS%20%7C%20Linux%20%7C%20Android%20%7C%20iOS%20%7C%20TV-1e293b?style=flat-square" alt="Platforms" />
    <a href="https://play.ttai.net">
      <img src="https://img.shields.io/badge/Website-play.ttai.net-ff7e57?style=flat-square" alt="Official Website" />
    </a>
  </p>

  <p>
    <a href="../../README.md">English</a> ·
    <a href="README.zh-CN.md">简体中文</a> ·
    <a href="README.zh-TW.md">繁體中文</a> ·
    <strong>日本語</strong> ·
    <a href="README.ko.md">한국어</a> ·
    <a href="README.es.md">Español</a> ·
    <a href="README.fr.md">Français</a> ·
    <a href="README.de.md">Deutsch</a> ·
    <a href="README.ru.md">Русский</a>
  </p>

  <p>
    <a href="https://play.ttai.net">公式サイト</a> ·
    <a href="#screenshots">スクリーンショット</a> ·
    <a href="#download">ダウンロード</a> ·
    <a href="#features">主な機能</a> ·
    <a href="#ttplay-links">ディープリンク</a> ·
    <a href="#building-from-source">ソースからビルド</a> ·
    <a href="#based-on-plezy">謝辞と由来</a> ·
    <a href="../../LICENSE">GPL-3.0</a>
  </p>

  <br />
  <img src="../images/hero-showcase.webp" alt="TTPlay デスクトップ・モバイルプレビュー" width="960" />
</div>

---

**TTPlay** はオープンソースプロジェクト [Plezy](https://github.com/edde746/plezy) を基盤とした派生プロジェクトです。**Flutter** とネイティブ再生エンジンで構築され、セルフホスト型 Go + React メディアライブラリサーバー（`media_library`）および Rust 並列ストリーミングエンジン（`ttplay_stream`）を統合しています。**Plex**、**Jellyfin**、**Emby**、**9つの主要クラウドドライブ**（Quark、115、123、Aliyun Drive、Baidu Netdisk、Tianyi 189、China Mobile 139、Guangya、OneDrive）、**WebDAV**、**SMB/NAS**、ローカルフォルダを統合し、デスクトップ・タブレット・モバイル・TV の全環境で一貫した 4K HDR / Dolby Vision 再生とポスターウォール体験を提供します（UI は 22 言語に対応）。

<a id="screenshots"></a>
## スクリーンショット

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-home.webp" alt="ホーム画面" /><br />
      <sub><strong>ディスカバーホーム</strong> — スポットライト表示＆クロスソース再生履歴</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-library.webp" alt="スマートポスターウォール" /><br />
      <sub><strong>スマートポスターウォール</strong> — 画質バッジ・評価・複合フィルター</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-movie.webp" alt="マルチバージョン詳細" /><br />
      <sub><strong>マルチバージョン詳細</strong> — クラウド・NAS・サーバーの版切り替え</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-player.webp" alt="4K HDR プレイヤー" /><br />
      <sub><strong>4K HDR プレイヤー</strong> — ハードウェアデコード＆リアルタイム弾幕</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-mounts.webp" alt="ソース＆サーバーハブ" /><br />
      <sub><strong>ソース＆サーバーハブ</strong> — クラウド OAuth・SMB/NAS・外部サーバー管理</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-iptv.webp" alt="IPTV & EPG" /><br />
      <sub><strong>IPTV &amp; EPG</strong> — M3U プレイリスト・番組表・マルチソース切替</sub>
    </td>
  </tr>
</table>

<details>
<summary>さらに表示：ロスレス音楽スペース、字幕スタジオ、設定画面、マルチデバイス UI（Pad / Phone / TV）</summary>

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-music.webp" alt="ロスレス音楽空間" /><br />
      <sub><strong>音楽スペース</strong> — 24bit/96kHz FLAC＆同期歌詞表示</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-subtitle.webp" alt="字幕スタイルリアルタイムプレビュー" /><br />
      <sub><strong>字幕スタジオ</strong> — ASS/SRT スタイルのリアルタイムプレビュー</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-settings.webp" alt="フラット設定センター" /><br />
      <sub><strong>設定センター</strong> — 検索対応のシングルページワークスペース</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/pad-home.webp" alt="タブレット Touch-Desktop V3" /><br />
      <sub><strong>タブレット（Pad）</strong> — Touch-Desktop V3 アダプティブレイアウト</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/phone-showcase.webp" alt="モバイル Liquid Glass UI" /><br />
      <sub><strong>モバイル（iOS / Android）</strong> — Liquid Glass フローティングドック</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/tv-home.webp" alt="TV 10フィート UI" /><br />
      <sub><strong>TV（Android TV / tvOS）</strong> — リモコン D-Pad フォーカス操作</sub>
    </td>
  </tr>
</table>

</details>

<a id="download"></a>
## ダウンロードとインストール

最新版の公式インストーラーは [GitHub Releases](https://github.com/ttainet/TTPlay/releases) または [公式サイト](https://play.ttai.net/#download) からダウンロードできます：

| プラットフォーム | アーキテクチャ / 形式 | 直接ダウンロード（Latest Release） |
| --- | --- | --- |
| **Windows** | インストーラー / ポータブル版 | [インストーラー (.exe)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-installer.exe) · [ポータブル x64 (.7z)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-x64-portable.7z) · [ポータブル arm64 (.7z)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-arm64-portable.7z) |
| **macOS** | Universal (Apple Silicon / Intel) | [ttplay-macos.dmg](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-macos.dmg) |
| **Android / TV** | ABI 別 APK | [arm64-v8a](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-arm64-v8a.apk) · [armeabi-v7a](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-armeabi-v7a.apk) · [x86_64](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-x86_64.apk) |
| **iOS / iPadOS** | 未署名 IPA（要自己署名） | [ttplay-ios.ipa](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-ios.ipa) |
| **Linux x64** | パッケージ / 汎用形式 | [.AppImage](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.AppImage) · [.flatpak](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.flatpak) · [.deb](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.deb) · [.rpm](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.rpm) · [.pkg.tar.zst](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.pkg.tar.zst) · [.tar.gz](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.tar.gz) |
| **Linux arm64** | パッケージ / 汎用形式 | [.AppImage](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.AppImage) · [.flatpak](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.flatpak) · [.deb](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.deb) · [.rpm](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.rpm) · [.pkg.tar.zst](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.pkg.tar.zst) · [.tar.gz](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.tar.gz) |

> Apple TV（`tvOS`）向けビルドは[ソースからビルド](#building-from-source)の手順をご参照ください。

<details>
<summary>Linux Flatpak・AppImage インストール手順</summary>

### Linux — Flatpak

パッケージマネージャーで `flatpak` を導入後、該当アーキテクチャの `.flatpak` をダウンロードして実行します：

```bash
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08
flatpak install --user ./ttplay-linux-x64.flatpak
flatpak run com.ttai.ttplay
```

`arm64` 環境では `ttplay-linux-arm64.flatpak` に置き換えてください。

<details>
<summary>Flatpak サンドボックス・映像出力・権限について</summary>

- Flathub には未公開であり、上記リモートは Freedesktop ランタイム（`org.freedesktop.Platform//25.08`）取得のみに使用します。
- 映像再生には Wayland セッションが必要です（純粋な X11 環境では UI は表示されますが動画プレーンを生成できません）。
- ホスト側のホームディレクトリへのアクセスはデフォルトで無効です（データ保存先は `~/.var/app/com.ttai.ttplay/`）。ローカルフォルダはファイルピッカーから許可してください。
- ネットワーク・画面・音声・デバイスアクセス権限（Flatpak 1.14 互換の `--device=all`）を使用します。

</details>

### Linux — AppImage

`.AppImage` に実行権限を付与して起動します：

```bash
chmod +x ttplay-linux-x64.AppImage
./ttplay-linux-x64.AppImage
```

[Gear Lever](https://flathub.org/apps/it.mijorus.gearlever) や `AppImageUpdate` による自動更新に対応しています。FUSE が利用できない環境では `--appimage-extract-and-run` を指定してください。

</details>

<a id="features"></a>
## 主な機能

### <img src="../../assets/readme_icons/browse.svg" height="20" alt="" align="center" /> マルチソース統合＆クラウドダイレクト再生
- **主要メディアサーバー**：複数の **Plex**、**Jellyfin**、**Emby** サーバーを同時接続し、映画・ドラマ・コレクション・キャストを横断検索・表示
- **9大クラウドドライブ対応**：OAuth・QR ログイン・WebView 認証に対応し、**Quark Drive**（PC QR・FN モード含む）、**115**、**123**、**Aliyun Drive**、**Baidu Netdisk**、**Tianyi 189**、**China Mobile 139**、**Guangya**、**OneDrive** を直接再生
- **LAN＆ローカルストレージ**：**WebDAV**、**SMB / NAS**（Synology・ZSpace・QNAP など）、ローカルディレクトリを直接スキャンして再生
- **スマートポスターウォール**：TMDB メタデータ取得、解像度 / HDR / Dolby Vision / 音声バッジ、詳細フィルター、五十音/アルファベット索引、シャッフル再生
- **クロスソース続きから再生**：重複作品の自動統合に加え、ホーム画面の「視聴を続ける」「次のエピソード」でソースを横断し再生時にバージョンを選択可能

### <img src="../../assets/readme_icons/explore.svg" height="20" alt="" align="center" /> セルフホストメディアサーバー（`media_library`）
- **Go + React オールインワン構成**：軽量 Go バックエンドと Web 管理コンソールを同梱し、自社・自宅サーバーへ容易にデプロイ可能
- **アカウント・QR ペアリング＆同期**：マルチアカウント、デバイス管理、E2EE QR クロスデバイスログイン、設定・ライブラリ・視聴進捗のクラウド同期
- **クラウドトークン集中管理＆スキャナー**：サーバー側での OAuth 認証情報管理、増分/全量スキャン、NFO 解析、手動メタデータ修正
- **弾幕＆字幕プロキシ**：弾幕マッチングとオンライン字幕取得 API を内蔵し、全クライアントでシームレスに共有

### <img src="../../assets/readme_icons/playback.svg" height="20" alt="" align="center" /> ネイティブストリーミングエンジン（`ttplay_stream`）＆ 4K HDR 再生
- **Rust 並列ストリームスケジューラ**：`native/ttplay_stream` によるマルチスレッド分割先読み、再生需要に応じた優先スケジューリング、クラウド直リンクの自動更新
- **デュアル再生エンジン**：デスクトップ・iOS・tvOS・Linux は **mpv**、Android は **ExoPlayer** と **mpv** を切り替え可能
- **ハードウェアデコード＆HDR**：HEVC・AV1・VP9 の高ビットレートハードウェア再生、4K HDR10・Dolby Vision に対応[^hdr]
- **字幕・弾幕・再生調整**：ASS/SSA スタイル完全描画、ダークルーム字幕リアルタイムプレビュー、オンライン字幕検索[^plex]、弾幕表示、0.25x〜8x 倍速、音ズレ補正、50%〜200% ズーム
- **オーディオ＆画質強化**：マルチチャンネル音声パススルー[^pass]、チャンネル制限・ラウドネス正規化、アンビエントライト、Anime4K / ArtCNN 等の GLSL シェーダー[^mpv]、OP/ED スキップ、ピクチャ・イン・ピクチャ[^pip]、リフレッシュレート同期[^rrm]、外部プレイヤー連携[^android]

### <img src="../../assets/readme_icons/customization.svg" height="20" alt="" align="center" /> 全プラットフォーム V3 体験
- **全主要 OS 対応**：Windows（x64 / arm64）、macOS（Universal）、Linux（x64 / arm64）、Android / Android TV、iOS / iPadOS / tvOS
- **フォームファクタ別 UI**：デスクトップ向け固定サイドバー・パンくずリスト・検索可能な設定ページ、モバイル向け Liquid Glass フローティングドック、タブレット向け Touch-Desktop V3、TV 向け 10 フィートリモコン操作
- **カスタマイズ**：標準 OLED ピュアブラック＆6 スロット配色エディタ、デスクトップ TV 強制モード、カスタムショートカット[^desktop]、設定インポート/エクスポート、22 言語 UI

### <img src="../../assets/readme_icons/live-tv.svg" height="20" alt="" align="center" /> IPTV・ライブ TV ＆ DVR
- **カスタム IPTV**：M3U プレイリスト管理、複数回線切替、カード形式のチャンネルブラウザ
- **Live TV & EPG**：電子番組表（EPG）、現在放送中一覧、お気に入りチャンネル、DVR 録画ルール管理[^plex]

### <img src="../../assets/readme_icons/music.svg" height="20" alt="" align="center" /> 専用ロスレス音楽スペース
- **音楽ライブラリ閲覧**：アーティスト・アルバム・トラック表示および Instant Mix 再生
- **シームレスな聴取体験**：ギャップレス再生、キュー管理、同期歌詞[^lyrics]、ミニプレイヤー、スリープタイマー、ロック画面・メディアキー操作[^bgaudio]
- **音質＆オフライン**：ロスレス FLAC / 320 / 192 / 128 kbps 切替とアルバムのオフラインキャッシュ

### <img src="../../assets/readme_icons/downloads.svg" height="20" alt="" align="center" /> オフライン保存・Watch Together ＆ 外部連携
- **オフラインキャッシュ**：一時停止/再開対応バックグラウンドキュー、自動同期ルール、オフライン視聴進捗の同期[^dl]
- **Watch Together**：[Open Watch Party](https://openwatch.party) ベースの 6 桁ルームコード同期視聴（独自リレー＆ホスト権限委譲対応）
- **外部エコシステム＆リモコン**：Trakt、MyAnimeList、AniList、Simkl、Seerr、MDBList、Discord Rich Presence[^desktop]、Watch Next / tvOS Top Shelf[^shelf]、TTPlay Remote スマホリモコン、[`ttplay://` ディープリンク](#ttplay-links)

[^plex]: Plex サーバーのみ対応。
[^hdr]: アプリ内 HDR 切替は Windows、macOS、iOS、tvOS、Linux（カラーマネジメント対応 Wayland コンポジタ必須）で利用可能。Dolby Vision は Android、macOS、Apple TV に対応。
[^pass]: デスクトップ、Android TV、Apple TV に対応。
[^mpv]: mpv バックエンドが必要です（Android は標準で ExoPlayer）。Apple 端末の Dolby Vision パススルー時はシェーダーを適用しません。
[^pip]: Android、iOS、macOS に対応（Android TV・Apple TV を除く）。
[^rrm]: Windows、Android、tvOS に対応。
[^android]: 外部プレイヤーの再生進捗同期は Android で対応。
[^lyrics]: メディアサーバーからの歌詞データ提供が必要です。
[^bgaudio]: tvOS はバックグラウンド移行時に音楽再生を一時停止します。
[^dl]: tvOS はオフラインダウンロード非対応です。
[^desktop]: デスクトップ環境のみ対応。
[^shelf]: Android TV / Fire TV および tvOS に対応。

<a id="ttplay-links"></a>
## `ttplay://` ディープリンク

ランチャー、Home Assistant、NFC タグ、Apple ショートカットなどから直接 TTPlay を起動し、特定の作品再生やチャンネル選局が可能です。すべてのリンクで `profile=<profile>`（Profile ID、Plex Home UUID、または大文字小文字を区別しない名前）を指定できます。

| URI パターン | 動作 |
| --- | --- |
| `ttplay://open` | TTPlay を起動または最前面に表示 |
| `ttplay://play?server=<server>&id=<item>` | 指定サーバーの特定アイテムを再生（全バックエンド対応） |
| `ttplay://play?type=movie\|show&tmdb=<n>` | 外部 ID（`tmdb`、`tvdb`、`imdb=tt<n>`、`plex=<hash>`）でサーバー横断再生 |
| `ttplay://live?channel=<channel>` | チャンネルキー・番号・コールサインで選局（`server=<server>`、`start=beginning\|live` 指定可） |

シリーズ作品では `mode=next`（標準）で次のエピソード、`mode=shuffle` でランダム再生を行います。各作品のメニューの **Show link**、または **Switch Profile** の **Show profile link** からリンクコピーや QR コード表示が可能です。

```sh
# Android / Android TV（adb 経由）
adb shell am start -a android.intent.action.VIEW -d "ttplay://play?type=show\&tvdb=81189\&profile=Kids"

# macOS
open "ttplay://play?type=movie&tmdb=603"
```

iOS ではショートカットアプリの **URL を開く** アクションから呼び出せます。

<a id="building-from-source"></a>
## プロジェクト構成とソースからのビルド

```text
├── lib/                    # Flutter クライアントソース（UI・状態管理・プレイヤー・ストレージ・i18n）
├── native/
│   ├── ttplay_stream/      # Rust 並列レンジストリーミング＆直リンク更新エンジン
│   └── ttplay_launcher/    # Rust Windows ポータブル自動更新ランチャー
├── media_library/          # セルフホスト Go サーバー + React Web コンソール（web/）
├── android/ ios/ macos/    # モバイル・macOS ネイティブプロジェクト
├── linux/ windows/ tvos/   # デスクトップ・TV ネイティブ描画＆パッケージングスクリプト
├── packages/               # ローカル固定依存パッケージ
└── scripts/                # コード生成・CI チェック・品質検証スクリプト
```

### 動作要件

- **Flutter SDK**：`3.47.0+`（プロジェクト固定バージョン推奨、CI は `3.47.1`）
- **Rust ツールチェーン**：`native/ttplay_stream` および `native/ttplay_launcher` のビルドに必要
- **Go `1.26+` & Node.js**：`media_library` バックエンドおよび Web コンソールをビルド・デプロイする場合のみ必要
- メディアソース：**Plex / Jellyfin / Emby**、セルフホスト **TTPlay `media_library`**、クラウドドライブ、WebDAV、SMB、またはローカルメディア

### クイックスタート

```bash
git clone https://github.com/ttainet/TTPlay.git
cd TTPlay
flutter pub get
scripts/codegen.sh
flutter run
```

<details>
<summary>コード生成と多言語翻訳（slang）</summary>

アノテーション付きモデルやプロバイダを編集した後に実行：

```bash
scripts/codegen.sh
```

`lib/i18n/*.i18n.json` を編集した後にキー構造の正規化と翻訳コードの再生成を実行：

```bash
python3 scripts/checks/clean_translations.py --clean
dart run slang
```

</details>

<details>
<summary>サーバービルド＆デプロイ（media_library）</summary>

```bash
# Web コンソール＆公式サイトのビルド
cd media_library/web
npm install
npm run build

# サーバーのテストと Go バイナリのビルド
cd ..
go test ./...
go build ./cmd/media-library
```

</details>

<details>
<summary>Linux Flatpak のパッケージング</summary>

ネイティブ依存関係を解決済みの **Linux Release Bundle**（固定版 `libmpv` や共有ライブラリを含む）から `.flatpak` を作成します（`flutter build linux` のみではランタイム依存が含まれないため、[build.yml](../../.github/workflows/build.yml) に従ってバンドルを準備してください）：

```bash
sudo apt-get update
sudo apt-get install -y flatpak flatpak-builder imagemagick
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08 org.freedesktop.Sdk//25.08

BUNDLE_DIR=build/linux/x64/release/bundle
python3 linux/packaging/build-flatpak.py --bundle "$BUNDLE_DIR" --arch x64 --output "$PWD"
```

Flatpak 内のランタイム依存関係チェック：

```bash
python3 linux/packaging/check-flatpak.py
```

GPU なしの環境では `flatpak run --env=GALLIUM_DRIVER=softpipe com.ttai.ttplay` でソフトウェア描画検証が可能です。

</details>

<details>
<summary>ローカル品質チェック＆E2E テスト</summary>

```bash
# フォーマット、コード生成鮮度、静的解析、ワークフローガードを実行
scripts/ci_checks.sh

# Git pre-commit フックをインストール
scripts/setup_hooks.sh

# Maestro Android E2E テストを実行（Android エミュレータ＆Docker が必要）
python3 scripts/maestro/run_maestro.py basic
```

</details>

## コントリビュート

コーディング規約、フォーマット、テスト手順、翻訳ガイドラインについては [CONTRIBUTING.md](../../CONTRIBUTING.md) をご覧ください。

<a id="based-on-plezy"></a>
## Plezy ベースの二次開発と謝辞

TTPlay はオープンソースプロジェクト **[Plezy](https://github.com/edde746/plezy)** を基盤として二次開発された独立派生版であり、独自のアプリ名、ロゴアイコン、URL スキーム（`ttplay://`）、セルフホストサーバーおよび配布体制を備えています。TTPlay は本プロジェクトのメンテナーによって独立して開発・保守されており、上流の Plezy プロジェクトとの提携や公式の承認関係はありません。

以下のオープンソースプロジェクトとエコシステムに深く感謝いたします：

- [Plezy](https://github.com/edde746/plezy) — 本プロジェクトの上流ベースプロジェクト
- [Flutter](https://flutter.dev) — クロスプラットフォーム UI・描画フレームワーク
- [mpv](https://mpv.io)、[ExoPlayer](https://developer.android.com/media/media3/exoplayer)、[libass-android](https://github.com/peerless2012/libass-android) — メディア再生＆字幕レンダリングエンジン
- [Anime4K](https://github.com/bloc97/Anime4K) & [ArtCNN](https://github.com/Artoriuz/ArtCNN) — リアルタイム GLSL 超解像シェーダー
- [Plex](https://www.plex.tv)、[Jellyfin](https://jellyfin.org)、[Emby](https://emby.media) — メディアサーバーエコシステム

## ライセンス

TTPlay は **[GNU General Public License v3.0 (GPL-3.0)](../../LICENSE)** の下で公開されています。本ライセンスはソースコードのみを対象とし、上流プロジェクト Plezy の名称やロゴに対する権利は付与されません。再配布時は GPL-3.0 および [TRADEMARKS.md](../../TRADEMARKS.md) の規定を遵守してください。
