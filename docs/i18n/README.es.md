<div align="center">
  <img src="../images/logo.png" alt="TTPlay Logo" width="96" />
  <h1>TTPlay</h1>
  <p>
    <strong>Biblioteca Multimedia Inteligente Multiplataforma y Reproductor Nativo Universal</strong><br />
    <sub>Centro unificado para Plex, Jellyfin, Emby, 9 nubes principales, WebDAV, SMB/NAS y bibliotecas locales — construido con Flutter, Rust y Go, basado en <a href="https://github.com/edde746/plezy">Plezy</a>.</sub>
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
    <strong>Español</strong> ·
    <a href="README.fr.md">Français</a> ·
    <a href="README.de.md">Deutsch</a> ·
    <a href="README.ru.md">Русский</a>
  </p>

  <p>
    <a href="https://play.ttai.net">Sitio Web</a> ·
    <a href="#screenshots">Capturas</a> ·
    <a href="#download">Descargas</a> ·
    <a href="#features">Características</a> ·
    <a href="#ttplay-links">Enlaces Profundos</a> ·
    <a href="#building-from-source">Compilar desde Código</a> ·
    <a href="#based-on-plezy">Créditos y Licencia</a> ·
    <a href="../../LICENSE">GPL-3.0</a>
  </p>

  <br />
  <img src="../images/hero-showcase.webp" alt="Vista previa de TTPlay en Escritorio y Móvil" width="960" />
</div>

---

