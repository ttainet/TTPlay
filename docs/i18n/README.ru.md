<div align="center">
  <img src="../images/logo.png" alt="TTPlay Logo" width="96" />
  <h1>TTPlay</h1>
  <p>
    <strong>Кроссплатформенная умная медиатека и нативный универсальный плеер</strong><br />
    <sub>Единый центр для Plex, Jellyfin, Emby, 9 облачных хранилищ, WebDAV, SMB/NAS и локальных папок — создан на Flutter, Rust и Go на основе <a href="https://github.com/edde746/plezy">Plezy</a>.</sub>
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
    <a href="README.de.md">Deutsch</a> ·
    <strong>Русский</strong>
  </p>

  <p>
    <a href="https://play.ttai.net">Официальный сайт</a> ·
    <a href="#screenshots">Скриншоты</a> ·
    <a href="#download">Скачать</a> ·
    <a href="#features">Возможности</a> ·
    <a href="#ttplay-links">Диплинки</a> ·
    <a href="#building-from-source">Сборка из исходников</a> ·
    <a href="#based-on-plezy">Основа и благодарности</a> ·
    <a href="../../LICENSE">GPL-3.0</a>
  </p>

  <br />
  <img src="../images/hero-showcase.webp" alt="Предпросмотр TTPlay на ПК и мобильных устройствах" width="960" />
</div>

---

