import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:cineva/core/constants/content_preference.dart';
import 'package:cineva/core/localization/app_language.dart';
import 'package:cineva/features/history/data/models/watch_history_item.dart';
import 'package:cineva/features/home/presentation/providers/home_providers.dart';
import 'package:cineva/features/history/data/repositories/watch_history_repository.dart';
import 'package:cineva/core/constants/app_constants.dart';
import 'package:cineva/features/live_tv/data/datasources/live_tv_channels_data.dart';
import 'package:cineva/features/live_tv/presentation/providers/live_tv_providers.dart';
import 'package:cineva/features/live_tv/presentation/screens/live_tv_screen.dart';
import 'package:cineva/features/live_tv/presentation/screens/live_tv_player_screen.dart';
import 'package:cineva/features/search/domain/entities/streaming_platform.dart';
import 'package:cineva/features/search/presentation/providers/platform_catalog_provider.dart';
import 'package:cineva/features/search/presentation/screens/platform_catalog_screen.dart';
import 'package:cineva/features/home/domain/entities/movie.dart';
import 'package:cineva/features/home/domain/entities/tv_series.dart';
import 'package:cineva/features/watchlist/presentation/screens/watchlist_screen.dart';
import 'package:cineva/shared/widgets/main_shell.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('cineva_livetv_test_');
    Hive.init(tempDir.path);
    await Hive.openBox(AppConstants.settingsBox);
    await Hive.openBox(AppConstants.historyBox);
    await Hive.openBox(AppConstants.watchlistBox);
  });

  tearDownAll(() async {
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('StreamingPlatform Entity Tests', () {
    test('Supported platforms list contains all 12 major networks including Vidio, WeTV, Viu, and YouTube with trilingual taglines', () {
      expect(StreamingPlatform.supportedPlatforms.length, 12);
      expect(StreamingPlatform.fromId('netflix').providerId, 8);
      expect(StreamingPlatform.fromId('prime').providerId, 9);
      expect(StreamingPlatform.fromId('disney').providerId, 337);
      expect(StreamingPlatform.fromId('apple').providerId, 350);
      expect(StreamingPlatform.fromId('max').providerId, 1899);
      expect(StreamingPlatform.fromId('hulu').providerId, 15);
      expect(StreamingPlatform.fromId('paramount').providerId, 531);
      expect(StreamingPlatform.fromId('peacock').providerId, 387);
      expect(StreamingPlatform.fromId('youtube').id, 'youtube');

      // Verify Vidio, WeTV, and Viu multi-source TMDB configuration
      final vidio = StreamingPlatform.fromId('vidio');
      expect(vidio.providerId, 489);
      expect(vidio.watchRegion, 'ID');
      expect(vidio.primaryNetworkIds, '3579');
      expect(vidio.companyIds, '147819|78913');
      expect(vidio.logoAsset, 'assets/images/platforms/vidio.png');

      final wetv = StreamingPlatform.fromId('wetv');
      expect(wetv.providerId, 623);
      expect(wetv.watchProviderQuery, '623|160');
      expect(wetv.watchRegion, 'ID');
      expect(wetv.primaryNetworkIds, '3732|2224');
      expect(wetv.secondaryNetworkIds, '2007');
      expect(wetv.companyIds, '174410|74457|84946|81620');
      expect(wetv.logoAsset, 'assets/images/platforms/wetv.png');

      final viu = StreamingPlatform.fromId('viu');
      expect(viu.providerId, 158);
      expect(viu.watchRegion, 'ID');
      expect(viu.extraWatchRegions, containsAll(['SG', 'MY', 'HK']));
      expect(viu.primaryNetworkIds, '7237|2980');
      expect(viu.logoAsset, 'assets/images/platforms/viu.png');

      // Verify tryFromQueryOrId and trilingual taglines (ID, EN, HI)
      expect(StreamingPlatform.tryFromQueryOrId('623|160')?.id, 'wetv');
      expect(StreamingPlatform.tryFromQueryOrId('489')?.id, 'vidio');
      expect(StreamingPlatform.tryFromQueryOrId('158')?.id, 'viu');

      for (final p in StreamingPlatform.supportedPlatforms) {
        expect(p.localizedTagline(AppLanguage.id).trim(), isNotEmpty);
        expect(p.localizedTagline(AppLanguage.en).trim(), isNotEmpty);
        expect(p.localizedTagline(AppLanguage.hi).trim(), isNotEmpty);
      }
    });

    test('Fallback to first platform for unknown id', () {
      expect(StreamingPlatform.fromId('unknown').id, 'netflix');
    });
  });

  group('LiveTvChannelsData Registry Tests', () {
    test('Default channels list contains curated valid channels', () {
      final channels = LiveTvChannelsData.defaultChannels;
      expect(channels.isNotEmpty, isTrue);

      final sports = channels.where((c) => c.category == 'Olahraga');
      expect(sports.isNotEmpty, isTrue);

      final news = channels.where((c) => c.category == 'Berita');
      expect(news.isNotEmpty, isTrue);

      final indo = channels.where((c) => c.category == 'Indonesia');
      expect(indo.isNotEmpty, isTrue);

      for (final ch in channels) {
        expect(ch.id.isNotEmpty, isTrue);
        expect(ch.name.isNotEmpty, isTrue);
        expect(ch.streamUrl.startsWith('http'), isTrue);
      }

      final indosiar = channels.firstWhere((c) => c.id == 'id_indosiar');
      expect(indosiar.streamUrl, 'https://astatv.karaa.web.id/api/s/1053.m3u8');
    });
  });

  group('Live TV Providers Filtering Tests', () {
    test('Filters channels by category correctly', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(liveTvCategoryProvider.notifier).state = 'Olahraga';
      final filtered = container.read(filteredLiveTvChannelsProvider);
      expect(filtered.every((c) => c.category == 'Olahraga'), isTrue);
    });

    test('Filters channels by search query correctly', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(liveTvCategoryProvider.notifier).state = 'Semua';
      container.read(liveTvSearchQueryProvider.notifier).state = 'BBC';
      final filtered = container.read(filteredLiveTvChannelsProvider);
      expect(filtered.any((c) => c.name.contains('BBC')), isTrue);
    });
  });

  group('LiveTvScreen Widget Tests', () {
    testWidgets('Renders TV Live header, search bar, and full channel catalog without stream card', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: LiveTvScreen(),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('TV Live'), findsWidgets);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Semua'), findsOneWidget);
      expect(find.text('Olahraga'), findsWidgets);
      expect(find.text('Berita'), findsWidgets);
      expect(find.text('TVRI Nasional'), findsWidgets);
      // No stream player on the channel browsing screen
      expect(find.byIcon(Icons.fullscreen_rounded), findsNothing);
    });
  });

  group('LiveTvPlayerScreen Widget Tests', () {
    testWidgets('Renders dedicated player with channel title, live badge, and controls', (tester) async {
      final initialChannel = LiveTvChannelsData.defaultChannels.first;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: LiveTvPlayerScreen(initialChannel: initialChannel),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Player and controls must appear
      expect(find.text('LIVE'), findsWidgets);
      expect(find.text(initialChannel.name), findsWidgets);
      expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);
      expect(find.byIcon(Icons.chevron_left_rounded), findsOneWidget);
      expect(find.byType(AspectRatio), findsWidgets);
    });
  });

  group('PlatformCatalogScreen Widget Tests', () {
    final mockMovies = [
      const Movie(
        id: 101,
        title: 'Stranger Things: The Movie',
        overview: 'Supernatural thriller in Hawkins',
        posterPath: '/stranger.jpg',
        backdropPath: '/stranger_bg.jpg',
        voteAverage: 8.7,
        releaseDate: '2024-05-10',
        genreIds: [18, 9648],
      ),
    ];

    final mockTv = [
      const TvSeries(
        id: 201,
        name: 'Wednesday',
        overview: 'Nevermore academy mysteries',
        posterPath: '/wednesday.jpg',
        backdropPath: '/wednesday_bg.jpg',
        voteAverage: 8.5,
        firstAirDate: '2022-11-23',
        genreIds: [35, 9648],
      ),
    ];

    testWidgets('Renders platform name, filter chips, and posters', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final platform = StreamingPlatform.fromId('netflix');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            paginatedPlatformMoviesProvider(platform.watchProviderQuery)
                .overrideWith((ref) => PlatformMoviesNotifier.withInitial(mockMovies)),
            paginatedPlatformTvProvider(platform.watchProviderQuery)
                .overrideWith((ref) => PlatformTvNotifier.withInitial(mockTv)),
          ],
          child: MaterialApp(
            home: PlatformCatalogScreen(platform: platform),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Netflix'), findsOneWidget);
      expect(find.text('Semua'), findsOneWidget);
      expect(find.text('Film'), findsWidgets);
      expect(find.text('Serial TV'), findsWidgets);
      expect(find.text('Stranger Things: The Movie'), findsOneWidget);
      expect(find.text('Wednesday'), findsOneWidget);
    });

    testWidgets(
      'Prioritizes Indonesian movies and TV series first when ContentPreference.indonesia is set, with global fallback below',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final mixedMovies = [
          const Movie(
            id: 501,
            title: 'Global Blockbuster US',
            overview: 'High popularity global movie',
            posterPath: '/global.jpg',
            voteAverage: 8.9,
            popularity: 950.0,
            releaseDate: '2025-01-10',
            originalLanguage: 'en',
            originCountry: ['US'],
          ),
          const Movie(
            id: 502,
            title: 'Ipar Adalah Maut',
            overview: 'Film drama Indonesia populer',
            posterPath: '/ipar.jpg',
            voteAverage: 8.4,
            popularity: 120.0,
            releaseDate: '2024-06-13',
            originalLanguage: 'id',
            originCountry: ['ID'],
          ),
        ];

        final mixedTv = [
          const TvSeries(
            id: 601,
            name: 'Gadis Kretek',
            overview: 'Serial Netflix Indonesia',
            posterPath: '/gadis.jpg',
            voteAverage: 8.6,
            popularity: 180.0,
            firstAirDate: '2023-11-02',
            originalLanguage: 'id',
            originCountry: ['ID'],
          ),
        ];

        final platform = StreamingPlatform.fromId('netflix');

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              contentPreferenceProvider.overrideWith(
                (ref) => ContentPreferenceNotifier()
                  ..state = ContentPreference.indonesia,
              ),
              paginatedPlatformMoviesProvider(platform.watchProviderQuery)
                  .overrideWith(
                    (ref) => PlatformMoviesNotifier.withInitial(mixedMovies),
                  ),
              paginatedPlatformTvProvider(platform.watchProviderQuery)
                  .overrideWith(
                    (ref) => PlatformTvNotifier.withInitial(mixedTv),
                  ),
            ],
            child: MaterialApp(
              home: PlatformCatalogScreen(platform: platform),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Indonesian titles ("Gadis Kretek" and "Ipar Adalah Maut") must appear
        // before "Global Blockbuster US" despite lower global popularity score.
        final gadisTopLeft = tester.getTopLeft(find.text('Gadis Kretek'));
        final iparTopLeft = tester.getTopLeft(find.text('Ipar Adalah Maut'));
        final globalTopLeft = tester.getTopLeft(
          find.text('Global Blockbuster US'),
        );

        expect(
          gadisTopLeft.dx < globalTopLeft.dx ||
              gadisTopLeft.dy < globalTopLeft.dy,
          isTrue,
        );
        expect(
          iparTopLeft.dx < globalTopLeft.dx ||
              iparTopLeft.dy < globalTopLeft.dy,
          isTrue,
        );
      },
    );
  });

  group('MainShell Navigation Tests', () {
    testWidgets('Renders TV Live navigation tab icon and label', (tester) async {
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const MainShell(child: Text('Content')),
          ),
          GoRoute(
            path: '/live-tv',
            builder: (context, state) => const MainShell(child: Text('Live TV Content')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(
            routerConfig: router,
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('TV Live'), findsOneWidget);
      expect(find.byIcon(Icons.live_tv_outlined), findsOneWidget);
    });

    testWidgets('Bottom navigation bar remains visible on /live-tv in portrait mode', (tester) async {
      final router = GoRouter(
        initialLocation: '/live-tv',
        routes: [
          GoRoute(
            path: '/live-tv',
            builder: (context, state) => const MainShell(child: Text('Live TV Portrait Content')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            liveTvFullscreenProvider.overrideWith((ref) => false),
          ],
          child: MaterialApp.router(
            routerConfig: router,
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Bottom bar elements must be visible
      expect(find.text('Beranda'), findsOneWidget);
      expect(find.text('TV Live'), findsOneWidget);
      expect(find.text('Cari'), findsOneWidget);
      expect(find.text('Riwayat'), findsOneWidget);
      expect(find.text('Live TV Portrait Content'), findsOneWidget);
    });

    testWidgets('Bottom navigation bar is hidden on /live-tv when fullscreen is true', (tester) async {
      final router = GoRouter(
        initialLocation: '/live-tv',
        routes: [
          GoRoute(
            path: '/live-tv',
            builder: (context, state) => const MainShell(child: Text('Live TV Fullscreen Content')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            liveTvFullscreenProvider.overrideWith((ref) => true),
          ],
          child: MaterialApp.router(
            routerConfig: router,
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Main body content is visible
      expect(find.text('Live TV Fullscreen Content'), findsOneWidget);
      // Bottom navigation tabs must NOT be present when fullscreen is active
      expect(find.text('Beranda'), findsNothing);
      expect(find.text('Cari'), findsNothing);
      expect(find.text('Riwayat'), findsNothing);
    });

    testWidgets('Bottom navigation bar slides down when Live TV is playing', (tester) async {
      final router = GoRouter(
        initialLocation: '/live-tv',
        routes: [
          GoRoute(
            path: '/live-tv',
            builder: (context, state) => const MainShell(child: Text('Live TV Streaming')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            liveTvIsPlayingProvider.overrideWith((ref) => true),
            liveTvFullscreenProvider.overrideWith((ref) => false),
          ],
          child: MaterialApp.router(
            routerConfig: router,
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Live TV Streaming'), findsOneWidget);
      // Bottom navigation bar is cleanly unmounted when Live TV is playing
      expect(find.text('Beranda'), findsNothing);
      expect(find.text('Cari'), findsNothing);
      expect(find.text('Riwayat'), findsNothing);
    });

    testWidgets('Bottom navigation bar is hidden on /watchlist and Watchlist shows Chevron Left', (tester) async {
      final router = GoRouter(
        initialLocation: '/watchlist',
        routes: [
          GoRoute(
            path: '/watchlist',
            builder: (context, state) => const MainShell(child: WatchlistScreen()),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(
            routerConfig: router,
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Watchlist displays Chevron Left back button
      expect(find.byIcon(Icons.chevron_left_rounded), findsOneWidget);

      // Bottom bar is cleanly hidden on /watchlist
      expect(find.text('Beranda'), findsNothing);
      expect(find.text('Cari'), findsNothing);
      expect(find.text('Riwayat'), findsNothing);
    });

    testWidgets(
      'Nested Scaffold inside MainShell leaves zero black gap above Android keyboard',
      (tester) async {
        tester.view.physicalSize = const Size(412, 892);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const bodyKey = Key('nested_search_body');
        final router = GoRouter(
          initialLocation: '/search',
          routes: [
            GoRoute(
              path: '/search',
              builder: (context, state) => MainShell(
                child: const Scaffold(
                  body: SizedBox.expand(key: bodyKey),
                ),
              ),
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(412, 892),
                devicePixelRatio: 1.0,
                padding: EdgeInsets.only(top: 32, bottom: 0),
                viewPadding: EdgeInsets.only(top: 32, bottom: 48),
                viewInsets: EdgeInsets.only(bottom: 300),
              ),
              child: MaterialApp.router(
                routerConfig: router,
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();

        // Screen height 892 - keyboard height 300 = 592.
        // Without subtracting MainShell's docked bottom bar height from
        // `viewInsets.bottom`, the nested Scaffold body would stop at 483
        // (leaving a ~109px black gap directly above the keyboard).
        final bodyRect = tester.getRect(find.byKey(bodyKey));
        expect(bodyRect.bottom, closeTo(592.0, 0.5));
      },
    );

    testWidgets(
      'Home bottom navigation smoothly slides down when scrolling down and slides up when scrolling up (only on Home)',
      (tester) async {
        tester.view.physicalSize = const Size(412, 892);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final router = GoRouter(
          initialLocation: '/',
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => MainShell(
                child: ListView.builder(
                  key: const Key('home_vertical_feed'),
                  itemCount: 40,
                  itemBuilder: (_, idx) => idx == 0
                      ? SizedBox(
                          height: 120,
                          child: ListView.builder(
                            key: const Key('home_horizontal_row'),
                            scrollDirection: Axis.horizontal,
                            itemCount: 10,
                            itemBuilder: (_, j) => SizedBox(
                              width: 140,
                              child: Text('Card $j'),
                            ),
                          ),
                        )
                      : SizedBox(height: 80, child: Text('Home Row $idx')),
                ),
              ),
            ),
            GoRoute(
              path: '/search',
              builder: (context, state) => MainShell(
                child: ListView.builder(
                  key: const Key('search_vertical_feed'),
                  itemCount: 40,
                  itemBuilder: (_, idx) =>
                      SizedBox(height: 80, child: Text('Search Row $idx')),
                ),
              ),
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        AnimatedSlide getSlide() => tester.widget<AnimatedSlide>(
          find.byKey(const Key('main_shell_bottom_nav_slide')),
        );
        IgnorePointer getIgnore() => tester.widget<IgnorePointer>(
          find.byKey(const Key('main_shell_bottom_nav_ignore_pointer')),
        );

        // 1. Starts visible on Home
        expect(getSlide().offset, Offset.zero);
        expect(getIgnore().ignoring, isFalse);

        // 2. Horizontal carousel drag on Home MUST NOT hide bottom nav
        await tester.drag(
          find.byKey(const Key('home_horizontal_row')),
          const Offset(-200, 0),
        );
        await tester.pumpAndSettle();
        expect(getSlide().offset, Offset.zero);
        expect(getIgnore().ignoring, isFalse);

        // 3. Scroll down on Home (finger drags bottom -> top: negative dy) -> smoothly slides down & hides
        await tester.drag(
          find.byKey(const Key('home_vertical_feed')),
          const Offset(0, -260),
        );
        await tester.pumpAndSettle();
        expect(getSlide().offset, const Offset(0, 1));
        expect(getIgnore().ignoring, isTrue);

        // 4. Scroll up on Home (finger drags top -> bottom: positive dy) -> smoothly slides up & shows
        await tester.drag(
          find.byKey(const Key('home_vertical_feed')),
          const Offset(0, 140),
        );
        await tester.pumpAndSettle();
        expect(getSlide().offset, Offset.zero);
        expect(getIgnore().ignoring, isFalse);

        // 5. Navigate to /search -> scrolling down keeps bottom nav visible
        router.go('/search');
        await tester.pumpAndSettle();
        await tester.drag(
          find.byKey(const Key('search_vertical_feed')),
          const Offset(0, -260),
        );
        await tester.pumpAndSettle();
        expect(getSlide().offset, Offset.zero);
        expect(getIgnore().ignoring, isFalse);
      },
    );
  });

  group('Watch History TV Series & Deduplication Tests', () {
    test('Overwrites previous in-progress TV episode with completed status and removes duplicates', () async {
      final repo = WatchHistoryRepository();
      await repo.clearAll();

      final inProgressEp2 = WatchHistoryItem(
        id: 84958,
        mediaType: 'tv',
        title: 'The Rookie',
        episodeTitle: 'S1:E2 Crash Course',
        season: 1,
        episode: 2,
        positionMs: 600000,
        durationMs: 2500000,
        lastWatchedAt: DateTime.now().subtract(const Duration(minutes: 10)),
        isCompleted: false,
      );

      await repo.saveProgress(inProgressEp2);
      expect(repo.getAll().length, 1);
      expect(repo.getAll().first.isInProgress, isTrue);
      expect(repo.getAll().first.isCompleted, isFalse);

      // Next Episode: Ep 2 is saved as 100% completed
      final completedEp2 = inProgressEp2.copyWith(
        positionMs: 2500000,
        isCompleted: true,
        lastWatchedAt: DateTime.now(),
      );

      await repo.saveProgress(completedEp2);

      final all = repo.getAll();
      expect(all.length, 1);
      expect(all.first.isCompleted, isTrue);
      expect(all.first.isInProgress, isFalse);
    });

    test('Consolidates in-progress TV series so only the latest episode is shown in Continue Watching', () async {
      final repo = WatchHistoryRepository();
      await repo.clearAll();

      final ep1 = WatchHistoryItem(
        id: 84958,
        mediaType: 'tv',
        title: 'The Rookie',
        episodeTitle: 'S1:E1 Pilot',
        season: 1,
        episode: 1,
        positionMs: 500000,
        durationMs: 2500000,
        lastWatchedAt: DateTime.now().subtract(const Duration(hours: 1)),
        isCompleted: false,
      );

      final ep2 = WatchHistoryItem(
        id: 84958,
        mediaType: 'tv',
        title: 'The Rookie',
        episodeTitle: 'S1:E2 Crash Course',
        season: 1,
        episode: 2,
        positionMs: 300000,
        durationMs: 2500000,
        lastWatchedAt: DateTime.now(),
        isCompleted: false,
      );

      await repo.saveProgress(ep1);
      await repo.saveProgress(ep2);

      final container = ProviderContainer();
      final inProgress = container.read(inProgressWatchHistoryProvider);

      // Should only contain 1 entry for The Rookie (the latest one, Episode 2)
      expect(inProgress.where((i) => i.id == 84958).length, 1);
      expect(inProgress.firstWhere((i) => i.id == 84958).episode, 2);
    });
  });

  group('Live TV Player Screen Landscape Tests', () {
    testWidgets('Renders landscape player and toggles YouTube-style channel drawer', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final channel = LiveTvChannelsData.defaultChannels.first;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: LiveTvPlayerScreen(initialChannel: channel),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Enter fullscreen by tapping fullscreen button
      final fullscreenBtn = find.byIcon(Icons.fullscreen_rounded);
      expect(fullscreenBtn, findsOneWidget);
      await tester.tap(fullscreenBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // In fullscreen, "Ganti Saluran" button is present
      expect(find.text('Ganti Saluran'), findsOneWidget);

      // Tap "Ganti Saluran" to open landscape drawer
      await tester.tap(find.text('Ganti Saluran'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Drawer is open: shows "Pilih Saluran", category chips, and "Tutup" button
      expect(find.text('Pilih Saluran'), findsOneWidget);
      expect(find.text('Tutup'), findsOneWidget);
      expect(find.text('Semua'), findsWidgets);

      // Tap "Tutup" to close landscape drawer
      await tester.tap(find.text('Tutup'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Drawer is closed: "Ganti Saluran" returns
      expect(find.text('Ganti Saluran'), findsOneWidget);
    });
  });
}
