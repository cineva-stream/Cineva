# Cineva v1.2.4 — Release Notes 🎬

**Cineva v1.2.4 (Build 25)** delivers major reliability and playback upgrades across both **Offline Downloads** and **Online Streaming**, introducing **Always On Display** support, **RFC 8216 Byte-Range Offline HLS with Automatic Legacy Indexing**, **Mid-Download Healthy-Provider Failover with Synced Backup Subtitles**, **3-Zone Double-Tap Controls & Interactive 3-Language Tutorial**, **99%–100% Exact Download Size Estimation**, **Stall-Free YouTube Hub Playback**, and a **Unified Pure-Black Minimalist UI**.

---

## Key Features & Enhancements (v1.2.4)

### 1. Always On Display (Keep Screen Awake)
* **Native Zero-Dependency Screen WakeLock**:
  * Added an **Always On Display** toggle (default **Off**) inside **Settings → Playback & Video Quality**, localized across Indonesian, English, and Hindi.
  * Powered natively by Android `WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON` and Windows `SetThreadExecutionState` via a reference-counted `ScreenWakeLockService`.
  * Automatically keeps the display awake during active downloads (`downloading`, `resolving`, `finalizing`) on the **Downloads** screen and throughout all video players (**Movie/TV Player**, **YouTube Player**, and **Live TV Players**) — even while paused — releasing automatically once downloads finish/pause or when exiting the screen.

### 2. Offline Download Engine & Zero-Reset Playback
* **RFC 8216 `#EXT-X-BYTERANGE` VOD Playlists & Instant Finalizing**:
  * Preserves every `#EXTINF` duration and `#EXT-X-DISCONTINUITY` boundary inside an RFC 8216 `#EXT-X-BYTERANGE` VOD playlist over unified `video.ts` / `audio.ts` containers while keeping `< 10ms` instant finalizing, O(1) accurate seeking (forward/backward and progress-bar scrubbing), and rock-solid A/V sync.
  * Added `OfflineTsIndexer` to automatically upgrade already-downloaded legacy `video.ts` / `audio.ts` (MPEG-TS and concatenated fMP4) bundles in a background isolate on first playback, eliminating ~30s–60s video resets to `00:00` on existing offline downloads as well.
* **Automatic Healthy-Provider Failover & Synced Backup Subtitles**:
  * If a primary CDN edge server fails mid-download (e.g. `HTTP 500` or broken placeholder chunks), `VideoDownloadService` automatically probes backup providers (2-segment health verification) and seamlessly completes the download from a healthy server.
  * Automatically re-syncs offline subtitles to match the backup server's video timing — prioritizing the user's primary subtitle language or top `CC`/`SDH`/`Captions` track with automatic translation and generation-guarded atomic `.srt` replacement.
* **99%–100% Exact Stream Size Estimator & Minimalist Download Modals**:
  * Built a 4-tier `ExactStreamSizeEstimator` (Direct HTTP `Content-Length`/`Content-Range`, HLS `#EXT-X-BYTERANGE`, full segment sweep, and stratified duration-weighted probing) for highly accurate real download size reporting.
  * Redesigned **Select Download Quality** and **Select Subtitle** bottom sheets into flat, borderless, single-tone Cineva black lists with smooth hairline dividers and radio selectors.

### 3. Next-Gen Player Controls, A/V Sync Guard & Clean Seekbar Preview
* **3-Zone Double-Tap Controls & Interactive 3-Language Live Tutorial**:
  * Replaced center Play/Pause and ±10s overlay buttons with intuitive **3-zone double-tap** controls on mobile (`-10s` left, `Play/Pause` center, `+10s` right) — fully usable even while player controls are visible — while keeping dedicated keyboard controls (`←`, `Space`, `→`) on Windows.
  * Added a minimalist, smooth **Live Control Tutorial** in Indonesian, English, and Hindi that keeps playback paused while open and includes a final-step **"I understand"** persistence checkbox.
* **Online & Offline HLS A/V Sync Protection**:
  * Aligned `libmpv` demuxer options (`ignore_editlist=1,fflags=+discardcorrupt+genpts`, balanced 30s readahead, `cache-pause-initial=yes`, `video-sync=audio`), debounced synced video-track recovery, and a periodic `avsync` drift monitor so video never jumps back to `00:00` behind audio.
* **Clean Real-Time Seekbar Preview**:
  * Simplified the timeline preview bubble during mobile touch scrubbing and Windows mouse hover to show only the real-time video frame and target timestamp below it.

### 4. YouTube Hub, Live TV & Cloud Sync Fixes
* **Stall-Free YouTube Playback & Locked Manual Quality**:
  * Upgraded YouTube InnerTube extraction to the `VISIONOS` primary client with `YouTubeChunkedStreamProxy` to eliminate ~2-minute / 10 MB PO-token playback stalls, added a 2-color buffered seekbar with zero-reset quality switching, and locked manual quality selection against unwanted auto-downgrades.
