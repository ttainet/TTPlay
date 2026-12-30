<div align="center">
  <img src="../images/logo.png" alt="TTPlay Logo" width="96" />
  <h1>TTPlay</h1>
  <p>
    <strong>크로스 플랫폼 스마트 미디어 라이브러리 &amp; 네이티브 통합 플레이어</strong><br />
    <sub>Plex, Jellyfin, Emby, 9대 클라우드 드라이브, WebDAV, SMB/NAS, 로컬 라이브러리를 하나로 통합 — Flutter, Rust, Go 기반으로 구축된 <a href="https://github.com/edde746/plezy">Plezy</a> 파생 프로젝트.</sub>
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
    <strong>한국어</strong> ·
    <a href="README.es.md">Español</a> ·
    <a href="README.fr.md">Français</a> ·
    <a href="README.de.md">Deutsch</a> ·
    <a href="README.ru.md">Русский</a>
  </p>

  <p>
    <a href="https://play.ttai.net">공식 웹사이트</a> ·
    <a href="#screenshots">스크린샷</a> ·
    <a href="#download">다운로드</a> ·
    <a href="#features">핵심 기능</a> ·
    <a href="#ttplay-links">딥 링크</a> ·
    <a href="#building-from-source">소스 빌드</a> ·
    <a href="#based-on-plezy">파생 안내 및 감사</a> ·
    <a href="../../LICENSE">GPL-3.0</a>
  </p>

  <br />
  <img src="../images/hero-showcase.webp" alt="TTPlay 데스크톱 및 모바일 미리보기" width="960" />
</div>

---

