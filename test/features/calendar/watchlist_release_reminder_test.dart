import 'package:cineva/features/calendar/data/models/airing_show_model.dart';
import 'package:cineva/features/calendar/data/models/upcoming_media_model.dart';
import 'package:cineva/features/calendar/data/services/watchlist_release_reminder_service.dart';
import 'package:cineva/features/watchlist/data/watchlist_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WatchlistReleaseReminderService.findTodayWatchlistReleases', () {
    final now = DateTime(2026, 12, 16, 10, 0);

    final watchlist = [
      WatchlistItem(
        id: 101,
        title: 'Severance',
        voteAverage: 8.6,
        type: 'tv',
        addedAt: DateTime(2026, 1, 1),
      ),
      WatchlistItem(
        id: 202,
        title: 'Dune Messiah',
        voteAverage: 8.9,
        type: 'movie',
        addedAt: DateTime(2026, 1, 2),
      ),
      WatchlistItem(
        id: 303,
        title: 'Not Today Movie',
        voteAverage: 7.5,
        type: 'movie',
        addedAt: DateTime(2026, 1, 3),
      ),
    ];

    const airingToday = [
      AiringShowModel(
        id: 101,
        name: 'Severance',
        overview: '',
        voteAverage: 8.6,
        voteCount: 1000,
        originalLanguage: 'en',
        originCountry: ['US'],
        genreIds: [18],
        popularity: 99,
      ),
      AiringShowModel(
        id: 999,
        name: 'Unrelated Show',
        overview: '',
        voteAverage: 7.0,
        voteCount: 10,
        originalLanguage: 'en',
        originCountry: ['US'],
        genreIds: [18],
        popularity: 10,
      ),
    ];

    const upcoming = [
      UpcomingMediaModel(
        id: 202,
        title: 'Dune Messiah',
        mediaType: 'movie',
        overview: '',
        releaseDate: '2026-12-16',
        voteAverage: 8.9,
        voteCount: 500,
        popularity: 150,
        genreIds: [878],
      ),
      UpcomingMediaModel(
        id: 303,
        title: 'Not Today Movie',
        mediaType: 'movie',
        overview: '',
        releaseDate: '2026-12-20',
        voteAverage: 7.5,
        voteCount: 50,
        popularity: 40,
        genreIds: [28],
      ),
    ];

    test('matches airing TV episodes and movies releasing today in Watchlist', () {
      final matches = WatchlistReleaseReminderService.findTodayWatchlistReleases(
        watchlist: watchlist,
        airingToday: airingToday,
        upcoming: upcoming,
        notifiedKeys: const {},
        now: now,
      );

      expect(matches.length, 2);
      expect(matches[0].id, 101);
      expect(matches[0].isEpisode, isTrue);
      expect(matches[0].deepLink, 'cineva://tv/101');
      expect(matches[0].dedupKey, 'tv_101_2026-12-16');

      expect(matches[1].id, 202);
      expect(matches[1].isEpisode, isFalse);
      expect(matches[1].deepLink, 'cineva://movie/202');
      expect(matches[1].dedupKey, 'movie_202_2026-12-16');
    });

    test('deduplicates already-notified items for the same day', () {
      final matches = WatchlistReleaseReminderService.findTodayWatchlistReleases(
        watchlist: watchlist,
        airingToday: airingToday,
        upcoming: upcoming,
        notifiedKeys: const {'tv_101_2026-12-16', 'movie_202_2026-12-16'},
        now: now,
      );

      expect(matches, isEmpty);
    });
  });
}
