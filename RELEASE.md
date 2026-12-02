# Cineva v1.2.3 — Release Notes 🎬

**Cineva v1.2.3 (Build 24)** introduces the built-in **Ad-Free YouTube Hub** with **Multi-Language Voice Search (85+ world languages)**, **Native Background Media Notification**, **Distraction-Free Fullscreen & Deduplicated Quality Sorting**, **PiP Mini-Player with Playback Resume**, and **Movie & TV Series Multi-Audio / Dubbing Discovery**, alongside a **Full-App Modern UI Redesign (*Graphite Screening Room*)** and **App-Wide Immersive Edge-to-Edge** across all 34 screens, modals, and bottom sheets on Android Mobile, Tablet, Windows Desktop, and Android TV.

---

## Key Features & Enhancements (v1.2.3)

### 1. Ad-Free YouTube Hub & Curated FYP Discovery Feed
* **True FYP Home Feed & 5-Second Dwell Inline Autoplay**:
  * Upgraded YouTube InnerTube feed extraction (`lockupViewModel` support and smart duration filtering `<= 45 min`) so the Home feed delivers a rich, diverse **For You (FYP)** video stream instead of sparse multi-hour uploads.
  * Resting on a video card for 5 seconds automatically triggers muted, ad-free inline preview playback with quick **Mute/Unmute**, **CC**, and progress scrubber controls.
* **Multi-Language Voice Search (85+ World Languages)**:
  * Wired the Search microphone button directly to native Android speech recognition (`MethodChannel` supporting `RecognizerIntent` + `SpeechRecognizer`) and Windows SAPI speech input, supporting automatic device language detection plus 85+ selectable languages worldwide.

### 2. YouTube Player Controls, Background Media Notification & Multi-Device Ergonomics
* **Real Channel Display Names & Bot-ID Filtering**:
  * Updated YouTube metadata parsing to always display the channel's real human-readable name instead of `@handle` usernames or raw `/channel/UC...` bot-like channel IDs across Home, Related Videos, Search, and Player views.
* **Deduplicated & Descending Quality Selector**:
  * Normalized and deduplicated YouTube video quality streams (preventing duplicate resolutions such as repeated `360p` entries) and strictly sorted available qualities from highest resolution at the top (`2160p`/`1080p`) to lowest at the bottom.
* **Distraction-Free Fullscreen Controls (5-Second Auto-Hide)**:
  * Hid the persistent bottom progress seekbar during fullscreen playback so the frame remains unobstructed; tapping reveals the standard YouTube-style overlay with seekbar and action controls, automatically hiding again after 5 seconds.
* **Native Android Background Media Notification**:
  * Added a music-style native Android media playback notification (`MediaStyle` + `MediaSessionCompat` foreground service with Play/Pause and Close controls, safeguarded by R8/ProGuard keep rules) whenever a YouTube video continues playing in the background.
* **Clean Player HUD & Adaptive Settings Panel**:
  * Removed redundant clutter badges from the player surface and added a dedicated **Settings** icon that opens a **right-side panel in Fullscreen** and a **bottom sheet in Vertical/Portrait mode**, offering quick control over **Video Quality**, **Playback Speed (`0.25x`–`2.0x`)**, and native **YouTube Closed Captions (CC)**.
* **Curved-Screen Safe Fullscreen Seekbar & Channel Avatars**:
  * Applied horizontal display-cutout and safe-area insets to the fullscreen progress bar so scrubbing at the start and end of the timeline is never obstructed by curved mobile display edges.
  * Fixed missing channel profile avatars in the vertical related-videos feed on mobile.
* **PiP Mini-Player with Accurate Position Preservation**:
  * Pressing the top-left chevron-down button now minimizes the active YouTube stream into a floating **Picture-in-Picture (PiP) Mini-Player** instead of closing playback, allowing uninterrupted watching while browsing or searching.
  * Fixed a bug where re-expanding from PiP reset playback back to `0:00`—video streams now seamlessly resume from the exact current timestamp.
* **Mobile Portrait Lock & Responsive Tablet/Windows Layouts**:
  * Locked all YouTube Hub pages to portrait orientation on mobile smartphones while allowing landscape automatically when entering fullscreen video playback, and refined responsive split-pane layouts for Tablets and Windows Desktop.

