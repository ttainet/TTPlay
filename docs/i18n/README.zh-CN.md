<div align="center">
  <img src="../images/logo.png" alt="TTPlay Logo" width="96" />
  <h1>TTPlay</h1>
  <p>
    <strong>全平台智能媒体库与原生影音播放器</strong><br />
    <sub>一站聚合 Plex、Jellyfin、Emby、九大云盘、WebDAV、SMB/NAS 与本地片源 — 基于 Flutter、Rust 与 Go 构建，衍生自开源项目 <a href="https://github.com/edde746/plezy">Plezy</a>。</sub>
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
    <strong>简体中文</strong> ·
    <a href="README.zh-TW.md">繁體中文</a> ·
    <a href="README.ja.md">日本語</a> ·
    <a href="README.ko.md">한국어</a> ·
    <a href="README.es.md">Español</a> ·
    <a href="README.fr.md">Français</a> ·
    <a href="README.de.md">Deutsch</a> ·
    <a href="README.ru.md">Русский</a>
  </p>

  <p>
    <a href="https://play.ttai.net">官方网站</a> ·
    <a href="#screenshots">界面预览</a> ·
    <a href="#download">下载安装</a> ·
    <a href="#features">核心特性</a> ·
    <a href="#ttplay-links">深度链接</a> ·
    <a href="#building-from-source">源码构建</a> ·
    <a href="#based-on-plezy">二次开发声明</a> ·
    <a href="../../LICENSE">GPL-3.0 协议</a>
  </p>

  <br />
  <img src="../images/hero-showcase.webp" alt="TTPlay 桌面端与移动端界面预览" width="960" />
</div>

---