**TTPlay**는 오픈소스 프로젝트 [Plezy](https://github.com/edde746/plezy)를 기반으로 개발된 독립 파생 프로젝트입니다. **Flutter**와 네이티브 재생 엔진으로 구축되었으며, 셀프 호스팅 Go + React 미디어 서버(`media_library`) 및 Rust 병렬 스트리밍 엔진(`ttplay_stream`)을 통합합니다. **Plex**, **Jellyfin**, **Emby**, **9대 주요 클라우드 드라이브**(Quark, 115, 123, Aliyun Drive, Baidu Netdisk, Tianyi 189, China Mobile 139, Guangya, OneDrive), **WebDAV**, **SMB/NAS**, 로컬 폴더를 통합하여 데스크톱·태블릿·모바일·TV 전반에서 일관된 4K HDR & Dolby Vision 재생과 포스터 월 경험을 제공합니다(22개 UI 언어 지원).

<a id="screenshots"></a>
## 스크린샷

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-home.webp" alt="홈 화면" /><br />
      <sub><strong>디스커버 홈</strong> — 스포트라이트 &amp; 소스 통합 이어 보기</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-library.webp" alt="스마트 포스터 월" /><br />
      <sub><strong>스마트 포스터 월</strong> — 화질 배지, 평점 및 복합 필터</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-movie.webp" alt="다중 버전 상세" /><br />
      <sub><strong>다중 버전 상세</strong> — 클라우드, NAS 및 서버 버전 선택</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-player.webp" alt="4K HDR 플레이어" /><br />
      <sub><strong>4K HDR 플레이어</strong> — 하드웨어 디코딩 및 실시간 탄막</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-mounts.webp" alt="소스 및 서버 허브" /><br />
      <sub><strong>소스 &amp; 서버 허브</strong> — 클라우드 OAuth, SMB/NAS 및 서버 관리</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-iptv.webp" alt="IPTV &amp; EPG" /><br />
      <sub><strong>IPTV &amp; EPG</strong> — M3U 재생목록, 편성표 및 다중 회선 전환</sub>
    </td>
  </tr>
</table>

<details>
<summary>추가 스크린샷: 무손실 음악 공간, 자막 스튜디오, 설정 및 멀티 디바이스 UI (Pad / Phone / TV)</summary>

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-music.webp" alt="무손실 음악 공간" /><br />
      <sub><strong>음악 공간</strong> — 24bit/96kHz FLAC &amp; 동기화 가사</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-subtitle.webp" alt="자막 실시간 미리보기" /><br />
      <sub><strong>자막 스튜디오</strong> — 다크룸 ASS/SRT 스타일 실시간 미리보기</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-settings.webp" alt="단일 페이지 설정 센터" /><br />
      <sub><strong>설정 센터</strong> — 검색 가능한 단일 페이지 워크스페이스</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/pad-home.webp" alt="태블릿 Touch-Desktop V3" /><br />
      <sub><strong>태블릿 (Pad)</strong> — Touch-Desktop V3 적응형 레이아웃</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/phone-showcase.webp" alt="모바일 Liquid Glass UI" /><br />
      <sub><strong>모바일 (iOS / Android)</strong> — Liquid Glass 플로팅 독</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/tv-home.webp" alt="TV 10피트 UI" /><br />
      <sub><strong>TV (Android TV / tvOS)</strong> — 리모컨 D-Pad 포커스 인터페이스</sub>
    </td>
  </tr>
</table>

</details>

<a id="download"></a>
## 다운로드 및 설치

[GitHub Releases](https://github.com/ttainet/TTPlay/releases) 또는 [공식 홈페이지](https://play.ttai.net/#download)에서 최신 공식 설치 파일을 받을 수 있습니다:

| 플랫폼 | 아키텍처 / 패키지 | 직접 다운로드 (Latest Release) |
| --- | --- | --- |
| **Windows** | 설치 관리자 / 포터블 | [설치 프로그램 (.exe)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-installer.exe) · [포터블 x64 (.7z)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-x64-portable.7z) · [포터블 arm64 (.7z)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-arm64-portable.7z) |
| **macOS** | Universal (Apple Silicon / Intel) | [ttplay-macos.dmg](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-macos.dmg) |
| **Android / TV** | ABI별 APK | [arm64-v8a](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-arm64-v8a.apk) · [armeabi-v7a](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-armeabi-v7a.apk) · [x86_64](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-x86_64.apk) |
| **iOS / iPadOS** | 미서명 IPA (자체 서명 필요) | [ttplay-ios.ipa](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-ios.ipa) |
| **Linux x64** | 배포판 및 범용 패키지 | [.AppImage](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.AppImage) · [.flatpak](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.flatpak) · [.deb](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.deb) · [.rpm](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.rpm) · [.pkg.tar.zst](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.pkg.tar.zst) · [.tar.gz](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.tar.gz) |
| **Linux arm64** | 배포판 및 범용 패키지 | [.AppImage](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.AppImage) · [.flatpak](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.flatpak) · [.deb](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.deb) · [.rpm](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.rpm) · [.pkg.tar.zst](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.pkg.tar.zst) · [.tar.gz](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.tar.gz) |

> Apple TV(`tvOS`) 빌드는 [소스에서 빌드](#building-from-source) 가이드를 통해 직접 배포할 수 있습니다.

<details>
<summary>Linux Flatpak 및 AppImage 설치 안내</summary>

### Linux — Flatpak

패키지 관리자로 `flatpak`을 설치한 뒤 해당 아키텍처의 `.flatpak` 패키지를 내려받아 실행하세요:

```bash
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08
flatpak install --user ./ttplay-linux-x64.flatpak
flatpak run com.ttai.ttplay
```

`arm64` 환경에서는 파일명을 `ttplay-linux-arm64.flatpak`으로 교체하세요.

<details>
<summary>Flatpak 샌드박스, 비디오 렌더링 및 권한 안내</summary>

- Flathub에 정식 등록되지 않았으며, 위 원격 저장소는 Freedesktop 런타임(`org.freedesktop.Platform//25.08`) 제공 용도로만 사용됩니다.
- 영상 재생을 위해서는 Wayland 세션이 필요합니다(순수 X11 세션에서는 UI만 표시되며 비디오 플레인을 생성할 수 없습니다).
- 기본적으로 호스트 및 홈 디렉터리 접근이 격리됩니다(앱 데이터 경로: `~/.var/app/com.ttai.ttplay/`). 파일 선택기로 로컬 폴더 권한을 부여하고 다운로드 폴더에 쓰기 권한이 있는지 확인하세요.
- 네트워크, 디스플레이, 오디오 및 장치 접근 권한(`--device=all`, Flatpak 1.14 호환)을 사용합니다.

</details>

### Linux — AppImage

해당 아키텍처의 `.AppImage`에 실행 권한을 부여하고 실행하세요:

```bash
chmod +x ttplay-linux-x64.AppImage
./ttplay-linux-x64.AppImage
```

[Gear Lever](https://flathub.org/apps/it.mijorus.gearlever) 또는 `AppImageUpdate`를 통한 자동 업데이트를 지원하며, FUSE가 없는 환경에서는 `--appimage-extract-and-run` 옵션을 추가하세요.

</details>

<a id="features"></a>
## 핵심 기능

### <img src="../../assets/readme_icons/browse.svg" height="20" alt="" align="center" /> 멀티 소스 통합 및 클라우드 직접 재생
- **주요 미디어 서버**: 여러 **Plex**, **Jellyfin**, **Emby** 서버를 동시에 연결하여 영화, 시리즈, 컬렉션, 출연진을 통합 검색 및 탐색
- **9대 클라우드 네이티브 마운트**: OAuth, QR 로그인, WebView 인증을 내장하여 **Quark Drive**(PC QR 및 FN 모드 포함), **115**, **123**, **Aliyun Drive**, **Baidu Netdisk**, **Tianyi 189**, **China Mobile 139**, **Guangya**, **OneDrive** 직접 재생 지원
- **LAN 및 로컬 스토리지**: **WebDAV**, **SMB / NAS**(Synology, ZSpace, QNAP 등) 및 로컬 폴더 직접 스캔 지원
- **스마트 포스터 월**: TMDB 메타데이터 스크래핑, 해상도 / HDR / Dolby Vision / 오디오 배지, 다중 필터링, 초성/알파벳 인덱스, 셔플 재생
- **크로스 소스 이어 보기 & 통합**: 중복 영화를 자동 병합하고 라이브러리/서버 간 **계속 시청** 및 **다음 에피소드**를 통합하여 재생 시 버전 선택 가능

### <img src="../../assets/readme_icons/explore.svg" height="20" alt="" align="center" /> 셀프 호스팅 미디어 서버 (`media_library`)
- **Go + React 올인원 서버**: 경량 Go 백엔드와 웹 관리 콘솔을 포함하여 개인 서버에 간편하게 배포 가능
- **계정, QR 페어링 및 동기화**: 다중 계정/멤버 관리, 기기 관리, E2EE QR 교차 기기 로그인, 설정·라이브러리·시청 기록 클라우드 동기화
- **관리형 클라우드 토큰 & 스캐너**: 서버 측 OAuth 자격 증명 중앙 관리, 증분/전체 스캔, NFO 파싱 및 수동 메타데이터 보정
- **탄막 & 자막 프록시**: 내장 탄막 매칭 및 온라인 자막 API로 모든 클라이언트에서 일관된 자막·탄막 환경 제공

### <img src="../../assets/readme_icons/playback.svg" height="20" alt="" align="center" /> 네이티브 스트리밍 엔진 (`ttplay_stream`) & 4K HDR 재생
- **Rust 병렬 스트림 스케줄러**: `native/ttplay_stream` 엔진으로 멀티스레드 분할 프리페치, 재생 수요 우선 스케줄링 및 클라우드 직링크 무중단 자동 갱신 지원
- **듀얼 재생 백엔드**: 데스크톱·iOS·tvOS·Linux는 **mpv** 기반이며, Android는 **ExoPlayer**와 **mpv** 전환 지원
- **하드웨어 디코딩 & HDR**: 고비트레이트 HEVC, AV1, VP9 하드웨어 가속 및 4K HDR10 / Dolby Vision 출력 지원[^hdr]
- **자막, 탄막 및 미세 조정**: ASS/SSA 스타일 완벽 렌더링, 다크룸 실시간 자막 스타일 미리보기, 온라인 자막 검색[^plex], 탄막 오버레이, 0.25x–8x 배속, A/V 싱크 오프셋, 50%–200% 화면 확대
- **오디오 및 화질 향상**: 다채널 오디오 패스스루[^pass], 채널 제한 및 라우드니스 정규화, 앰비언트 라이팅, Anime4K / ArtCNN 등 GLSL 셰이더[^mpv], 오프닝/엔딩 건너뛰기, PIP[^pip], 주사율 자동 일치[^rrm], 외부 플레이어 연동[^android]

### <img src="../../assets/readme_icons/customization.svg" height="20" alt="" align="center" /> 크로스 플랫폼 V3 사용자 경험
- **전 플랫폼 지원**: Windows(x64 / arm64), macOS(Universal), Linux(x64 / arm64), Android / Android TV, iOS / iPadOS / tvOS
- **기기별 맞춤 UI**: 접이식 사이드바·브레드크럼·단일 페이지 설정(데스크톱), Liquid Glass 플로팅 독(모바일), Touch-Desktop V3(태블릿), 10피트 리모컨/게임패드 포커스(TV)
- **개인화**: 기본 OLED 퓨어 블랙 및 6슬롯 커스텀 팔레트, 데스크톱 TV 강제 모드, 단축키 커스터마이징[^desktop], 설정 가져오기/내보내기, 22개 언어 지원

### <img src="../../assets/readme_icons/live-tv.svg" height="20" alt="" align="center" /> IPTV, 라이브 TV & DVR
- **커스텀 IPTV**: M3U 재생목록 관리, 다중 소스 전환 및 카드형 채널 브라우저
- **Live TV & EPG**: 전자 프로그램 가이드(EPG), 현재 방영 현황, 채널 즐겨찾기 및 DVR 녹화 규칙 관리[^plex]

### <img src="../../assets/readme_icons/music.svg" height="20" alt="" align="center" /> 전용 무손실 음악 공간
- **음악 라이브러리 탐색**: 아티스트, 앨범, 트랙 탐색 및 Instant Mix 재생
- **끊김 없는 청취**: 갭리스 재생, 대기열 관리, 동기화 가사[^lyrics], 미니 플레이어, 취침 타이머 및 잠금화면/미디어 키 제어[^bgaudio]
- **음질 & 오프라인**: 무손실 FLAC / 320 / 192 / 128 kbps 음질 전환 및 앨범 오프라인 캐시

### <img src="../../assets/readme_icons/downloads.svg" height="20" alt="" align="center" /> 오프라인 다운로드, Watch Together & 생태계 통합
- **오프라인 캐싱**: 일시정지/재개 백그라운드 큐, 자동 동기화 규칙 및 오프라인 시청 기록 동기화[^dl]
- **Watch Together**: [Open Watch Party](https://openwatch.party) 기반 6자리 방 코드 동기화 시청(자체 릴레이 및 호스트 권한 이양 지원)
- **생태계 & 리모컨**: Trakt, MyAnimeList, AniList, Simkl, Seerr, MDBList, Discord Rich Presence[^desktop], Watch Next / tvOS Top Shelf[^shelf], TTPlay Remote 모바일 리모컨 및 [`ttplay://` 딥 링크](#ttplay-links)

[^plex]: Plex 서버에서만 지원됩니다.
[^hdr]: 앱 내 HDR 전환은 Windows, macOS, iOS, tvOS, Linux(색상 관리 지원 Wayland 컴포지터 필요)에서 지원되며, Dolby Vision은 Android, macOS, Apple TV에서 지원됩니다.
[^pass]: 데스크톱, Android TV, Apple TV에서 지원됩니다.
[^mpv]: mpv 백엔드가 필요합니다(Android 기본값은 ExoPlayer). Apple 기기 Dolby Vision 패스스루 시에는 셰이더가 적용되지 않습니다.
[^pip]: Android, iOS, macOS에서 지원됩니다(Android TV 및 Apple TV 제외).
[^rrm]: Windows, Android, tvOS에서 지원됩니다.
[^android]: Android에서 외부 플레이어 재생 진행률 동기화를 지원합니다.
[^lyrics]: 미디어 서버에서 가사 메타데이터를 제공해야 합니다.
[^bgaudio]: tvOS는 백그라운드 전환 시 음악 재생이 일시정지됩니다.
[^dl]: tvOS에서는 오프라인 다운로드를 지원하지 않습니다.
[^desktop]: 데스크톱 플랫폼에서만 지원됩니다.
[^shelf]: Android TV / Fire TV 및 tvOS에서 지원됩니다.

<a id="ttplay-links"></a>
## `ttplay://` 딥 링크

런처, Home Assistant, NFC 태그, 단축어 등에서 직접 TTPlay를 실행해 특정 콘텐츠를 재생하거나 라이브 채널로 이동할 수 있습니다. 모든 링크에 `profile=<profile>`(Profile ID, Plex Home UUID 또는 대소문자 구분 없는 이름)을 추가할 수 있습니다.

| URI 패턴 | 동작 |
| --- | --- |
| `ttplay://open` | TTPlay 실행 또는 포커스 전환 |
| `ttplay://play?server=<server>&id=<item>` | 지정한 서버의 특정 항목 재생(모든 백엔드 지원) |
| `ttplay://play?type=movie\|show&tmdb=<n>` | 외부 ID(`tmdb`, `tvdb`, `imdb=tt<n>`, `plex=<hash>`)로 서버 간 매칭 재생 |
| `ttplay://live?channel=<channel>` | 채널 키, 번호 또는 호출 부호로 라이브 채널 튜닝(`server=<server>`, `start=beginning\|live` 옵션) |

시리즈의 경우 `mode=next`(기본값)는 다음 에피소드를, `mode=shuffle`은 무작위 에피소드를 재생합니다. 항목 메뉴의 **Show link** 또는 **Switch Profile**의 **Show profile link**에서 링크 복사 및 QR 코드를 확인할 수 있습니다.

```sh
# Android / Android TV (adb 사용)
adb shell am start -a android.intent.action.VIEW -d "ttplay://play?type=show\&tvdb=81189\&profile=Kids"

# macOS
open "ttplay://play?type=movie&tmdb=603"
```

iOS에서는 단축어 앱의 **URL 열기** 동작으로 호출할 수 있습니다.

<a id="building-from-source"></a>
## 프로젝트 구조 및 소스에서 빌드

```text
├── lib/                    # Flutter 클라이언트 소스 (UI, 상태 관리, 플레이어, 스토리지, i18n)
├── native/
│   ├── ttplay_stream/      # Rust 병렬 레인지 스트리밍 및 직링크 갱신 엔진
│   └── ttplay_launcher/    # Rust Windows 포터블 자동 업데이트 런처
├── media_library/          # 셀프 호스팅 Go 서버 + React 웹 콘솔 (web/)
├── android/ ios/ macos/    # 모바일 및 macOS 네이티브 프로젝트
├── linux/ windows/ tvos/   # 데스크톱 및 TV 네이티브 렌더링·패키징 스크립트
├── packages/               # 로컬 고정 의존성 패키지
└── scripts/                # 코드 생성, CI 검증 및 품질 검사 스크립트
```

### 사전 준비

- **Flutter SDK**: `3.47.0+` (고정 버전 권장, CI는 `3.47.1` 사용)
- **Rust 툴체인**: `native/ttplay_stream` 및 `native/ttplay_launcher` 빌드에 필요
- **Go `1.26+` & Node.js**: `media_library` 백엔드와 웹 콘솔을 빌드/배포할 때만 필요
- 미디어 소스: **Plex / Jellyfin / Emby**, 셀프 호스팅 **TTPlay `media_library`**, 클라우드 드라이브, WebDAV, SMB 또는 로컬 미디어

### 빠른 시작

```bash
git clone https://github.com/ttainet/TTPlay.git
cd TTPlay
flutter pub get
scripts/codegen.sh
flutter run
```

<details>
<summary>코드 생성 및 다국어 번역 (slang)</summary>

어노테이션이 적용된 모델이나 프로바이더를 수정한 후 실행:

```bash
scripts/codegen.sh
```

`lib/i18n/*.i18n.json` 수정 후 키 구조 정규화 및 번역 코드 생성:

```bash
python3 scripts/checks/clean_translations.py --clean
dart run slang
```

</details>

<details>
<summary>서버 빌드 및 배포 (media_library)</summary>

```bash
# 웹 콘솔 및 공식 웹사이트 빌드
cd media_library/web
npm install
npm run build

# 서버 테스트 및 Go 바이너리 빌드
cd ..
go test ./...
go build ./cmd/media-library
```

</details>

<details>
<summary>Linux Flatpak 패키징</summary>

네이티브 의존성이 모두 포함된 **Linux Release Bundle**(고정 버전 `libmpv` 및 공유 라이브러리 포함; `flutter build linux`만으로는 누락되므로 [build.yml](../../.github/workflows/build.yml)에 따라 번들을 준비하세요)을 `.flatpak`으로 패키징합니다:

```bash
sudo apt-get update
sudo apt-get install -y flatpak flatpak-builder imagemagick
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08 org.freedesktop.Sdk//25.08

BUNDLE_DIR=build/linux/x64/release/bundle
python3 linux/packaging/build-flatpak.py --bundle "$BUNDLE_DIR" --arch x64 --output "$PWD"
```

Flatpak 런타임 의존성 검증:

```bash
python3 linux/packaging/check-flatpak.py
```

GPU가 없는 컨테이너에서는 `flatpak run --env=GALLIUM_DRIVER=softpipe com.ttai.ttplay`로 소프트웨어 렌더링 실행을 검증할 수 있습니다.

</details>

<details>
<summary>로컬 품질 검사 및 E2E 테스트</summary>

```bash
# 포맷, 코드 생성 최신화, 정적 분석 및 워크플로우 가드 실행
scripts/ci_checks.sh

# Git pre-commit 훅 설치
scripts/setup_hooks.sh

# Maestro Android E2E 테스트 실행 (Android 에뮬레이터 및 Docker 필요)
python3 scripts/maestro/run_maestro.py basic
```

</details>

## 기여하기

코딩 규칙, 포매팅, 테스트 절차 및 번역 가이드는 [CONTRIBUTING.md](../../CONTRIBUTING.md)를 참고해 주세요.

<a id="based-on-plezy"></a>
## Plezy 기반 파생 및 감사의 글

TTPlay는 오픈소스 프로젝트 **[Plezy](https://github.com/edde746/plezy)**를 기반으로 독립적으로 파생·개발된 버전이며, 자체 앱 이름, 로고 아이콘, URL 스킴(`ttplay://`), 셀프 호스팅 서버 및 배포 체계를 갖추고 있습니다. TTPlay는 본 프로젝트 유지관리자가 독립적으로 개발·유지보수하며 상류 Plezy 프로젝트와 공식 제휴나 보증 관계가 없습니다.

다음 오픈소스 프로젝트와 생태계에 깊이 감사드립니다:

- [Plezy](https://github.com/edde746/plezy) — 본 프로젝트의 상류 기반 프로젝트
- [Flutter](https://flutter.dev) — 크로스 플랫폼 UI 및 렌더링 프레임워크
- [mpv](https://mpv.io), [ExoPlayer](https://developer.android.com/media/media3/exoplayer), [libass-android](https://github.com/peerless2012/libass-android) — 미디어 디코딩 및 자막 렌더링 엔진
- [Anime4K](https://github.com/bloc97/Anime4K) & [ArtCNN](https://github.com/Artoriuz/ArtCNN) — 실시간 GLSL 초해상도 셰이더
- [Plex](https://www.plex.tv), [Jellyfin](https://jellyfin.org), [Emby](https://emby.media) — 미디어 서버 생태계

## 라이선스

TTPlay는 **[GNU General Public License v3.0 (GPL-3.0)](../../LICENSE)** 라이선스 하에 배포되는 오픈소스 소프트웨어입니다. 이 라이선스는 소스 코드에만 적용되며 상류 프로젝트 Plezy의 이름과 로고에 대한 권리를 부여하지 않습니다. 재배포 시 GPL-3.0 및 [TRADEMARKS.md](../../TRADEMARKS.md) 규정을 함께 준수해야 합니다.
