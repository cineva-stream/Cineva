/// Balanced `libmpv` HLS demuxer, buffering, and A/V sync configuration for
/// Cineva's Movie & TV Series player (`PlayerScreen`).
///
/// Prevents the classic HLS multi-rendition bug where aggressive audio readahead
/// (`demuxer-readahead-secs=180`) or mid-stream segment hiccups reset ONLY the
/// video rendition PTS back to `00:00` while audio continues from `~01:00`,
/// forcing `libmpv` to speed up video (~1.25x) to catch up.
class PlayerAvSyncConfig {
  PlayerAvSyncConfig._();

  /// Minimum `|avsync|` drift (in seconds) that indicates a genuine video/audio
  /// timeline split (e.g. broken CDN HLS discontinuity or PTS reset) rather than
  /// normal playback jitter.
  static const double desyncThresholdSeconds = 2.5;

  /// Upper sanity bound to ignore garbage/uninitialized `avsync` readings.
  static const double maxValidDesyncSeconds = 3600.0;

  /// Minimum cooldown between automatic `seek()` A/V resync corrections so the
  /// player can never enter a seek loop.
  static const Duration resyncCooldown = Duration(seconds: 12);

  /// Balanced `libmpv` properties for online HLS & direct HTTP streams:
  /// - 30s readahead (prevents audio from buffering minutes ahead of video)
  /// - `cache-pause=yes` + `cache-pause-initial=yes` (prevents audio running ahead on stalls)
  /// - `initial-audio-sync=yes`, `video-sync=audio`, `autosync=30`, `framedrop=vo`
  /// - `demuxer-lavf-o`: `ignore_editlist=1,fflags=+discardcorrupt+genpts`
  /// - `stream-lavf-o`: automatic seamless HTTP reconnect on transient CDN drops
  static const Map<String, String> onlineHlsMpvProperties = <String, String>{
    'demuxer-lavf-analyzeduration': '2.0',
    'demuxer-lavf-o': 'ignore_editlist=1,fflags=+discardcorrupt+genpts',
    'stream-lavf-o':
        'reconnect=1,reconnect_streamed=1,reconnect_delay_max=5,reconnect_on_network_error=1',
    'cache': 'yes',
    'cache-pause': 'yes',
    'cache-pause-initial': 'yes',
    'cache-pause-wait': '1.5',
    'demuxer-readahead-secs': '30',
    'cache-secs': '30',
    'demuxer-max-bytes': '67108864', // 64 MiB forward cache
    'demuxer-max-back-bytes': '16777216', // 16 MiB backward cache
    'stream-buffer-size': '524288', // 512 KiB stream reads
    'initial-audio-sync': 'yes',
    'video-sync': 'audio',
    'autosync': '30',
    'framedrop': 'vo',
    'hr-seek': 'yes',
    'hr-seek-framedrop': 'yes',
    'network-timeout': '30',
  };

  /// Maps user's preferred quality setting (`'Auto'`, `'1080p'`, `'720p'`, `'480p'`)
  /// to `libmpv`'s `hls-bitrate` option BEFORE `open()` so FFmpeg picks the right
  /// HLS variant immediately instead of switching video renditions mid-playback.
  static String hlsBitrateForQuality(String quality) {
    final normalized = quality.trim().toLowerCase();
    if (normalized == '480p' || normalized == '360p') {
      return '1500000';
    }
    if (normalized == '720p') {
      return '3500000';
    }
    return 'max';
  }

  /// Decides whether an automatic `seek(position)` A/V snap should run to repair
  /// a genuine video/audio timestamp split (e.g. video reset to 00:00 while audio
  /// kept playing at 01:00).
  static bool shouldTriggerAvDesyncResync({
    required double? avSyncSeconds,
    required bool isPlaying,
    required bool isBuffering,
    required bool isSwitchingQuality,
    required bool isSwitchingAudio,
    required bool isScrubbing,
    required Duration position,
    required DateTime? lastResyncAt,
    required DateTime now,
  }) {
    if (avSyncSeconds == null || avSyncSeconds.isNaN || avSyncSeconds.isInfinite) {
      return false;
    }
    if (!isPlaying || isBuffering || isSwitchingQuality || isSwitchingAudio || isScrubbing) {
      return false;
    }
    // Wait until playback is settled past the first 3 seconds
    if (position <= const Duration(seconds: 3)) {
      return false;
    }
    final absDrift = avSyncSeconds.abs();
    if (absDrift < desyncThresholdSeconds || absDrift >= maxValidDesyncSeconds) {
      return false;
    }
    if (lastResyncAt != null && now.difference(lastResyncAt) < resyncCooldown) {
      return false;
    }
    return true;
  }
}
