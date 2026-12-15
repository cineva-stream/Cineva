import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

/// Soft offline ambient background music controller for Cineva Story.
///
/// Plays the bundled `assets/audio/cineva_story_ambient.mp3` in a seamless loop
/// at gentle volume via `media_kit`, supports instant mute/unmute, pause/resume
/// while holding a story slide or backgrounding the app, and fails silently in
/// headless unit/widget test environments where native libmpv is absent.
class StoryAudioController {
  static const String assetPath = 'assets/audio/cineva_story_ambient.mp3';
  static const double defaultVolume = 36.0;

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

      final player = Player();
      _player = player;
      await player.setPlaylistMode(PlaylistMode.single);
      await player.setVolume(_isMuted ? 0.0 : defaultVolume);
      await player.open(Media(localFile.path), play: !_isPausedByUser);
    } catch (e) {
      // Safe no-op in headless test environments or unsupported audio devices
      debugPrint('[StoryAudioController] Ambient audio unavailable: $e');
    }
  }

  Future<File?> _extractAssetToTempFile() async {
    try {
      final tempDir = await getTemporaryDirectory();
      final outFile = File('${tempDir.path}/cineva_story_ambient.mp3');
      if (await outFile.exists() && await outFile.length() > 1024) {
        return outFile;
      }
      final data = await rootBundle.load(assetPath);
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      await outFile.writeAsBytes(bytes, flush: true);
      return outFile;
    } catch (_) {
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
