import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Media actions triggered by the user from Android's music-style background
/// playback notification (or lockscreen / Bluetooth media controls).
enum YouTubeMediaNotificationAction {
  play,
  pause,
  togglePlayPause,
  rewind10,
  forward10,
  stop,
}

typedef YouTubeMediaActionHandler =
    void Function(YouTubeMediaNotificationAction action);

/// Bridges Flutter's YouTube player & PiP session with Android's native
/// `YouTubeMediaPlaybackService` (ForegroundService + `MediaStyle` notification).
class YouTubeMediaNotificationService {
  YouTubeMediaNotificationService._() {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  static final YouTubeMediaNotificationService instance =
      YouTubeMediaNotificationService._();

  static const MethodChannel _channel = MethodChannel(
    'com.cinevagroup.cinevastream/youtube_media_notification',
  );

  YouTubeMediaActionHandler? _actionHandler;
  bool _isShowing = false;

  @visibleForTesting
  bool get isShowingForTest => _isShowing;

  @visibleForTesting
  Map<String, dynamic>? lastPayloadForTest;

  bool get _isAndroidRuntime =>
      !kIsWeb &&
      !Platform.environment.containsKey('FLUTTER_TEST') &&
      Platform.isAndroid;

  /// Registers the active callback receiving notification button actions.
  void setActionHandler(YouTubeMediaActionHandler? handler) {
    _actionHandler = handler;
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onMediaAction') {
      final raw = (call.arguments ?? '').toString().trim();
      final action = parseAction(raw);
      if (action != null) {
        _actionHandler?.call(action);
      }
    }
    return null;
  }

  /// Parses a native action string into a typed [YouTubeMediaNotificationAction].
  static YouTubeMediaNotificationAction? parseAction(String raw) {
    switch (raw) {
      case 'play':
        return YouTubeMediaNotificationAction.play;
      case 'pause':
        return YouTubeMediaNotificationAction.pause;
      case 'togglePlayPause':
        return YouTubeMediaNotificationAction.togglePlayPause;
      case 'rewind10':
        return YouTubeMediaNotificationAction.rewind10;
      case 'forward10':
        return YouTubeMediaNotificationAction.forward10;
      case 'stop':
        return YouTubeMediaNotificationAction.stop;
      default:
        return null;
    }
  }

  /// Dispatches an action directly for unit testing.
  @visibleForTesting
  void simulateNativeActionForTest(String rawAction) {
    final action = parseAction(rawAction);
    if (action != null) {
      _actionHandler?.call(action);
    }
  }

  /// Displays or updates Android's music-style media notification for background playback.
  Future<void> showOrUpdate({
    required String title,
    required String channelName,
    String? thumbnailUrl,
    required bool isPlaying,
    Duration position = Duration.zero,
    Duration duration = Duration.zero,
  }) async {
    final payload = <String, dynamic>{
      'title': title.trim().isNotEmpty ? title.trim() : 'YouTube',
      'channelName': channelName.trim().isNotEmpty
          ? channelName.trim()
          : 'YouTube',
      'thumbnailUrl': thumbnailUrl ?? '',
      'isPlaying': isPlaying,
      'positionMs': position.inMilliseconds,
      'durationMs': duration.inMilliseconds,
    };
    _isShowing = true;
    lastPayloadForTest = payload;

    if (!_isAndroidRuntime) return;
    try {
      await _channel.invokeMethod<bool>('showOrUpdate', payload);
    } catch (e) {
      debugPrint('[YouTubeMediaNotificationService] showOrUpdate note: $e');
    }
  }

  /// Dismisses the media notification and stops the background foreground service.
  Future<void> dismiss() async {
    _isShowing = false;
    if (!_isAndroidRuntime) return;
    try {
      await _channel.invokeMethod<bool>('dismiss');
    } catch (e) {
      debugPrint('[YouTubeMediaNotificationService] dismiss note: $e');
    }
  }
}
