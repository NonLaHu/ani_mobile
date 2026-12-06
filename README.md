# ani-mobile 🎬

[![GitHub Release](https://img.shields.io/github/v/release/NonLaHu/ani_mobile?color=blue&style=flat-square)](https://github.com/NonLaHu/ani_mobile/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg?style=flat-square)](LICENSE)
[![Flutter](https://img.shields.io/badge/Flutter-3.3%2B-02569B?logo=flutter&style=flat-square)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.0%2B-0175C2?logo=dart&style=flat-square)](https://dart.dev)

A cross-platform Flutter anime streaming and downloading application.

`ani-mobile` allows anime enthusiasts to search for titles, select episodes, switch between subbed and dubbed audio, and stream high-quality video directly inside the app with custom on-screen player controls, automated fallback recovery, offline downloads, and watch history tracking.

> [!NOTE]
> **DRM Limitation:** `ani-mobile` does not support DRM-protected streams (such as Widevine, PlayReady, or FairPlay); only unencrypted HLS and direct video streams can be played or downloaded.

---

## 📱 Demo

<p align="center">
  <a href="https://github.com/NonLaHu/ani_mobile/raw/main/assets/demo.mp4">
    <img src="assets/demo_preview.gif" alt="ani-mobile demo preview" width="300" style="border-radius: 12px; box-shadow: 0 4px 12px rgba(0,0,0,0.4);" />
  </a>
  <br />
  <sub>▶️ <b>Click preview above to watch or download the full demo video (<a href="https://github.com/NonLaHu/ani_mobile/raw/main/assets/demo.mp4">assets/demo.mp4</a>)</b></sub>
</p>

---

## 🚀 Installation & Quick Start

### 1. Download Pre-Compiled Android APK (Easiest)

Grab the latest release directly from [GitHub Releases](https://github.com/NonLaHu/ani_mobile/releases/latest):

| Package / Architecture | Target Devices | Description |
| :--- | :--- | :--- |
| **`ani_mobile-v1.0.4.apk`** | **All Devices (Universal)** | Universal APK containing all native ABIs. Compatible with any Android 5.0+ device. |
| **`ani_mobile-v1.0.4-arm64-v8a.apk`** | 64-bit ARM | Optimized for modern smartphones and tablets (smaller file size). |
| **`ani_mobile-v1.0.4-armeabi-v7a.apk`** | 32-bit ARM | For legacy or budget 32-bit Android devices. |
| **`ani_mobile-v1.0.4-x86_64.apk`** | 64-bit x86 | Best for Android emulators, ChromeOS, and x86 tablets. |

> [!TIP]
> **Automatic In-App Updates**: `ani-mobile` checks GitHub Releases on startup. When a new version is available, you can view release notes and download/install the update directly within the app in one tap.

---

### 2. Build & Run from Source

#### Prerequisites
- [Flutter SDK](https://docs.flutter.dev/get-started/install) (v3.3.0 or later)
- Android SDK (for Android builds) or Desktop toolchains (for Linux/Windows)

#### Step-by-Step

1. **Clone the repository**:
   ```bash
   git clone https://github.com/NonLaHu/ani_mobile.git
   cd ani_mobile
   ```

2. **Install Flutter dependencies**:
   ```bash
   flutter pub get
   ```

3. **Run unit tests**:
   ```bash
   flutter test
   ```

4. **Launch the application**:
   ```bash
   # On Connected Android Device or Emulator:
   flutter run -d android

   # On Linux Desktop:
   flutter run -d linux

   # On Windows:
   flutter run -d windows
   ```

5. **Build Android Release APK**:
   ```bash
   # Universal release APK:
   flutter build apk --release

   # Or generate split per-ABI APKs (smaller file sizes):
   flutter build apk --split-per-abi --release
   ```
   Generated binaries are output to `build/app/outputs/flutter-apk/`.

---

### 🔧 Platform-Specific Setup for `media_kit`

`media_kit` uses native `mpv` under the hood. Depending on your operating system, ensure the required native dependencies are present:

#### 🐧 Linux
On Ubuntu / Debian:
```bash
sudo apt update
sudo apt install -y libmpv-dev mpv libgtk-3-dev
```
On Arch Linux:
```bash
sudo pacman -S mpv gtk3
```

#### 🤖 Android
Configured out of the box in `android/`:
- `minSdkVersion 21` in `android/app/build.gradle.kts`.
- Permissions (`INTERNET`, `ACCESS_NETWORK_STATE`, `REQUEST_INSTALL_PACKAGES`) and `hardwareAccelerated="true"` in `AndroidManifest.xml`.

#### 🍎 iOS / macOS
Ensure arbitrary loads are permitted in `ios/Runner/Info.plist` to stream from diverse anime CDNs:
```xml
<key>NSAppTransportSecurity</key>
<dict>
    <key>NSAllowsArbitraryLoads</key>
    <true/>
</dict>
```

#### 🪟 Windows
Windows builds automatically link with `media_kit_libs_video` pre-compiled DLLs. Ensure the Visual Studio C++ desktop development workload is installed.

---

## 🌟 Key Features

- **Fast & Clean UX**: Minimalist, fast, and media-focused workflow in a modern GUI.
- **Hardware-Accelerated MPV Playback**: Powered by `media_kit` (using `libmpv` under the hood), supporting high-performance HLS multi-bitrate streaming (`.m3u8`) and direct MP4 playback.
- **Custom HTTP Header Injection**: Native injection of required `Referer`, `User-Agent`, and `Origin` headers into both `Dio` HTTP network requests and `media_kit` `Media` streaming instances to prevent CDN 403 Forbidden errors.
- **Automatic Stream Fallback & Error Recovery**: If a video source link fails, times out, or is blocked, the player automatically catches the error and falls back to the next available quality or backup server without interrupting playback.
- **Quick Skip Intro (+85s)**: One-tap button to instantly leap past anime opening themes (defaulting to the standard 85-second anime opening window or custom scraped timestamps).
- **Sub / Dub Catalog Switching**: Quick toggle between Japanese Subtitled and English Dubbed episode releases.
- **Watch History & Progress Resume**: Persists playback position and completed episodes locally using `shared_preferences` with a "Continue Watching" carousel on the home screen.
- **Modern Dark-Mode Material 3 UI**: Clean OLED-friendly obsidian & slate theme with electric violet and cyan accents tailored for late-night viewing.
- **Dynamic Remote Scraping Rules (`scraping_logic.json`)**: Scraping domains, endpoints, CSS selectors, regexes, and deobfuscation keys are hosted in [`scraping_logic.json`](scraping_logic.json) on GitHub rather than hardcoded in the app binary. The app gracefully syncs rules once per day (with local offline caching and a manual refresh button in Settings), allowing instant provider fixes without releasing a new APK.
- **Background-Friendly Android Downloads**: Uses a native Android `dataSync` Foreground Service (`DownloadForegroundService`) with CPU WakeLock, WiFi Lock, per-segment automatic retries, and resumable state persistence so downloads keep running reliably even when you minimize the app or lock your screen.
- **Multi-Provider Architecture**: Modular scraper architecture supporting primary streaming providers, fallback providers, and test providers.

---

## 🏗️ Project Architecture

The repository decouples remote scraping configuration (`scraping_logic.json`), scraping engines, background download handling, state management, and UI:

```
ani_mobile/
├── scraping_logic.json                # Remote scraping rules synced daily from GitHub
├── version.json                       # Remote app release metadata for in-app updates
├── android/.../DownloadForegroundService.kt # Native Android dataSync foreground service
└── lib/
    ├── main.dart                      # App entrypoint & MediaKit initialization
    ├── models/
    │   ├── anime.dart                 # Anime title, synopsis, genres, and metadata
    │   ├── episode.dart               # Episode numbers, titles, dub/sub flags
    │   ├── scraping_config.dart       # Strongly-typed model parsed from scraping_logic.json
    │   ├── video_source.dart          # Stream URLs, qualities, HTTP headers, & bundles
    │   └── watch_history.dart         # Resume timestamps & playback progress
    ├── services/
    │   ├── download/
    │   │   ├── background_download_service.dart # Android foreground service bridge
    │   │   └── download_service.dart  # Resumable HLS & direct video downloader with retries
    │   └── scraper/
    │       ├── anime_scraper_service.dart       # Abstract scraper interface
    │       ├── base_scraper.dart      # Dio networking, regex extraction, & HTML helpers
    │       ├── scraping_rules_service.dart      # Daily graceful GitHub sync + local cache
    │       ├── hianime_scraper_service.dart     # Primary provider engine (JSON-driven)
    │       ├── live_scraper_service.dart        # Secondary provider engine (JSON-driven)
    │       ├── demo_scraper_service.dart        # Provider 3 test streams
    │       └── scraper_factory.dart   # Factory for toggling scraper engines
    ├── providers/
    │   ├── scraping_rules_provider.dart # Reactive remote rules sync state
    │   ├── scraper_provider.dart      # Scraper engine selector provider
    │   ├── search_provider.dart       # Query state, search results, & search history
    │   ├── anime_details_provider.dart # Anime details, sub/dub toggle, & episode lists
    │   ├── player_provider.dart       # Active episode, stream sources, & fallback logic
    │   ├── download_provider.dart     # Download state, background service sync, & persistence
    │   └── watch_history_provider.dart # SharedPreferences watch history persistence
    ├── screens/
    │   ├── home_screen.dart           # Search bar, engine switcher, continue watching, grid
    │   ├── details_screen.dart        # Hero banner, synopsis, sub/dub toggle, episode list/grid
    │   ├── player_screen.dart         # Fullscreen media_kit video player with custom controls
    │   ├── downloads_screen.dart      # Offline downloaded, resumable & active media manager
    │   └── settings_screen.dart       # Theme, rendering, remote rules sync & update controls
    ├── widgets/
    │   ├── anime_card.dart            # Responsive anime poster card with badges
    │   ├── history_card.dart          # Continue watching card with progress indicator
    │   ├── quality_selector_sheet.dart # Modal sheet for switching stream quality & servers
    │   └── custom_video_controls.dart # Seeker, play/pause, +/-10s, next/prev, skip intro
    └── theme/
        └── app_theme.dart             # Dark & light Material 3 theme palette & styling
```

---

## 📦 Tech Stack & Packages

| Package | Version | Purpose |
| :--- | :--- | :--- |
| **`dio`** | `^5.7.0` | High-performance HTTP client with interceptors, timeouts, and custom headers. |
| **`html`** | `^0.15.4` | DOM querying and CSS-selector parsing for scraping anime portals. |
| **`media_kit`** | `^1.1.11` | Cross-platform video player core utilizing `mpv` under the hood. |
| **`media_kit_video`**| `^1.2.5` | Flutter widgets and texture rendering for `media_kit`. |
| **`media_kit_libs_video`** | `^1.0.5` | Platform-specific pre-compiled native `libmpv` binaries. |
| **`flutter_riverpod`** | `^2.6.1` | Reactive state management decoupling business logic from UI. |
| **`shared_preferences`**| `^2.3.2` | Persistent key-value storage for watch history and user preferences. |

---

## 🌐 Custom HTTP Header Injection Details

Many video streaming CDNs reject requests that lack appropriate `Referer` or `User-Agent` headers. `ani-mobile` natively injects custom headers into both Dio and `media_kit`:

### 1. In Scraper Network Requests (`Dio`):
```dart
final headers = buildHeaders(
  referer: 'https://megacloud.tv/embed-2/e-1/?z=',
  userAgent: BaseScraper.defaultUserAgent,
  extra: {'Origin': 'https://megacloud.tv'},
);
```

### 2. In Video Streaming (`media_kit`):
```dart
// Native libmpv header injection
final media = Media(
  source.url,
  httpHeaders: source.headers,
  start: startPosition > Duration.zero ? startPosition : null,
);

_player.open(media, play: true);
```

---

## 🔄 Dynamic Remote Scraping Rules & Contributing

Scraping domains, API endpoints, CSS selectors, regexes, and deobfuscation keys are **not hardcoded** in the Flutter application binary. Instead, `ani-mobile` fetches [`scraping_logic.json`](scraping_logic.json) directly from GitHub:

- **Graceful Daily Sync**: On startup, the app checks if 24 hours have passed since the last sync and quietly refreshes `scraping_logic.json` (with automatic jsDelivr CDN fallback). If GitHub is unreachable, it seamlessly continues using its locally cached rules.
- **Instant Manual Refresh**: Users can tap **Settings → Remote Scraping Rules → Refresh** at any time to pull freshly merged fixes immediately.
- **No App Update Required for Scraper Fixes**: When an upstream provider rotates its domain, changes an HTML selector, or updates an embed regex/XOR key, updating [`scraping_logic.json`](scraping_logic.json) fixes every installed app automatically!

### 🤝 Contributing Scraping Rule Fixes

Want to fix a broken provider or update selectors? You don't even need Flutter installed to contribute a scraping fix:

1. Fork this repository and open [`scraping_logic.json`](scraping_logic.json).
2. Update the affected fields (`base_url`, `endpoints`, CSS selectors, `blob_regex`, `xor_key`, or `not_found_markers`) and bump `rules_version` / `updated_at`.
3. Validate that the JSON is well-formed (and optionally run `flutter test` locally).
4. Open a **Pull Request** describing what broke and how you verified the updated rule.

See [CONTRIBUTING.md](CONTRIBUTING.md) for the full `scraping_logic.json` schema reference and code contribution guidelines.

---

## 💡 Troubleshooting & Playback Tips

- **Provider Not Loading / Broken Search**: Go to **Settings → Remote Scraping Rules → Refresh** to pull the latest [`scraping_logic.json`](scraping_logic.json) from GitHub without waiting for the daily sync.
- **False-Positive "Not Aired Yet" / Stream Unavailable**: If an episode appears unavailable even though it has aired, the third-party embed host may be geo-restricted or blocked by your ISP/network. Enabling a VPN or switching server regions resolves most host blockades.
- **Background Downloads on Android**: `ani-mobile` runs an active `dataSync` Foreground Service with WakeLock & WiFi Lock while downloading. If your device vendor (e.g., Xiaomi/MIUI, Samsung, OnePlus) still kills background tasks aggressively, set **Battery** to **Unrestricted** for `ani-mobile` in Android App Info.
- **Hardware Acceleration**: On Linux systems or devices with specific GPU driver limitations, software rendering can be toggled in `Settings > Video Player Rendering`.

---

## ⚖️ Disclaimer

The developers of `ani-mobile` do not host, store, or distribute any media files; users assume full legal responsibility for how they use this tool and for complying with applicable local laws.

---

## 📜 License

Licensed under the [MIT License](LICENSE).
