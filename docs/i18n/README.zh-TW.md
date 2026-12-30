<div align="center">
  <img src="../images/logo.png" alt="TTPlay Logo" width="96" />
  <h1>TTPlay</h1>
  <p>
    <strong>全平台智慧媒體庫與原生影音播放器</strong><br />
    <sub>一站整合 Plex、Jellyfin、Emby、九大雲端硬碟、WebDAV、SMB/NAS 與本機片源 — 採用 Flutter、Rust 與 Go 建構，衍生自開源專案 <a href="https://github.com/edde746/plezy">Plezy</a>。</sub>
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
    <strong>繁體中文</strong> ·
    <a href="README.ja.md">日本語</a> ·
    <a href="README.ko.md">한국어</a> ·
    <a href="README.es.md">Español</a> ·
    <a href="README.fr.md">Français</a> ·
    <a href="README.de.md">Deutsch</a> ·
    <a href="README.ru.md">Русский</a>
  </p>

  <p>
    <a href="https://play.ttai.net">官方網站</a> ·
    <a href="#screenshots">介面預覽</a> ·
    <a href="#download">下載安裝</a> ·
    <a href="#features">核心特性</a> ·
    <a href="#ttplay-links">深度連結</a> ·
    <a href="#building-from-source">原始碼建置</a> ·
    <a href="#based-on-plezy">二次開發聲明</a> ·
    <a href="../../LICENSE">GPL-3.0 授權條款</a>
  </p>

  <br />
  <img src="../images/hero-showcase.webp" alt="TTPlay 桌面端與行動端介面預覽" width="960" />
</div>

---

