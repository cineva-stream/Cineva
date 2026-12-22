# Cineva v1.2.5 — Release Notes 🎬

**Cineva v1.2.5 (Build 26)** introduces a full **Light Theme** (*Warm Alabaster Editorial*) with adaptive branding and bright Cineva amber accents, **Cineva Story** interactive recap with remastered ambient audio, **Minimalist Cross-Season Auto-Next Episode (45s)**, **Crowd-Sourced Skip Intro & Next Episode Timing via Supabase**, **End-to-End Encrypted (E2EE) Watch Party Chat**, **Watchlist Local Release Reminders**, **Realtime Announcements, Maintenance Mode & Remote Provider Controls**, an **Offline Poster Grid Redesign**, and a **Realtime 0.5-Star Rating Prompt**.

---

## Key Features & Enhancements (v1.2.5)

### 1. Full Light Theme (*Warm Alabaster Editorial*) & Adaptive Branding
* **Consistent Light Theme Across Every Screen**:
  * Added **Dark** (default), **Light**, and **System Default** theme options in **Settings → App Theme** with instant reactive switching and Hive persistence.
  * Adapted all screens, bottom sheets, dialogs, search & platform catalogs, Movie/TV detail views (mobile & desktop), Airing Calendar active date cards, Watch History thumbnails, Downloads (in-progress & completed), Edit Profile, Onboarding flow, Watch Statistics / Cineva Story CTA, YouTube Hub, Live TV player, and all 12 Movie/TV player right side panels (`Settings`, `Quality`, `Audio`, `Subtitle`, `Server`, `Speed`, `Info`, `Watch Party`, `Rating`, `Next Episode Timing`, `Skip Intro Timing`).
  * Unified bottom sheet presentation over the bottom navigation bar (`useRootNavigator: true`), fixed status bar / notch shadow handling across Android API 28+, and brightened the Light Theme Cineva Amber accent to `#F59E0B` (`#FBBF24` highlight) to match the brand logo.
* **Adaptive Light Logo & 3-Language Dev Warning Modal**:
  * `SplashScreen` (intro & onboarding language phase) and `AdaptiveNavRail` sidebar (Tablet/Desktop/TV) automatically switch to `logo_cineva_light.png` in light mode.
  * Added a 3-language (**Indonesian**, **English**, **Hindi**) warning popup when entering Light Theme (either directly or via System Default while the device is in light mode) with a quick link to **Share Your Thoughts**.

### 2. Cineva Story & Offline Download Poster Grid Redesign
* **Interactive Cineva Story (Wrapped-Style Recap)**:
  * Animated Story recap (`This Month`, `Last Month`, `This Year`, `All Time`) with activity tracking, shareable cards, remote event banner configuration, and remastered ambient soundtrack powered by `libmpv`.
* **Home-Style Offline Poster Grid & Series Detail**:
  * Redesigned the **Downloads → Completed** tab into a clean 2:3 poster grid with offline artwork caching, category filters, and a dedicated **Offline Series Detail** screen while remaining backward-compatible with existing downloads.
* **Realtime 0.5-Star Rating & Suggestion Prompt**:
  * Added a live Firebase RTDB listener displaying a 0.5-increment star rating & suggestion modal — rendered as a bottom sheet on browsing screens and a smooth video-shrinking right side panel inside `PlayerScreen` with zero overlap.

### 3. Auto-Next Episode (45s), Skip Intro & Supabase Community Timing
* **Minimalist Cross-Season Auto-Next Episode Card**:
  * Raised the default Auto-Next trigger window from 30s to **45s** with reliable EOF handling for offline downloads (including cross-season transitions such as `S1 E22 → S2 E1`) and TMDB season episode counts for online streaming.
  * Simplified the card to a clean dark/adaptive floating card with direct thumbnail tap to play next and a close (`×`) button to cancel.
* **Crowd-Sourced Next Episode & Skip Intro Database (Supabase Publishable Key)**:
  * Integrated zero-hardcode Supabase REST + RPC support (`SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`) with strict RLS and median consensus functions (`submit_next_episode_timing`, `submit_skip_intro_timing`).
  * Added a **Skip Intro** toggle in Settings (default **Off**, default `+1 min` jump when enabled without community data) supporting both **1-tap Mark End Only** (e.g. `00:00 → 03:12`) and full cold-open start/end ranges for Movies and TV Series.