**TTPlay** — это независимый открытый проект на базе [Plezy](https://github.com/edde746/plezy). Созданный на **Flutter** с нативными движками воспроизведения, он включает автономный сервер Go + React (`media_library`) и многопоточный потоковый движок на Rust (`ttplay_stream`). TTPlay объединяет **Plex**, **Jellyfin**, **Emby**, **9 облачных дисков** (Quark, 115, 123, Aliyun Drive, Baidu Netdisk, Tianyi 189, China Mobile 139, Guangya, OneDrive), **WebDAV**, **SMB/NAS** и локальные папки в единый кинотеатр с поддержкой 4K HDR и Dolby Vision на ПК, планшетах, смартфонах и ТВ, локализованный на 22 языка.

<a id="screenshots"></a>
## Скриншоты

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-home.webp" alt="Главная страница" /><br />
      <sub><strong>Главная (Обзор)</strong> — Рекомендации и единый список просмотра</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-library.webp" alt="Стена постеров" /><br />
      <sub><strong>Умная стена постеров</strong> — Значки качества, фильтры и рейтинги</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-movie.webp" alt="Карточка с выбором версий" /><br />
      <sub><strong>Выбор версий</strong> — Облако, NAS и серверы в одной карточке</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-player.webp" alt="Плеер 4K HDR" /><br />
      <sub><strong>Плеер 4K HDR</strong> — Аппаратное декодирование и живой данмаку</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-mounts.webp" alt="Центр источников" /><br />
      <sub><strong>Источники и серверы</strong> — OAuth облаков, SMB/NAS и медиасерверы</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-iptv.webp" alt="IPTV и EPG" /><br />
      <sub><strong>IPTV и EPG</strong> — Списки M3U, телепрограмма и переключение потоков</sub>
    </td>
  </tr>
</table>

<details>
<summary>Больше скриншотов: Lossless-музыка, студия субтитров, настройки и форматы (Pad / Phone / TV)</summary>

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-music.webp" alt="Музыкальное пространство" /><br />
      <sub><strong>Lossless-музыка</strong> — FLAC 24бит/96кГц и синхронизированные тексты</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-subtitle.webp" alt="Предпросмотр субтитров" /><br />
      <sub><strong>Студия субтитров</strong> — Предпросмотр стилей ASS/SRT в реальном времени</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-settings.webp" alt="Единый центр настроек" /><br />
      <sub><strong>Центр настроек</strong> — Единая страница с быстрым поиском</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/pad-home.webp" alt="Планшет Touch-Desktop V3" /><br />
      <sub><strong>Планшет (Pad)</strong> — Адаптивный интерфейс Touch-Desktop V3</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/phone-showcase.webp" alt="Мобильный Liquid Glass UI" /><br />
      <sub><strong>Смартфон (iOS / Android)</strong> — Плавающая панель Liquid Glass</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/tv-home.webp" alt="ТВ-интерфейс" /><br />
      <sub><strong>ТВ (Android TV / tvOS)</strong> — Навигация с пульта D-Pad</sub>
    </td>
  </tr>
</table>

</details>

<a id="download"></a>
## Скачивание и установка

Актуальные официальные сборки доступны на [GitHub Releases](https://github.com/ttainet/TTPlay/releases) и [play.ttai.net](https://play.ttai.net/#download):

| Платформа | Архитектура / Формат | Прямая ссылка (Последний релиз) |
| --- | --- | --- |
| **Windows** | Установщик / Портативная | [Установщик (.exe)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-installer.exe) · [Портативная x64 (.7z)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-x64-portable.7z) · [Портативная arm64 (.7z)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-arm64-portable.7z) |
| **macOS** | Universal (Apple Silicon / Intel) | [ttplay-macos.dmg](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-macos.dmg) |
| **Android / TV** | APK по архитектурам | [arm64-v8a](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-arm64-v8a.apk) · [armeabi-v7a](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-armeabi-v7a.apk) · [x86_64](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-x86_64.apk) |
| **iOS / iPadOS** | Неподписанный IPA (нужна подпись) | [ttplay-ios.ipa](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-ios.ipa) |
| **Linux x64** | Пакеты дистрибутивов и универсальные | [.AppImage](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.AppImage) · [.flatpak](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.flatpak) · [.deb](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.deb) · [.rpm](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.rpm) · [.pkg.tar.zst](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.pkg.tar.zst) · [.tar.gz](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.tar.gz) |
| **Linux arm64** | Пакеты дистрибутивов и универсальные | [.AppImage](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.AppImage) · [.flatpak](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.flatpak) · [.deb](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.deb) · [.rpm](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.rpm) · [.pkg.tar.zst](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.pkg.tar.zst) · [.tar.gz](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.tar.gz) |

> Сборки для Apple TV (`tvOS`) доступны через [Сборку из исходников](#building-from-source).

<details>
<summary>Инструкция по установке Linux Flatpak и AppImage</summary>

### Linux — Flatpak

После установки `flatpak` через системный пакетный менеджер скачайте `.flatpak` для вашей архитектуры и выполните:

```bash
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08
flatpak install --user ./ttplay-linux-x64.flatpak
flatpak run com.ttai.ttplay
```

Для `arm64` замените имя файла на `ttplay-linux-arm64.flatpak`.

<details>
<summary>Песочница Flatpak, вывод видео и права доступа</summary>

- Приложение не размещено на Flathub; указанный репозиторий нужен только для среды выполнения Freedesktop (`org.freedesktop.Platform//25.08`).
- Воспроизведение видео требует сеанса Wayland; в чистом X11 отображается интерфейс, но невозможно прикрепить видеослой.
- Доступ к файлам хоста и домашнего каталога изолирован по умолчанию (`~/.var/app/com.ttai.ttplay/`); выдавайте доступ к локальным папкам через системный выбор файлов.
- Включены права сети, экрана, звука и устройств (`--device=all` для совместимости с Flatpak 1.14).

</details>

### Linux — AppImage

Скачайте `.AppImage`, сделайте файл исполняемым и запустите:

```bash
chmod +x ttplay-linux-x64.AppImage
./ttplay-linux-x64.AppImage
```

Автообновление из последнего релиза поддерживается через [Gear Lever](https://flathub.org/apps/it.mijorus.gearlever) или `AppImageUpdate`. Если в системе нет FUSE, используйте `--appimage-extract-and-run`.

</details>

<a id="features"></a>
## Основные возможности

### <img src="../../assets/readme_icons/browse.svg" height="20" alt="" align="center" /> Агрегация источников и прямое воспроизведение из облака
- **Популярные медиасерверы**: Одновременное подключение нескольких серверов **Plex**, **Jellyfin** и **Emby** с общим поиском, коллекциями и актёрским составом.
- **9 облачных дисков из коробки**: Авторизация через OAuth, QR-код и WebView для **Quark Drive** (включая PC QR и режим FN), **115**, **123**, **Aliyun Drive**, **Baidu Netdisk**, **Tianyi 189**, **China Mobile 139**, **Guangya** и **OneDrive**.
- **Локальная сеть и файлы**: Прямой доступ к **WebDAV**, **SMB / NAS** (Synology, ZSpace, QNAP и др.) и локальным папкам.
- **Умная стена постеров**: Встроенный скрапер TMDB, бейджи разрешения / HDR / Dolby Vision / аудио, комбинированные фильтры, алфавитный указатель и случайное воспроизведение.
- **Сквозное продолжение и объединение**: Автоматическое объединение дубликатов фильмов и выбор версии воспроизведения между облаком, NAS и серверами.

### <img src="../../assets/readme_icons/explore.svg" height="20" alt="" align="center" /> Автономный медиасервер (`media_library`)
- **Единый стек Go + React**: Лёгкий сервер на Go со встроенной веб-консолью управления и посадочной страницей.
- **Аккаунты, QR-вход и синхронизация**: Мультипользовательские аккаунты, управление устройствами, E2EE QR-авторизация и облачная синхронизация библиотек, настроек и прогресса.
- **Централизованные токены и сканер**: Хранение OAuth-токенов на сервере, инкрементальное и полное сканирование, парсинг NFO и ручное исправление метаданных.
- **Прокси данмаку и субтитров**: Сопоставление данмаку и онлайн-поиск субтитров для всех клиентов.

### <img src="../../assets/readme_icons/playback.svg" height="20" alt="" align="center" /> Нативный потоковый движок (`ttplay_stream`) и 4K HDR
- **Многопоточный планировщик на Rust**: `native/ttplay_stream` обеспечивает сегментную предзагрузку, приоритезацию по запросу плеера и бесшовное продление прямых облачных ссылок.
- **Два движка воспроизведения**: **mpv** на ПК, iOS, tvOS и Linux; на Android — переключение между **ExoPlayer** и **mpv**.
- **Аппаратное декодирование и HDR**: Высокобитрейтные HEVC, AV1 и VP9 с поддержкой 4K HDR10 и Dolby Vision[^hdr].
- **Субтитры, данмаку и настройка**: Полный рендеринг ASS/SSA, предпросмотр стиля субтитров в реальном времени, онлайн-поиск субтитров[^plex], данмаку, скорость 0.25x–8x, сдвиг A/V и масштаб 50%–200%.
- **Звук и улучшение изображения**: Многоканальный passthrough[^pass], нормализация громкости, фоновая подсветка, GLSL-шейдеры Anime4K / ArtCNN[^mpv], пропуск заставки/титров, PiP[^pip], авточастота экрана[^rrm] и интеграция внешних плееров[^android].

### <img src="../../assets/readme_icons/customization.svg" height="20" alt="" align="center" /> Кроссплатформенный интерфейс V3
- **Все платформы**: Windows (x64 / arm64), macOS (Universal), Linux (x64 / arm64), Android / Android TV и iOS / iPadOS / tvOS.
- **Адаптация под устройства**: Боковая панель, «хлебные крошки» и одностраничные настройки на ПК; плавающая панель Liquid Glass на смартфонах; Touch-Desktop V3 на планшетах; навигация с пульта и геймпада на ТВ.
- **Персонализация**: Чисто чёрная OLED-тема по умолчанию, 6-слотовый редактор палитры, принудительный ТВ-режим на ПК, настраиваемые горячие клавиши[^desktop], импорт/экспорт и 22 языка.

### <img src="../../assets/readme_icons/live-tv.svg" height="20" alt="" align="center" /> IPTV, Прямой эфир и DVR
- **Пользовательский IPTV**: Управление плейлистами M3U, переключение источников потока и карточный каталог каналов.
- **Live TV и EPG**: Электронная телепрограмма (EPG), обзор текущих передач, избранное и правила записи DVR[^plex].

### <img src="../../assets/readme_icons/music.svg" height="20" alt="" align="center" /> Выделенный раздел Lossless-музыки
- **Полная фонотека**: Исполнители, альбомы, треки и Instant Mix.
- **Непрерывное воспроизведение**: Воспроизведение без пауз (gapless), очередь, синхронизированные тексты[^lyrics], мини-плеер, таймер сна и управление с экрана блокировки[^bgaudio].
- **Качество и офлайн**: Переключение между FLAC без потерь и 320 / 192 / 128 кбит/с, офлайн-кеш альбомов.

### <img src="../../assets/readme_icons/downloads.svg" height="20" alt="" align="center" /> Загрузки, Watch Together и экосистема
- **Офлайн-кеш**: Фоновая очередь с паузой/возобновлением, автосинхронизацией и отправкой прогресса[^dl].
- **Watch Together**: Совместный просмотр по 6-значному коду комнаты через [Open Watch Party](https://openwatch.party) с поддержкой собственного Relay и передачи прав хоста.
- **Интеграции и пульт**: Trakt, MyAnimeList, AniList, Simkl, Seerr, MDBList, Discord Rich Presence[^desktop], Watch Next / tvOS Top Shelf[^shelf], мобильный пульт TTPlay Remote и [диплинки `ttplay://`](#ttplay-links).

[^plex]: Только для серверов Plex.
[^hdr]: Переключатель HDR в приложении доступен на Windows, macOS, iOS, tvOS и Linux (требуется композитор Wayland с управлением цветом); Dolby Vision поддерживается на Android, macOS и Apple TV.
[^pass]: Поддерживается на ПК, Android TV и Apple TV.
[^mpv]: Требуется движок mpv (на Android по умолчанию используется ExoPlayer); шейдеры отключаются при passthrough Dolby Vision на устройствах Apple.
[^pip]: Поддерживается на Android, iOS и macOS (кроме Android TV и Apple TV).
[^rrm]: Поддерживается на Windows, Android и tvOS.
[^android]: Синхронизация прогресса внешних плееров поддерживается на Android.
[^lyrics]: Требуются метаданные текстов песен от медиасервера.
[^bgaudio]: tvOS ставит музыку на паузу при сворачивании в фон.
[^dl]: Офлайн-загрузки не поддерживаются на tvOS.
[^desktop]: Только на настольных платформах.
[^shelf]: Поддерживается на Android TV / Fire TV и tvOS.

<a id="ttplay-links"></a>
## Диплинки `ttplay://`

Запускайте TTPlay из лаунчеров, Home Assistant, NFC-меток или Быстрых команд для воспроизведения медиа или переключения каналов. К любой ссылке можно добавить `profile=<profile>` (ID профиля, Plex Home UUID или имя без учёта регистра).

| Шаблон URI | Действие |
| --- | --- |
| `ttplay://open` | Запускает или выводит на экран TTPlay |
| `ttplay://play?server=<server>&id=<item>` | Воспроизводит конкретный элемент на выбранном сервере |
| `ttplay://play?type=movie\|show&tmdb=<n>` | Сопоставление и запуск между серверами по внешнему ID (`tmdb`, `tvdb`, `imdb=tt<n>` или `plex=<hash>`) |
| `ttplay://live?channel=<channel>` | Включает канал по ключу, номеру или позывному (`server=<server>`, `start=beginning\|live` опционально) |

Для сериалов `mode=next` (по умолчанию) запускает следующую серию, а `mode=shuffle` — случайную. Используйте **Show link** в меню фильма/сериала или **Show profile link** в **Switch Profile**, чтобы скопировать ссылку или открыть QR-код.

```sh
# Android / Android TV (через adb)
adb shell am start -a android.intent.action.VIEW -d "ttplay://play?type=show\&tvdb=81189\&profile=Kids"

# macOS
open "ttplay://play?type=movie&tmdb=603"
```

На iOS используйте действие **Открыть URL** в приложении «Команды».

<a id="building-from-source"></a>
## Структура проекта и сборка из исходников

```text
├── lib/                    # Исходный код клиента Flutter (UI, состояние, плееры, хранилища, i18n)
├── native/
│   ├── ttplay_stream/      # Потоковый движок на Rust и автопродление ссылок
│   └── ttplay_launcher/    # Портативный лаунчер с автообновлением для Windows (Rust)
├── media_library/          # Автономный сервер на Go + веб-консоль на React (web/)
├── android/ ios/ macos/    # Нативные проекты для мобильных платформ и macOS
├── linux/ windows/ tvos/   # Нативный рендеринг и скрипты упаковки для ПК и ТВ
├── packages/               # Локальные копии зависимостей
└── scripts/                # Кодогенерация, проверки CI и контроль качества
```

### Требования

- **Flutter SDK**: `3.47.0+` (рекомендуется закреплённая версия; CI использует `3.47.1`)
- **Инструментарий Rust**: Необходим для сборки `native/ttplay_stream` и `native/ttplay_launcher`
- **Go `1.26+` и Node.js**: Требуются только для сборки или деплоя сервера `media_library` и веб-консоли
- Источник медиа: **Plex / Jellyfin / Emby**, **TTPlay `media_library`**, облака, WebDAV, SMB или локальные файлы

### Быстрый старт

```bash
git clone https://github.com/ttainet/TTPlay.git
cd TTPlay
flutter pub get
scripts/codegen.sh
flutter run
```

<details>
<summary>Генерация кода и локализация (slang)</summary>

Запускайте после изменения аннотированных моделей или провайдеров:

```bash
scripts/codegen.sh
```

Запускайте после редактирования `lib/i18n/*.i18n.json` для выравнивания ключей и генерации переводов:

```bash
python3 scripts/checks/clean_translations.py --clean
dart run slang
```

</details>

<details>
<summary>Сборка и деплой сервера (media_library)</summary>

```bash
# Сборка веб-консоли и посадочной страницы
cd media_library/web
npm install
npm run build

# Запуск тестов и сборка бинарника Go
cd ..
go test ./...
go build ./cmd/media-library
```

</details>

<details>
<summary>Упаковка Linux Flatpak</summary>

Упаковка **полностью собранного Linux Release Bundle** (содержащего `libmpv` и общие библиотеки; `flutter build linux` сам по себе не включает зависимости — подготовьте бандл согласно [build.yml](../../.github/workflows/build.yml)):

```bash
sudo apt-get update
sudo apt-get install -y flatpak flatpak-builder imagemagick
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08 org.freedesktop.Sdk//25.08

BUNDLE_DIR=build/linux/x64/release/bundle
python3 linux/packaging/build-flatpak.py --bundle "$BUNDLE_DIR" --arch x64 --output "$PWD"
```

Проверка зависимостей среды выполнения:

```bash
python3 linux/packaging/check-flatpak.py
```

В контейнерах без GPU запуск можно проверить командой `flatpak run --env=GALLIUM_DRIVER=softpipe com.ttai.ttplay`.

</details>

<details>
<summary>Локальные проверки качества и E2E-тесты</summary>

```bash
# Проверка форматирования, кодогенерации, анализатора и CI-гардов
scripts/ci_checks.sh

# Установка Git pre-commit хуков
scripts/setup_hooks.sh

# Запуск E2E-тестов Maestro (требуется эмулятор Android и Docker)
python3 scripts/maestro/run_maestro.py basic
```

</details>

## Участие в разработке

Правила оформления кода, форматирования, тестирования и перевода описаны в [CONTRIBUTING.md](../../CONTRIBUTING.md).

<a id="based-on-plezy"></a>
## На основе Plezy и благодарности

TTPlay — это независимый форк на базе **[Plezy](https://github.com/edde746/plezy)** со своим названием, логотипами, схемой URL (`ttplay://`), автономным сервером и системой релизов. TTPlay разрабатывается и поддерживается независимо, без официального сотрудничества или одобрения со стороны оригинального проекта Plezy.

Благодарим следующие открытые проекты и экосистемы:

- [Plezy](https://github.com/edde746/plezy) — Исходный апстрим-проект
- [Flutter](https://flutter.dev) — Кроссплатформенный UI-фреймворк
- [mpv](https://mpv.io), [ExoPlayer](https://developer.android.com/media/media3/exoplayer) и [libass-android](https://github.com/peerless2012/libass-android) — Движки воспроизведения и рендеринга субтитров
- [Anime4K](https://github.com/bloc97/Anime4K) & [ArtCNN](https://github.com/Artoriuz/ArtCNN) — GLSL-шейдеры суперразрешения в реальном времени
- [Plex](https://www.plex.tv), [Jellyfin](https://jellyfin.org) и [Emby](https://emby.media) — Экосистемы медиасерверов

## Лицензия

TTPlay распространяется под открытой лицензией **[GNU General Public License v3.0 (GPL-3.0)](../../LICENSE)**. Лицензия распространяется только на исходный код и не даёт прав на название и логотипы Plezy; при дальнейшем распространении необходимо соблюдать условия GPL-3.0 и [TRADEMARKS.md](../../TRADEMARKS.md).
