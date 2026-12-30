<div align="center">
  <img src="docs/images/logo.png" alt="TTPlay Logo" width="96" />
  <h1>TTPlay</h1>
  <p>
    <strong>Cross-Platform Smart Media Library &amp; Native Universal Player</strong><br />
    <sub>Unified media hub for Plex, Jellyfin, Emby, 9 cloud drives, WebDAV, SMB/NAS, IPTV, and local libraries — built with Flutter, Rust, and Go, based on <a href="https://github.com/edde746/plezy">Plezy</a>.</sub>
  </p>

  <p>
    <a href="https://github.com/ttainet/TTPlay/releases/latest">
      <img src="https://img.shields.io/github/v/release/ttainet/TTPlay?style=flat-square&color=ff7e57" alt="Latest Release" />
    </a>
    <a href="LICENSE">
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
    <strong>English</strong> ·
    <a href="docs/i18n/README.zh-CN.md">简体中文</a> ·
    <a href="docs/i18n/README.zh-TW.md">繁體中文</a> ·
    <a href="docs/i18n/README.ja.md">日本語</a> ·
    <a href="docs/i18n/README.ko.md">한국어</a> ·
    <a href="docs/i18n/README.es.md">Español</a> ·
    <a href="docs/i18n/README.fr.md">Français</a> ·
    <a href="docs/i18n/README.de.md">Deutsch</a> ·
    <a href="docs/i18n/README.ru.md">Русский</a>
  </p>

  <p>
    <a href="https://play.ttai.net">Website</a> ·
    <a href="#screenshots">Screenshots</a> ·
    <a href="#download">Download</a> ·
    <a href="#features">Features</a> ·
    <a href="#ttplay-links">Deep Links</a> ·
    <a href="#building-from-source">Build from Source</a> ·
    <a href="#based-on-plezy">Upstream &amp; Credits</a> ·
    <a href="LICENSE">GPL-3.0</a>
  </p>

  <br />
  <img src="docs/images/hero-showcase.webp" alt="TTPlay Desktop and Mobile Showcase" width="960" />
</div>

---

