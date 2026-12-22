import 'package:cineva/core/localization/app_language.dart';
import 'package:cineva/features/remote_config/domain/models/announcement_config.dart';
import 'package:cineva/features/remote_config/domain/models/provider_control_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AnnouncementConfig', () {
    test('parses info announcement and localizes ID/EN/HI', () {
      final cfg = AnnouncementConfig.fromRemoteJson({
        'active': true,
        'announcementId': 'ann_2026_01',
        'mode': 'info',
        'titleId': 'Pembaruan Server',
        'messageId': 'Streaming kini lebih cepat.',
        'titleEn': 'Server Update',
        'messageEn': 'Streaming is now faster.',
        'titleHi': 'सर्वर अपडेट',
        'messageHi': 'स्ट्रीमिंग अब तेज है।',
        'actionLabel': 'Lihat Info',
        'actionUrl': 'https://cineva-stream.github.io',
      });

      expect(cfg, isNotNull);
      expect(cfg!.isMaintenance, isFalse);
      expect(cfg.localizedTitle(AppLanguage.id), 'Pembaruan Server');
      expect(cfg.localizedTitle(AppLanguage.en), 'Server Update');
      expect(cfg.localizedTitle(AppLanguage.hi), 'सर्वर अपडेट');
      expect(cfg.actionUrl, 'https://cineva-stream.github.io');
    });

    test('parses maintenance mode and rejects non-HTTPS actionUrl', () {
      final cfg = AnnouncementConfig.fromRemoteJson({
        'active': true,
        'announcementId': 'maint_01',
        'mode': 'maintenance',
        'titleId': 'Maintenance',
        'messageId': 'Sedang perbaikan rutin.',
        'actionUrl': 'javascript:alert(1)',
      });

      expect(cfg, isNotNull);
      expect(cfg!.isMaintenance, isTrue);
      expect(cfg.actionUrl, isNull);
    });

    test('returns null when inactive or missing message', () {
      expect(
        AnnouncementConfig.fromRemoteJson({
          'active': false,
          'announcementId': 'ann_1',
          'messageId': 'Halo',
        }),
        isNull,
      );
      expect(
        AnnouncementConfig.fromRemoteJson({
          'active': true,
          'announcementId': 'ann_2',
          'messageId': '   ',
        }),
        isNull,
      );
    });
  });

  group('ProviderControlConfig', () {
    test('filters disabled providers and sorts by priority order', () {
      final cfg = ProviderControlConfig.fromRemoteJson({
        'disabledProviders': ['vidsrc', 'scraper:flixhq'],
        'priorityOrder': ['scraper:movy', 'vixsrc', 'vidlink'],
        'primaryScraperUrl': 'https://primary.example.com/',
        'fallbackScraperUrl': 'http://insecure.example.com',
      });

      final input = ['vidlink', 'vidsrc', 'vixsrc', 'scraper:movy', 'scraper:flixhq', 'autoembed'];
      final result = cfg.filterAndSort(input, (e) => e);

      expect(result, ['scraper:movy', 'vixsrc', 'vidlink', 'autoembed']);
      expect(cfg.primaryScraperUrlOverride, 'https://primary.example.com');
      expect(cfg.fallbackScraperUrlOverride, '');
    });

    test('supports Firebase map format for disabledProviders', () {
      final cfg = ProviderControlConfig.fromRemoteJson({
        'disabledProviders': {
          'movy': true,
          'vixsrc': false,
        },
      });

      expect(cfg.isDisabled('scraper:movy'), isTrue);
      expect(cfg.isDisabled('vixsrc'), isFalse);
    });
  });
}
