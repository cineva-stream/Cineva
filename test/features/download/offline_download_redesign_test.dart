import 'dart:io';
import 'package:cineva/core/constants/app_constants.dart';
import 'package:cineva/core/localization/app_language.dart';
import 'package:cineva/core/localization/app_language_provider.dart';
import 'package:cineva/features/download/data/repositories/download_repository.dart';
import 'package:cineva/features/download/domain/models/download_item.dart';
import 'package:cineva/features/download/presentation/providers/download_provider.dart';
import 'package:cineva/features/download/presentation/screens/download_list_screen.dart';
import 'package:cineva/features/download/presentation/screens/offline_series_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

class _TestDownloadNotifier extends DownloadNotifier {
  _TestDownloadNotifier(super.repo, List<DownloadItem> initial) {
    state = initial;
  }
}

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('cineva_offline_grid_test_');
    Hive.init(tempDir.path);
    if (!Hive.isBoxOpen(AppConstants.downloadsBox)) {
      await Hive.openBox(AppConstants.downloadsBox);
    }
    if (!Hive.isBoxOpen(AppConstants.settingsBox)) {
      await Hive.openBox(AppConstants.settingsBox);
    }
  });

  group('Offline Download Poster Grid & Series Detail Tests', () {
    test('DownloadItem persists optional local artwork paths backward-compatibly', () {
      final item = DownloadItem(
        id: 'movie_550',
        tmdbId: 550,
        title: 'Fight Club',
        mediaType: 'movie',
        releaseYear: '1999',
        posterPath: '/poster.jpg',
        localPosterPath: '/tmp/movie_550/poster.jpg',
        localBackdropPath: '/tmp/movie_550/backdrop.jpg',
        status: DownloadStatus.completed,
        progress: 1.0,
        videoFileName: 'Fight Club - 1999.mp4',
        subtitleFileName: 'Fight Club - 1999.srt',
        videoPath: '/tmp/movie_550/master.m3u8',
        createdAt: DateTime(2026, 12, 14),
      );

      final restored = DownloadItem.fromJson(item.toJson());
      expect(restored.localPosterPath, '/tmp/movie_550/poster.jpg');
      expect(restored.localBackdropPath, '/tmp/movie_550/backdrop.jpg');
      expect(restored.localStillPath, isNull);
    });

    testWidgets('Renders Home-style poster grid with filters and navigates to OfflineSeriesDetailScreen', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(900, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final items = [
        DownloadItem(
          id: 'movie_101',
          tmdbId: 101,
          title: 'Interstellar',
          mediaType: 'movie',
          releaseYear: '2014',
          resolution: '1080p',
          totalBytes: 1500 * 1024 * 1024,
          status: DownloadStatus.completed,
          progress: 1.0,
          videoFileName: 'Interstellar - 2014.mp4',
          subtitleFileName: 'Interstellar - 2014.srt',
          videoPath: '/tmp/interstellar/master.m3u8',
          createdAt: DateTime(2026, 12, 10),
        ),
        DownloadItem(
          id: 'tv_202_s1_e1',
          tmdbId: 202,
          title: 'The Rookie',
          mediaType: 'tv',
          seasonNumber: 1,
          episodeNumber: 1,
          episodeTitle: 'Pilot',
          resolution: '720p',
          totalBytes: 420 * 1024 * 1024,
          status: DownloadStatus.completed,
          progress: 1.0,
          videoFileName: 'The Rookie - S1 E1.mp4',
          subtitleFileName: 'The Rookie - S1 E1.srt',
          videoPath: '/tmp/rookie_s1e1/master.m3u8',
          createdAt: DateTime(2026, 12, 11),
        ),
        DownloadItem(
          id: 'tv_202_s2_e1',
          tmdbId: 202,
          title: 'The Rookie',
          mediaType: 'tv',
          seasonNumber: 2,
          episodeNumber: 1,
          episodeTitle: 'Impact',
          resolution: '720p',
          totalBytes: 430 * 1024 * 1024,
          status: DownloadStatus.completed,
          progress: 1.0,
          videoFileName: 'The Rookie - S2 E1.mp4',
          subtitleFileName: 'The Rookie - S2 E1.srt',
          videoPath: '/tmp/rookie_s2e1/master.m3u8',
          createdAt: DateTime(2026, 12, 12),
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appLanguageProvider.overrideWith(
              (ref) => AppLanguageNotifier(AppLanguage.id),
            ),
            downloadManagerProvider.overrideWith(
              (ref) => _TestDownloadNotifier(
                ref.watch(downloadRepositoryProvider),
                items,
              ),
            ),
          ],
          child: const MaterialApp(home: DownloadListScreen()),
        ),
      );
      await tester.pump();

      // Switch to Completed tab
      await tester.tap(find.text('Tersimpan Offline'));
      await tester.pumpAndSettle();

      // Both movie and grouped TV series poster cards appear in GridView
      expect(find.byType(GridView), findsOneWidget);
      expect(find.text('Interstellar'), findsOneWidget);
      expect(find.text('The Rookie'), findsOneWidget);
      expect(find.text('2 Ep'), findsOneWidget);
      expect(find.text('2 Season • 2 Episode'), findsOneWidget);

      // Filter by Film only hides TV Series
      await tester.tap(find.text('Film'));
      await tester.pumpAndSettle();
      expect(find.text('Interstellar'), findsOneWidget);
      expect(find.text('The Rookie'), findsNothing);

      // Filter by Serial TV shows TV Series and opens OfflineSeriesDetailScreen on tap
      await tester.tap(find.text('Serial TV'));
      await tester.pumpAndSettle();
      expect(find.text('The Rookie'), findsOneWidget);

      await tester.tap(find.text('The Rookie'));
      await tester.pumpAndSettle();

      expect(find.byType(OfflineSeriesDetailScreen), findsOneWidget);
      expect(find.text('Pilih Season:'), findsOneWidget);
      expect(find.text('E1 • Pilot'), findsOneWidget);
    });
  });
}
