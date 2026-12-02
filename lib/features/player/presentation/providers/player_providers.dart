import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/services/torrent_source_service.dart';
import '../../data/services/torrent_stream_service.dart';
import '../../data/services/subtitle_service.dart';
import '../../data/services/subtitle_translator_service.dart';
import '../../data/services/network_quality_service.dart';
import '../../data/services/provider_loader_service.dart';
import '../../data/services/audio_dubbing_discovery_service.dart';
import '../../data/services/smart_stream_service.dart';
import '../../data/models/subtitle_cue.dart';
import '../../data/models/subtitle_style_settings.dart';
import '../../../settings/data/settings_service.dart';

/// Singleton torrent source service provider.
final torrentSourceServiceProvider = Provider<TorrentSourceService>((ref) {
  final service = TorrentSourceService();
  ref.onDispose(() => service.dispose());
  return service;
});

/// Singleton torrent streaming engine provider.
final torrentStreamServiceProvider = Provider<TorrentStreamService>((ref) {
  final service = TorrentStreamService();
  ref.onDispose(() => service.dispose());
  return service;
});

/// Singleton subtitle service provider.
final subtitleServiceProvider = Provider<SubtitleService>((ref) {
  final service = SubtitleService();
  ref.onDispose(() => service.dispose());
  return service;
});

/// Singleton subtitle translator service provider.
final subtitleTranslatorServiceProvider = Provider<SubtitleTranslatorService>((ref) {
  final service = SubtitleTranslatorService();
  ref.onDispose(() => service.dispose());
  return service;
});

/// Singleton network quality & auto source selector service provider.
final networkQualityServiceProvider = Provider<NetworkQualityService>((ref) {
  return NetworkQualityService();
});

/// Singleton provider loader service provider.
final providerLoaderServiceProvider = Provider<ProviderLoaderService>((ref) {
  return ProviderLoaderService();
});

/// Singleton audio dubbing & multi-audio discovery service provider.
final audioDubbingDiscoveryServiceProvider =
    Provider<AudioDubbingDiscoveryService>((ref) {
      final loader = ref.watch(providerLoaderServiceProvider);
      return AudioDubbingDiscoveryService(providerLoader: loader);
    });

/// Fetches available streaming servers (Direct HLS providers + Fallback Web servers).
final streamServersProvider = FutureProvider<List<SmartStreamServer>>((ref) async {
  final loader = ref.watch(providerLoaderServiceProvider);
  final providers = await loader.getAvailableProviders();
  return SmartStreamService.buildCombinedServers(providers);
});

/// Fetches available torrent sources for a given IMDb ID.
final torrentSourcesProvider = FutureProvider.family<List<TorrentSource>, String>((ref, imdbId) async {
  final service = ref.watch(torrentSourceServiceProvider);
  return service.searchByImdbId(imdbId);
});

/// Fetches stream/torrent sources for a movie or TV episode.
final streamSourcesProvider = FutureProvider.family<List<TorrentSource>, ({String imdbId, int? season, int? episode})>((ref, params) async {
  final service = ref.watch(torrentSourceServiceProvider);
  return service.searchByImdbId(
    params.imdbId,
    season: params.season,
    episode: params.episode,
  );
});

/// Fetches subtitles for a given IMDb ID with optional language, season, and episode.
final subtitlesProvider = FutureProvider.family<List<SubtitleInfo>, ({String imdbId, String? language, int? season, int? episode})>((ref, params) async {
  final service = ref.watch(subtitleServiceProvider);
  return service.searchByImdbId(
    params.imdbId,
    language: params.language,
    seasonNumber: params.season,
    episodeNumber: params.episode,
  );
});

/// State notifier for subtitle styling, positioning, and timing synchronization.
class SubtitleStyleNotifier extends StateNotifier<SubtitleStyleSettings> {
  SubtitleStyleNotifier() : super(SubtitleStyleSettings.fromSettings());

  void reloadFromSettings() {
    state = state.copyWith(
      fontSize: SettingsService.getSubtitleFontSizePoints(),
      backgroundOpacity: SettingsService.getSubtitleBackgroundOpacity(),
      strokeWidth: SettingsService.getSubtitleStrokeWidth(),
      bottomOffset: SettingsService.getSubtitleBottomOffset(),
      textColor: Color(SettingsService.getSubtitleTextColorValue()),
    );
  }

  void updateStrokeWidth(double width) {
    state = state.copyWith(strokeWidth: width);
    try {
      SettingsService.setSubtitleStrokeWidth(width);
    } catch (_) {}
  }

  void updateFontSize(double size) {
    state = state.copyWith(fontSize: size);
    try {
      if (size <= 17.0) {
        SettingsService.setSubtitleFontSize('Kecil');
      } else if (size >= 23.0) {
        SettingsService.setSubtitleFontSize('Besar');
      } else {
        SettingsService.setSubtitleFontSize('Sedang');
      }
    } catch (_) {}
  }

  void updateTextColor(dynamic color) {
    final colorObj = color is Color ? color : Color(color as int);
    state = state.copyWith(textColor: colorObj);
    try {
      SettingsService.setSubtitleTextColorValue(colorObj.toARGB32());
    } catch (_) {}
  }

  void updateBottomOffset(double offset) {
    state = state.copyWith(bottomOffset: offset);
    try {
      SettingsService.setSubtitleBottomOffset(offset);
    } catch (_) {}
  }

  void updateBackgroundOpacity(double opacity) {
    state = state.copyWith(backgroundOpacity: opacity);
    try {
      if (opacity <= 0.15) {
        SettingsService.setSubtitleBackground('Transparan');
      } else if (opacity >= 0.8) {
        SettingsService.setSubtitleBackground('Hitam Pekat');
      } else {
        SettingsService.setSubtitleBackground('Semi-Transparan');
      }
    } catch (_) {}
  }

  void adjustSyncOffset(int deltaMs) {
    state = state.copyWith(syncOffsetMs: state.syncOffsetMs + deltaMs);
  }

  void resetSyncOffset() {
    state = state.copyWith(syncOffsetMs: 0);
  }

  void resetAppearance() {
    updateFontSize(20.0);
    updateTextColor(Colors.white);
    updateBackgroundOpacity(0.0);
    updateStrokeWidth(2.5);
    updateBottomOffset(32.0);
  }
}

final subtitleStyleProvider = StateNotifierProvider<SubtitleStyleNotifier, SubtitleStyleSettings>((ref) {
  return SubtitleStyleNotifier();
});

/// Currently active subtitle cues list loaded in the player.
final activeSubtitleCuesProvider = StateProvider<List<SubtitleCue>>((ref) => []);
