<div align="center">
  <img src="../images/logo.png" alt="TTPlay Logo" width="96" />
  <h1>TTPlay</h1>
  <p>
    <strong>Plattformübergreifende Smart-Mediathek &amp; Nativer Universal-Player</strong><br />
    <sub>Zentrale Medienplattform für Plex, Jellyfin, Emby, 9 Cloud-Laufwerke, WebDAV, SMB/NAS und lokale Ordner — entwickelt mit Flutter, Rust und Go auf Basis von <a href="https://github.com/edde746/plezy">Plezy</a>.</sub>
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
    <a href="README.ja.md">日本語</a> ·
    <a href="README.ko.md">한국어</a> ·
    <a href="README.es.md">Español</a> ·
    <a href="README.fr.md">Français</a> ·
    <strong>Deutsch</strong> ·
    <a href="README.ru.md">Русский</a>
  </p>

  <p>
    <a href="https://play.ttai.net">Webseite</a> ·
    <a href="#screenshots">Screenshots</a> ·
    <a href="#download">Download</a> ·
    <a href="#features">Funktionen</a> ·
    <a href="#ttplay-links">Deep Links</a> ·
    <a href="#building-from-source">Selbst kompilieren</a> ·
    <a href="#based-on-plezy">Herkunft &amp; Dank</a> ·
    <a href="../../LICENSE">GPL-3.0</a>
  </p>

  <br />
  <img src="../images/hero-showcase.webp" alt="TTPlay Desktop- und Mobilvorschau" width="960" />
</div>

---