* **Live TV, IME & Sync Hardening**:
  * Improved Live TV stream stability & HD quality locking, fixed Android keyboard IME bottom insets, resolved YouTube Search UI edge cases, and hardened `ContentPreference` Google Cloud Sync against stale reverts.

### 5. Pure-Black Minimalist UI & Scroll-Reactive Navigation
* **Smooth Auto-Hide Home Bottom Navigation**:
  * The Home screen bottom navigation bar now smoothly slides down on scroll down and slides back up on scroll up.
* **Unified Pure-Black Theme & Cleaner Visuals**:
  * Unified app backgrounds with pure Cineva black (`#0C0C0D`), removed outer borders from the bottom navigation bar and all bottom sheets, refined Watch Statistics rank titles to natural English milestones (`Newcomer`, `Casual Viewer`, `Film Enthusiast`, `Cinephile`, `Cinema Legend`), and simplified onboarding sign-in buttons into clean border-only actions.

---

## Previous Releases

### Cineva v1.2.3
* **Ad-Free YouTube Hub & Curated FYP Discovery**: Built-in YouTube Hub with FYP feed, 5-second inline autoplay, 85+ language native Voice Search, background media notification (`MediaStyle` + `MediaSessionCompat`), deduplicated descending quality selector, and PiP Mini-Player with timestamp resume.
* **Full-App *Graphite Screening Room* Redesign & Edge-to-Edge**: Unified typography (`Plus Jakarta Sans` + `JetBrains Mono`), calm hover/focus transitions, and Android SDK 35+ edge-to-edge support across all 34 screens.
* **Movie & TV Series Multi-Audio & Dubbing Discovery**: Preserved embedded HLS multi-audio renditions and added background cross-provider dubbing discovery.

### Cineva v1.2.2
* **Real-Time EPG Football Match Detection & Tournament Modal**: Cross-verified live XMLTV EPG schedules against ESPN Soccer Scoreboard with a redesigned tournament matchday modal and live broadcaster mapping.
* **Live TV DASH-to-HLS fMP4 Bridge & 75 Verified Channels**: Built an in-app loopback proxy for dynamic DASH MPD channels alongside 75 curated channels with multi-URL failover and verified official logos.
* **Vidio, WeTV & Viu Catalogs & Content-Preference Prioritization**: Expanded Browse by Platform to 11 streaming platforms with Multi-Source TMDB Aggregation and country/language prioritization.
* **Local Auto Backup, Scene Bookmarks & Quote Card Studio**: Added account-free scheduled backups to `Documents/Cineva`, timestamped scene bookmarks with shareable quote cards, two-row poster deep-link sharing (`0ms` launch), Watch Party `1.05x` micro-speed catch-up, 3-missed-updates Mandatory Update guard, dedicated Content Preference screen, and trilingual Release Notes timeline.

### Cineva v1.2.1
* **Full Trilingual Localization (`id`, `en`, `hi`)**: Complete user interface localization across Indonesian, English, and Hindi (हिन्दी), paired with automatic `en-US` episode metadata enrichment.
* **Personalized *"Because You Watched..."* Recommendations**: Dynamic home screen rails curated from your most recently watched movies and TV series.
* **Cineva Insights & Member Card Studio**: Visual watch-time analytics, genre distribution, and milestone tracking in the Profile tab, complete with shareable ID-style and ATM-style Cineva Member Cards.
* **High-Speed Background Isolate Download Engine**: Offloaded HLS segment fetching, parallel `AES-128-CBC` decryption, and MPEG-TS packet alignment to a dedicated background `Isolate` with instant progressive finalization and a Smart Concurrent Download Queue.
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

* **App Version**: 1.2.4
* **Build Number**: 25
* **Supported Platforms**: Android 5.0 (API 21)+ (Smartphones, Tablets & Android TV / Google TV), Windows 10/11 (64-bit)
* **Release Assets**:
  * `Cineva_setup_v1.2.4.exe` (Official Windows Desktop Installer)
  * `Cineva_v1.2.4-android-tv.apk` (Dedicated Android TV & Smart TV Build — **Recommended for TV**)
  * `Cineva_v1.2.4-arm64-v8a.apk` (Modern 64-bit Android Phones & Tablets)
  * `Cineva_v1.2.4-armeabi-v7a.apk` (Legacy 32-bit Android Devices)
  * `Cineva_v1.2.4-x86_64.apk` (PC Emulators & x86_64 Android Devices)
  * `Cineva_v1.2.4.apk` (Universal APK — All CPU Architectures)
