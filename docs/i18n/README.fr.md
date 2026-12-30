<div align="center">
  <img src="../images/logo.png" alt="TTPlay Logo" width="96" />
  <h1>TTPlay</h1>
  <p>
    <strong>Médiathèque Intelligente Multiplateforme &amp; Lecteur Universel Natif</strong><br />
    <sub>Hub unifié pour Plex, Jellyfin, Emby, 9 services cloud, WebDAV, SMB/NAS et dossiers locaux — conçu avec Flutter, Rust et Go, basé sur <a href="https://github.com/edde746/plezy">Plezy</a>.</sub>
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
    <strong>Français</strong> ·
    <a href="README.de.md">Deutsch</a> ·
    <a href="README.ru.md">Русский</a>
  </p>

  <p>
    <a href="https://play.ttai.net">Site Officiel</a> ·
    <a href="#screenshots">Captures</a> ·
    <a href="#download">Télécharger</a> ·
    <a href="#features">Fonctionnalités</a> ·
    <a href="#ttplay-links">Liens Profonds</a> ·
    <a href="#building-from-source">Compiler</a> ·
    <a href="#based-on-plezy">Crédits</a> ·
    <a href="../../LICENSE">GPL-3.0</a>
  </p>

  <br />
  <img src="../images/hero-showcase.webp" alt="Aperçu TTPlay Bureau et Mobile" width="960" />
</div>

---

