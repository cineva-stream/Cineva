import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

/// Soft offline ambient background music controller for Cineva Story.
///
/// Plays the bundled `assets/audio/cineva_story_ambient.mp3` in a seamless loop
/// via `media_kit` configured in audio-only mode (`vid=no`, `vo=null`,
/// `loop-file=inf`), supports instant mute/unmute, pause/resume while holding
/// a slide or backgrounding the app, and fails silently in headless tests.
class StoryAudioController {
  static const String assetPath = 'assets/audio/cineva_story_ambient.mp3';
  static const String _cacheFileName = 'cineva_story_ambient_v2.mp3';

  /// Effective libmpv volume (cubic loudness curve: 85.0 ≈ -4.2 dB — warm and
  /// clearly audible on both phone speakers and desktop without overpowering).
  static const double defaultVolume = 85.0;

  Player? _player;
  bool _isMuted = false;
  bool _isPausedByUser = false;
  bool _isDisposed = false;
  bool _initialized = false;

  bool get isMuted => _isMuted;

  Future<void> initAndPlay() async {
    if (_isDisposed || _initialized) return;
    _initialized = true;

    try {
      final localFile = await _extractAssetToTempFile();
      if (localFile == null || _isDisposed) return;

      final player = Player(
        configuration: const PlayerConfiguration(
          bufferSize: 4 * 1024 * 1024,
        ),
      );
      _player = player;

      // Configure libmpv strictly for audio-only looped playback (no VideoController needed)
      try {
        final dynamic native = player.platform;
        await native.setProperty('vid', 'no');
        await native.setProperty('vo', 'null');
        await native.setProperty('loop-file', 'inf');
      } catch (e) {
        debugPrint('[StoryAudioController] Native property hint skipped: $e');
      }

      if (_isDisposed) {
        await player.dispose();
        _player = null;
        return;
      }

      final uriString = Uri.file(localFile.path).toString();
      await player.open(
        Media(uriString),
        play: !_isPausedByUser,
      );
      await player.setPlaylistMode(PlaylistMode.single);
      await player.setVolume(_isMuted ? 0.0 : defaultVolume);

      if (!_isPausedByUser && !_isDisposed) {
        await player.play();
      }
    } catch (e) {
      // Safe no-op in headless test environments or unsupported audio devices
      debugPrint('[StoryAudioController] Ambient audio unavailable: $e');
    }
  }

  Future<File?> _extractAssetToTempFile() async {
    try {
      final tempDir = await getTemporaryDirectory();
      final outFile = File('${tempDir.path}/$_cacheFileName');
      if (await outFile.exists() && await outFile.length() > 10000) {
        return outFile;
      }
      final data = await rootBundle.load(assetPath);
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      final tmpFile = File('${outFile.path}.tmp');
      await tmpFile.writeAsBytes(bytes, flush: true);
      if (await outFile.exists()) {
        await outFile.delete();
      }
      return await tmpFile.rename(outFile.path);
    } catch (e) {
      debugPrint('[StoryAudioController] Failed to extract audio asset: $e');
      return null;
    }
  }

  Future<void> toggleMute() async {
    _isMuted = !_isMuted;
    try {
      await _player?.setVolume(_isMuted ? 0.0 : defaultVolume);
    } catch (_) {}
  }

  Future<void> setPaused(bool paused) async {
    _isPausedByUser = paused;
    try {
      if (paused) {
        await _player?.pause();
      } else {
        await _player?.play();
      }
    } catch (_) {}
  }

  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    final p = _player;
    _player = null;
    try {
      await p?.stop();
      await p?.dispose();
    } catch (_) {}
  }
}
