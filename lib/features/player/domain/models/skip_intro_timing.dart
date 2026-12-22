/// Aggregated community Skip Intro timing for a Movie or TV series (and optional season).
/// When [introStartSeconds] is 0, Skip Intro appears from the start and jumps
/// straight to [introEndSeconds] (e.g., 03:12 -> 192s).
class SkipIntroTiming {
  final String mediaType; // 'movie' or 'tv'
  final int tmdbId;
  final int seasonNumber;
  final String title;
  final int introStartSeconds;
  final int introEndSeconds;
  final int votesCount;
  final DateTime? updatedAt;

  const SkipIntroTiming({
    required this.mediaType,
    required this.tmdbId,
    this.seasonNumber = 0,
    this.title = '',
    this.introStartSeconds = 0,
    required this.introEndSeconds,
    this.votesCount = 1,
    this.updatedAt,
  });

  bool get isEndOnly => introStartSeconds <= 0;

  Map<String, dynamic> toJson() => {
        'media_type': mediaType,
        'tmdb_id': tmdbId,
        'season_number': seasonNumber,
        'title': title,
        'intro_start_seconds': introStartSeconds,
        'intro_end_seconds': introEndSeconds,
        'votes_count': votesCount,
        if (updatedAt != null) 'updated_at': updatedAt!.toIso8601String(),
      };

  static SkipIntroTiming? fromJson(Map<dynamic, dynamic>? raw) {
    if (raw == null) return null;
    final type = (raw['media_type'] as String? ?? '').trim().toLowerCase();
    final tmdbId = (raw['tmdb_id'] as num?)?.toInt() ?? 0;
    final start = (raw['intro_start_seconds'] as num?)?.toInt() ?? 0;
    final end = (raw['intro_end_seconds'] as num?)?.toInt() ?? 0;
    if ((type != 'movie' && type != 'tv') || tmdbId <= 0) return null;
    if (start < 0 || end < 10 || end > 900 || end <= start) return null;

    return SkipIntroTiming(
      mediaType: type,
      tmdbId: tmdbId,
      seasonNumber: type == 'movie' ? 0 : ((raw['season_number'] as num?)?.toInt() ?? 0),
      title: (raw['title'] as String? ?? '').trim(),
      introStartSeconds: start,
      introEndSeconds: end,
      votesCount: ((raw['votes_count'] as num?)?.toInt() ?? 1).clamp(1, 999999),
      updatedAt: DateTime.tryParse(raw['updated_at']?.toString() ?? ''),
    );
  }
}