**TTPlay** 是基於開源專案 [Plezy](https://github.com/edde746/plezy) 進行二次開發的衍生版本，採用 **Flutter** 與原生播放核心建構，並整合自託管 Go + React 媒體庫伺服端（`media_library`）與 Rust 併發串流引擎（`ttplay_stream`）。支援 **Plex**、**Jellyfin**、**Emby**、**九大主流雲端硬碟**（夸克網盤、115 網盤、123 雲盤、阿里雲盤、百度網盤、天翼雲盤 189、中國移動雲盤 139、光鴨雲盤、OneDrive）、**WebDAV**、**SMB/NAS** 與本機資料夾，在桌面端、平板端、行動端與客廳 TV 端提供一致的 4K HDR 杜比視界直出播放與海報牆體驗，內建 22 種介面語言。

<a id="screenshots"></a>
## 介面預覽

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-home.webp" alt="探索首頁" /><br />
      <sub><strong>探索首頁</strong> — 劇院級推薦焦點與跨來源繼續觀看</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-library.webp" alt="智慧海報牆" /><br />
      <sub><strong>智慧海報牆</strong> — 統一畫質角標、評分與複合篩選</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-movie.webp" alt="多版本詳情" /><br />
      <sub><strong>多版本詳情</strong> — 雲端原盤、NAS 與媒體伺服器片源整合</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-player.webp" alt="4K HDR 播放核心" /><br />
      <sub><strong>4K HDR 播放核心</strong> — 原生硬體解碼與即時彈幕渲染</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-mounts.webp" alt="片源與伺服器中心" /><br />
      <sub><strong>片源與伺服器</strong> — 雲端硬碟 OAuth、SMB/NAS 與伺服器管理</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-iptv.webp" alt="IPTV 直播與 EPG" /><br />
      <sub><strong>IPTV 與 EPG</strong> — M3U 訂閱管理、節目單與多線路切換</sub>
    </td>
  </tr>
</table>

<details>
<summary>更多截圖：無損音樂空間、字幕即時預覽、系統設定及四端形態（Pad / Phone / TV）</summary>

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-music.webp" alt="無損音樂空間" /><br />
      <sub><strong>無損音樂空間</strong> — 24bit/96kHz FLAC 與逐行同步歌詞</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-subtitle.webp" alt="字幕樣式即時預覽" /><br />
      <sub><strong>字幕樣式工坊</strong> — 暗夜劇場即時預覽 ASS/SRT 排版</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-settings.webp" alt="單頁平鋪設定中心" /><br />
      <sub><strong>系統設定中心</strong> — 單頁搜尋過濾與雲端工作區同步</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/pad-home.webp" alt="平板 Touch-Desktop V3" /><br />
      <sub><strong>平板端（Pad）</strong> — Touch-Desktop V3 融合觸控介面</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/phone-showcase.webp" alt="行動端液態玻璃介面" /><br />
      <sub><strong>行動端（iOS / Android）</strong> — 液態玻璃懸浮底欄與字母索引</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/tv-home.webp" alt="客廳 TV 端介面" /><br />
      <sub><strong>客廳 TV 端</strong> — 10 英尺遙控器 D-Pad 焦點互動</sub>
    </td>
  </tr>
</table>

</details>

<a id="download"></a>
## 下載與安裝

前往 [GitHub Releases](https://github.com/ttainet/TTPlay/releases) 或 [產品主頁](https://play.ttai.net/#download) 取得最新版本安裝檔：

| 平台 | 架構 / 類型 | 下載直連（Latest Release） |
| --- | --- | --- |
| **Windows** | 安裝程式 / 可攜版 | [安裝程式 (.exe)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-installer.exe) · [可攜版 x64 (.7z)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-x64-portable.7z) · [可攜版 arm64 (.7z)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-arm64-portable.7z) |
| **macOS** | Universal (Apple Silicon / Intel) | [ttplay-macos.dmg](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-macos.dmg) |
| **Android / TV** | APK 分架構套件 | [arm64-v8a](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-arm64-v8a.apk) · [armeabi-v7a](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-armeabi-v7a.apk) · [x86_64](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-x86_64.apk) |
| **iOS / iPadOS** | 未簽署套件（需自行簽署） | [ttplay-ios.ipa](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-ios.ipa) |
| **Linux x64** | 發行版套件 / 通用套件 | [.AppImage](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.AppImage) · [.flatpak](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.flatpak) · [.deb](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.deb) · [.rpm](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.rpm) · [.pkg.tar.zst](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.pkg.tar.zst) · [.tar.gz](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.tar.gz) |
| **Linux arm64** | 發行版套件 / 通用套件 | [.AppImage](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.AppImage) · [.flatpak](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.flatpak) · [.deb](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.deb) · [.rpm](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.rpm) · [.pkg.tar.zst](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.pkg.tar.zst) · [.tar.gz](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.tar.gz) |

> Apple TV（`tvOS`）端支援透過[從原始碼建置](#building-from-source)自行編譯部署。

<details>
<summary>Linux Flatpak 與 AppImage 安裝說明</summary>

### Linux — Flatpak

透過系統套件管理員安裝 Flatpak 後，下載對應架構的 `.flatpak` 安裝套件並執行：

```bash
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08
flatpak install --user ./ttplay-linux-x64.flatpak
flatpak run com.ttai.ttplay
```

若為 arm64 架構，請將安裝檔替換為 `ttplay-linux-arm64.flatpak`。

<details>
<summary>Flatpak 沙盒、視訊渲染與目錄權限說明</summary>

- 未上架 Flathub，上述 remote 僅用於提供 Freedesktop 執行階段（`org.freedesktop.Platform//25.08`）。
- 影片播放依賴 Wayland 工作階段；純 X11 工作階段可顯示介面，但無法建立視訊渲染平面。
- 預設不存取宿主或主目錄檔案，應用程式資料位於 `~/.var/app/com.ttai.ttplay/`；請透過桌面檔案選擇器授權本機資料夾，並確保下載目錄可寫入。
- 已啟用網路、顯示、音訊及裝置存取權限（`--device=all` 相容 Flatpak 1.14）。

</details>

### Linux — AppImage

下載對應架構的 `.AppImage` 後賦予可執行權限即可執行：

```bash
chmod +x ttplay-linux-x64.AppImage
./ttplay-linux-x64.AppImage
```

支援透過 [Gear Lever](https://flathub.org/apps/it.mijorus.gearlever) 或 `AppImageUpdate` 從最新 Release 自動更新；若宿主環境無 FUSE，可附加 `--appimage-extract-and-run` 參數啟動。

</details>

<a id="features"></a>
## 核心特性

### <img src="../../assets/readme_icons/browse.svg" height="20" alt="" align="center" /> 多來源整合與雲端硬碟直出播放
- **主流媒體伺服器**：同時連線多個 **Plex**、**Jellyfin** 與 **Emby** 伺服器，跨伺服器統一展示與搜尋電影、劇集、合集與演職員
- **九大雲端硬碟原生掛載**：內建 OAuth、掃碼與 WebView 授權，原生支援 **夸克網盤**（含 PC 掃碼與飛牛 FN 模式）、**115 網盤**、**123 雲盤**、**阿里雲盤**、**百度網盤**、**天翼雲盤（189）**、**中國移動雲盤（139）**、**光鴨雲盤** 與 **OneDrive** 直出播放
- **區域網路與本機儲存**：支援 **WebDAV**、**SMB / NAS**（群暉、極空間、威聯通等）與本機資料夾直讀掃描
- **智慧海報牆**：內建 TMDB 刮削、畫質 / HDR / 杜比視界 / 音訊規格角標、複合篩選排序、字母索引與隨機播放
- **跨庫續播與多版本合併**：自動合併重複影片副本，首頁「繼續觀看」與「下一集」整合多庫多服片源，支援起播時一鍵切換版本

### <img src="../../assets/readme_icons/explore.svg" height="20" alt="" align="center" /> 自託管媒體庫伺服端（`media_library`）
- **Go + React 一體化伺服端**：內建輕量後端與 Web 管理控制台，可一鍵部署至自有伺服器
- **成員、掃碼配對與同步體系**：支援多帳號/成員管理、裝置管理、E2EE 跨裝置掃碼配對與個人偏好/片庫/觀看紀錄雲端同步
- **託管雲端硬碟與掃描器**：在伺服端集中託管雲端硬碟 OAuth 憑證，支援增量掃描、全碟掃描、NFO 解析與手動比對修正
- **彈幕與字幕服務**：內建彈幕比對與線上字幕介面，多裝置無縫取得彈幕與外掛字幕

### <img src="../../assets/readme_icons/playback.svg" height="20" alt="" align="center" /> 原生串流引擎（`ttplay_stream`）與 4K HDR 播放
- **Rust 併發串流排程**：內建 `native/ttplay_stream` 引擎，支援多執行緒分片併發預取、播放需求優先排程與雲端直連無感自動續期
- **雙播放核心**：桌面端 / iOS / tvOS / Linux 採用 **mpv**，Android 支援 **ExoPlayer** 與 mpv 自由切換
- **畫質與硬體解碼**：支援 HEVC、AV1、VP9 等高碼率硬體解碼，支援 4K HDR10 與 Dolby Vision 直出[^hdr]
- **字幕、彈幕與調校**：完整 ASS/SSA 樣式渲染、暗夜劇場即時字幕樣式預覽、線上字幕搜尋[^plex]、彈幕載入、0.25x–8x 倍速、音畫延遲偏移與 50%–200% 畫面縮放
- **音訊與畫質增強**：多聲道音訊直通[^pass]、聲道限制與響度均衡、環境光效、Anime4K / ArtCNN 等 GLSL 著色器預設[^mpv]、片頭片尾跳過、子母畫面[^pip]、更新率匹配[^rrm] 與外部播放器連動[^android]

### <img src="../../assets/readme_icons/customization.svg" height="20" alt="" align="center" /> 全平台 V3 互動體驗
- **全端覆蓋**：支援 Windows（x64 / arm64）、macOS、Linux（x64 / arm64）、Android / Android TV、iOS / iPadOS / tvOS
- **四端專屬版面**：桌面端固定側欄、麵包屑頂欄與單頁平鋪設定中心；行動端液態玻璃懸浮底欄；平板 Touch-Desktop V3 版面；TV 端完整遙控器 / 鍵盤 / 手把焦點導覽
- **外觀與個人化**：預設 OLED 純黑與六槽自訂調色盤編輯器、強制桌面 TV 模式、自訂桌面快捷鍵[^desktop]、設定匯入匯出與 22 種介面語言

### <img src="../../assets/readme_icons/live-tv.svg" height="20" alt="" align="center" /> IPTV、直播與 DVR
- **自訂 IPTV**：支援 M3U 播放清單管理、多直播來源線路切換與卡片化頻道瀏覽
- **Live TV & EPG**：電子節目單（EPG）、正在播出概覽、頻道收藏與 DVR 錄製規則管理[^plex]

### <img src="../../assets/readme_icons/music.svg" height="20" alt="" align="center" /> 音樂庫與獨立播放器
- **完整音樂瀏覽**：演出者、專輯、曲目瀏覽與 Instant Mix 混合播放
- **無縫播放體驗**：無間隙切換、播放佇列管理、同步歌詞[^lyrics]、迷你播放器、睡眠定時與背景鎖定畫面/媒體鍵控制[^bgaudio]
- **離線與音質**：支援原始無損 FLAC / 320 / 192 / 128 kbps 碼率切換與離線專輯快取

### <img src="../../assets/readme_icons/downloads.svg" height="20" alt="" align="center" /> 離線下載、一起看與生態整合
- **離線快取**：背景佇列支援暫停/恢復、自動同步規則與離線播放進度回傳[^dl]
- **Watch Together**：基於 [Open Watch Party](https://openwatch.party) 的 6 位房間碼同步觀影，支援自建 Relay 與房主權限交接
- **生態與遙控**：整合 Trakt、MyAnimeList、AniList、Simkl、Seerr、MDBList、Discord Rich Presence[^desktop]、Watch Next / tvOS Top Shelf[^shelf]、TTPlay Remote 手機遙控桌面與 TV 端，以及 [`ttplay://` 深度連結](#ttplay-links)

[^plex]: 僅 Plex 支援。
[^hdr]: Windows、macOS、iOS、tvOS 與 Linux（需支援色彩管理的 Wayland 合成器）提供應用程式內 HDR 開關；Dolby Vision 支援 Android、macOS 與 Apple TV。
[^pass]: 支援桌面端、Android TV 與 Apple TV。
[^mpv]: 需使用 mpv 播放核心（Android 預設使用 ExoPlayer）；Apple 平台杜比視界直通時不套用著色器。
[^pip]: 支援 Android、iOS 與 macOS（Android TV 與 Apple TV 除外）。
[^rrm]: 支援 Windows、Android 與 tvOS。
[^android]: 支援在 Android 上同步外部播放器進度。
[^lyrics]: 需媒體伺服器提供歌詞資料。
[^bgaudio]: tvOS 在切入背景時會暫停音樂播放。
[^dl]: tvOS 暫不支援離線下載。
[^desktop]: 僅桌面端支援。
[^shelf]: 支援 Android TV / Fire TV 與 tvOS。

<a id="ttplay-links"></a>
## `ttplay://` 深度連結

支援從桌面啟動器、Home Assistant、NFC 標籤或捷徑直接喚起 TTPlay 播放指定片源或切換頻道。任意連結皆可附加 `profile=<profile>` 參數（支援 Profile ID、Plex Home UUID 或不分大小寫的名稱）。

| 連結格式 | 作用 |
| --- | --- |
| `ttplay://open` | 啟動或喚起 TTPlay |
| `ttplay://play?server=<server>&id=<item>` | 播放指定伺服器上的具體項目（全後端通用） |
| `ttplay://play?type=movie\|show&tmdb=<n>` | 依外部 ID 跨伺服器比對播放，支援 `tmdb`、`tvdb`、`imdb=tt<n>` 或 `plex=<hash>` |
| `ttplay://live?channel=<channel>` | 依頻道 Key、頻道號或呼號調諧直播頻道，可選 `server=<server>` 與 `start=beginning\|live` |

針對劇集，`mode=next`（預設）播放下一集，`mode=shuffle` 隨機播放；在任意影片或劇集選單中點擊 **Show link**、在 **Switch Profile** 中點擊 **Show profile link** 皆可直接複製連結或檢視 QR Code。

```sh
# Android / Android TV（透過 adb 調起）
adb shell am start -a android.intent.action.VIEW -d "ttplay://play?type=show\&tvdb=81189\&profile=Kids"

# macOS
open "ttplay://play?type=movie&tmdb=603"
```

在 iOS 上可透過「捷徑」中的 **打開 URL** 動作呼叫。

<a id="building-from-source"></a>
## 專案結構與從原始碼建置

```text
├── lib/                    # Flutter 用戶端原始碼（UI、狀態管理、播放器、多來源儲存、i18n）
├── native/
│   ├── ttplay_stream/      # Rust 多執行緒併發串流排程與直連續期引擎
│   └── ttplay_launcher/    # Windows 可攜自更新啟動器（Rust）
├── media_library/          # 自託管 Go 媒體庫伺服端 + React Web 控制台（web/）
├── android/ ios/ macos/    # 各平台原生工程與外掛橋接層
├── linux/ windows/ tvos/   # 桌面與 TV 端原生渲染、封裝腳本
├── packages/               # 本機固定的相依套件副本
└── scripts/                # 程式碼產生、CI 驗證與品質檢查腳本
```

### 環境準備

- **Flutter SDK**：`3.47.0+`（建議使用專案固定版本，CI 使用 `3.47.1`）
- **Rust 工具鏈**：建置 `native/ttplay_stream`（全平台串流引擎）與 `native/ttplay_launcher`（Windows 啟動器）
- **Go `1.26+` & Node.js**：僅在本機編譯或部署 `media_library` 伺服端與 Web 控制台時需要
- 一個可用的 **Plex / Jellyfin / Emby** 伺服器、**TTPlay 媒體庫伺服端**，或雲端硬碟 / WebDAV / SMB / 本機片源

### 快速開始

```bash
git clone https://github.com/ttainet/TTPlay.git
cd TTPlay
flutter pub get
scripts/codegen.sh
flutter run
```

<details>
<summary>程式碼產生與多語言翻譯（slang）</summary>

修改模型定義或帶註解的程式碼後執行：

```bash
scripts/codegen.sh
```

修改 `lib/i18n/*.i18n.json` 後執行鍵結構對齊與程式碼產生：

```bash
python3 scripts/checks/clean_translations.py --clean
dart run slang
```

</details>

<details>
<summary>伺服端建置與部署（media_library）</summary>

```bash
# 建置 Web 控制台與產品官網
cd media_library/web
npm install
npm run build

# 執行伺服端單元測試與建置
cd ..
go test ./...
go build ./cmd/media-library
```

</details>

<details>
<summary>封裝 Linux Flatpak</summary>

用於在對應架構的 Linux 上將**已完成原生相依解析的 Release Bundle**（含固定版本的 `libmpv` 與共享函式庫）封裝為 `.flatpak`（注意：僅執行 `flutter build linux` 不會包含全部封裝相依，需先依 [build.yml](../../.github/workflows/build.yml) 準備 Bundle）：

```bash
sudo apt-get update
sudo apt-get install -y flatpak flatpak-builder imagemagick
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08 org.freedesktop.Sdk//25.08

BUNDLE_DIR=build/linux/x64/release/bundle
python3 linux/packaging/build-flatpak.py --bundle "$BUNDLE_DIR" --arch x64 --output "$PWD"
```

該指令會在目前目錄產生 `ttplay-linux-x64.flatpak`（arm64 請傳入對應 bundle 目錄與 `--arch arm64`）。驗證執行階段相依可執行：

```bash
python3 linux/packaging/check-flatpak.py
```

在無 GPU 的容器中可使用 `flatpak run --env=GALLIUM_DRIVER=softpipe com.ttai.ttplay` 進行軟體渲染啟動驗證。

</details>

<details>
<summary>本機品質檢查與端對端測試</summary>

```bash
# 執行本機完整靜態檢查、格式校驗與腳本守衛
scripts/ci_checks.sh

# 安裝 Git pre-commit 鉤子
scripts/setup_hooks.sh

# 執行 Maestro 端對端測試（需 Android 模擬器與 Docker）
python3 scripts/maestro/run_maestro.py basic
```

</details>

## 參與貢獻

開發規範、程式碼格式化、測試流程及翻譯指南請參閱 [CONTRIBUTING.md](../../CONTRIBUTING.md)。

<a id="based-on-plezy"></a>
## 基於 Plezy 二次開發 & 致謝

TTPlay 是基於開源專案 **[Plezy](https://github.com/edde746/plezy)** 進行二次開發的獨立衍生版本，擁有獨立的應用程式名稱、圖示徽標、URL Scheme（`ttplay://`）、伺服端與發佈體系；TTPlay 由本專案維護者獨立開發與維護，與 Plezy 原專案無隸屬或官方背書關係。

同時感謝以下開源專案與生態支援：

- [Plezy](https://github.com/edde746/plezy) — 本專案二次開發的上游基礎專案
- [Flutter](https://flutter.dev) — 跨平台 UI 與渲染框架
- [mpv](https://mpv.io)、[ExoPlayer](https://developer.android.com/media/media3/exoplayer) 與 [libass-android](https://github.com/peerless2012/libass-android) — 音視訊解碼與字幕渲染核心
- [Anime4K](https://github.com/bloc97/Anime4K) & [ArtCNN](https://github.com/Artoriuz/ArtCNN) — 即時視訊超分與畫質增強著色器
- [Plex](https://www.plex.tv)、[Jellyfin](https://jellyfin.org) 與 [Emby](https://emby.media) — 媒體伺服器生態

## 開源授權條款

TTPlay 基於 **[GNU General Public License v3.0 (GPL-3.0)](../../LICENSE)** 授權條款開源。該條款僅涵蓋原始碼本身，不涵蓋上游 Plezy 名稱與徽標；基於本儲存庫程式碼進行二次分發時請同時遵守 GPL-3.0 條款及 [TRADEMARKS.md](../../TRADEMARKS.md) 中的相關規定。