**TTPlay** is a derivative open-source project built on top of [Plezy](https://github.com/edde746/plezy). Powered by **Flutter** and native playback engines, it integrates a self-hosted Go + React media library server (`media_library`) and a concurrent Rust streaming engine (`ttplay_stream`). TTPlay unifies **Plex**, **Jellyfin**, **Emby**, **9 major cloud drives** (Quark, 115, 123, Aliyun Drive, Baidu Netdisk, Tianyi 189, China Mobile 139, Guangya, OneDrive), **WebDAV**, **SMB/NAS**, and local folders into a single 4K HDR & Dolby Vision poster-wall cinema experience across desktop, tablet, mobile, and TV platforms, localized in 22 UI languages.

<a id="screenshots"></a>
## Screenshots

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="docs/images/desktop-home.webp" alt="Discover Home" /><br />
      <sub><strong>Discover Home</strong> — Hero spotlight &amp; cross-source Continue Watching</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="docs/images/desktop-library.webp" alt="Smart Poster Wall" /><br />
      <sub><strong>Smart Poster Wall</strong> — Unified badges, filters &amp; ratings</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="docs/images/desktop-movie.webp" alt="Multi-Version Detail" /><br />
      <sub><strong>Multi-Version Detail</strong> — Cloud, NAS &amp; server copy selector</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33.3%">
      <img src="docs/images/desktop-player.webp" alt="4K HDR Player" /><br />
      <sub><strong>4K HDR Player</strong> — Hardware decoding &amp; real-time danmaku</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="docs/images/desktop-mounts.webp" alt="Sources Hub" /><br />
      <sub><strong>Sources Hub</strong> — Cloud OAuth, SMB/NAS &amp; external servers</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="docs/images/desktop-iptv.webp" alt="IPTV &amp; EPG" /><br />
      <sub><strong>IPTV &amp; EPG</strong> — M3U playlists, program guide &amp; multi-line</sub>
    </td>
  </tr>
</table>

<details>
<summary>More Screenshots: Music Space, Subtitle Studio, Settings &amp; Multi-Device Layouts (Pad / Phone / TV)</summary>

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="docs/images/desktop-music.webp" alt="Lossless Music Space" /><br />
      <sub><strong>Music Space</strong> — 24bit/96kHz FLAC &amp; synced lyrics</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="docs/images/desktop-subtitle.webp" alt="Live Subtitle Preview" /><br />
      <sub><strong>Subtitle Studio</strong> — Real-time ASS/SRT style preview</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="docs/images/desktop-settings.webp" alt="Flat Settings Center" /><br />
      <sub><strong>Settings Center</strong> — Single-page filterable workspace</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33.3%">
      <img src="docs/images/pad-home.webp" alt="Pad Touch-Desktop V3" /><br />
      <sub><strong>Tablet (Pad)</strong> — Touch-Desktop V3 adaptive layout</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="docs/images/phone-showcase.webp" alt="Mobile Liquid Glass UI" /><br />
      <sub><strong>Mobile (iOS / Android)</strong> — Liquid Glass floating dock</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="docs/images/tv-home.webp" alt="TV 10-Foot UI" /><br />
      <sub><strong>TV (Android TV / tvOS)</strong> — 10-foot D-Pad focus interface</sub>
    </td>
  </tr>
</table>

</details>

<a id="download"></a>
## Download & Installation

Get the latest official release artifacts from [GitHub Releases](https://github.com/ttainet/TTPlay/releases) or [play.ttai.net](https://play.ttai.net/#download):

| Platform | Architecture / Package | Direct Download (Latest Release) |
| --- | --- | --- |
| **Windows** | Installer / Portable | [Installer (.exe)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-installer.exe) · [Portable x64 (.7z)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-x64-portable.7z) · [Portable arm64 (.7z)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-arm64-portable.7z) |
| **macOS** | Universal (Apple Silicon / Intel) | [ttplay-macos.dmg](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-macos.dmg) |
| **Android / TV** | Per-ABI APK | [arm64-v8a](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-arm64-v8a.apk) · [armeabi-v7a](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-armeabi-v7a.apk) · [x86_64](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-x86_64.apk) |
| **iOS / iPadOS** | Unsigned IPA (self-sign required) | [ttplay-ios.ipa](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-ios.ipa) |
| **Linux x64** | Distro &amp; Universal Packages | [.AppImage](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.AppImage) · [.flatpak](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.flatpak) · [.deb](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.deb) · [.rpm](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.rpm) · [.pkg.tar.zst](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.pkg.tar.zst) · [.tar.gz](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.tar.gz) |
| **Linux arm64** | Distro &amp; Universal Packages | [.AppImage](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.AppImage) · [.flatpak](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.flatpak) · [.deb](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.deb) · [.rpm](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.rpm) · [.pkg.tar.zst](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.pkg.tar.zst) · [.tar.gz](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.tar.gz) |

> Apple TV (`tvOS`) builds are supported via [Building from Source](#building-from-source).

<details>
<summary>Linux Flatpak &amp; AppImage Installation Notes</summary>

### Linux — Flatpak

After installing `flatpak` via your system package manager, download the `.flatpak` bundle for your architecture and run:

```bash
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08
flatpak install --user ./ttplay-linux-x64.flatpak
flatpak run com.ttai.ttplay
```

For `arm64`, replace the bundle filename with `ttplay-linux-arm64.flatpak`.

<details>
<summary>Flatpak Sandbox, Video Rendering &amp; Permissions</summary>

- Not published on Flathub; the remote above only provides the Freedesktop runtime (`org.freedesktop.Platform//25.08`).
- Video playback requires a Wayland session; pure X11 sessions render the UI but cannot attach the Wayland video plane.
- Host and home files are isolated by default (`~/.var/app/com.ttai.ttplay/`); grant local library folders via the desktop file picker and ensure the download directory is writable.
- Grants network, display, audio, and device access (`--device=all` for Flatpak 1.14 compatibility).

</details>

### Linux — AppImage

Download the `.AppImage` for your architecture, make it executable, and run:

```bash
chmod +x ttplay-linux-x64.AppImage
./ttplay-linux-x64.AppImage
```

Supports automatic updates from the latest Release via [Gear Lever](https://flathub.org/apps/it.mijorus.gearlever) or `AppImageUpdate`. On hosts without FUSE, pass `--appimage-extract-and-run`.

</details>

<a id="features"></a>
## Core Features

### <img src="assets/readme_icons/browse.svg" height="20" alt="" align="center" /> Multi-Source Aggregation & Direct Cloud Playback
- **Major Media Servers**: Connect multiple **Plex**, **Jellyfin**, and **Emby** servers simultaneously with unified cross-server discovery, search, collections, and cast views.
- **9 Native Cloud Drives**: Built-in OAuth, QR login, and WebView authorization for **Quark Drive** (including PC QR & FN mode), **115 Drive**, **123 Cloud Drive**, **Aliyun Drive**, **Baidu Netdisk**, **Tianyi Cloud Drive (189)**, **China Mobile Cloud Drive (139)**, **Guangya Drive**, and **OneDrive**.
- **LAN & Local Storage**: Direct access to **WebDAV**, **SMB / NAS** (Synology, ZSpace, QNAP, etc.), and local directories.
- **Smart Poster Wall**: Built-in TMDB metadata matching, resolution / HDR / Dolby Vision / audio badges, multi-criteria filtering, alphabet index, and shuffle play.
- **Cross-Source Resume & Merge**: Automatically merges duplicate movie copies and aggregates **Continue Watching** / **On Deck** across libraries and servers with per-version selection.

### <img src="assets/readme_icons/explore.svg" height="20" alt="" align="center" /> Self-Hosted Media Server (`media_library`)
- **All-in-One Go + React Stack**: Lightweight Go backend with a bundled Web management console and landing portal for effortless private deployment.
- **Accounts, QR Pairing & Sync**: Multi-account management, device authorization, E2EE QR cross-device login, and cloud sync for preferences, libraries, and watch progress.
- **Managed Drive Tokens & Scanner**: Centrally managed cloud OAuth credentials with incremental/full scanning, NFO parsing, and manual metadata correction.
- **Danmaku & Subtitle Proxy**: Integrated danmaku matching and online subtitle proxy shared seamlessly across all clients.

### <img src="assets/readme_icons/playback.svg" height="20" alt="" align="center" /> Native Streaming Engine (`ttplay_stream`) & 4K HDR Playback
- **Rust Concurrent Stream Scheduler**: Built-in `native/ttplay_stream` engine providing multi-threaded range prefetching, playback-demand scheduling, and seamless cloud direct-link renewal.
- **Dual Playback Backends**: Powered by **mpv** on Desktop, iOS, tvOS, and Linux, and switchable between **ExoPlayer** and **mpv** on Android.
- **Hardware Decoding & HDR**: High-bitrate HEVC, AV1, and VP9 hardware acceleration with 4K HDR10 and Dolby Vision support[^hdr].
- **Subtitles, Danmaku & Tuning**: Full ASS/SSA styling, live dark-room subtitle style preview, online subtitle search[^plex], danmaku overlay controls, 0.25x–8x speed, A/V sync offset, and 50%–200% zoom.
- **Audio & Visual Enhancements**: Multi-channel audio passthrough[^pass], channel limiting & loudness normalization, ambient lighting, GLSL shaders including Anime4K / ArtCNN[^mpv], intro/credits skip, Picture-in-Picture[^pip], display refresh rate matching[^rrm], and external player integration[^android].

### <img src="assets/readme_icons/customization.svg" height="20" alt="" align="center" /> Cross-Platform V3 Experience
- **All Major Platforms**: Windows (x64 / arm64), macOS (Universal), Linux (x64 / arm64), Android / Android TV, and iOS / iPadOS / tvOS.
- **Tailored Form Factors**: Collapsible desktop sidebar, unified breadcrumbs, and single-page filterable settings; mobile Liquid Glass floating dock; Touch-Desktop V3 tablet layout; 10-foot D-Pad / keyboard / gamepad TV focus navigation.
- **Personalization**: Default OLED pure black theme with 6-slot custom palette editor, forced desktop TV mode, customizable desktop shortcuts[^desktop], config import/export, and 22 languages.

### <img src="assets/readme_icons/live-tv.svg" height="20" alt="" align="center" /> IPTV, Live TV & DVR
- **Custom IPTV**: M3U playlist management, multi-source line switching, and card-based channel browsing.
- **Live TV & EPG**: Electronic Program Guide (EPG), "What's On" overview, channel favorites, and DVR recording rules[^plex].

### <img src="assets/readme_icons/music.svg" height="20" alt="" align="center" /> Dedicated Lossless Music Space
- **Full Library Browsing**: Browse artists, albums, and tracks with Instant Mix generation.
- **Seamless Audio Experience**: Gapless playback, queue management, synced lyrics[^lyrics], mini player, sleep timer, and lock-screen / media key controls[^bgaudio].
- **Quality & Offline**: Switch between original lossless FLAC and 320 / 192 / 128 kbps streams, plus offline album caching.

### <img src="assets/readme_icons/downloads.svg" height="20" alt="" align="center" /> Offline Downloads, Watch Together & Integrations
- **Offline Caching**: Background queue with pause/resume, auto-sync rules, and offline watch progress sync[^dl].
- **Watch Together**: Synchronized 6-character room playback powered by [Open Watch Party](https://openwatch.party), supporting custom relays and host handoff.
- **Ecosystem & Remote Control**: Trakt, MyAnimeList, AniList, Simkl, Seerr, MDBList, Discord Rich Presence[^desktop], Watch Next / tvOS Top Shelf[^shelf], TTPlay Remote mobile companion, and [`ttplay://` deep links](#ttplay-links).

[^plex]: Plex servers only.
[^hdr]: In-app HDR toggle available on Windows, macOS, iOS, tvOS, and Linux (requires a color-managed Wayland compositor); Dolby Vision supported on Android, macOS, and Apple TV.
[^pass]: Supported on Desktop, Android TV, and Apple TV.
[^mpv]: Requires the mpv backend (Android defaults to ExoPlayer); shaders are skipped during Apple Dolby Vision passthrough.
[^pip]: Supported on Android, iOS, and macOS (excludes Android TV and Apple TV).
[^rrm]: Supported on Windows, Android, and tvOS.
[^android]: External player progress sync supported on Android.
[^lyrics]: Requires lyrics metadata from the media server.
[^bgaudio]: tvOS pauses music playback when moved to background.
[^dl]: Offline downloads are not supported on tvOS.
[^desktop]: Desktop platforms only.
[^shelf]: Supported on Android TV / Fire TV and tvOS.

<a id="ttplay-links"></a>
## `ttplay://` Deep Links

Launch TTPlay directly from launchers, Home Assistant, NFC tags, or Shortcuts to play specific items or tune live channels. Any link accepts an optional `profile=<profile>` parameter (Profile ID, Plex Home UUID, or case-insensitive name).

| URI Pattern | Action |
| --- | --- |
| `ttplay://open` | Launch or focus TTPlay |
| `ttplay://play?server=<server>&id=<item>` | Play a specific item on a target server (all backends) |
| `ttplay://play?type=movie\|show&tmdb=<n>` | Match and play across servers by external ID (`tmdb`, `tvdb`, `imdb=tt<n>`, or `plex=<hash>`) |
| `ttplay://live?channel=<channel>` | Tune a live channel by key, number, or call sign, with optional `server=<server>` and `start=beginning\|live` |

For shows, `mode=next` (default) plays the next episode while `mode=shuffle` picks a random episode. Use **Show link** on any item menu or **Show profile link** in **Switch Profile** to copy links or scan QR codes.

```sh
# Android / Android TV (via adb)
adb shell am start -a android.intent.action.VIEW -d "ttplay://play?type=show\&tvdb=81189\&profile=Kids"

# macOS
open "ttplay://play?type=movie&tmdb=603"
```

On iOS, invoke links using the **Open URLs** action in Apple Shortcuts.

<a id="building-from-source"></a>
## Project Structure & Building from Source

```text
├── lib/                    # Flutter client source (UI, state, players, storage, i18n)
├── native/
│   ├── ttplay_stream/      # Rust concurrent range streaming & link-renewal engine
│   └── ttplay_launcher/    # Rust Windows portable self-updating launcher
├── media_library/          # Self-hosted Go server + React Web console (web/)
├── android/ ios/ macos/    # Mobile & macOS native runners and platform bridges
├── linux/ windows/ tvos/   # Desktop & TV native rendering and packaging scripts
├── packages/               # Vendored local dependency overrides
└── scripts/                # Codegen, CI checks, and quality verification scripts
```

### Prerequisites

- **Flutter SDK**: `3.47.0+` (pinned version recommended; CI uses `3.47.1`)
- **Rust Toolchain**: Required to build `native/ttplay_stream` and `native/ttplay_launcher`
- **Go `1.26+` & Node.js**: Required only when compiling or deploying the `media_library` backend and Web console
- A media source: **Plex / Jellyfin / Emby**, a self-hosted **TTPlay `media_library`**, cloud drives, WebDAV, SMB, or local media

### Quick Start

```bash
git clone https://github.com/ttainet/TTPlay.git
cd TTPlay
flutter pub get
scripts/codegen.sh
flutter run
```

<details>
<summary>Code Generation &amp; Localization (slang)</summary>

Run after editing annotated models or providers:

```bash
scripts/codegen.sh
```

Run after modifying `lib/i18n/*.i18n.json` to normalize keys and regenerate translation code:

```bash
python3 scripts/checks/clean_translations.py --clean
dart run slang
```

</details>

<details>
<summary>Building &amp; Deploying the Server (media_library)</summary>

```bash
# Build the Web console & landing page
cd media_library/web
npm install
npm run build

# Run server tests and compile the Go binary
cd ..
go test ./...
go build ./cmd/media-library
```

</details>

<details>
<summary>Packaging Linux Flatpak</summary>

To package a **fully resolved Linux Release Bundle** (including the pinned `libmpv` and shared libraries; note that `flutter build linux` alone omits runtime dependencies — prepare the bundle per [build.yml](.github/workflows/build.yml)):

```bash
sudo apt-get update
sudo apt-get install -y flatpak flatpak-builder imagemagick
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08 org.freedesktop.Sdk//25.08

BUNDLE_DIR=build/linux/x64/release/bundle
python3 linux/packaging/build-flatpak.py --bundle "$BUNDLE_DIR" --arch x64 --output "$PWD"
```

Validate runtime dependencies inside the Flatpak:

```bash
python3 linux/packaging/check-flatpak.py
```

In headless environments without GPU access, verify startup with `flatpak run --env=GALLIUM_DRIVER=softpipe com.ttai.ttplay`.

</details>

<details>
<summary>Local Quality Checks &amp; E2E Tests</summary>

```bash
# Run formatting, codegen freshness, analyzer, and workflow guards
scripts/ci_checks.sh

# Install Git pre-commit hooks
scripts/setup_hooks.sh

# Run Maestro Android E2E tests (requires Android emulator & Docker)
python3 scripts/maestro/run_maestro.py basic
```

</details>

## Contributing

Please refer to [CONTRIBUTING.md](CONTRIBUTING.md) for coding conventions, formatting checks, testing workflows, and translation guidelines.

<a id="based-on-plezy"></a>
## Based on Plezy & Acknowledgments

TTPlay is an independent derivative fork based on **[Plezy](https://github.com/edde746/plezy)**, featuring its own application name, brand icons, URL scheme (`ttplay://`), self-hosted server, and release distribution. TTPlay is independently developed and maintained without official affiliation or endorsement from the upstream Plezy project.

We gratefully acknowledge the following open-source projects and ecosystems:

- [Plezy](https://github.com/edde746/plezy) — Upstream foundation project
- [Flutter](https://flutter.dev) — Cross-platform UI and rendering framework
- [mpv](https://mpv.io), [ExoPlayer](https://developer.android.com/media/media3/exoplayer), and [libass-android](https://github.com/peerless2012/libass-android) — Media playback and subtitle rendering engines
- [Anime4K](https://github.com/bloc97/Anime4K) & [ArtCNN](https://github.com/Artoriuz/ArtCNN) — Real-time GLSL super-resolution shaders
- [Plex](https://www.plex.tv), [Jellyfin](https://jellyfin.org), and [Emby](https://emby.media) — Media server ecosystems

## License

TTPlay is open-source software licensed under the **[GNU General Public License v3.0 (GPL-3.0)](LICENSE)**. This license applies to the source code and does not grant rights to the upstream Plezy name or logos; redistributions must comply with both GPL-3.0 and [TRADEMARKS.md](TRADEMARKS.md).