**TTPlay** es un proyecto derivado de código abierto basado en [Plezy](https://github.com/edde746/plezy). Desarrollado con **Flutter** y motores nativos de reproducción, integra un servidor autoalojado en Go + React (`media_library`) y un motor de streaming concurrente en Rust (`ttplay_stream`). Unifica **Plex**, **Jellyfin**, **Emby**, **9 servicios de almacenamiento en la nube** (Quark, 115, 123, Aliyun Drive, Baidu Netdisk, Tianyi 189, China Mobile 139, Guangya, OneDrive), **WebDAV**, **SMB/NAS** y carpetas locales en una experiencia cinematográfica 4K HDR y Dolby Vision consistente en escritorio, tablet, móvil y TV, con interfaz traducida a 22 idiomas.

<a id="screenshots"></a>
## Capturas de Pantalla

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-home.webp" alt="Inicio Descubrir" /><br />
      <sub><strong>Inicio Descubrir</strong> — Destacados y Seguir viendo entre fuentes</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-library.webp" alt="Muro de Pósters" /><br />
      <sub><strong>Muro Inteligente</strong> — Insignias de calidad, filtros y puntuaciones</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-movie.webp" alt="Detalle Multiversión" /><br />
      <sub><strong>Detalle Multiversión</strong> — Selector entre nube, NAS y servidor</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-player.webp" alt="Reproductor 4K HDR" /><br />
      <sub><strong>Reproductor 4K HDR</strong> — Decodificación por hardware y danmaku</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-mounts.webp" alt="Centro de Fuentes" /><br />
      <sub><strong>Centro de Fuentes</strong> — OAuth en la nube, SMB/NAS y servidores</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-iptv.webp" alt="IPTV y EPG" /><br />
      <sub><strong>IPTV y EPG</strong> — Listas M3U, guía de programación y multi-fuente</sub>
    </td>
  </tr>
</table>

<details>
<summary>Más capturas: Espacio Musical Lossless, Estudio de Subtítulos, Ajustes y Formatos (Pad / Phone / TV)</summary>

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-music.webp" alt="Espacio Musical" /><br />
      <sub><strong>Música Lossless</strong> — FLAC 24bit/96kHz y letras sincronizadas</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-subtitle.webp" alt="Vista previa de Subtítulos" /><br />
      <sub><strong>Estudio de Subtítulos</strong> — Vista previa ASS/SRT en tiempo real</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-settings.webp" alt="Centro de Ajustes" /><br />
      <sub><strong>Centro de Ajustes</strong> — Configuración unificada con búsqueda rápida</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/pad-home.webp" alt="Tablet Touch-Desktop V3" /><br />
      <sub><strong>Tablet (Pad)</strong> — Diseño adaptativo Touch-Desktop V3</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/phone-showcase.webp" alt="Móvil Liquid Glass" /><br />
      <sub><strong>Móvil (iOS / Android)</strong> — Barra flotante Liquid Glass</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/tv-home.webp" alt="Interfaz TV" /><br />
      <sub><strong>TV (Android TV / tvOS)</strong> — Navegación D-Pad a 3 metros</sub>
    </td>
  </tr>
</table>

</details>

<a id="download"></a>
## Descarga e Instalación

Obtén los últimos instaladores oficiales desde [GitHub Releases](https://github.com/ttainet/TTPlay/releases) o [play.ttai.net](https://play.ttai.net/#download):

| Plataforma | Arquitectura / Formato | Descarga Directa (Última Versión) |
| --- | --- | --- |
| **Windows** | Instalador / Portable | [Instalador (.exe)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-installer.exe) · [Portable x64 (.7z)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-x64-portable.7z) · [Portable arm64 (.7z)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-arm64-portable.7z) |
| **macOS** | Universal (Apple Silicon / Intel) | [ttplay-macos.dmg](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-macos.dmg) |
| **Android / TV** | APK por arquitectura | [arm64-v8a](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-arm64-v8a.apk) · [armeabi-v7a](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-armeabi-v7a.apk) · [x86_64](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-x86_64.apk) |
| **iOS / iPadOS** | IPA sin firmar (requiere autofirma) | [ttplay-ios.ipa](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-ios.ipa) |
| **Linux x64** | Paquetes nativos y universales | [.AppImage](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.AppImage) · [.flatpak](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.flatpak) · [.deb](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.deb) · [.rpm](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.rpm) · [.pkg.tar.zst](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.pkg.tar.zst) · [.tar.gz](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.tar.gz) |
| **Linux arm64** | Paquetes nativos y universales | [.AppImage](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.AppImage) · [.flatpak](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.flatpak) · [.deb](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.deb) · [.rpm](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.rpm) · [.pkg.tar.zst](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.pkg.tar.zst) · [.tar.gz](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.tar.gz) |

> Las compilaciones para Apple TV (`tvOS`) están disponibles mediante [Compilación desde el código fuente](#building-from-source).

<details>
<summary>Notas de instalación para Linux Flatpak y AppImage</summary>

### Linux — Flatpak

Tras instalar `flatpak` con el gestor de paquetes de tu distribución, descarga el `.flatpak` de tu arquitectura y ejecuta:

```bash
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08
flatpak install --user ./ttplay-linux-x64.flatpak
flatpak run com.ttai.ttplay
```

Para `arm64`, sustituye el archivo por `ttplay-linux-arm64.flatpak`.

<details>
<summary>Sandbox de Flatpak, renderizado de vídeo y permisos</summary>

- No publicado en Flathub; el repositorio anterior solo provee el entorno de ejecución Freedesktop (`org.freedesktop.Platform//25.08`).
- La reproducción de vídeo requiere una sesión Wayland; en X11 puro se muestra la interfaz pero no se puede adjuntar el plano de vídeo.
- Los archivos del sistema y del directorio personal están aislados por defecto (`~/.var/app/com.ttai.ttplay/`); autoriza tus carpetas locales mediante el selector de archivos del sistema.
- Incluye permisos de red, pantalla, audio y acceso a dispositivos (`--device=all` compatible con Flatpak 1.14).

</details>

### Linux — AppImage

Descarga el `.AppImage`, concede permisos de ejecución y ábrelo:

```bash
chmod +x ttplay-linux-x64.AppImage
./ttplay-linux-x64.AppImage
```

Compatible con actualizaciones automáticas mediante [Gear Lever](https://flathub.org/apps/it.mijorus.gearlever) o `AppImageUpdate`. Si el entorno carece de FUSE, añade `--appimage-extract-and-run`.

</details>

<a id="features"></a>
## Características Principales

### <img src="../../assets/readme_icons/browse.svg" height="20" alt="" align="center" /> Agregación Multifuente y Reproducción Directa en la Nube
- **Servidores Multimedia Principales**: Conecta múltiples servidores **Plex**, **Jellyfin** y **Emby** simultáneamente con búsqueda unificada, colecciones y reparto.
- **9 Nubes Compatibles de Forma Nativa**: Autorización integrada mediante OAuth, código QR y WebView para **Quark Drive** (incluidos modos PC QR y FN), **115**, **123**, **Aliyun Drive**, **Baidu Netdisk**, **Tianyi 189**, **China Mobile 139**, **Guangya** y **OneDrive**.
- **Almacenamiento Local y Red**: Acceso directo a **WebDAV**, **SMB / NAS** (Synology, ZSpace, QNAP, etc.) y carpetas locales.
- **Muro de Pósters Inteligente**: Metadatos TMDB, insignias de resolución / HDR / Dolby Vision / audio, filtros avanzados, índice alfabético y reproducción aleatoria.
- **Continuar Viendo Entre Fuentes**: Fusión automática de copias duplicadas y selector de versión unificado entre nubes, NAS y servidores.

### <img src="../../assets/readme_icons/explore.svg" height="20" alt="" align="center" /> Servidor Autoalojado (`media_library`)
- **Arquitectura Go + React Todo-en-Uno**: Backend ligero en Go con consola administrativa Web y página oficial integradas.
- **Cuentas, Emparejamiento QR y Sincronización**: Gestión multiusuario, autorización de dispositivos, inicio de sesión E2EE por QR y sincronización en la nube de progreso y preferencias.
- **Tokens Gestionados y Escáner**: Gestión centralizada de credenciales OAuth, escaneo incremental/completo, análisis NFO y corrección manual de metadatos.
- **Proxy de Danmaku y Subtítulos**: Coincidencia de danmaku y búsqueda de subtítulos en línea compartida entre todos los dispositivos.

### <img src="../../assets/readme_icons/playback.svg" height="20" alt="" align="center" /> Motor de Streaming Nativo (`ttplay_stream`) y Reproducción 4K HDR
- **Planificador Concurrente en Rust**: `native/ttplay_stream` ofrece prefetching multihilo por rangos, prioridad bajo demanda y renovación automática transparente de enlaces directos.
- **Doble Motor de Reproducción**: Basado en **mpv** en Escritorio, iOS, tvOS y Linux, con cambio entre **ExoPlayer** y **mpv** en Android.
- **Aceleración por Hardware y HDR**: Decodificación HEVC, AV1 y VP9 con soporte para 4K HDR10 y Dolby Vision[^hdr].
- **Subtítulos, Danmaku y Ajustes**: Renderizado completo ASS/SSA, vista previa de estilos en tiempo real, búsqueda de subtítulos en línea[^plex], control de danmaku, velocidad 0.25x–8x, retardo A/V y zoom 50%–200%.
- **Audio y Mejoras Visuales**: Passthrough multicanal[^pass], limitación de canales, normalización de volumen, luz ambiental, shaders GLSL como Anime4K y ArtCNN[^mpv], omisión de intro/créditos, PiP[^pip], tasa de refresco automática[^rrm] y sincronización con reproductores externos[^android].

### <img src="../../assets/readme_icons/customization.svg" height="20" alt="" align="center" /> Experiencia V3 Multiplataforma
- **Cobertura Total**: Windows (x64 / arm64), macOS (Universal), Linux (x64 / arm64), Android / Android TV e iOS / iPadOS / tvOS.
- **Diseños Dedicados**: Barra lateral plegable y ajustes en página única en escritorio; barra flotante Liquid Glass en móvil; diseño Touch-Desktop V3 en tablet; navegación D-Pad / teclado / mando en TV.
- **Personalización**: Tema negro puro OLED por defecto, editor de paleta de 6 ranuras, modo TV forzado en escritorio, atajos personalizados[^desktop], exportación/importación y 22 idiomas.

### <img src="../../assets/readme_icons/live-tv.svg" height="20" alt="" align="center" /> IPTV, TV en Directo y DVR
- **IPTV Personalizada**: Gestión de listas M3U, cambio entre múltiples líneas de emisión y catálogo de canales en tarjetas.
- **Live TV & EPG**: Guía electrónica de programas (EPG), resumen en emisión, canales favoritos y reglas de grabación DVR[^plex].

### <img src="../../assets/readme_icons/music.svg" height="20" alt="" align="center" /> Espacio Musical Lossless Dedicado
- **Exploración Completa**: Artistas, álbumes, pistas e Instant Mix.
- **Reproducción Continua**: Transición sin pausas (gapless), gestión de cola, letras sincronizadas[^lyrics], minirreproductor, temporizador y controles multimedia en segundo plano[^bgaudio].
- **Calidad y Modo Sin Conexión**: Cambio entre FLAC sin pérdida y 320 / 192 / 128 kbps más caché de álbumes sin conexión.

### <img src="../../assets/readme_icons/downloads.svg" height="20" alt="" align="center" /> Descargas, Watch Together e Integraciones
- **Caché Sin Conexión**: Cola en segundo plano con pausa/reanudación, sincronización automática y retorno de progreso[^dl].
- **Watch Together**: Salas sincronizadas con código de 6 dígitos mediante [Open Watch Party](https://openwatch.party), con soporte de relay propio y transferencia de anfitrión.
- **Ecosistema y Control Remoto**: Trakt, MyAnimeList, AniList, Simkl, Seerr, MDBList, Discord Rich Presence[^desktop], Watch Next / tvOS Top Shelf[^shelf], mando móvil TTPlay Remote y [enlaces profundos `ttplay://`](#ttplay-links).

[^plex]: Solo disponible en servidores Plex.
[^hdr]: Conmutador HDR integrado en Windows, macOS, iOS, tvOS y Linux (requiere compositor Wayland con gestión de color); Dolby Vision compatible en Android, macOS y Apple TV.
[^pass]: Compatible en Escritorio, Android TV y Apple TV.
[^mpv]: Requiere el motor mpv (Android usa ExoPlayer por defecto); los shaders no se aplican durante el passthrough de Dolby Vision en Apple.
[^pip]: Compatible en Android, iOS y macOS (excluye Android TV y Apple TV).
[^rrm]: Compatible en Windows, Android y tvOS.
[^android]: Sincronización de progreso con reproductores externos compatible en Android.
[^lyrics]: Requiere metadatos de letras provistos por el servidor multimedia.
[^bgaudio]: tvOS pausa la reproducción musical al pasar a segundo plano.
[^dl]: Las descargas sin conexión no están disponibles en tvOS.
[^desktop]: Solo en plataformas de escritorio.
[^shelf]: Compatible con Android TV / Fire TV y tvOS.

<a id="ttplay-links"></a>
## Enlaces Profundos `ttplay://`

Abre TTPlay directamente desde lanzadores, Home Assistant, etiquetas NFC o Atajos para reproducir un título o sintonizar un canal. Cualquier enlace acepta `profile=<profile>` (ID de perfil, UUID de Plex Home o nombre sin distinguir mayúsculas).

| Patrón URI | Acción |
| --- | --- |
| `ttplay://open` | Inicia o enfoca TTPlay |
| `ttplay://play?server=<server>&id=<item>` | Reproduce un elemento específico en un servidor concreto |
| `ttplay://play?type=movie\|show&tmdb=<n>` | Empareja y reproduce entre servidores por ID externo (`tmdb`, `tvdb`, `imdb=tt<n>` o `plex=<hash>`) |
| `ttplay://live?channel=<channel>` | Sintoniza un canal por clave, número o indicativo, con `server=<server>` y `start=beginning\|live` opcionales |

Para series, `mode=next` (predeterminado) reproduce el siguiente episodio y `mode=shuffle` uno aleatorio. Usa **Show link** en cualquier ficha o **Show profile link** en **Switch Profile** para copiar el enlace o ver el código QR.

```sh
# Android / Android TV (vía adb)
adb shell am start -a android.intent.action.VIEW -d "ttplay://play?type=show\&tvdb=81189\&profile=Kids"

# macOS
open "ttplay://play?type=movie&tmdb=603"
```

En iOS puede invocarse mediante la acción **Abrir URL** en Atajos de Apple.

<a id="building-from-source"></a>
## Estructura del Proyecto y Compilación desde el Código

```text
├── lib/                    # Código cliente Flutter (UI, estado, reproductores, almacenamiento, i18n)
├── native/
│   ├── ttplay_stream/      # Motor concurrente de streaming en Rust y renovación de enlaces
│   └── ttplay_launcher/    # Lanzador portable con autoactualización para Windows (Rust)
├── media_library/          # Servidor autoalojado en Go + consola web React (web/)
├── android/ ios/ macos/    # Proyectos nativos móviles y macOS
├── linux/ windows/ tvos/   # Renderizado nativo y empaquetado para escritorio y TV
├── packages/               # Dependencias locales vendored
└── scripts/                # Generación de código, CI y validación de calidad
```

### Requisitos Previos

- **Flutter SDK**: `3.47.0+` (se recomienda la versión fijada; CI usa `3.47.1`)
- **Cadena de herramientas Rust**: Necesaria para compilar `native/ttplay_stream` y `native/ttplay_launcher`
- **Go `1.26+` y Node.js**: Necesarios únicamente si compilas o despliegas el servidor `media_library` y la consola web
- Una fuente multimedia: **Plex / Jellyfin / Emby**, **TTPlay `media_library`**, nubes, WebDAV, SMB o medios locales

### Inicio Rápido

```bash
git clone https://github.com/ttainet/TTPlay.git
cd TTPlay
flutter pub get
scripts/codegen.sh
flutter run
```

<details>
<summary>Generación de Código y Traducciones (slang)</summary>

Ejecuta tras modificar modelos anotados o providers:

```bash
scripts/codegen.sh
```

Ejecuta tras editar `lib/i18n/*.i18n.json` para alinear claves y regenerar traducciones:

```bash
python3 scripts/checks/clean_translations.py --clean
dart run slang
```

</details>

<details>
<summary>Compilación y Despliegue del Servidor (media_library)</summary>

```bash
# Compilar la consola Web y página de producto
cd media_library/web
npm install
npm run build

# Ejecutar pruebas y compilar el binario Go
cd ..
go test ./...
go build ./cmd/media-library
```

</details>

<details>
<summary>Empaquetado Linux Flatpak</summary>

Empaqueta un **Release Bundle de Linux completamente resuelto** (incluyendo `libmpv` y bibliotecas compartidas; `flutter build linux` por sí solo no incluye las dependencias — prepara el bundle según [build.yml](../../.github/workflows/build.yml)):

```bash
sudo apt-get update
sudo apt-get install -y flatpak flatpak-builder imagemagick
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08 org.freedesktop.Sdk//25.08

BUNDLE_DIR=build/linux/x64/release/bundle
python3 linux/packaging/build-flatpak.py --bundle "$BUNDLE_DIR" --arch x64 --output "$PWD"
```

Verifica las dependencias en tiempo de ejecución:

```bash
python3 linux/packaging/check-flatpak.py
```

En contenedores sin GPU puedes validar el arranque con `flatpak run --env=GALLIUM_DRIVER=softpipe com.ttai.ttplay`.

</details>

<details>
<summary>Controles Locales de Calidad y Pruebas E2E</summary>

```bash
# Ejecutar formato, vigencia de codegen, análisis estático y guardas de CI
scripts/ci_checks.sh

# Instalar hooks pre-commit de Git
scripts/setup_hooks.sh

# Ejecutar pruebas E2E con Maestro (requiere emulador Android y Docker)
python3 scripts/maestro/run_maestro.py basic
```

</details>

## Contribuir

Consulta [CONTRIBUTING.md](../../CONTRIBUTING.md) para conocer las normas de código, formato, pruebas y traducción.

<a id="based-on-plezy"></a>
## Basado en Plezy y Agradecimientos

TTPlay es una bifurcación derivada independiente basada en **[Plezy](https://github.com/edde746/plezy)**, con nombre, logotipos, esquema de URL (`ttplay://`), servidor autoalojado y sistema de distribución propios. TTPlay es desarrollado y mantenido de forma independiente, sin afiliación ni respaldo oficial del proyecto original Plezy.

Agradecemos a los siguientes proyectos y ecosistemas de código abierto:

- [Plezy](https://github.com/edde746/plezy) — Proyecto base original
- [Flutter](https://flutter.dev) — Framework multiplataforma de interfaz y renderizado
- [mpv](https://mpv.io), [ExoPlayer](https://developer.android.com/media/media3/exoplayer) y [libass-android](https://github.com/peerless2012/libass-android) — Motores de decodificación y renderizado de subtítulos
- [Anime4K](https://github.com/bloc97/Anime4K) & [ArtCNN](https://github.com/Artoriuz/ArtCNN) — Shaders GLSL de superresolución en tiempo real
- [Plex](https://www.plex.tv), [Jellyfin](https://jellyfin.org) y [Emby](https://emby.media) — Ecosistemas de servidores multimedia

## Licencia

TTPlay es software de código abierto publicado bajo la licencia **[GNU General Public License v3.0 (GPL-3.0)](../../LICENSE)**. Esta licencia cubre únicamente el código fuente y no otorga derechos sobre el nombre ni los logotipos originales de Plezy; toda redistribución debe cumplir tanto con GPL-3.0 como con [TRADEMARKS.md](../../TRADEMARKS.md).