**TTPlay** est un projet dérivé open source basé sur [Plezy](https://github.com/edde746/plezy). Développé avec **Flutter** et des moteurs de lecture natifs, il intègre un serveur média auto-hébergé en Go + React (`media_library`) ainsi qu'un moteur de streaming concurrent en Rust (`ttplay_stream`). TTPlay rassemble **Plex**, **Jellyfin**, **Emby**, **9 services cloud majeurs** (Quark, 115, 123, Aliyun Drive, Baidu Netdisk, Tianyi 189, China Mobile 139, Guangya, OneDrive), **WebDAV**, **SMB/NAS** et vos dossiers locaux dans une expérience cinéma 4K HDR & Dolby Vision cohérente sur ordinateur, tablette, mobile et TV, avec une interface traduite en 22 langues.

<a id="screenshots"></a>
## Aperçu de l'Interface

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-home.webp" alt="Accueil Découverte" /><br />
      <sub><strong>Accueil Découverte</strong> — Mise en avant et reprise multi-sources</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-library.webp" alt="Mur d'Affiches" /><br />
      <sub><strong>Mur d'Affiches Intelligent</strong> — Badges qualité, filtres et notes</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-movie.webp" alt="Détail Multi-Versions" /><br />
      <sub><strong>Détail Multi-Versions</strong> — Sélecteur Cloud, NAS et serveurs</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-player.webp" alt="Lecteur 4K HDR" /><br />
      <sub><strong>Lecteur 4K HDR</strong> — Décodage matériel et danmaku en direct</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-mounts.webp" alt="Centre de Sources" /><br />
      <sub><strong>Centre de Sources</strong> — OAuth Cloud, SMB/NAS et serveurs</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-iptv.webp" alt="IPTV et EPG" /><br />
      <sub><strong>IPTV &amp; EPG</strong> — Listes M3U, guide TV et sources multiples</sub>
    </td>
  </tr>
</table>

<details>
<summary>Plus de captures : Espace Musique Lossless, Studio Sous-titres, Paramètres et Formats (Pad / Phone / TV)</summary>

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/desktop-music.webp" alt="Musique Lossless" /><br />
      <sub><strong>Espace Musique</strong> — FLAC 24bit/96kHz et paroles synchronisées</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-subtitle.webp" alt="Aperçu Sous-titres" /><br />
      <sub><strong>Studio Sous-titres</strong> — Aperçu ASS/SRT en temps réel</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/desktop-settings.webp" alt="Centre de Paramètres" /><br />
      <sub><strong>Paramètres Unifiés</strong> — Page unique filtrable et synchronisée</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33.3%">
      <img src="../images/pad-home.webp" alt="Tablette Touch-Desktop V3" /><br />
      <sub><strong>Tablette (Pad)</strong> — Mise en page adaptative Touch-Desktop V3</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/phone-showcase.webp" alt="Mobile Liquid Glass" /><br />
      <sub><strong>Mobile (iOS / Android)</strong> — Barre flottante Liquid Glass</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="../images/tv-home.webp" alt="Interface TV" /><br />
      <sub><strong>TV (Android TV / tvOS)</strong> — Navigation D-Pad à 3 mètres</sub>
    </td>
  </tr>
</table>

</details>

<a id="download"></a>
## Téléchargement et Installation

Téléchargez les derniers paquets officiels depuis [GitHub Releases](https://github.com/ttainet/TTPlay/releases) ou [play.ttai.net](https://play.ttai.net/#download) :

| Plateforme | Architecture / Format | Téléchargement Direct (Dernière Version) |
| --- | --- | --- |
| **Windows** | Installateur / Portable | [Installateur (.exe)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-installer.exe) · [Portable x64 (.7z)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-x64-portable.7z) · [Portable arm64 (.7z)](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-windows-arm64-portable.7z) |
| **macOS** | Universal (Apple Silicon / Intel) | [ttplay-macos.dmg](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-macos.dmg) |
| **Android / TV** | APK par ABI | [arm64-v8a](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-arm64-v8a.apk) · [armeabi-v7a](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-armeabi-v7a.apk) · [x86_64](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-android-x86_64.apk) |
| **iOS / iPadOS** | IPA non signé (signature requise) | [ttplay-ios.ipa](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-ios.ipa) |
| **Linux x64** | Paquets natifs &amp; universels | [.AppImage](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.AppImage) · [.flatpak](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.flatpak) · [.deb](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.deb) · [.rpm](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.rpm) · [.pkg.tar.zst](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.pkg.tar.zst) · [.tar.gz](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-x64.tar.gz) |
| **Linux arm64** | Paquets natifs &amp; universels | [.AppImage](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.AppImage) · [.flatpak](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.flatpak) · [.deb](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.deb) · [.rpm](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.rpm) · [.pkg.tar.zst](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.pkg.tar.zst) · [.tar.gz](https://github.com/ttainet/TTPlay/releases/latest/download/ttplay-linux-arm64.tar.gz) |

> Les binaires Apple TV (`tvOS`) peuvent être compilés via la section [Compilation depuis les sources](#building-from-source).

<details>
<summary>Notes d'installation Linux Flatpak &amp; AppImage</summary>

### Linux — Flatpak

Après avoir installé `flatpak` via votre gestionnaire de paquets, téléchargez le fichier `.flatpak` correspondant à votre architecture :

```bash
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08
flatpak install --user ./ttplay-linux-x64.flatpak
flatpak run com.ttai.ttplay
```

Pour `arm64`, remplacez le fichier par `ttplay-linux-arm64.flatpak`.

<details>
<summary>Bac à sable Flatpak, rendu vidéo et permissions</summary>

- Non publié sur Flathub ; le dépôt ci-dessus sert uniquement à fournir le runtime Freedesktop (`org.freedesktop.Platform//25.08`).
- La lecture vidéo nécessite une session Wayland ; sous X11 pur, l'interface s'affiche mais le plan vidéo ne peut pas être créé.
- L'accès au système hôte et au dossier personnel est isolé par défaut (`~/.var/app/com.ttai.ttplay/`) ; autorisez vos dossiers locaux via le sélecteur de fichiers.
- Permissions accordées : réseau, affichage, audio et périphériques (`--device=all` pour compatibilité Flatpak 1.14).

</details>

### Linux — AppImage

Téléchargez l'`.AppImage`, rendez-le exécutable et lancez-le :

```bash
chmod +x ttplay-linux-x64.AppImage
./ttplay-linux-x64.AppImage
```

Mises à jour automatiques prises en charge via [Gear Lever](https://flathub.org/apps/it.mijorus.gearlever) ou `AppImageUpdate`. Sur un système sans FUSE, ajoutez `--appimage-extract-and-run`.

</details>

<a id="features"></a>
## Fonctionnalités Principales

### <img src="../../assets/readme_icons/browse.svg" height="20" alt="" align="center" /> Agrégation Multi-Sources & Lecture Cloud Directe
- **Serveurs Multimédias Majeurs** : Connectez simultanément plusieurs serveurs **Plex**, **Jellyfin** et **Emby** avec recherche transversale, collections et distribution.
- **9 Services Cloud Natifs** : Authentification OAuth, QR Code et WebView intégrée pour **Quark Drive** (modes PC QR et FN inclus), **115**, **123**, **Aliyun Drive**, **Baidu Netdisk**, **Tianyi 189**, **China Mobile 139**, **Guangya** et **OneDrive**.
- **Réseau Local & Stockage** : Accès direct à **WebDAV**, **SMB / NAS** (Synology, ZSpace, QNAP, etc.) et dossiers locaux.
- **Mur d'Affiches Intelligent** : Identification TMDB intégrée, badges résolution / HDR / Dolby Vision / audio, filtres combinés, index alphabétique et lecture aléatoire.
- **Reprise & Fusion Multi-Sources** : Fusion automatique des doublons et agrégation « Continuer à regarder » / « À suivre » avec sélection de version.

### <img src="../../assets/readme_icons/explore.svg" height="20" alt="" align="center" /> Serveur Auto-Hébergé (`media_library`)
- **Stack Go + React Tout-en-Un** : Backend Go léger incluant la console d'administration Web et le portail officiel.
- **Comptes, Appairage QR & Synchronisation** : Gestion multi-utilisateurs, gestion des appareils, connexion QR chiffrée E2EE et synchronisation cloud de l'avancement et des préférences.
- **Jetons Cloud & Scanner** : Stockage centralisé des identifiants OAuth, scan incrémental/complet, analyse NFO et correction manuelle.
- **Proxy Danmaku & Sous-titres** : Correspondance danmaku et recherche de sous-titres en ligne partagées entre tous vos appareils.

### <img src="../../assets/readme_icons/playback.svg" height="20" alt="" align="center" /> Moteur de Streaming Natif (`ttplay_stream`) & Lecture 4K HDR
- **Ordonnanceur Concurrent Rust** : `native/ttplay_stream` assure le préchargement segmenté multithread, la priorisation à la demande et le renouvellement transparent des liens directs.
- **Double Moteur de Lecture** : Propulsé par **mpv** sur Ordinateur, iOS, tvOS et Linux, et commutable entre **ExoPlayer** et **mpv** sur Android.
- **Décodage Matériel & HDR** : Accélération matérielle HEVC, AV1 et VP9 haut débit avec prise en charge 4K HDR10 et Dolby Vision[^hdr].
- **Sous-titres, Danmaku & Réglages** : Rendu ASS/SSA complet, aperçu en direct en chambre noire, recherche de sous-titres en ligne[^plex], danmaku, vitesse 0.25x–8x, décalage A/V et zoom 50%–200%.
- **Audio & Améliorations Visuelles** : Passthrough multicanal[^pass], limitation de canaux, normalisation sonore, éclairage ambiant, shaders GLSL Anime4K / ArtCNN[^mpv], saut d'intro/générique, Picture-in-Picture[^pip], adaptation du taux de rafraîchissement[^rrm] et synchronisation avec lecteurs externes[^android].

### <img src="../../assets/readme_icons/customization.svg" height="20" alt="" align="center" /> Expérience V3 Multiplateforme
- **Toutes Plateformes** : Windows (x64 / arm64), macOS (Universal), Linux (x64 / arm64), Android / Android TV et iOS / iPadOS / tvOS.
- **Interfaces Adaptées** : Barre latérale repliable et paramètres en page unique sur bureau ; dock flottant Liquid Glass sur mobile ; mode Touch-Desktop V3 sur tablette ; navigation D-Pad / clavier / manette sur TV.
- **Personnalisation** : Thème noir pur OLED par défaut, éditeur de palette à 6 emplacements, mode TV forcé sur bureau, raccourcis clavier personnalisés[^desktop], import/export et 22 langues.

### <img src="../../assets/readme_icons/live-tv.svg" height="20" alt="" align="center" /> IPTV, TV en Direct & DVR
- **IPTV Personnalisée** : Gestion de playlists M3U, bascule entre plusieurs flux et navigation par cartes.
- **Live TV & EPG** : Guide électronique des programmes (EPG), vue « En ce moment », chaînes favorites et règles d'enregistrement DVR[^plex].

### <img src="../../assets/readme_icons/music.svg" height="20" alt="" align="center" /> Espace Musique Lossless Dédié
- **Exploration Complète** : Artistes, albums, titres et Instant Mix.
- **Écoute Fluide** : Lecture sans coupure (gapless), file d'attente, paroles synchronisées[^lyrics], mini-lecteur, minuterie de mise en veille et commandes écran verrouillé[^bgaudio].
- **Qualité & Hors-Ligne** : Bascule FLAC sans perte / 320 / 192 / 128 kbps et cache d'albums hors ligne.

### <img src="../../assets/readme_icons/downloads.svg" height="20" alt="" align="center" /> Téléchargements, Watch Together & Écosystème
- **Cache Hors-Ligne** : File d'attente en arrière-plan (pause/reprise), règles de synchro auto et retour de progression[^dl].
- **Watch Together** : Visionnage synchronisé par code à 6 caractères via [Open Watch Party](https://openwatch.party), avec relais auto-hébergé et transfert d'hôte.
- **Intégrations & Télécommande** : Trakt, MyAnimeList, AniList, Simkl, Seerr, MDBList, Discord Rich Presence[^desktop], Watch Next / tvOS Top Shelf[^shelf], télécommande mobile TTPlay Remote et [liens profonds `ttplay://`](#ttplay-links).

[^plex]: Serveurs Plex uniquement.
[^hdr]: Option HDR intégrée sous Windows, macOS, iOS, tvOS et Linux (compositeur Wayland avec gestion colorimétrique requis) ; Dolby Vision pris en charge sur Android, macOS et Apple TV.
[^pass]: Pris en charge sur Ordinateur, Android TV et Apple TV.
[^mpv]: Nécessite le moteur mpv (Android utilise ExoPlayer par défaut) ; les shaders sont désactivés en passthrough Dolby Vision sur Apple.
[^pip]: Pris en charge sur Android, iOS et macOS (hors Android TV et Apple TV).
[^rrm]: Pris en charge sur Windows, Android et tvOS.
[^android]: Synchronisation de progression avec lecteur externe prise en charge sur Android.
[^lyrics]: Nécessite les métadonnées de paroles fournies par le serveur média.
[^bgaudio]: tvOS met la lecture musicale en pause lors du passage en arrière-plan.
[^dl]: Les téléchargements hors ligne ne sont pas pris en charge sur tvOS.
[^desktop]: Plateformes de bureau uniquement.
[^shelf]: Pris en charge sur Android TV / Fire TV et tvOS.

<a id="ttplay-links"></a>
## Liens Profonds `ttplay://`

Lancez TTPlay depuis un lanceur, Home Assistant, un tag NFC ou Raccourcis pour lire un média ou changer de chaîne. Tout lien accepte `profile=<profile>` (ID de profil, UUID Plex Home ou nom insensible à la casse).

| Modèle d'URI | Action |
| --- | --- |
| `ttplay://open` | Lance ou met TTPlay au premier plan |
| `ttplay://play?server=<server>&id=<item>` | Lit un élément précis sur un serveur cible (tous backends) |
| `ttplay://play?type=movie\|show&tmdb=<n>` | Associe et lit entre serveurs via ID externe (`tmdb`, `tvdb`, `imdb=tt<n>` ou `plex=<hash>`) |
| `ttplay://live?channel=<channel>` | Syntonise une chaîne par clé, numéro ou indicatif (`server=<server>` et `start=beginning\|live` en option) |

Pour les séries, `mode=next` (par défaut) lit l'épisode suivant et `mode=shuffle` en choisit un au hasard. Utilisez **Show link** sur un élément ou **Show profile link** dans **Switch Profile** pour copier le lien ou afficher le QR code.

```sh
# Android / Android TV (via adb)
adb shell am start -a android.intent.action.VIEW -d "ttplay://play?type=show\&tvdb=81189\&profile=Kids"

# macOS
open "ttplay://play?type=movie&tmdb=603"
```

Sous iOS, utilisez l'action **Ouvrir l'URL** dans Apple Raccourcis.

<a id="building-from-source"></a>
## Structure du Projet & Compilation depuis les Sources

```text
├── lib/                    # Code client Flutter (UI, état, lecteurs, stockage, i18n)
├── native/
│   ├── ttplay_stream/      # Moteur de streaming concurrent Rust & renouvellement de liens
│   └── ttplay_launcher/    # Lanceur portable Windows auto-actualisable (Rust)
├── media_library/          # Serveur auto-hébergé Go + console Web React (web/)
├── android/ ios/ macos/    # Projets natifs mobiles et macOS
├── linux/ windows/ tvos/   # Rendu natif et scripts d'empaquetage bureau & TV
├── packages/               # Dépendances locales intégrées
└── scripts/                # Génération de code, contrôles CI et scripts qualité
```

### Prérequis

- **Flutter SDK** : `3.47.0+` (version fixée recommandée ; CI utilise `3.47.1`)
- **Chaîne d'outils Rust** : Requise pour compiler `native/ttplay_stream` et `native/ttplay_launcher`
- **Go `1.26+` & Node.js** : Requis uniquement pour compiler ou déployer le serveur `media_library` et la console Web
- Une source média : **Plex / Jellyfin / Emby**, **TTPlay `media_library`**, disques cloud, WebDAV, SMB ou médias locaux

### Démarrage Rapide

```bash
git clone https://github.com/ttainet/TTPlay.git
cd TTPlay
flutter pub get
scripts/codegen.sh
flutter run
```

<details>
<summary>Génération de Code &amp; Traductions (slang)</summary>

Exécuter après modification de modèles annotés ou providers :

```bash
scripts/codegen.sh
```

Exécuter après modification de `lib/i18n/*.i18n.json` pour normaliser et régénérer les traductions :

```bash
python3 scripts/checks/clean_translations.py --clean
dart run slang
```

</details>

<details>
<summary>Compilation &amp; Déploiement du Serveur (media_library)</summary>

```bash
# Compiler la console Web et la page d'accueil
cd media_library/web
npm install
npm run build

# Exécuter les tests et compiler le binaire Go
cd ..
go test ./...
go build ./cmd/media-library
```

</details>

<details>
<summary>Empaquetage Linux Flatpak</summary>

Permet d'empaqueter un **Release Bundle Linux complet** (incluant `libmpv` et bibliothèques partagées ; `flutter build linux` seul omet ces dépendances — préparez le bundle selon [build.yml](../../.github/workflows/build.yml)) :

```bash
sudo apt-get update
sudo apt-get install -y flatpak flatpak-builder imagemagick
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08 org.freedesktop.Sdk//25.08

BUNDLE_DIR=build/linux/x64/release/bundle
python3 linux/packaging/build-flatpak.py --bundle "$BUNDLE_DIR" --arch x64 --output "$PWD"
```

Vérifier les dépendances d'exécution :

```bash
python3 linux/packaging/check-flatpak.py
```

Dans un conteneur sans GPU, testez le lancement avec `flatpak run --env=GALLIUM_DRIVER=softpipe com.ttai.ttplay`.

</details>

<details>
<summary>Contrôles Qualité Locaux &amp; Tests E2E</summary>

```bash
# Exécuter formatage, fraîcheur codegen, analyseur et gardes CI
scripts/ci_checks.sh

# Installer les hooks Git pre-commit
scripts/setup_hooks.sh

# Exécuter les tests E2E Maestro (émulateur Android et Docker requis)
python3 scripts/maestro/run_maestro.py basic
```

</details>

## Contribuer

Veuillez consulter [CONTRIBUTING.md](../../CONTRIBUTING.md) pour les conventions de code, le formatage, les tests et les traductions.

<a id="based-on-plezy"></a>
## Basé sur Plezy & Remerciements

TTPlay est un fork dérivé indépendant basé sur **[Plezy](https://github.com/edde746/plezy)**, disposant de son propre nom, de ses icônes, de son schéma d'URL (`ttplay://`), de son serveur auto-hébergé et de sa propre chaîne de publication. TTPlay est développé et maintenu indépendamment, sans affiliation ni approbation officielle du projet Plezy d'origine.

Nous remercions chaleureusement les projets et écosystèmes open source suivants :

- [Plezy](https://github.com/edde746/plezy) — Projet amont d'origine
- [Flutter](https://flutter.dev) — Framework UI et moteur de rendu multiplateforme
- [mpv](https://mpv.io), [ExoPlayer](https://developer.android.com/media/media3/exoplayer) et [libass-android](https://github.com/peerless2012/libass-android) — Moteurs de lecture et rendu de sous-titres
- [Anime4K](https://github.com/bloc97/Anime4K) & [ArtCNN](https://github.com/Artoriuz/ArtCNN) — Shaders GLSL de super-résolution temps réel
- [Plex](https://www.plex.tv), [Jellyfin](https://jellyfin.org) et [Emby](https://emby.media) — Écosystèmes de serveurs multimédias

## Licence

TTPlay est un logiciel libre distribué sous licence **[GNU General Public License v3.0 (GPL-3.0)](../../LICENSE)**. Cette licence s'applique uniquement au code source et n'accorde aucun droit sur le nom ou les logos Plezy d'origine ; toute redistribution doit respecter à la fois la licence GPL-3.0 et [TRADEMARKS.md](../../TRADEMARKS.md).
