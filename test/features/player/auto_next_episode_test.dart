import 'package:cineva/core/localization/app_language.dart';
import 'package:cineva/core/localization/app_strings.dart';
import 'package:cineva/features/download/domain/models/download_item.dart';
import 'package:cineva/features/player/data/services/offline_next_episode_resolver.dart';
import 'package:cineva/features/player/domain/models/next_episode_candidate.dart';
import 'package:cineva/features/player/presentation/widgets/auto_next_episode_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

DownloadItem _makeEpisode({
  required String id,
  required int tmdbId,
  required String title,
  required int season,
  required int episode,
  String? episodeTitle,
  DownloadStatus status = DownloadStatus.completed,
}) {
  return DownloadItem(
    id: id,
    tmdbId: tmdbId,
    title: title,
    mediaType: 'tv',
    seasonNumber: season,
    episodeNumber: episode,
    episodeTitle: episodeTitle,
    status: status,
    videoFileName: 's${season}e$episode.mp4',
    subtitleFileName: 's${season}e$episode.vtt',
    videoPath: '/offline/s${season}e$episode.mp4',
    createdAt: DateTime(2026, 1, 1),
  );
}

void main() {
  group('OfflineNextEpisodeResolver', () {
    test('resolves next completed episode within the same season', () {
      final downloads = [
        _makeEpisode(id: '1', tmdbId: 100, title: 'The Rookie', season: 1, episode: 1, episodeTitle: 'Pilot'),
        _makeEpisode(id: '2', tmdbId: 100, title: 'The Rookie', season: 1, episode: 2, episodeTitle: 'Crash Course', status: DownloadStatus.downloading),
        _makeEpisode(id: '3', tmdbId: 100, title: 'The Rookie', season: 1, episode: 3, episodeTitle: 'The Good, the Bad and the Ugly'),
      ];

      final next = OfflineNextEpisodeResolver.findNextOfflineEpisode(
        allDownloads: downloads,
        tmdbId: 100,
        seriesTitle: 'The Rookie',
        currentSeason: 1,
        currentEpisode: 1,
      );

      expect(next, isNotNull);
      expect(next!.season, 1);
      expect(next.episode, 3);
      expect(next.title, 'The Good, the Bad and the Ugly');
      expect(next.isOffline, isTrue);
    });

    test('advances cleanly across seasons when current season ends', () {
      final downloads = [
        _makeEpisode(id: '1', tmdbId: 100, title: 'The Rookie', season: 1, episode: 20, episodeTitle: 'Free Fall'),
        _makeEpisode(id: '2', tmdbId: 100, title: 'The Rookie', season: 2, episode: 1, episodeTitle: 'Impact'),
        _makeEpisode(id: '3', tmdbId: 200, title: 'Other Show', season: 1, episode: 2, episodeTitle: 'Ignore Me'),
      ];

      final next = OfflineNextEpisodeResolver.findNextOfflineEpisode(
        allDownloads: downloads,
        tmdbId: 100,
        seriesTitle: 'The Rookie',
        currentSeason: 1,
        currentEpisode: 20,
      );

      expect(next, isNotNull);
      expect(next!.season, 2);
      expect(next.episode, 1);
      expect(next.title, 'Impact');
    });

    test('returns null when no subsequent episode is downloaded', () {
      final downloads = [
        _makeEpisode(id: '1', tmdbId: 100, title: 'The Rookie', season: 2, episode: 1),
      ];

      final next = OfflineNextEpisodeResolver.findNextOfflineEpisode(
        allDownloads: downloads,
        tmdbId: 100,
        seriesTitle: 'The Rookie',
        currentSeason: 2,
        currentEpisode: 1,
      );

      expect(next, isNull);
    });

    test('resolveOnlineNextCoordinates advances S1 E22 to S2 E1 and returns null on series finale', () {
      const seasons = {1: 22, 2: 20};

      expect(
        OfflineNextEpisodeResolver.resolveOnlineNextCoordinates(
          currentSeason: 1,
          currentEpisode: 21,
          seasonEpisodeCounts: seasons,
        ),
        (season: 1, episode: 22),
      );

      expect(
        OfflineNextEpisodeResolver.resolveOnlineNextCoordinates(
          currentSeason: 1,
          currentEpisode: 22,
          seasonEpisodeCounts: seasons,
        ),
        (season: 2, episode: 1),
      );

      expect(
        OfflineNextEpisodeResolver.resolveOnlineNextCoordinates(
          currentSeason: 2,
          currentEpisode: 20,
          seasonEpisodeCounts: seasons,
        ),
        isNull,
      );
    });
  });

  testWidgets('AutoNextEpisodeCard renders offline badge and invokes callbacks', (tester) async {
    var played = false;
    var cancelled = false;

    const candidate = NextEpisodeCandidate(
      season: 2,
      episode: 1,
      title: 'Impact',
      isOffline: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AutoNextEpisodeCard(
            candidate: candidate,
            countdownSeconds: 7,
            totalCountdownSeconds: 10,
            s: const AppStrings(AppLanguage.id),
            onPlayNow: () => played = true,
            onCancel: () => cancelled = true,
          ),
        ),
      ),
    );

    expect(find.text('S2 · E1'), findsOneWidget);
    expect(find.text('OFFLINE'), findsOneWidget);
    expect(find.text('Impact'), findsOneWidget);
    expect(find.text('Berikutnya dalam 7d'), findsOneWidget);
    expect(find.text('Putar Sekarang'), findsNothing);
    expect(find.text('Batal'), findsNothing);

    await tester.tap(find.byKey(const Key('auto_next_play_tap')));
    expect(played, isTrue);

    await tester.tap(find.byKey(const Key('auto_next_close_btn')));
    expect(cancelled, isTrue);
  });
}