### 4. Watch Party E2EE, Local Release Reminders & Remote Controls
* **End-to-End Encrypted (E2EE) Watch Party Chat**:
  * Secured Watch Party messages with **ECDH P-256 + AES-256-GCM** so zero plaintext is stored in Firebase RTDB, paired with a clear encryption lock indicator in Host and Guest chat panels.
* **Local Watchlist Release Reminders (Android & Windows)**:
  * Added a **Watchlist Release Reminders** toggle in Settings with an Android `WorkManager` background worker (`ReleaseReminderWorker.kt`) featuring the transparent Cineva notification icon and deep-linking, plus an in-app release banner on Windows Home.
* **Realtime Announcements, Maintenance Mode & Provider Control**:
  * Added Firebase RTDB listeners for **Info Announcements** (1× per ID, HTTPS-validated CTA, ID/EN/HI auto-translation), **Maintenance Lock Screen**, **Provider Kill-Switch & Priority**, optional **Scraper API URL override**, and anonymous server health telemetry.

---

## Previous Releases

### Cineva v1.2.4
* **Always On Display**: Native zero-dependency screen wake-lock toggle (default **Off**) for active downloads and all video players.
* **Offline Download Engine & Zero-Reset Playback**: RFC 8216 `#EXT-X-BYTERANGE` VOD playlists with automatic legacy indexing, mid-download healthy-provider failover, and synced backup CC/SDH subtitles.
* **3-Zone Double-Tap Controls & Live Tutorial**: Intuitive mobile double-tap zones (`-10s` / `Play/Pause` / `+10s`), Windows keyboard controls, and minimalist 3-language live tutorial.
* **99%–100% Exact Stream Size Estimator & Clean Seekbar Preview**: 4-tier exact stream size estimator, minimalist download modals, and real-time frame + timestamp seekbar preview.
* **YouTube Hub Stall-Free Playback**: Upgraded InnerTube extraction (`VISIONOS` client + `YouTubeChunkedStreamProxy`) and locked manual quality selection.

### Cineva v1.2.3
* **Ad-Free YouTube Hub & Curated FYP Discovery**: Built-in YouTube Hub with FYP feed, 5-second inline autoplay, 85+ language native Voice Search, background media notification, deduplicated quality selector, and PiP Mini-Player.
* **Full-App *Graphite Screening Room* Redesign & Edge-to-Edge**: Unified typography (`Plus Jakarta Sans` + `JetBrains Mono`) and Android SDK 35+ edge-to-edge support across all 34 screens.
* **Movie & TV Series Multi-Audio & Dubbing Discovery**: Preserved embedded HLS multi-audio renditions and background cross-provider dubbing discovery.

### Cineva v1.2.2
* **Real-Time EPG Football Match Detection & Tournament Modal**: Cross-verified live XMLTV EPG schedules against ESPN Soccer Scoreboard.
* **Live TV DASH-to-HLS fMP4 Bridge & 75 Verified Channels**: In-app loopback proxy for dynamic DASH MPD channels with multi-URL failover.
* **Vidio, WeTV & Viu Catalogs & Content-Preference Prioritization**: Expanded Browse by Platform to 11 streaming platforms.
* **Local Auto Backup, Scene Bookmarks & Quote Card Studio**: Account-free scheduled backups, timestamped scene bookmarks, two-row poster deep-link sharing, Watch Party `1.05x` catch-up, Mandatory Update guard, Content Preference screen, and trilingual Release Notes timeline.

---

## Release Information

* **App Version**: 1.2.5
* **Build Number**: 26
* **Supported Platforms**: Android 5.0 (API 21)+ (Smartphones, Tablets & Android TV / Google TV), Windows 10/11 (64-bit)
* **Release Assets**:
  * `Cineva_setup_v1.2.5.exe` (Official Windows Desktop Installer)
  * `Cineva_v1.2.5-android-tv.apk` (Dedicated Android TV & Smart TV Build — **Recommended for TV**)
  * `Cineva_v1.2.5-arm64-v8a.apk` (Modern 64-bit Android Phones & Tablets)
  * `Cineva_v1.2.5-armeabi-v7a.apk` (Legacy 32-bit Android Devices)
  * `Cineva_v1.2.5-x86_64.apk` (PC Emulators & x86_64 Android Devices)
  * `Cineva_v1.2.5.apk` (Universal APK — All CPU Architectures)
