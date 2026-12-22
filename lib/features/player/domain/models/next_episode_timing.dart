/// Aggregated community timing for when the Next Episode card should appear
/// before an episode ends for a given TV series (and optional season).
class NextEpisodeTiming {
  final int tmdbId;
  final int seasonNumber;
  final String seriesTitle;
  final int secondsBeforeEnd;
  final int votesCount;
  final DateTime? updatedAt;

  const NextEpisodeTiming({
    required this.tmdbId,
    this.seasonNumber = 0,
    this.seriesTitle = '',
    required this.secondsBeforeEnd,
    this.votesCount = 1,
    this.updatedAt,
  });

  bool get isSeasonSpecific => seasonNumber > 0;

  Map<String, dynamic> toJson() => {
        'tmdb_id': tmdbId,
        'season_number': seasonNumber,
        'series_title': seriesTitle,
        'seconds_before_end': secondsBeforeEnd,
        'votes_count': votesCount,
        if (updatedAt != null) 'updated_at': updatedAt!.toIso8601String(),
      };

  static NextEpisodeTiming? fromJson(Map<dynamic, dynamic>? raw) {
    if (raw == null) return null;
    final tmdbId = (raw['tmdb_id'] as num?)?.toInt() ?? 0;
    final seconds = (raw['seconds_before_end'] as num?)?.toInt() ?? 0;
    if (tmdbId <= 0 || seconds < 10 || seconds > 300) return null;
    return NextEpisodeTiming(
      tmdbId: tmdbId,
      seasonNumber: (raw['season_number'] as num?)?.toInt() ?? 0,
      seriesTitle: (raw['series_title'] as String? ?? '').trim(),
      secondsBeforeEnd: seconds,
      votesCount: ((raw['votes_count'] as num?)?.toInt() ?? 1).clamp(1, 999999),
      updatedAt: DateTime.tryParse(raw['updated_at']?.toString() ?? ''),
    );
  }
}