**TTPlay** ist ein unabhängiges Open-Source-Derivat auf Basis von [Plezy](https://github.com/edde746/plezy). Die Anwendung basiert auf **Flutter** und nativen Wiedergabe-Engines und integriert einen selbst gehosteten Go-+-React-Medienserver (`media_library`) sowie eine parallele Rust-Streaming-Engine (`ttplay_stream`). TTPlay vereint **Plex**, **Jellyfin**, **Emby**, **9 Cloud-Speicherdienste** (Quark, 115, 123, Aliyun Drive, Baidu Netdisk, Tianyi 189, China Mobile 139, Guangya, OneDrive), **WebDAV**, **SMB/NAS** und lokale Verzeichnisse zu einem einheitlichen 4K-HDR- & Dolby-Vision-Kinoerlebnis für Desktop, Tablet, Smartphone und TV – lokalisiert in 22 UI-Sprachen.

<a id="screenshots"></a>
## Screenshots

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-home.webp" alt="Entdecken-Startseite" /><br />
      <sub><strong>Entdecken</strong> — Hero-Spotlight &amp; quellenübergreifend Weiterschauen</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-library.webp" alt="Smarte Posterwand" /><br />
      <sub><strong>Smarte Posterwand</strong> — Qualitäts-Badges, Filter &amp; Bewertungen</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-movie.webp" alt="Multi-Versions-Detail" /><br />
      <sub><strong>Versionsauswahl</strong> — Cloud-, NAS- &amp; Serverkopien im Überblick</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-player.webp" alt="4K HDR Player" /><br />
      <sub><strong>4K HDR Player</strong> — Hardware-Dekodierung &amp; Live-Danmaku</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-mounts.webp" alt="Quellen-Hub" /><br />
      <sub><strong>Quellen-Hub</strong> — Cloud-OAuth, SMB/NAS &amp; externe Server</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-iptv.webp" alt="IPTV &amp; EPG" /><br />
      <sub><strong>IPTV &amp; EPG</strong> — M3U-Listen, Programmguide &amp; Multi-Stream</sub>
    </td>
  </tr>
</table>

<details>
<summary>Weitere Screenshots: Lossless-Musikbereich, Untertitel-Studio, Einstellungen &amp; Geräte-Layouts (Pad / Phone / TV)</summary>

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-music.webp" alt="Lossless Musikbereich" /><br />
      <sub><strong>Musikbereich</strong> — 24bit/96kHz FLAC &amp; synchronisierte Texte</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-subtitle.webp" alt="Live-Untertitelvorschau" /><br />
      <sub><strong>Untertitel-Studio</strong> — Echtzeit-Vorschau für ASS/SRT-Stile</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-settings.webp" alt="Einstellungszentrum" /><br />
      <sub><strong>Einstellungszentrum</strong> — Durchsuchbare Einzelansicht</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/pad-home.webp" alt="Tablet Touch-Desktop V3" /><br />
      <sub><strong>Tablet (Pad)</strong> — Adaptives Touch-Desktop-V3-Layout</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/phone-showcase.webp" alt="Mobiles Liquid-Glass-Design" /><br />
      <sub><strong>Mobil (iOS / Android)</strong> — Schwebendes Liquid-Glass-Dock</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/tv-home.webp" alt="TV-Oberfläche" /><br />
      <sub><strong>TV (Android TV / tvOS)</strong> — 10-Foot-D-Pad-Fokusnavigation</sub>
    </td>
  </tr>
</table>

</details>

<a id="download"></a>
## Download & Installation

Laden Sie die aktuellen offiziellen Pakete über [GitHub Releases](https://github.com/ttainet/TTPlay/releases) oder [play.ttai.net](https://play.ttai.net/#download) herunter:

| Plattform | Architektur / Paket | Direkter Download (Aktuelles Release) |
| --- | --- | --- |
| **Windows** | Installer / Portable | [Installer (.exe)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-installer.exe) · [Portable x64 (.7z)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-x64-portable.7z) · [Portable arm64 (.7z)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-arm64-portable.7z) |
| **macOS** | Universal (Apple Silicon / Intel) | [ttplay-macos.dmg](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-macos.dmg) |
| **Android / TV** | APK nach ABI | [arm64-v8a](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-arm64-v8a.apk) · [armeabi-v7a](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-armeabi-v7a.apk) · [x86_64](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-x86_64.apk) |
| **iOS / iPadOS** | Unsignierte IPA (Selbstsignatur) | [ttplay-ios.ipa](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-ios.ipa) |
| **Linux x64** | Distro- &amp; Universalpakete | [.AppImage](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.AppImage) · [.flatpak](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.flatpak) · [.deb](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.deb) · [.rpm](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.rpm) · [.pkg.tar.zst](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.pkg.tar.zst) · [.tar.gz](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.tar.gz) |
| **Linux arm64** | Distro- &amp; Universalpakete | [.AppImage](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.AppImage) · [.flatpak](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.flatpak) · [.deb](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.deb) · [.rpm](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.rpm) · [.pkg.tar.zst](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.pkg.tar.zst) · [.tar.gz](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.tar.gz) |

> Apple TV (`tvOS`) wird über den Abschnitt [Aus dem Quellcode kompilieren](#building-from-source) unterstützt.

<details>
<summary>Installationshinweise für Linux Flatpak &amp; AppImage</summary>

### Linux — Flatpak

Nach der Installation von `flatpak` über Ihren Paketmanager laden Sie das passende `.flatpak`-Paket herunter und führen aus:

```bash
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08
flatpak install --user ./ttplay-linux-x64.flatpak
flatpak run com.ttai.ttplay
```

Ersetzen Sie bei `arm64` den Dateinamen durch `ttplay-linux-arm64.flatpak`.

<details>
<summary>Flatpak-Sandbox, Videowiedergabe &amp; Berechtigungen</summary>

- Nicht auf Flathub gelistet; das obige Remote stellt lediglich die Freedesktop-Laufzeitumgebung (`org.freedesktop.Platform//25.08`) bereit.
- Die Videowiedergabe erfordert eine Wayland-Sitzung; unter reinem X11 wird zwar die Oberfläche gerendert, die Videoebene kann jedoch nicht eingebunden werden.
- Host- und Home-Dateien sind standardmäßig isoliert (`~/.var/app/com.ttai.ttplay/`); geben Sie lokale Ordner über den System-Dateiauswahldialog frei.
- Beinhaltet Netzwerk-, Anzeige-, Audio- und Gerätezugriff (`--device=all` zur Kompatibilität mit Flatpak 1.14).

</details>

### Linux — AppImage

Laden Sie das passende `.AppImage` herunter, machen Sie es ausführbar und starten Sie es:

```bash
chmod +x ttplay-linux-x64.AppImage
./ttplay-linux-x64.AppImage
```

Automatische Updates werden über [Gear Lever](https://flathub.org/apps/it.mijorus.gearlever) oder `AppImageUpdate` unterstützt. Ohne FUSE nutzen Sie `--appimage-extract-and-run`.

</details>

<a id="features"></a>
## Kernfunktionen

### <img src="../../assets/readme_icons/browse.svg" height="20" alt="" align="center" /> Multi-Quellen-Aggregation & Direkte Cloud-Wiedergabe
- **Führende Medienserver**: Gleichzeitige Verbindung mehrerer **Plex**-, **Jellyfin**- und **Emby**-Server mit übergreifender Suche, Sammlungen und Besetzungsansicht.
- **9 Native Cloud-Dienste**: Integrierte OAuth-, QR- und WebView-Autorisierung für **Quark Drive** (inkl. PC-QR und FN-Modus), **115**, **123**, **Aliyun Drive**, **Baidu Netdisk**, **Tianyi 189**, **China Mobile 139**, **Guangya** und **OneDrive**.
- **LAN & Lokaler Speicher**: Direkter Zugriff auf **WebDAV**, **SMB / NAS** (Synology, ZSpace, QNAP usw.) sowie lokale Verzeichnisse.
- **Smarte Posterwand**: Integrierter TMDB-Scraper, Auflösungs-/HDR-/Dolby-Vision-/Audio-Badges, Mehrfachfilter, Alphabet-Index und Zufallswiedergabe.
- **Quellenübergreifendes Weiterschauen**: Automatische Zusammenführung doppelter Film-Kopien und Versionsauswahl zwischen Cloud, NAS und Servern.

### <img src="../../assets/readme_icons/explore.svg" height="20" alt="" align="center" /> Selbst gehosteter Medienserver (`media_library`)
- **Go + React All-in-One-Server**: Schlankes Go-Backend mit integrierter Web-Verwaltungskonsole und Produktportal.
- **Konten, QR-Kopplung & Sync**: Mehrbenutzerverwaltung, Geräteautorisierung, E2EE-QR-Login und Cloud-Synchronisierung von Bibliotheken, Einstellungen und Fortschritt.
- **Zentrale Cloud-Tokens & Scanner**: Serverseitige OAuth-Verwaltung mit inkrementellem/vollständigem Scan, NFO-Analyse und manueller Zuordnungskorrektur.
- **Danmaku- & Untertitel-Proxy**: Integrierte Danmaku-Zuordnung und Online-Untertitelsuche für alle Clients.

### <img src="../../assets/readme_icons/playback.svg" height="20" alt="" align="center" /> Native Streaming-Engine (`ttplay_stream`) & 4K HDR
- **Paralleler Rust-Stream-Scheduler**: `native/ttplay_stream` bietet Multi-Thread-Range-Prefetching, bedarfsgesteuerte Priorisierung und unterbrechungsfreie Erneuerung direkter Cloud-Links.
- **Zwei Wiedergabe-Backends**: **mpv** auf Desktop, iOS, tvOS und Linux; auf Android flexibel umschaltbar zwischen **ExoPlayer** und **mpv**.
- **Hardware-Dekodierung & HDR**: Hochbitratiges HEVC, AV1 und VP9 mit 4K HDR10 und Dolby Vision[^hdr].
- **Untertitel, Danmaku & Feintuning**: Vollständiges ASS/SSA-Rendering, Live-Vorschau im Dunkelraum, Online-Untertitelsuche[^plex], Danmaku-Steuerung, 0.25x–8x Tempo, A/V-Delay und 50%–200% Zoom.
- **Audio & Bildoptimierung**: Mehrkanal-Passthrough[^pass], Kanalbegrenzung, Lautheitsnormalisierung, Ambient Light, GLSL-Shader wie Anime4K & ArtCNN[^mpv], Intro-/Abspann-Skip, Bild-in-Bild[^pip], Bildwiederholraten-Anpassung[^rrm] und Synchronisierung externer Player[^android].

### <img src="../../assets/readme_icons/customization.svg" height="20" alt="" align="center" /> Plattformübergreifendes V3-Erlebnis
- **Alle Plattformen**: Windows (x64 / arm64), macOS (Universal), Linux (x64 / arm64), Android / Android TV und iOS / iPadOS / tvOS.
- **Spezialisierte Layouts**: Einklappbare Seitenleiste, Breadcrumbs und durchsuchbare Einstellungen am Desktop; schwebendes Liquid-Glass-Dock mobil; Touch-Desktop V3 auf Tablets; 10-Foot-D-Pad-/Gamepad-Steuerung am TV.
- **Personalisierung**: Standardmäßiges OLED-Tiefschwarz, 6-Slot-Farbeditor, erzwingbarer Desktop-TV-Modus, anpassbare Tastenkürzel[^desktop], Export/Import und 22 Sprachen.

### <img src="../../assets/readme_icons/live-tv.svg" height="20" alt="" align="center" /> IPTV, Live-TV & DVR
- **Eigenes IPTV**: Verwaltung von M3U-Playlists, Mehrquellen-Umschaltung und kartenbasierte Kanalübersicht.
- **Live TV & EPG**: Elektronischer Programmführer (EPG), „Jetzt läuft“-Ansicht, Senderfavoriten und DVR-Aufnahmeregeln[^plex].

### <img src="../../assets/readme_icons/music.svg" height="20" alt="" align="center" /> Lossless-Musikbereich & Eigenständiger Player
- **Vollständige Musikbibliothek**: Künstler, Alben, Titel und Instant Mix.
- **Nahtloses Hörerlebnis**: Lückenlose Wiedergabe (Gapless), Warteschlangen, synchronisierte Songtexte[^lyrics], Mini-Player, Sleep-Timer und Sperrbildschirm-/Medientastensteuerung[^bgaudio].
- **Qualität & Offline**: Umschaltung zwischen verlustfreiem FLAC und 320 / 192 / 128 kbps sowie Offline-Album-Cache.

### <img src="../../assets/readme_icons/downloads.svg" height="20" alt="" align="center" /> Offline-Downloads, Watch Together & Ökosystem
- **Offline-Cache**: Hintergrund-Warteschlange mit Pause/Fortsetzen, Auto-Sync-Regeln und Fortschrittsabgleich[^dl].
- **Watch Together**: Synchronisiertes Schauen mit 6-stelligem Raumcode über [Open Watch Party](https://openwatch.party), inkl. eigenem Relay und Host-Übergabe.
- **Integrationen & Fernbedienung**: Trakt, MyAnimeList, AniList, Simkl, Seerr, MDBList, Discord Rich Presence[^desktop], Watch Next / tvOS Top Shelf[^shelf], TTPlay Remote App und [`ttplay://` Deep Links](#ttplay-links).

[^plex]: Nur für Plex-Server verfügbar.
[^hdr]: In-App-HDR-Schalter unter Windows, macOS, iOS, tvOS und Linux (erfordert farbverwalteten Wayland-Compositor); Dolby Vision auf Android, macOS und Apple TV.
[^pass]: Unterstützt auf Desktop, Android TV und Apple TV.
[^mpv]: Erfordert das mpv-Backend (Android nutzt standardmäßig ExoPlayer); bei Apple Dolby Vision Passthrough werden Shader übersprungen.
[^pip]: Unterstützt auf Android, iOS und macOS (ohne Android TV und Apple TV).
[^rrm]: Unterstützt auf Windows, Android und tvOS.
[^android]: Fortschrittssynchronisierung externer Player auf Android unterstützt.
[^lyrics]: Erfordert Songtext-Metadaten vom Medienserver.
[^bgaudio]: tvOS pausiert die Musikwiedergabe im Hintergrund.
[^dl]: Offline-Downloads werden auf tvOS nicht unterstützt.
[^desktop]: Nur auf Desktop-Plattformen.
[^shelf]: Unterstützt auf Android TV / Fire TV und tvOS.

<a id="ttplay-links"></a>
## `ttplay://` Deep Links

Starten Sie TTPlay direkt über Launcher, Home Assistant, NFC-Tags oder Kurzbefehle zur Wiedergabe bestimmter Medien oder Live-Kanäle. Jeder Link akzeptiert optional `profile=<profile>` (Profil-ID, Plex Home UUID oder Name).

| URI-Muster | Aktion |
| --- | --- |
| `ttplay://open` | Startet oder fokussiert TTPlay |
| `ttplay://play?server=<server>&id=<item>` | Spielt ein Element auf dem angegebenen Server ab (alle Backends) |
| `ttplay://play?type=movie\|show&tmdb=<n>` | Serverübergreifender Abgleich per externer ID (`tmdb`, `tvdb`, `imdb=tt<n>` oder `plex=<hash>`) |
| `ttplay://live?channel=<channel>` | Schaltet Live-Kanal per Key, Nummer oder Rufzeichen ein (`server=<server>`, `start=beginning\|live` optional) |

Bei Serien startet `mode=next` (Standard) die nächste Folge und `mode=shuffle` eine zufällige. Über **Show link** bzw. **Show profile link** in **Switch Profile** lassen sich Links kopieren oder als QR-Code anzeigen.

```sh
# Android / Android TV (per adb)
adb shell am start -a android.intent.action.VIEW -d "ttplay://play?type=show\&tvdb=81189\&profile=Kids"

# macOS
open "ttplay://play?type=movie&tmdb=603"
```

Unter iOS können Links über die Aktion **URLs öffnen** in Apple Kurzbefehle aufgerufen werden.

<a id="building-from-source"></a>
## Projektstruktur & Selbst Kompilieren

```text
├── lib/                    # Flutter-Client-Quellcode (UI, State, Player, Speicher, i18n)
├── native/
│   ├── ttplay_stream/      # Parallele Rust-Streaming-Engine & Link-Erneuerung
│   └── ttplay_launcher/    # Portabler Windows-Auto-Update-Launcher (Rust)
├── media_library/          # Selbst gehosteter Go-Server + React-Webkonsole (web/)
├── android/ ios/ macos/    # Native Mobile- und macOS-Projekte
├── linux/ windows/ tvos/   # Desktop- & TV-Rendering und Paketierungs-Skripte
├── packages/               # Lokal eingebundene Paket-Overrides
└── scripts/                # Codegen, CI-Prüfungen & Qualitätsskripte
```

### Voraussetzungen

- **Flutter SDK**: `3.47.0+` (fixierte Version empfohlen; CI nutzt `3.47.1`)
- **Rust-Toolchain**: Erforderlich für `native/ttplay_stream` und `native/ttplay_launcher`
- **Go `1.26+` & Node.js**: Nur beim Kompilieren/Deployen von `media_library` und Web-Konsole erforderlich
- Medienquelle: **Plex / Jellyfin / Emby**, **TTPlay `media_library`**, Cloud-Speicher, WebDAV, SMB oder lokale Medien

### Schnellstart

```bash
git clone https://github.com/ttainet/TTPlay.git
cd TTPlay
flutter pub get
scripts/codegen.sh
flutter run
```

<details>
<summary>Codegenerierung &amp; Lokalisierung (slang)</summary>

Nach Änderungen an annotierten Modellen oder Providern ausführen:

```bash
scripts/codegen.sh
```

Nach Änderungen an `lib/i18n/*.i18n.json` zur Schlüsselbereinigung und Codegenerierung:

```bash
python3 scripts/checks/clean_translations.py --clean
dart run slang
```

</details>

<details>
<summary>Server bauen &amp; bereitstellen (media_library)</summary>

```bash
# Web-Konsole & Landingpage bauen
cd media_library/web
npm install
npm run build

# Server-Tests ausführen und Go-Binary kompilieren
cd ..
go test ./...
go build ./cmd/media-library
```

</details>

<details>
<summary>Linux Flatpak paketieren</summary>

Paketiert ein **vollständig aufgelöstes Linux Release Bundle** (inkl. festem `libmpv` und Shared Libraries; `flutter build linux` allein lässt Laufzeitbibliotheken weg — Bundle gemäß [build.yml](../../.github/workflows/build.yml) vorbereiten):

```bash
sudo apt-get update
sudo apt-get install -y flatpak flatpak-builder imagemagick
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08 org.freedesktop.Sdk//25.08

BUNDLE_DIR=build/linux/x64/release/bundle
python3 linux/packaging/build-flatpak.py --bundle "$BUNDLE_DIR" --arch x64 --output "$PWD"
```

Laufzeitabhängigkeiten prüfen:

```bash
python3 linux/packaging/check-flatpak.py
```

In Containern ohne GPU lässt sich der Start via `flatpak run --env=GALLIUM_DRIVER=softpipe com.ttai.ttplay` testen.

</details>

<details>
<summary>Lokale Qualitätsprüfungen &amp; E2E-Tests</summary>

```bash
# Formatierung, Codegen-Aktualität, Analyzer & Workflow-Guards prüfen
scripts/ci_checks.sh

# Git-Pre-Commit-Hooks installieren
scripts/setup_hooks.sh

# Maestro Android-E2E-Tests ausführen (Android-Emulator & Docker nötig)
python3 scripts/maestro/run_maestro.py basic
```

</details>

## Mitwirken

Hinweise zu Code-Konventionen, Formatierung, Tests und Übersetzungen finden Sie in [CONTRIBUTING.md](../../CONTRIBUTING.md).

<a id="based-on-plezy"></a>
## Basierend auf Plezy & Danksagung

TTPlay ist ein eigenständiger Fork auf Basis von **[Plezy](https://github.com/edde746/plezy)** mit eigenem Namen, eigenen Logos, eigenem URL-Schema (`ttplay://`), selbst gehostetem Server und eigener Release-Verteilung. TTPlay wird unabhängig entwickelt und gepflegt und steht in keiner offiziellen Verbindung zum Upstream-Projekt Plezy.

Wir danken folgenden Open-Source-Projekten und Ökosystemen:

- [Plezy](https://github.com/edde746/plezy) — Upstream-Basisprojekt
- [Flutter](https://flutter.dev) — Plattformübergreifendes UI- und Rendering-Framework
- [mpv](https://mpv.io), [ExoPlayer](https://developer.android.com/media/media3/exoplayer) & [libass-android](https://github.com/peerless2012/libass-android) — Medienwiedergabe und Untertitel-Engines
- [Anime4K](https://github.com/bloc97/Anime4K) & [ArtCNN](https://github.com/Artoriuz/ArtCNN) — Echtzeit-GLSL-Super-Resolution-Shader
- [Plex](https://www.plex.tv), [Jellyfin](https://jellyfin.org) & [Emby](https://emby.media) — Medienserver-Ökosysteme

## Lizenz

TTPlay ist Open-Source-Software unter der **[GNU General Public License v3.0 (GPL-3.0)](../../LICENSE)**. Diese Lizenz gilt ausschließlich für den Quellcode und gewährt keine Rechte am Namen oder den Logos von Plezy; bei Weiterverbreitung sind sowohl GPL-3.0 als auch [TRADEMARKS.md](../../TRADEMARKS.md) einzuhalten.