**TTPlay** 基于开源项目 [Plezy](https://github.com/edde746/plezy) 二次开发，采用 **Flutter** 与原生播放内核构建，并集成自托管 Go + React 媒体库服务端（`media_library`）与 Rust 并发流媒体引擎（`ttplay_stream`）。支持 **Plex**、**Jellyfin**、**Emby**、**九大主流云盘**（夸克网盘、115 网盘、123 云盘、阿里云盘、百度网盘、天翼云盘 189、中国移动云盘 139、光鸭云盘、OneDrive）、**WebDAV**、**SMB/NAS** 与本地文件夹，在桌面端、平板端、移动端与客厅 TV 端提供一致的 4K HDR 杜比视界直放与海报墙体验，内置 22 种界面语言。

<a id="screenshots"></a>
## 界面预览

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-home.webp" alt="发现首页" /><br />
      <sub><strong>发现首页</strong> — 影院级推荐焦点与跨源继续观看</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-library.webp" alt="智能海报墙" /><br />
      <sub><strong>智能海报墙</strong> — 统一清晰度角标、评分与复合筛选</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-movie.webp" alt="多版本详情" /><br />
      <sub><strong>多版本详情</strong> — 云盘原盘、NAS 与媒体服片源聚合</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-player.webp" alt="4K HDR 播放内核" /><br />
      <sub><strong>4K HDR 播放内核</strong> — 原生硬解与实时弹幕渲染</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-mounts.webp" alt="片源与服务器中心" /><br />
      <sub><strong>片源与服务器</strong> — 云盘 OAuth、SMB/NAS 与媒体服管理</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-iptv.webp" alt="IPTV 直播与 EPG" /><br />
      <sub><strong>IPTV 与 EPG</strong> — M3U 订阅管理、节目单与多线路切换</sub>
    </td>
  </tr>
</table>

<details>
<summary>更多截图：无损音乐空间、字幕实时预览、系统设置及四端形态（Pad / Phone / TV）</summary>

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-music.webp" alt="无损音乐空间" /><br />
      <sub><strong>无损音乐空间</strong> — 24bit/96kHz FLAC 与逐行同步歌词</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-subtitle.webp" alt="字幕样式实时预览" /><br />
      <sub><strong>字幕样式工坊</strong> — 暗夜剧场实时预览 ASS/SRT 排版</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-settings.webp" alt="单页平铺设置中心" /><br />
      <sub><strong>系统设置中心</strong> — 单页平铺搜索与云端工作区对齐</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/pad-home.webp" alt="平板 Touch-Desktop V3" /><br />
      <sub><strong>平板端（Pad）</strong> — Touch-Desktop V3 融合触控布局</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/phone-showcase.webp" alt="移动端液态玻璃界面" /><br />
      <sub><strong>移动端（iOS / Android）</strong> — 液态玻璃浮动底栏与字母索引</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/tv-home.webp" alt="客厅 TV 端界面" /><br />
      <sub><strong>客厅 TV 端</strong> — 10 英尺遥控器 D-Pad 焦点交互</sub>
    </td>
  </tr>
</table>

</details>

<a id="download"></a>
## 下载与安装

前往 [GitHub Releases](https://github.com/ttainet/TTPlay/releases) 或 [产品主页](https://play.ttai.net/#download) 获取最新版本安装包：

| 平台 | 架构 / 类型 | 下载直链（Latest Release） |
| --- | --- | --- |
| **Windows** | 安装包 / 便携版 | [安装程序 (.exe)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-installer.exe) · [便携版 x64 (.7z)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-x64-portable.7z) · [便携版 arm64 (.7z)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-arm64-portable.7z) |
| **macOS** | Universal (Apple Silicon / Intel) | [ttplay-macos.dmg](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-macos.dmg) |
| **Android / TV** | APK 分架构包 | [arm64-v8a](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-arm64-v8a.apk) · [armeabi-v7a](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-armeabi-v7a.apk) · [x86_64](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-x86_64.apk) |
| **iOS / iPadOS** | 未签名包（需自签） | [ttplay-ios.ipa](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-ios.ipa) |
| **Linux x64** | 发行版包 / 通用包 | [.AppImage](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.AppImage) · [.flatpak](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.flatpak) · [.deb](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.deb) · [.rpm](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.rpm) · [.pkg.tar.zst](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.pkg.tar.zst) · [.tar.gz](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.tar.gz) |
| **Linux arm64** | 发行版包 / 通用包 | [.AppImage](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.AppImage) · [.flatpak](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.flatpak) · [.deb](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.deb) · [.rpm](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.rpm) · [.pkg.tar.zst](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.pkg.tar.zst) · [.tar.gz](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.tar.gz) |

> Apple TV（`tvOS`）端支持通过[从源码构建](#building-from-source)自行编译部署。

<details>
<summary>Linux Flatpak 与 AppImage 安装说明</summary>

### Linux — Flatpak

通过系统包管理器安装 Flatpak 后，下载对应架构的 `.flatpak` 安装包并执行：

```bash
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08
flatpak install --user ./ttplay-linux-x64.flatpak
flatpak run com.ttai.ttplay
```

若为 arm64 架构，请将安装包替换为 `ttplay-linux-arm64.flatpak`。

<details>
<summary>Flatpak 沙箱、视频渲染与目录权限说明</summary>

- 未上架 Flathub，上述 remote 仅用于提供 Freedesktop 运行时（`org.freedesktop.Platform//25.08`）。
- 视频播放依赖 Wayland 会话；纯 X11 会话可显示界面，但无法创建视频渲染平面。
- 默认不访问宿主或主目录文件，应用数据位于 `~/.var/app/com.ttai.ttplay/`；请通过桌面文件选择器授权本地文件夹，并确保下载目录可写。
- 已启用网络、显示、音频及设备访问权限（`--device=all` 兼容 Flatpak 1.14）。

</details>

### Linux — AppImage

下载对应架构的 `.AppImage` 后赋予可执行权限即可运行：

```bash
chmod +x ttplay-linux-x64.AppImage
./ttplay-linux-x64.AppImage
```

支持通过 [Gear Lever](https://flathub.org/apps/it.mijorus.gearlever) 或 `AppImageUpdate` 从最新 Release 自动更新；若宿主环境无 FUSE，可附加 `--appimage-extract-and-run` 参数启动。

</details>

<a id="features"></a>
## 核心特性

### <img src="../../assets/readme_icons/browse.svg" height="20" alt="" align="center" /> 多源聚合与网盘直放
- **主流媒体服务器**：同时连接多个 **Plex**、**Jellyfin** 与 **Emby** 服务器，跨服统一展示与搜索电影、剧集、合集与演职员
- **九大云盘原生挂载**：内置 OAuth、扫码与 WebView 授权，原生支持 **夸克网盘**（含 PC 扫码与飞牛 FN 模式）、**115 网盘**、**123 云盘**、**阿里云盘**、**百度网盘**、**天翼云盘（189）**、**中国移动云盘（139）**、**光鸭云盘** 与 **OneDrive** 直放
- **局域网与本地存储**：支持 **WebDAV**、**SMB / NAS**（群晖、极空间、威联通等）与本地文件夹直读扫描
- **智能海报墙**：内置 TMDB 刮削、清晰度 / HDR / 杜比视界 / 音频规格角标、复合筛选排序、字母索引与随机播放
- **跨库续播与多版本合并**：自动合并重复影片副本，首页「继续观看」与「下一集」聚合多库多服片源，支持起播时一键切换版本

### <img src="../../assets/readme_icons/explore.svg" height="20" alt="" align="center" /> 自托管媒体库服务端（`media_library`）
- **Go + React 一体化服务端**：内置轻量后端与 Web 管理控制台，可一键部署到自有服务器
- **成员、扫码配对与同步体系**：支持多账号/成员管理、设备管理、E2EE 跨端扫码配对与个人偏好/片库/观影记录云端同步
- **托管网盘与扫描器**：在服务端集中托管网盘 OAuth 凭证，支持增量扫描、全盘扫描、NFO 解析与手动匹配纠偏
- **弹幕与字幕服务**：内置弹幕匹配与在线字幕接口，多端无缝获取弹幕与外挂字幕

### <img src="../../assets/readme_icons/playback.svg" height="20" alt="" align="center" /> 原生流媒体引擎（`ttplay_stream`）与 4K HDR 播放
- **Rust 并发流调度**：内置 `native/ttplay_stream` 引擎，支持多线程分片并发预取、播放需求优先调度与网盘直链无感自动续期
- **双播放内核**：桌面端 / iOS / tvOS / Linux 基于 **mpv**，Android 支持 **ExoPlayer** 与 mpv 自由切换
- **画质与硬解**：支持 HEVC、AV1、VP9 等高码率硬解，支持 4K HDR10 与 Dolby Vision 直出[^hdr]
- **字幕、弹幕与调校**：完整 ASS/SSA 样式渲染、暗夜剧场实时字幕样式预览、在线字幕搜索[^plex]、弹幕加载、0.25x–8x 倍速、音画延迟偏移与 50%–200% 画面缩放
- **音频与画质增强**：多声道音频直通[^pass]、声道限制与响度均衡、环境光效、Anime4K / ArtCNN 等 GLSL 着色器预设[^mpv]、片头片尾跳过、画中画[^pip]、刷新率匹配[^rrm] 与外部播放器联动[^android]

### <img src="../../assets/readme_icons/customization.svg" height="20" alt="" align="center" /> 全平台 V3 交互体验
- **全端覆盖**：适配 Windows（x64 / arm64）、macOS、Linux（x64 / arm64）、Android / Android TV、iOS / iPadOS / tvOS
- **四端专属布局**：桌面端固定侧栏、面包屑顶栏与单页平铺设置中心；移动端液态玻璃浮动底栏；平板 Touch-Desktop V3 布局；TV 端完整遥控器 / 键盘 / 手柄焦点导航
- **外观与个性化**：默认 OLED 纯黑与六槽自定义调色盘编辑器、强制桌面 TV 模式、自定义桌面快捷键[^desktop]、配置导入导出与 22 种界面语言

### <img src="../../assets/readme_icons/live-tv.svg" height="20" alt="" align="center" /> IPTV、直播与 DVR
- **自定义 IPTV**：支持 M3U 播放列表管理、多直播源线路切换与卡片化频道浏览
- **Live TV & EPG**：电子节目单（EPG）、正在播出概览、频道收藏与 DVR 录制规则管理[^plex]

### <img src="../../assets/readme_icons/music.svg" height="20" alt="" align="center" /> 音乐库与独立播放器
- **完整音乐浏览**：艺术家、专辑、曲目浏览与 Instant Mix 混合播放
- **无缝播放体验**：无间隙切换、播放队列管理、同步歌词[^lyrics]、迷你播放器、睡眠定时与后台锁屏/媒体键控制[^bgaudio]
- **离线与音质**：支持原始无损 FLAC / 320 / 192 / 128 kbps 码率切换与离线专辑缓存

### <img src="../../assets/readme_icons/downloads.svg" height="20" alt="" align="center" /> 离线下载、一起看与生态集成
- **离线缓存**：后台队列支持暂停/恢复、自动同步规则与离线播放状态回传[^dl]
- **Watch Together**：基于 [Open Watch Party](https://openwatch.party) 的 6 位房间码同步观影，支持自建 Relay 与房主权限交接
- **生态与遥控**：集成 Trakt、MyAnimeList、AniList、Simkl、Seerr、MDBList、Discord Rich Presence[^desktop]、Watch Next / tvOS Top Shelf[^shelf]、TTPlay Remote 手机遥控桌面与 TV 端，以及 [`ttplay://` 深度链接](#ttplay-links)

[^plex]: 仅 Plex 支持。
[^hdr]: Windows、macOS、iOS、tvOS 与 Linux（需支持色彩管理的 Wayland 合成器）提供应用内 HDR 开关；Dolby Vision 支持 Android、macOS 与 Apple TV。
[^pass]: 支持桌面端、Android TV 与 Apple TV。
[^mpv]: 需使用 mpv 播放内核（Android 默认使用 ExoPlayer）；Apple 平台杜比视界直通时不应用着色器。
[^pip]: 支持 Android、iOS 与 macOS（Android TV 与 Apple TV 除外）。
[^rrm]: 支持 Windows、Android 与 tvOS。
[^android]: 支持在 Android 上同步外部播放器进度。
[^lyrics]: 需媒体服务器提供歌词数据。
[^bgaudio]: tvOS 在切入后台时会暂停音乐播放。
[^dl]: tvOS 暂不支持离线下载。
[^desktop]: 仅桌面端支持。
[^shelf]: 支持 Android TV / Fire TV 与 tvOS。

<a id="ttplay-links"></a>
## `ttplay://` 深度链接

支持从桌面启动器、Home Assistant、NFC 标签或快捷指令直接唤起 TTPlay 播放指定片源或切换频道。任意链接均可追加 `profile=<profile>` 参数（支持 Profile ID、Plex Home UUID 或不区分大小写的名称）。

| 链接格式 | 作用 |
| --- | --- |
| `ttplay://open` | 启动或唤起 TTPlay |
| `ttplay://play?server=<server>&id=<item>` | 播放指定服务器上的具体条目（全后端通用） |
| `ttplay://play?type=movie\|show&tmdb=<n>` | 按外部 ID 跨服匹配播放，支持 `tmdb`、`tvdb`、`imdb=tt<n>` 或 `plex=<hash>` |
| `ttplay://live?channel=<channel>` | 按频道 Key、频道号或呼号调谐直播频道，可选 `server=<server>` 与 `start=beginning\|live` |

针对剧集，`mode=next`（默认）播放下一集，`mode=shuffle` 随机播放；在任意影片或剧集菜单中点击 **Show link**、在 **Switch Profile** 中点击 **Show profile link** 均可直接复制链接或查看二维码。

```sh
# Android / Android TV（通过 adb 调起）
adb shell am start -a android.intent.action.VIEW -d "ttplay://play?type=show\&tvdb=81189\&profile=Kids"

# macOS
open "ttplay://play?type=movie&tmdb=603"
```

在 iOS 上可通过「快捷指令」中的 **打开 URL** 动作调用。

<a id="building-from-source"></a>
## 项目结构与从源码构建

```text
├── lib/                    # Flutter 客户端源码（UI、状态管理、播放器、多源存储、i18n）
├── native/
│   ├── ttplay_stream/      # Rust 多线程并发流调度与直链续期引擎
│   └── ttplay_launcher/    # Windows 便携自更新启动器（Rust）
├── media_library/          # 自托管 Go 媒体库服务端 + React Web 控制台（web/）
├── android/ ios/ macos/    # 各平台原生工程与插件胶水层
├── linux/ windows/ tvos/   # 桌面与 TV 端原生渲染、打包脚本
├── packages/               # 本地固定的依赖包副本
└── scripts/                # 代码生成、CI 校验与质量检查脚本
```

### 环境准备

- **Flutter SDK**：`3.47.0+`（推荐使用项目固定版本，CI 使用 `3.47.1`）
- **Rust 工具链**：构建 `native/ttplay_stream`（全平台流媒体引擎）与 `native/ttplay_launcher`（Windows 启动器）
- **Go `1.26+` & Node.js**：仅在本地编译或部署 `media_library` 服务端与 Web 控制台时需要
- 一个可用的 **Plex / Jellyfin / Emby** 服务器、**TTPlay 媒体库服务端**，或网盘 / WebDAV / SMB / 本地片源

### 快速开始

```bash
git clone https://github.com/ttainet/TTPlay.git
cd TTPlay
flutter pub get
scripts/codegen.sh
flutter run
```

<details>
<summary>代码生成与多语言翻译（slang）</summary>

修改模型定义或带注解的代码后运行：

```bash
scripts/codegen.sh
```

修改 `lib/i18n/*.i18n.json` 后运行键结构对齐与代码生成：

```bash
python3 scripts/checks/clean_translations.py --clean
dart run slang
```

</details>

<details>
<summary>服务端构建与部署（media_library）</summary>

```bash
# 构建 Web 控制台与产品官网
cd media_library/web
npm install
npm run build

# 运行服务端单元测试与构建
cd ..
go test ./...
go build ./cmd/media-library
```

</details>

<details>
<summary>打包 Linux Flatpak</summary>

用于在对应架构的 Linux 上将**已完成原生依赖解析的 Release Bundle**（含固定版本的 `libmpv` 与共享库）打包为 `.flatpak`（注意：仅运行 `flutter build linux` 不会包含全部打包依赖，需先按 [build.yml](../../.github/workflows/build.yml) 准备 Bundle）：

```bash
sudo apt-get update
sudo apt-get install -y flatpak flatpak-builder imagemagick
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08 org.freedesktop.Sdk//25.08

BUNDLE_DIR=build/linux/x64/release/bundle
python3 linux/packaging/build-flatpak.py --bundle "$BUNDLE_DIR" --arch x64 --output "$PWD"
```

该命令会在当前目录生成 `ttplay-linux-x64.flatpak`（arm64 请传入对应 bundle 目录与 `--arch arm64`）。校验运行时依赖可执行：

```bash
python3 linux/packaging/check-flatpak.py
```

在无 GPU 的容器中可使用 `flatpak run --env=GALLIUM_DRIVER=softpipe com.ttai.ttplay` 进行软件渲染启动验证。

</details>

<details>
<summary>本地质量检查与端到端测试</summary>

```bash
# 运行本地完整静态检查、格式校验与脚本守卫
scripts/ci_checks.sh

# 安装 Git pre-commit 钩子
scripts/setup_hooks.sh

# 运行 Maestro 端到端测试（需 Android 模拟器与 Docker）
python3 scripts/maestro/run_maestro.py basic
```

</details>

## 参与贡献

开发规范、代码格式化、测试流程及翻译指南请参见 [CONTRIBUTING.md](../../CONTRIBUTING.md)。

<a id="based-on-plezy"></a>
## 基于 Plezy 二次开发 & 致谢

TTPlay 是基于开源项目 **[Plezy](https://github.com/edde746/plezy)** 进行二次开发的独立衍生版本，拥有独立的应用名称、图标徽标、URL Scheme（`ttplay://`）、服务端与发布体系；TTPlay 由本项目维护者独立开发与维护，与 Plezy 原项目无隶属或官方背书关系。

同时感谢以下开源项目与生态支持：

- [Plezy](https://github.com/edde746/plezy) — 本项目二次开发的上游基础项目
- [Flutter](https://flutter.dev) — 跨平台 UI 与渲染框架
- [mpv](https://mpv.io)、[ExoPlayer](https://developer.android.com/media/media3/exoplayer) 与 [libass-android](https://github.com/peerless2012/libass-android) — 音视频解码与字幕渲染内核
- [Anime4K](https://github.com/bloc97/Anime4K) & [ArtCNN](https://github.com/Artoriuz/ArtCNN) — 实时视频超分与画质增强着色器
- [Plex](https://www.plex.tv)、[Jellyfin](https://jellyfin.org) 与 [Emby](https://emby.media) — 媒体服务器生态

## 开源协议

TTPlay 基于 **[GNU General Public License v3.0 (GPL-3.0)](../../LICENSE)** 协议开源。该协议仅涵盖源码本身，不涵盖上游 Plezy 名称与徽标；基于本仓库代码进行二次分发时请同时遵守 GPL-3.0 协议及 [TRADEMARKS.md](../../TRADEMARKS.md) 中的相关规定。