### 3. Full-App UI Redesign — *Graphite Screening Room* (All 34 Screens)
* **Matte Graphite Surface Ramp & Quiet Visual Hierarchy**:
  * Redesigned all 34 screens, modals, and bottom sheets around a cohesive **Graphite Screening Room** palette (`#0C0C0D` chrome rail, `#111113` canvas, `#18181B` surface, `#1D1D20` variant, `#232327` elevated) with subtle `1px` hairlines (`8%`) and a single restrained **Tungsten Amber (`#F59E0B`)** accent dot.
  * Eliminated colored glow shadows, ambient radial blobs, hue-to-hue chrome gradients, decorative sparkle icons, and stacked uppercase badge clutter across Home, Hero Billboard, Detail pages, Airing Calendar, Downloads, Insights, Updater, Watch Party, Settings, and Players.
* **Unified Typography, Tabular Metrics & Motion System**:
  * Standardized interface typography onto **`Plus Jakarta Sans`** (`w400`–`w600` max) paired with **`JetBrains Mono`** tabular figures (`tnum`) for all ratings, timestamps, file sizes, years, and counts.
  * Replaced jumpy desktop hover scaling (`1.06x`–`1.08x`) in `TvFocusable` with calm hairline hover highlights (`140ms`) and crisp `1.5px` keyboard/D-Pad focus rings on a unified easing curve (`Cubic(0.22, 1, 0.36, 1)`).
  * Refined interface copy across all 3 supported languages (**Indonesian, English, and Hindi**) to be clear and direct.

### 4. App-Wide Immersive Edge-to-Edge & Flush Navigation Shell
* **End-to-End Edge-to-Edge Support (Android SDK 35+)**:
  * Added a centralized `CinevaEdgeToEdge` utility (`StatusBarProtection`, `scrollBottomPadding`, `shellScrollBottomPadding`, `imeBottomPadding`, `horizontalSafePadding`), root `AnnotatedRegion<SystemUiOverlayStyle>`, and dark launch/normal Android window themes (`#111113`) with `compileSdk`/`targetSdk >= 35`.
  * Converted all scrollable screens to `SafeArea(bottom: false)` with proper bottom `contentPadding` so lists scroll cleanly behind transparent navigation bars without clipping or IME keyboard double-padding.
* **Pixel-Snapped Flush Mobile Bottom Navigation Bar**:
  * Resolved a sub-pixel gap beneath the mobile bottom navigation bar where long scrolling pages could peek through as a thin line on fractional-DPR Android screens by docking the opaque `chromeRail` bar flush to physical pixel boundaries.

### 5. Movie & TV Series Multi-Audio & Dubbing Discovery
* **Embedded HLS Multi-Audio Preservation & Cross-Provider Dubbing Search**:
  * Preserved master HLS `#EXT-X-MEDIA:TYPE=AUDIO` renditions when selecting video resolutions and added a background multi-provider dubbing discovery engine for Movies and TV Series.
  * Playback always starts with the **Original** audio track and presents all detected stream audio tracks and alternate dubbed audio sources inside **Settings → Audio & Volume** (with instant switching or timestamp-preserving stream switching), fully localized in **Indonesian, English, and Hindi**.

---

## Previous Releases

### Cineva v1.2.2
* **Real-Time EPG Football Match Detection & Tournament Modal**: Cross-verified live XMLTV EPG schedules against ESPN Soccer Scoreboard with a redesigned tournament matchday modal and live broadcaster mapping.
* **Live TV DASH-to-HLS fMP4 Bridge & 75 Verified Channels**: Built an in-app loopback proxy for dynamic DASH MPD channels alongside 75 curated channels with multi-URL failover and verified official logos.
* **Vidio, WeTV & Viu Catalogs & Content-Preference Prioritization**: Expanded Browse by Platform to 11 streaming platforms with Multi-Source TMDB Aggregation and country/language prioritization.
* **Local Auto Backup, Scene Bookmarks & Quote Card Studio**: Added account-free scheduled backups to `Documents/Cineva`, timestamped scene bookmarks with shareable quote cards, two-row poster deep-link sharing (`0ms` launch), Watch Party `1.05x` micro-speed catch-up, 3-missed-updates Mandatory Update guard, dedicated Content Preference screen, and trilingual Release Notes timeline.

