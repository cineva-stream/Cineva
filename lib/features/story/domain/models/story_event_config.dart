import '../../../../core/localization/app_language.dart';
import 'cineva_story_models.dart';

/// Represents an active Cineva Story special event banner (either auto-scheduled
/// by local calendar or pushed dynamically from Firebase Realtime Database).
class StoryEventConfig {
  final String eventId;
  final StoryPeriod period;
  final bool isRemoteOverride;
  final String titleId;
  final String subtitleId;
  final String titleEn;
  final String subtitleEn;
  final String titleHi;
  final String subtitleHi;

  const StoryEventConfig({
    required this.eventId,
    required this.period,
    this.isRemoteOverride = false,
    required this.titleId,
    required this.subtitleId,
    required this.titleEn,
    required this.subtitleEn,
    required this.titleHi,
    required this.subtitleHi,
  });

  String localizedTitle(AppLanguage lang) {
    if (lang.isHindi) return titleHi;
    return lang.isIndonesian ? titleId : titleEn;
  }

  String localizedSubtitle(AppLanguage lang) {
    if (lang.isHindi) return subtitleHi;
    return lang.isIndonesian ? subtitleId : subtitleEn;
  }

  static StoryEventConfig? fromRemoteJson(Map<dynamic, dynamic>? raw) {
    if (raw == null) return null;
    final active = raw['active'] == true;
    if (!active) return null;

    final eventId = (raw['eventId'] ?? '').toString().trim();
    if (eventId.isEmpty) return null;

    final period = StoryPeriod.fromKey(raw['period']?.toString());
    final titleEn = (raw['titleEn'] ?? 'Your Cineva Story is Ready!').toString();
    final subtitleEn = (raw['subtitleEn'] ??
            'Relive your favorite movies, searches & watch time.')
        .toString();

    return StoryEventConfig(
      eventId: eventId,
      period: period,
      isRemoteOverride: true,
      titleId: (raw['titleId'] ?? 'Cineva Story-mu Sudah Siap!').toString(),
      subtitleId: (raw['subtitleId'] ??
              'Lihat kembali tontonan, pencarian & durasi favoritmu.')
          .toString(),
      titleEn: titleEn,
      subtitleEn: subtitleEn,
      titleHi: (raw['titleHi'] ?? 'आपकी Cineva स्टोरी तैयार है!').toString(),
      subtitleHi: (raw['subtitleHi'] ??
              'अपनी पसंदीदा फ़िल्में, खोज और कुल समय फिर से देखें।')
          .toString(),
    );
  }
}
