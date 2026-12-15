import 'package:cineva/core/localization/app_language.dart';
import 'package:cineva/core/localization/app_language_provider.dart';
import 'package:cineva/features/backup/data/google_sync_service.dart';
import 'package:cineva/features/rating/data/services/rating_prompt_service.dart';
import 'package:cineva/features/rating/domain/models/rating_prompt_config.dart';
import 'package:cineva/features/rating/presentation/widgets/app_rating_modal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const sampleConfig = RatingPromptConfig(
    promptId: 'rating_2026_12',
    active: true,
    titleId: 'Suka Nonton di Cineva?',
    descId: 'Beri rating dan saran singkatmu.',
    titleEn: 'Enjoying Cineva?',
    descEn: 'Rate your experience and share feedback.',
    titleHi: 'क्या आपको Cineva पसंद आ रहा है?',
    descHi: 'अपना अनुभव रेट करें।',
  );

  group('RatingPromptService & User Directory Unit Tests', () {
    test('Normalizes half-star ratings strictly into [0.5, 5.0] step 0.5', () {
      expect(RatingPromptService.normalizeHalfStarRating(0.1), 0.5);
      expect(RatingPromptService.normalizeHalfStarRating(0.5), 0.5);
      expect(RatingPromptService.normalizeHalfStarRating(1.4), 1.5);
      expect(RatingPromptService.normalizeHalfStarRating(3.74), 3.5);
      expect(RatingPromptService.normalizeHalfStarRating(3.76), 4.0);
      expect(RatingPromptService.normalizeHalfStarRating(4.5), 4.5);
      expect(RatingPromptService.normalizeHalfStarRating(6.2), 5.0);
    });

    test('shouldShowPrompt respects active flag, completedIds, and 24h snooze window', () {
      final now = DateTime(2026, 12, 15, 12, 0);

      expect(
        RatingPromptService.shouldShowPrompt(
          config: sampleConfig,
          completedIds: const {},
          snoozedUntil: null,
          now: now,
        ),
        isTrue,
      );

      // Completed promptId is permanently suppressed
      expect(
        RatingPromptService.shouldShowPrompt(
          config: sampleConfig,
          completedIds: const {'rating_2026_12'},
          snoozedUntil: null,
          now: now,
        ),
        isFalse,
      );

      // Active snooze suppresses until expiry
      expect(
        RatingPromptService.shouldShowPrompt(
          config: sampleConfig,
          completedIds: const {},
          snoozedUntil: now.add(const Duration(hours: 6)),
          now: now,
        ),
        isFalse,
      );

      // Expired snooze allows showing again
      expect(
        RatingPromptService.shouldShowPrompt(
          config: sampleConfig,
          completedIds: const {},
          snoozedUntil: now.subtract(const Duration(minutes: 5)),
          now: now,
        ),
        isTrue,
      );
    });

    test('GoogleSyncService.buildUserDirectoryEntry produces compact expected schema', () {
      final entry = GoogleSyncService.buildUserDirectoryEntry(
        uid: 'uid_abc123',
        name: 'Wisnu',
        username: 'wisnu_cinema',
        email: 'wisnu@example.com',
        platform: 'Android',
        appVersion: '1.2.4+25',
        totalWatchedCount: 19,
        now: DateTime.utc(2026, 12, 15, 5, 0),
      );

      expect(entry['uid'], 'uid_abc123');
      expect(entry['name'], 'Wisnu');
      expect(entry['username'], 'wisnu_cinema');
      expect(entry['email'], 'wisnu@example.com');
      expect(entry['platform'], 'Android');
      expect(entry['appVersion'], '1.2.4+25');
      expect(entry['totalWatchedCount'], 19);
      expect(entry['lastActiveAt'], '2026-12-15T05:00:00.000Z');
    });
  });

  group('AppRatingModal & HalfStarRatingBar Widget Tests', () {
    testWidgets('Selects 0.5-increment star rating, enables Submit, and sends rating + optional suggestion', (
      tester,
    ) async {
      double? submittedRating;
      String? submittedSuggestion;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appLanguageProvider.overrideWith(
              (ref) => AppLanguageNotifier(AppLanguage.id),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: AppRatingModal(
                config: sampleConfig,
                onSubmitOverride: ({
                  required promptId,
                  required rating,
                  required suggestion,
                }) async {
                  submittedRating = rating;
                  submittedSuggestion = suggestion;
                  return true;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Initially Submit button is disabled until a rating >= 0.5 is chosen
      final submitBtn = tester.widget<ElevatedButton>(
        find.byType(ElevatedButton),
      );
      expect(submitBtn.onPressed, isNull);

      // Tap right around 85% across HalfStarRatingBar -> 4.5 / 5.0
      final starBar = find.byType(HalfStarRatingBar);
      final rect = tester.getRect(starBar);
      await tester.tapAt(Offset(rect.left + rect.width * 0.85, rect.center.dy));
      await tester.pump();

      expect(find.text('4.5 / 5.0'), findsOneWidget);

      // Enter optional suggestion and tap Submit
      await tester.enterText(find.byType(TextField), 'UI download baru sangat rapi');
      await tester.tap(find.text('Kirim Penilaian'));
      await tester.pumpAndSettle();

      expect(submittedRating, 4.5);
      expect(submittedSuggestion, 'UI download baru sangat rapi');
    });

    testWidgets('Remind Later and Don\'t Show Again trigger snooze & permanent dismiss callbacks', (
      tester,
    ) async {
      String? snoozedId;
      String? dismissedId;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appLanguageProvider.overrideWith(
              (ref) => AppLanguageNotifier(AppLanguage.id),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: AppRatingModal(
                config: sampleConfig,
                onSnoozeOverride: (id) async => snoozedId = id,
                onDismissForeverOverride: (id) async => dismissedId = id,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Nanti Saja'));
      await tester.pumpAndSettle();
      expect(snoozedId, 'rating_2026_12');

      // Re-mount modal cleanly to test permanent dismissal
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appLanguageProvider.overrideWith(
              (ref) => AppLanguageNotifier(AppLanguage.id),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: AppRatingModal(
                config: sampleConfig,
                onDismissForeverOverride: (id) async => dismissedId = id,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Jangan Tampilkan Lagi'));
      await tester.pumpAndSettle();
      expect(dismissedId, 'rating_2026_12');
    });

    testWidgets('Renders compactly in PlayerScreen side panel mode (320px wide) and invokes onClose', (
      tester,
    ) async {
      bool closed = false;
      double? submittedRating;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appLanguageProvider.overrideWith(
              (ref) => AppLanguageNotifier(AppLanguage.id),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 320,
                height: 480,
                child: AppRatingModal(
                  config: sampleConfig,
                  isSidePanel: true,
                  onClose: () => closed = true,
                  onSubmitOverride: ({
                    required promptId,
                    required rating,
                    required suggestion,
                  }) async {
                    submittedRating = rating;
                    return true;
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final starBar = find.byType(HalfStarRatingBar);
      final rect = tester.getRect(starBar);
      await tester.tapAt(Offset(rect.left + rect.width * 0.95, rect.center.dy));
      await tester.pump();

      expect(find.text('5.0 / 5.0'), findsOneWidget);

      await tester.tap(find.text('Kirim Penilaian'));
      await tester.pumpAndSettle();

      expect(submittedRating, 5.0);
      expect(closed, isTrue);
    });
  });
}