### Cineva v1.2.1
* **Full Trilingual Localization (`id`, `en`, `hi`)**: Complete user interface localization across Indonesian, English, and Hindi (हिन्दी), paired with automatic `en-US` episode metadata enrichment.
* **Personalized *"Because You Watched..."* Recommendations**: Dynamic home screen rails curated from your most recently watched movies and TV series.
* **Cineva Insights & Member Card Studio**: Visual watch-time analytics, genre distribution, and milestone tracking in the Profile tab, complete with shareable ID-style and ATM-style Cineva Member Cards.
* **High-Speed Background Isolate Download Engine**: Offloaded HLS segment fetching, 16-worker parallel `AES-128-CBC` decryption, and MPEG-TS packet alignment to a dedicated background `Isolate` with instant (`< 0.5s`) progressive finalization and a Smart Concurrent Download Queue.
* **5 New Regional Catalogs & Unified Smart Filter Bar**: Added **Anime, K-Drama, Indonesian, Hollywood, and Bollywood** home sections with full infinite-scroll *See All* pages, smart *"Coming Soon"* release guards, newest-first search sorting, and official Telegram channel integration (`https://t.me/cineva_platform`).

### Cineva v1.2.0
* **Dynamic Island Watch Party Chat Notifications**: Floating glassmorphic chat preview capsules when the Watch Party side panel is collapsed.
* **16:9 Seekbar Mini Preview & Floating Timecode Delta**: Live video frame previews with precise digital timecodes and seek delta indicators on desktop hover and mobile touch scrubbing.
* **Real-Time Floating Emoji Reaction Particles**: TikTok Live-inspired synchronized emoji streams across all Watch Party participants.
* **4-Digit Watch Party Room PIN & Deep Linking**: Optional 4-digit room security PINs and direct room invitation deep links.
* **Redesigned App Info Screen & Official Package Identity**: Borderless poster mosaic header on the App Info page and package migration to `com.cinevagroup.cinevastream`.

### Cineva v1.1.9
* **Seamless Cross-Device Hand-Off**: Cloud-tracked playback sessions with instant resume notifications at the exact timestamp across devices.
* **Remote Watch Party & Sync Play Engine**: 8-digit room codes, dual-engine cloud relay (Firebase & Cloud Relay), side-panel live chat, and latency-compensated playback sync.
* **Natural Acronym Normalization & Cinematic NLP Subtitle Engine**: Improved period-boundary tokenization (`L.A.P.D.`, `U.S.A.`) and local natural-dialogue post-processing for cinema-grade subtitle translations.
* **Real-Time Cloud Synchronization**: Automatic background cloud sync for Watchlist, Watch History, and user profiles.

### Cineva v1.1.8
* **Responsive Multi-Device Layouts**: Adaptive grids and Side Navigation Rail support for Tablets, Windows Desktop, and Android TV.
* **Complete Android TV D-Pad Remote Navigation**: Dedicated `TvFocusable` focus engine across Search, Detail, Watchlist, History, Downloads, and Video Player controls.
* **Standalone Offline HLS Downloader**: HLS `.m3u8` parser, `AES-128` segment decryption, and standalone MP4 container assembly via `OfflineMp4Builder`.
* **Video Player & Native Android PiP Refinements**: Ergonomic top control bar, clean Back navigation separated from Picture-in-Picture activation, and automatic 1080p/4K subtitle scaling for TV screens.

---

## Release Information

* **App Version**: 1.2.3
* **Build Number**: 24
* **Supported Platforms**: Android 5.0 (API 21)+ (Smartphones, Tablets & Android TV / Google TV), Windows 10/11 (64-bit)
* **Release Assets**:
  * `Cineva_setup_v1.2.3.exe` (Official Windows Desktop Installer)
  * `Cineva_v1.2.3-android-tv.apk` (Dedicated Android TV & Smart TV Build — **Recommended for TV**)
  * `Cineva_v1.2.3-arm64-v8a.apk` (Modern 64-bit Android Phones & Tablets)
  * `Cineva_v1.2.3-armeabi-v7a.apk` (Legacy 32-bit Android Devices)
  * `Cineva_v1.2.3-x86_64.apk` (PC Emulators & x86_64 Android Devices)
  * `Cineva_v1.2.3.apk` (Universal APK — All CPU Architectures)
