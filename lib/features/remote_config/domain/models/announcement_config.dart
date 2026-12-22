import '../../../../core/localization/app_language.dart';

enum AnnouncementMode {
  info,
  maintenance;

  static AnnouncementMode fromWire(String? raw) {
    return (raw ?? '').trim().toLowerCase() == 'maintenance'
        ? AnnouncementMode.maintenance
        : AnnouncementMode.info;
  }

  String get wireKey =>
      this == AnnouncementMode.maintenance ? 'maintenance' : 'info';
}

/// Live remote configuration stored at `app_config/announcement` in Firebase RTDB.
class AnnouncementConfig {
  final String announcementId;
  final bool active;
  final AnnouncementMode mode;
  final String titleId;
  final String messageId;
  final String titleEn;
  final String messageEn;
  final String titleHi;
  final String messageHi;
  final String? actionLabel;
  final String? actionUrl;

  const AnnouncementConfig({
    required this.announcementId,
    required this.active,
    required this.mode,
    required this.titleId,
    required this.messageId,
    required this.titleEn,
    required this.messageEn,
    required this.titleHi,
    required this.messageHi,
    this.actionLabel,
    this.actionUrl,
  });

  bool get isMaintenance => mode == AnnouncementMode.maintenance;

  String localizedTitle(AppLanguage lang) {
    if (lang.isHindi) return titleHi;
    return lang.isIndonesian ? titleId : titleEn;
  }

  String localizedMessage(AppLanguage lang) {
    if (lang.isHindi) return messageHi;
    return lang.isIndonesian ? messageId : messageEn;
  }

  static AnnouncementConfig? fromRemoteJson(Map<dynamic, dynamic>? raw) {
    if (raw == null || raw['active'] != true) return null;
    final id = (raw['announcementId'] ?? '').toString().trim();
    if (id.isEmpty) return null;

    final mode = AnnouncementMode.fromWire(raw['mode']?.toString());
    final defaultTitle = mode == AnnouncementMode.maintenance
        ? 'Pemeliharaan Server'
        : 'Pengumuman Cineva';
    final titleId = (raw['titleId'] ?? defaultTitle).toString().trim();
    final messageId = (raw['messageId'] ?? '').toString().trim();
    if (messageId.isEmpty) return null;

    final rawActionLabel = (raw['actionLabel'] ?? '').toString().trim();
    final rawActionUrl = (raw['actionUrl'] ?? '').toString().trim();
    final validActionUrl = rawActionUrl.startsWith('https://') ? rawActionUrl : null;

    return AnnouncementConfig(
      announcementId: id,
      active: true,
      mode: mode,
      titleId: titleId.isEmpty ? defaultTitle : titleId,
      messageId: messageId,
      titleEn: ((raw['titleEn'] ?? '').toString().trim()).isNotEmpty
          ? raw['titleEn'].toString().trim()
          : titleId,
      messageEn: ((raw['messageEn'] ?? '').toString().trim()).isNotEmpty
          ? raw['messageEn'].toString().trim()
          : messageId,
      titleHi: ((raw['titleHi'] ?? '').toString().trim()).isNotEmpty
          ? raw['titleHi'].toString().trim()
          : titleId,
      messageHi: ((raw['messageHi'] ?? '').toString().trim()).isNotEmpty
          ? raw['messageHi'].toString().trim()
          : messageId,
      actionLabel: rawActionLabel.isEmpty ? null : rawActionLabel,
      actionUrl: validActionUrl,
    );
  }
}
