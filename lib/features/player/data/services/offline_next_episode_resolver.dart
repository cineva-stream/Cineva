import '../../../download/domain/models/download_item.dart';
import '../../domain/models/next_episode_candidate.dart';

/// Resolves the next downloaded episode of a TV series for 100%-offline
/// Auto-Next Episode playback (same season first, then earliest episode in a later season).
class OfflineNextEpisodeResolver {
  OfflineNextEpisodeResolver._();

  static NextEpisodeCandidate? findNextOfflineEpisode({
    required List<DownloadItem> allDownloads,
    required int? tmdbId,
    required String seriesTitle,
    required int currentSeason,
    required int currentEpisode,
  }) {
    final normalizedTitle = seriesTitle.trim().toLowerCase();
    final matching = allDownloads.where((item) {
      if (!item.isCompleted || !item.isTv) return false;
      if (item.seasonNumber == null || item.episodeNumber == null) return false;
      if (tmdbId != null && tmdbId > 0 && item.tmdbId > 0) {
        return item.tmdbId == tmdbId;
      }
      return item.title.trim().toLowerCase() == normalizedTitle;
    }).toList();

    if (matching.isEmpty) return null;

    matching.sort((a, b) {
      final sCmp = (a.seasonNumber ?? 0).compareTo(b.seasonNumber ?? 0);
      if (sCmp != 0) return sCmp;
      return (a.episodeNumber ?? 0).compareTo(b.episodeNumber ?? 0);
    });

    for (final ep in matching) {
      final s = ep.seasonNumber!;
      final e = ep.episodeNumber!;
      final isAfterCurrent =
          s > currentSeason || (s == currentSeason && e > currentEpisode);
      if (isAfterCurrent) {
        return NextEpisodeCandidate(
          season: s,
          episode: e,
          title: (ep.episodeTitle != null && ep.episodeTitle!.trim().isNotEmpty)
              ? ep.episodeTitle!.trim()
              : 'Episode $e',
          stillPath: ep.episodeStillPath ?? ep.backdropPath ?? ep.posterPath,
          localStillPath:
              ep.localStillPath ?? ep.localBackdropPath ?? ep.localPosterPath,
          isOffline: true,
          offlineItem: ep,
        );
      }
    }

    return null;
  }

  /// Resolves the true next episode coordinates `(season, episode)` using TMDB
  /// season episode counts so the last episode of Season N advances to `S(N+1) · E1`
  /// instead of fabricating `SN · E(max+1)`, and returns `null` on the series finale.
  static ({int season, int episode})? resolveOnlineNextCoordinates({
    required int currentSeason,
    required int currentEpisode,
    required Map<int, int> seasonEpisodeCounts,
  }) {
    if (seasonEpisodeCounts.isEmpty) return null;

    final currentCount = seasonEpisodeCounts[currentSeason];
    if (currentCount != null && currentEpisode < currentCount) {
      return (season: currentSeason, episode: currentEpisode + 1);
    }

    final laterSeasons = seasonEpisodeCounts.keys
        .where((s) => s > currentSeason && (seasonEpisodeCounts[s] ?? 0) > 0)
        .toList()
      ..sort();
    if (laterSeasons.isNotEmpty) {
      return (season: laterSeasons.first, episode: 1);
    }

    return null;
  }
}
