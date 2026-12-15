import '../../../../core/localization/app_language.dart';

/// Remote configuration for the live "Rating App & Suggestion" prompt stored
/// in Firebase Realtime Database at `app_config/rating_prompt`.
class RatingPromptConfig {
  final String promptId;
  final bool active;
  final String titleId;
  final String descId;
  final String titleEn;
  final String descEn;
  final String titleHi;
  final String descHi;

  const RatingPromptConfig({
    required this.promptId,
    required this.active,
    required this.titleId,
    required this.descId,
    required this.titleEn,
    required this.descEn,
    required this.titleHi,
    required this.descHi,
  });

  String localizedTitle(AppLanguage lang) {
    if (lang.isHindi) return titleHi;
    return lang.isIndonesian ? titleId : titleEn;
  }

  String localizedDescription(AppLanguage lang) {
    if (lang.isHindi) return descHi;
    return lang.isIndonesian ? descId : descEn;
  }

  static RatingPromptConfig? fromRemoteJson(Map<dynamic, dynamic>? raw) {
    if (raw == null) return null;
    if (raw['active'] != true) return null;

    final promptId = (raw['promptId'] ?? '').toString().trim();
    if (promptId.isEmpty) return null;

    final titleId = (raw['titleId'] ?? 'Suka Nonton di Cineva?').toString().trim();
    final descId = (raw['descId'] ??
            'Beri rating dan saran singkatmu agar Cineva makin nyaman dipakai.')
        .toString()
        .trim();

    return RatingPromptConfig(
      promptId: promptId,
      active: true,
      titleId: titleId,
      descId: descId,
      titleEn: (raw['titleEn'] ?? titleId).toString().trim(),
      descEn: (raw['descEn'] ?? descId).toString().trim(),
      titleHi: (raw['titleHi'] ?? titleId).toString().trim(),
      descHi: (raw['descHi'] ?? descId).toString().trim(),
    );
  }
}
