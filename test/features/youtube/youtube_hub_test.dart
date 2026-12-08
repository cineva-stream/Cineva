import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cineva/core/localization/app_language.dart';
import 'package:cineva/core/localization/app_language_provider.dart';
import 'package:cineva/features/youtube/data/services/youtube_chunked_stream_proxy.dart';
import 'package:cineva/features/youtube/data/services/youtube_innertube_service.dart';
import 'package:cineva/features/youtube/data/services/youtube_media_notification_service.dart';
import 'package:cineva/features/youtube/data/services/youtube_voice_search_service.dart';
import 'package:cineva/features/youtube/domain/entities/youtube_models.dart';
import 'package:cineva/features/youtube/presentation/providers/youtube_providers.dart';
import 'package:cineva/features/youtube/presentation/screens/youtube_home_screen.dart';
import 'package:cineva/features/youtube/presentation/screens/youtube_player_screen.dart';

class _FakeYouTubeVoiceSearchService extends YouTubeVoiceSearchService {
  final String? responseText;
  String? lastRequestedLocale;

  _FakeYouTubeVoiceSearchService({this.responseText});

  @override
  Future<String?> startVoiceSearch({
    String locale = 'auto',
    String? prompt,
  }) async {
    lastRequestedLocale = locale;
    return responseText;
  }
}

void main() {
  const sampleVideo1 = YouTubeVideoItem(
    videoId: 'vid_1',
    title: 'When Cops Chase Real Life GTA 6 Getaway Vehicles',
    thumbnailUrl: 'https://i.ytimg.com/vi/vid_1/hq720.jpg',
    channelName: 'Conner Rickabaugh',
    channelHandle: '@connerrickabaugh',
    channelId: 'UC_conner',
    viewCountText: '367 views',
    publishedTimeText: '1d ago',
    durationText: '25:41',
  );

  const sampleVideo2 = YouTubeVideoItem(
    videoId: 'vid_2',
    title: 'Minibike leads LAPD officers on pursuit through South LA',
    thumbnailUrl: 'https://i.ytimg.com/vi/vid_2/hq720.jpg',
    channelName: 'CBS LA',
    channelHandle: '@cbsla',
    channelId: 'UC_cbsla',
    viewCountText: '756K views',
    publishedTimeText: '6d ago',
    durationText: '11:10',
  );

  const sampleVideoViral = YouTubeVideoItem(
    videoId: 'vid_viral',
    title: 'Bodycam Released in Crash of UPS Airlines Flight 2976',
    thumbnailUrl: 'https://i.ytimg.com/vi/vid_viral/hq720.jpg',
    channelName: 'Midwest Safety',
    channelHandle: '@MidwestSafety',
    channelId: 'UC_midwest',
    viewCountText: '28M views',
    publishedTimeText: '9mo ago',
    durationText: '39:33',
  );

  const sampleDetail = YouTubeVideoDetail(
    video: sampleVideo1,
    description:
        'High-speed police pursuit breakdown and dashcam commentary across Los Angeles highways.',
    likeCountText: '3 likes',
    subscriberCountText: '125K subscribers',
    muxedStreamUrl: 'https://example.com/stream_360p.mp4',
    qualityVideoUrls: {
      '1080p': 'https://example.com/stream_1080p.mp4',
      '720p': 'https://example.com/stream_720p.mp4',
      '360p': 'https://example.com/stream_360p.mp4',
    },
    captionTracks: [
      YouTubeCaptionTrack(
        languageCode: 'id',
        name: 'Bahasa Indonesia',
        baseUrl: 'https://www.youtube.com/api/timedtext?v=vid_1&lang=id',
      ),
      YouTubeCaptionTrack(
        languageCode: 'en',
        name: 'English',
        baseUrl: 'https://www.youtube.com/api/timedtext?v=vid_1&lang=en',
      ),
    ],
    relatedVideos: [sampleVideo2],
    comments: [
      YouTubeComment(
        commentId: 'c1',
        authorName: '@movie_fan_id',
        publishedTimeText: '5h ago',
        content: 'Keren banget tayangannya tanpa iklan sama sekali!',
        likeCountText: '42',
      ),
    ],
    commentCountText: '128',
  );

  group('YouTubeInnerTubeService Parser & FYP View Count Ranking Unit Tests', () {
    test('parseSearchResponse extracts videoRenderer items accurately', () {
      final rawJson = <String, dynamic>{
        'contents': {
          'twoColumnSearchResultsRenderer': {
            'primaryContents': {
              'sectionListRenderer': {
                'contents': [
                  {
                    'itemSectionRenderer': {
                      'contents': [
                        {
                          'videoRenderer': {
                            'videoId': 'uxG7j7yqO2s',
                            'title': {
                              'runs': [
                                {'text': 'Official Trailer Film Zona Merah'},
                              ],
                            },
                            'lengthText': {'simpleText': '1:57'},
                            'shortViewCountText': {
                              'simpleText': '232 rb x ditonton',
                            },
                            'publishedTimeText': {
                              'simpleText': '2 minggu yang lalu',
                            },
                            'ownerText': {
                              'runs': [
                                {
                                  'text': 'Screenplay Films',
                                  'navigationEndpoint': {
                                    'browseEndpoint': {
                                      'browseId': 'UC_screenplay',
                                      'canonicalBaseUrl': '/@ScreenplayFilms',
                                    },
                                  },
                                },
                              ],
                            },
                          },
                        },
                      ],
                    },
                  },
                ],
              },
            },
          },
        },
      };

      final items = YouTubeInnerTubeService.parseSearchResponse(rawJson);
      expect(items.length, 1);
      expect(items.first.videoId, 'uxG7j7yqO2s');
      expect(items.first.title, 'Official Trailer Film Zona Merah');
      expect(items.first.durationText, '1:57');
      expect(items.first.channelName, 'Screenplay Films');
      expect(items.first.displayHandle, '@ScreenplayFilms');
    });

    test('parseApproximateViewCount and sortByHighestViewCount rank viral FYP videos first', () {
      expect(
        YouTubeInnerTubeService.parseApproximateViewCount('28M views'),
        28000000,
      );
      expect(
        YouTubeInnerTubeService.parseApproximateViewCount('756K views'),
        756000,
      );
      expect(
        YouTubeInnerTubeService.parseApproximateViewCount('3,4 jt x ditonton'),
        3400000,
      );
      expect(
        YouTubeInnerTubeService.parseApproximateViewCount('232 rb x ditonton'),
        232000,
      );

      final sorted = YouTubeInnerTubeService.sortByHighestViewCount([
        sampleVideo1, // 367 views
        sampleVideoViral, // 28M views
        sampleVideo2, // 756K views
      ]);
      expect(
        sorted.map((v) => v.videoId).toList(),
        equals(['vid_viral', 'vid_2', 'vid_1']),
      );
    });

    test('parseSearchResponse extracts lockupViewModel with channelAvatarUrl and isFypEligibleVideo filters multi-hour streams', () {
      final rawLockupJson = <String, dynamic>{
        'contents': [
          {
            'lockupViewModel': {
              'contentId': 'abc12345678',
              'metadata': {
                'lockupMetadataViewModel': {
                  'title': {'content': 'FYP Viral Creator Challenge'},
                  'image': {
                    'decoratedAvatarViewModel': {
                      'avatar': {
                        'avatarViewModel': {
                          'image': {
                            'sources': [
                              {'url': 'https://yt3.ggpht.com/avatar_abc.jpg'},
                            ],
                          },
                        },
                      },
                    },
                  },
                  'metadata': {
                    'contentMetadataViewModel': {
                      'metadataRows': [
                        {
                          'metadataParts': [
                            {
                              'text': {'content': 'Creator ID'},
                            },
                          ],
                        },
                        {
                          'metadataParts': [
                            {
                              'text': {'content': '1.8M views'},
                            },
                            {
                              'text': {'content': '2 days ago'},
                            },
                          ],
                        },
                      ],
                    },
                  },
                },
              },
              'contentImage': {
                'thumbnailViewModel': {
                  'overlays': [
                    {
                      'thumbnailOverlayBadgeViewModel': {
                        'thumbnailBadges': [
                          {
                            'thumbnailBadgeViewModel': {'text': '14:20'},
                          },
                        ],
                      },
                    },
                  ],
                },
              },
            },
          },
        ],
      };

      final items = YouTubeInnerTubeService.parseSearchResponse(rawLockupJson);
      expect(items.length, 1);
      expect(items.first.videoId, 'abc12345678');
      expect(
        items.first.channelAvatarUrl,
        'https://yt3.ggpht.com/avatar_abc.jpg',
      );
      expect(items.first.durationText, '14:20');
      expect(YouTubeInnerTubeService.isFypEligibleVideo(items.first), isTrue);

      // Multi-hour marathon video (3 hours 45 mins) must be filtered out of FYP Home
      const marathonVideo = YouTubeVideoItem(
        videoId: 'vid_long',
        title: '4 Hours Nonstop Compilation',
        thumbnailUrl: '',
        channelName: 'Long Channel',
        channelHandle: '@long',
        viewCountText: '500K views',
        publishedTimeText: '1w ago',
        durationText: '3:45:00',
      );
      expect(
        YouTubeInnerTubeService.isFypEligibleVideo(marathonVideo),
        isFalse,
      );
    });

    test('parseCaptionTracks and parseTimedTextResponse extract YouTube CC subtitles', () {
      final playerJson = <String, dynamic>{
        'captions': {
          'playerCaptionsTracklistRenderer': {
            'captionTracks': [
              {
                'baseUrl': 'https://www.youtube.com/api/timedtext?v=vid_1&lang=en',
                'name': {'simpleText': 'English'},
                'languageCode': 'en',
                'isTranslatable': true,
              },
            ],
          },
        },
      };

      final tracks = YouTubeInnerTubeService.parseCaptionTracks(playerJson);
      expect(tracks.isNotEmpty, isTrue);
      expect(tracks.any((t) => t.languageCode == 'id'), isTrue);

      const sampleJson3 =
          '{"events":[{"tStartMs":1000,"dDurationMs":3000,"segs":[{"utf8":"Halo penonton Cineva!"}]}]}';
      final cues = YouTubeInnerTubeService.parseTimedTextResponse(sampleJson3);
      expect(cues.length, 1);
      expect(cues.first.text, 'Halo penonton Cineva!');
    });

    test('YouTubeSearchHistoryNotifier starts with 0 items and only attaches thumbnail after relevant video is watched', () {
      final notifier = YouTubeSearchHistoryNotifier();
      // 1. Initially empty (0 items)
      expect(notifier.state, isEmpty);

      // 2. User searches 'lapd chase' -> saved locally with NO thumbnail yet
      notifier.addQuery('lapd chase');
      expect(notifier.state.length, 1);
      expect(notifier.state.first.query, 'lapd chase');
      expect(notifier.state.first.thumbnailUrl, isNull);

      // 3. User watches a relevant video ('Minibike leads LAPD officers on pursuit through South LA')
      notifier.recordWatchedVideo(sampleVideo2);
      expect(
        notifier.state.first.thumbnailUrl,
        sampleVideo2.highResThumbnailUrl,
      );
    });

    test('parseCommentsResponse extracts commentEntityPayload items', () {
      final rawComm = <String, dynamic>{
        'frameworkUpdates': {
          'entityBatchUpdate': {
            'mutations': [
              {
                'payload': {
                  'commentEntityPayload': {
                    'properties': {
                      'commentId': 'comm_101',
                      'content': {'content': 'Great ad-free YouTube player!'},
                      'publishedTime': '3 hours ago',
                    },
                    'author': {
                      'displayName': '@cineva_viewer',
                    },
                    'toolbar': {
                      'likeCountNotliked': '19',
                    },
                  },
                },
              },
            ],
          },
        },
      };

      final comments = YouTubeInnerTubeService.parseCommentsResponse(rawComm);
      expect(comments.length, 1);
      expect(comments.first.commentId, 'comm_101');
      expect(comments.first.authorName, '@cineva_viewer');
      expect(comments.first.content, 'Great ad-free YouTube player!');
      expect(comments.first.likeCountText, '19');
    });

    test('YouTubeVoiceLanguageCatalog supports 85+ world languages and multilingual auto-detect', () {
      expect(
        YouTubeVoiceLanguageCatalog.worldLanguages.length,
        greaterThanOrEqualTo(85),
      );
      expect(
        YouTubeVoiceLanguageCatalog.findByCode('auto').isAuto,
        isTrue,
      );
      expect(
        YouTubeVoiceLanguageCatalog.findByCode('id-ID').nativeName,
        'Bahasa Indonesia',
      );
      expect(
        YouTubeVoiceLanguageCatalog.findByCode('ja-JP').nativeName,
        '日本語',
      );
      expect(
        YouTubeVoiceLanguageCatalog.findByCode('ko-KR').nativeName,
        '한국어',
      );
      expect(
        YouTubeVoiceLanguageCatalog.findByCode('ar-SA').region,
        'Middle East',
      );
      expect(
        YouTubeVoiceLanguageCatalog.findByCode('hi-IN').nativeName,
        'हिन्दी',
      );
      expect(
        YouTubeVoiceLanguageCatalog.search('japanese').first.code,
        'ja-JP',
      );
    });
  });

  group('YouTubeHomeScreen, 5s Dwell Autoplay & Clean Search Overlay Widget Tests', () {
    testWidgets(
      'Renders YouTube Home without notification icon, triggers 5-second dwell inline autoplay, and renders single-layer search input with empty initial history',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appLanguageProvider.overrideWith(
                (ref) => AppLanguageNotifier(AppLanguage.en),
              ),
              youtubeHomeFeedProvider.overrideWith(
                (ref) => Future.value([sampleVideoViral, sampleVideo1, sampleVideo2]),
              ),
              youtubeSearchSuggestionsProvider.overrideWith(
                (ref) => Future.value(const []),
              ),
            ],
            child: const MaterialApp(
              home: YouTubeHomeScreen(),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // 1. Verify YouTube header has NO notification icon (`Icons.notifications_none_rounded`)
        expect(find.text('YouTube'), findsOneWidget);
        expect(find.byIcon(Icons.notifications_none_rounded), findsNothing);
        expect(find.text('Home'), findsOneWidget);
        expect(
          find.text('Bodycam Released in Crash of UPS Airlines Flight 2976'),
          findsOneWidget,
        );

        final homeState = tester.state<YouTubeHomeScreenState>(
          find.byType(YouTubeHomeScreen),
        );
        expect(homeState.inlinePlayingVideoIdForTest, isNull);

        // 2. Hold on the Home screen for 5 seconds -> 5-second dwell inline autoplay activates on the top viral video!
        await tester.pump(const Duration(seconds: 5));
        expect(homeState.inlinePlayingVideoIdForTest, 'vid_viral');
        expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);
        expect(find.byIcon(Icons.closed_caption_outlined), findsOneWidget);

        // 3. Tap Search icon -> Opens `youtube_search.jpg` search overlay with 0 initial history items
        await tester.tap(find.byKey(const Key('yt_open_search_btn')));
        await tester.pump();

        expect(find.text('Search YouTube'), findsOneWidget);
        expect(find.byIcon(Icons.history_rounded), findsNothing);

        // Verify the search TextField overrides global InputDecorationTheme (filled == false, enabledBorder == InputBorder.none)
        final textField = tester.widget<TextField>(find.byType(TextField));
        expect(textField.decoration?.filled, isFalse);
        expect(textField.decoration?.enabledBorder, InputBorder.none);
        expect(textField.decoration?.focusedBorder, InputBorder.none);
      },
    );

    testWidgets(
      'Tapping YouTube Search microphone button triggers multi-language voice recognition and submits recognized query',
      (tester) async {
        final fakeVoiceService = _FakeYouTubeVoiceSearchService(
          responseText: 'stellar blade gameplay 4k',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appLanguageProvider.overrideWith(
                (ref) => AppLanguageNotifier(AppLanguage.id),
              ),
              youtubeHomeFeedProvider.overrideWith(
                (ref) => Future.value([sampleVideo1, sampleVideo2]),
              ),
              youtubeSearchSuggestionsProvider.overrideWith(
                (ref) => Future.value(const []),
              ),
              youtubeVoiceSearchServiceProvider.overrideWithValue(
                fakeVoiceService,
              ),
            ],
            child: const MaterialApp(
              home: YouTubeHomeScreen(),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Open search overlay
        await tester.tap(find.byKey(const Key('yt_open_search_btn')));
        await tester.pump();

        // Voice Language filter chip is intentionally removed for a cleaner search UI
        expect(find.byKey(const Key('yt_voice_lang_pill')), findsNothing);

        // Long-press microphone button still opens the 85+ world languages picker
        await tester.longPress(find.byKey(const Key('yt_voice_search_top_btn')));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('85+ Bahasa Dunia'),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const Key('yt_voice_lang_search_input')),
          'Japanese',
        );
        await tester.pumpAndSettle();

        await tester.tap(find.textContaining('日本語'));
        await tester.pumpAndSettle();

        // Now tap the top-right microphone button to speak
        await tester.tap(find.byKey(const Key('yt_voice_search_top_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(fakeVoiceService.lastRequestedLocale, 'ja-JP');
        // Verify search overlay closed, query submitted, and search results shown
        expect(find.text('stellar blade gameplay 4k'), findsOneWidget);
      },
    );
  });

  group('YouTubePlayerScreen Mobile, Tablet/Desktop & Quality Switch Resume Tests', () {
    testWidgets(
      'Renders 1-column mobile layout, 2-column Tablet/Desktop layout, and resumes playback position on quality switch',
      (tester) async {
        // 1. Mobile Portrait Viewport (< 840px)
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appLanguageProvider.overrideWith(
                (ref) => AppLanguageNotifier(AppLanguage.en),
              ),
              youtubeVideoDetailProvider(sampleVideo1).overrideWith(
                (ref) => Future.value(sampleDetail),
              ),
            ],
            child: const MaterialApp(
              home: YouTubePlayerScreen(
                videoId: 'vid_1',
                initialVideo: sampleVideo1,
              ),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(
          find.text('When Cops Chase Real Life GTA 6 Getaway Vehicles'),
          findsOneWidget,
        );
        expect(find.text('Subscribe'), findsOneWidget);
        expect(find.text('Comments'), findsOneWidget);

        // Verify AD-FREE badge, Gemini/Sparkle icon, and old 'Auto' text badge are removed
        expect(find.text('AD-FREE'), findsNothing);
        expect(find.byIcon(Icons.auto_awesome_rounded), findsNothing);
        expect(find.byKey(const Key('yt_player_settings_btn')), findsOneWidget);

        // Simulate playback at 02:15 (135 seconds) with 25:41 duration
        final playerState = tester.state<YouTubePlayerScreenState>(
          find.byType(YouTubePlayerScreen),
        );
        playerState.simulateDurationForTest(
          const Duration(minutes: 25, seconds: 41),
        );
        playerState.simulatePositionForTest(
          const Duration(minutes: 2, seconds: 15),
        );

        // 1. In normal vertical mode: tapping Settings gear opens Bottom Sheet with Quality, Playback Speed, and Captions (CC)
        await tester.tap(find.byKey(const Key('yt_player_settings_btn')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('yt_vertical_settings_bottom_sheet')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('yt_setting_row_quality')), findsOneWidget);
        expect(find.byKey(const Key('yt_setting_row_speed')), findsOneWidget);
        expect(find.byKey(const Key('yt_setting_row_captions')), findsOneWidget);

        // Tap Quality -> Select 1080p -> Verify playback position is preserved at 02:15
        await tester.tap(find.byKey(const Key('yt_setting_row_quality')));
        await tester.pumpAndSettle();
        expect(find.text('1080p'), findsOneWidget);
        await tester.tap(find.text('1080p'));
        await tester.pumpAndSettle();

        expect(
          playerState.lastQualitySwitchResumePositionForTest,
          const Duration(minutes: 2, seconds: 15),
        );

        // 2. Enter Fullscreen mode -> Verify interactive SeekBar exists and Settings opens Right Side Panel
        await tester.tap(find.byKey(const Key('yt_player_fullscreen_btn')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('yt_player_seek_slider')), findsOneWidget);

        await tester.tap(find.byKey(const Key('yt_player_settings_btn')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('yt_fullscreen_right_side_panel')),
          findsOneWidget,
        );

        // Change Playback Speed to 1.5x inside Fullscreen Right Side Panel
        await tester.tap(find.byKey(const Key('yt_setting_row_speed')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('1.5x'));
        await tester.pumpAndSettle();
        expect(playerState.playbackSpeedForTest, 1.5);

        // Exit Fullscreen
        await tester.tap(find.byKey(const Key('yt_player_fullscreen_btn')));
        await tester.pumpAndSettle();

        // 3. Tablet / Desktop Wide Viewport (>= 840px -> 2-Column Layout)
        tester.view.physicalSize = const Size(1280, 860);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('125K subscribers'), findsOneWidget);
        expect(
          find.textContaining('High-speed police pursuit breakdown'),
          findsOneWidget,
        );
        expect(find.text('Comments (1)'), findsOneWidget);
        expect(find.text('Up Next'), findsOneWidget);
      },
    );

    testWidgets(
      'Tapping top-left chevron down minimizes YouTubePlayerScreen into persistent PiP mini-player on Home and Search',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appLanguageProvider.overrideWith(
                (ref) => AppLanguageNotifier(AppLanguage.id),
              ),
              youtubeHomeFeedProvider.overrideWith(
                (ref) => Future.value([sampleVideo2]),
              ),
              youtubeSearchSuggestionsProvider.overrideWith(
                (ref) => Future.value(const []),
              ),
              youtubeVideoDetailProvider(sampleVideo1).overrideWith(
                (ref) => Future.value(sampleDetail),
              ),
            ],
            child: MaterialApp(
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: Stack(
                    children: [
                      const YouTubeHomeScreen(),
                      ElevatedButton(
                        key: const Key('push_yt_player_test_btn'),
                        onPressed: () {
                          Navigator.of(ctx).push(
                            MaterialPageRoute(
                              builder: (_) => const YouTubePlayerScreen(
                                videoId: 'vid_1',
                                initialVideo: sampleVideo1,
                              ),
                            ),
                          );
                        },
                        child: const Text('Open Player'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Open YouTubePlayerScreen
        await tester.tap(find.byKey(const Key('push_yt_player_test_btn')));
        await tester.pumpAndSettle();

        expect(find.byType(YouTubePlayerScreen), findsOneWidget);

        // Simulate playback at 03:45 (225s) out of 25:41
        final initialPlayerState = tester.state<YouTubePlayerScreenState>(
          find.byType(YouTubePlayerScreen),
        );
        initialPlayerState.simulateDurationForTest(
          const Duration(minutes: 25, seconds: 41),
        );
        initialPlayerState.simulatePositionForTest(
          const Duration(minutes: 3, seconds: 45),
        );

        // Tap top-left chevron down button (`yt_player_pip_minimize_btn`)
        await tester.tap(find.byKey(const Key('yt_player_pip_minimize_btn')));
        await tester.pumpAndSettle();

        // Player screen popped back to YouTubeHomeScreen AND PiP Mini-Player is active!
        expect(find.byType(YouTubePlayerScreen), findsNothing);
        expect(find.byKey(const Key('yt_pip_mini_player')), findsOneWidget);
        expect(
          find.text('When Cops Chase Real Life GTA 6 Getaway Vehicles'),
          findsOneWidget,
        );

        // Expand PiP back to YouTubePlayerScreen -> Verify playback position is preserved at 03:45 (NOT reset to 0:00!)
        await tester.tap(find.byKey(const Key('push_yt_player_test_btn')));
        await tester.pumpAndSettle();

        final restoredPlayerState = tester.state<YouTubePlayerScreenState>(
          find.byType(YouTubePlayerScreen),
        );
        expect(
          restoredPlayerState.positionForTest,
          const Duration(minutes: 3, seconds: 45),
        );
        expect(find.text('3:45 / 25:41'), findsOneWidget);

        // Minimize back to PiP again
        await tester.tap(find.byKey(const Key('yt_player_pip_minimize_btn')));
        await tester.pumpAndSettle();

        // Open YouTube Search overlay -> PiP Mini-Player remains visible while searching!
        await tester.tap(find.byKey(const Key('yt_open_search_btn')));
        await tester.pump();
        expect(find.byKey(const Key('yt_pip_mini_player')), findsOneWidget);

        // Toggle Play/Pause on PiP Mini-Player
        await tester.tap(find.byKey(const Key('yt_pip_play_pause_btn')));
        await tester.pump();
        expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);

        // Close PiP Mini-Player
        await tester.tap(find.byKey(const Key('yt_pip_close_btn')));
        await tester.pump();
        expect(find.byKey(const Key('yt_pip_mini_player')), findsNothing);
      },
    );

    testWidgets(
      'Renders YouTubeHomeScreen responsive grid and Search overlay cleanly on Tablet (1024x768) and Windows Desktop (1600x900) without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 768);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appLanguageProvider.overrideWith(
                (ref) => AppLanguageNotifier(AppLanguage.id),
              ),
              youtubeHomeFeedProvider.overrideWith(
                (ref) => Future.value([
                  sampleVideoViral,
                  sampleVideo1,
                  sampleVideo2,
                ]),
              ),
              youtubeSearchSuggestionsProvider.overrideWith(
                (ref) => Future.value(const ['gta 6 trailer', 'gta 6 gameplay']),
              ),
            ],
            child: const MaterialApp(
              home: YouTubeHomeScreen(),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // 1. Tablet 1024x768 -> Renders GridView with zero overflow
        expect(find.byType(GridView), findsOneWidget);
        expect(
          find.text('Bodycam Released in Crash of UPS Airlines Flight 2976'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        // 2. Windows Desktop 1600x900 (4-column GridView) -> Zero overflow
        tester.view.physicalSize = const Size(1600, 900);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(GridView), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 3. Open Search Overlay on Windows Desktop 1600x900 -> Centered maxWidth 840
        await tester.tap(find.byKey(const Key('yt_open_search_btn')));
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    test(
      'Sanitizes raw /channel/UC... URLs so channel names never display bot-like @channelUC handles',
      () {
        final searchJson = {
          'contents': {
            'twoColumnSearchResultsRenderer': {
              'primaryContents': {
                'sectionListRenderer': {
                  'contents': [
                    {
                      'itemSectionRenderer': {
                        'contents': [
                          {
                            'videoRenderer': {
                              'videoId': 'botFix12345',
                              'title': {
                                'runs': [
                                  {'text': 'Review Smartphone Terbaru 2026'},
                                ],
                              },
                              'ownerText': {
                                'runs': [
                                  {
                                    'text': 'GadgetIn',
                                    'navigationEndpoint': {
                                      'browseEndpoint': {
                                        'browseId': 'UC1234567890abcdefghijkl',
                                        'canonicalBaseUrl':
                                            '/channel/UC1234567890abcdefghijkl',
                                      },
                                    },
                                  },
                                ],
                              },
                              'lengthText': {'simpleText': '12:30'},
                            },
                          },
                        ],
                      },
                    },
                  ],
                },
              },
            },
          },
        };

        final items = YouTubeInnerTubeService.parseSearchResponse(searchJson);
        expect(items.length, 1);
        expect(items.first.channelName, 'GadgetIn');
        expect(items.first.displayChannelName, 'GadgetIn');
        expect(items.first.channelHandle, isEmpty);
        expect(items.first.displayHandle, '@gadgetin');
        expect(
          YouTubeVideoItem.isRawChannelId('@channelUC1234567890abcdefghijkl'),
          isTrue,
        );
      },
    );

    test(
      'Deduplicates video qualities (e.g. multiple 360p/1080p60) and sorts strictly Highest to Lowest',
      () {
        const detail = YouTubeVideoDetail(
          video: sampleVideo1,
          description: 'Test',
          muxedStreamUrl: 'https://googlevideo.com/muxed_360p',
          qualityVideoUrls: {
            '360p': 'https://googlevideo.com/muxed_360p',
            '240p': 'https://googlevideo.com/240p',
            '1080p60': 'https://googlevideo.com/1080p60',
            '720p': 'https://googlevideo.com/720p',
            '360p60': 'https://googlevideo.com/adaptive_360p60',
            '144p': 'https://googlevideo.com/144p',
            '480p': 'https://googlevideo.com/480p',
            '1080p': 'https://googlevideo.com/1080p',
          },
        );

        expect(
          detail.availableQualities,
          equals(['1080p', '720p', '480p', '360p', '240p', '144p']),
        );
        expect(
          detail.streamUrlForQuality('360p'),
          'https://googlevideo.com/muxed_360p',
        );
        expect(
          detail.streamUrlForQuality('1080p'),
          'https://googlevideo.com/1080p',
        );
      },
    );

    testWidgets(
      'Fullscreen hides persistent bottom progress bar when controls auto-hide after 5 seconds',
      (tester) async {
        tester.view.physicalSize = const Size(844, 390);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        expect(
          YouTubePlayerScreenState.controlsAutoHideDelay,
          const Duration(seconds: 5),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appLanguageProvider.overrideWith(
                (ref) => AppLanguageNotifier(AppLanguage.id),
              ),
              youtubeVideoDetailProvider(sampleVideo1).overrideWith(
                (ref) => Future.value(
                  const YouTubeVideoDetail(
                    video: sampleVideo1,
                    description: 'Test',
                    qualityVideoUrls: {
                      '1080p': 'https://example.com/1080.mp4',
                      '360p': 'https://example.com/360.mp4',
                    },
                  ),
                ),
              ),
            ],
            child: const MaterialApp(
              home: YouTubePlayerScreen(
                videoId: 'vid_1',
                initialVideo: sampleVideo1,
              ),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // Player displays real Channel Name (not @handle)
        expect(find.text('Conner Rickabaugh'), findsOneWidget);
        expect(find.text('@connerrickabaugh'), findsNothing);

        // Enter Fullscreen mode
        await tester.tap(find.byKey(const Key('yt_player_fullscreen_btn')));
        await tester.pump();

        // Controls (including seek slider) are visible right after tapping
        expect(find.byKey(const Key('yt_player_seek_slider')), findsOneWidget);

        // Wait 5 seconds -> controls auto-hide AND persistent slim progress bar is NOT shown in fullscreen!
        await tester.pump(const Duration(seconds: 5));
        expect(find.byKey(const Key('yt_player_seek_slider')), findsNothing);
        expect(
          find.byKey(const Key('yt_player_slim_progress_bar')),
          findsNothing,
        );
      },
    );

    test(
      'YouTubeMediaNotificationService updates background payload, dispatches actions, and dismisses cleanly',
      () async {
        final svc = YouTubeMediaNotificationService.instance;
        final received = <YouTubeMediaNotificationAction>[];
        svc.setActionHandler(received.add);

        await svc.showOrUpdate(
          title: 'Cineva Live Music Session',
          channelName: 'GadgetIn',
          thumbnailUrl: 'https://i.ytimg.com/vi/abc12345678/hq720.jpg',
          isPlaying: true,
          position: const Duration(seconds: 42),
          duration: const Duration(minutes: 5),
        );

        expect(svc.isShowingForTest, isTrue);
        expect(svc.lastPayloadForTest?['title'], 'Cineva Live Music Session');
        expect(svc.lastPayloadForTest?['channelName'], 'GadgetIn');
        expect(svc.lastPayloadForTest?['isPlaying'], isTrue);
        expect(svc.lastPayloadForTest?['positionMs'], 42000);

        svc.simulateNativeActionForTest('togglePlayPause');
        svc.simulateNativeActionForTest('rewind10');
        svc.simulateNativeActionForTest('forward10');
        svc.simulateNativeActionForTest('stop');

        expect(
          received,
          equals([
            YouTubeMediaNotificationAction.togglePlayPause,
            YouTubeMediaNotificationAction.rewind10,
            YouTubeMediaNotificationAction.forward10,
            YouTubeMediaNotificationAction.stop,
          ]),
        );

        await svc.dismiss();
        expect(svc.isShowingForTest, isFalse);
        svc.setActionHandler(null);
      },
    );

    test(
      'parseStreamingData ranks avc1 > vp9 > av01 codecs, selects itag 140 128kbps audio over itag 139, and accurately tracks isLiveContent',
      () {
        final playerJson = <String, dynamic>{
          'videoDetails': {
            'title': '4K 2-Hour Documentary',
            'author': 'World History',
            'isLiveContent': false,
          },
          'streamingData': {
            'hlsManifestUrl': 'https://manifest.googlevideo.com/vod.m3u8',
            'formats': [
              {
                'itag': 18,
                'qualityLabel': '360p',
                'height': 360,
                'bitrate': 500000,
                'mimeType': 'video/mp4; codecs="avc1.42001E, mp4a.40.2"',
                'url': 'https://googlevideo.com/muxed_360p',
              },
            ],
            'adaptiveFormats': [
              {
                'itag': 401,
                'qualityLabel': '2160p',
                'height': 2160,
                'bitrate': 17000000,
                'mimeType': 'video/mp4; codecs="av01.0.12M.08"',
                'url': 'https://googlevideo.com/2160p_av1',
              },
              {
                'itag': 313,
                'qualityLabel': '2160p',
                'height': 2160,
                'bitrate': 16000000,
                'mimeType': 'video/webm; codecs="vp9"',
                'url': 'https://googlevideo.com/2160p_vp9',
              },
              {
                'itag': 399,
                'qualityLabel': '1080p',
                'height': 1080,
                'bitrate': 5000000,
                'mimeType': 'video/mp4; codecs="av01.0.08M.08"',
                'url': 'https://googlevideo.com/1080p_av1',
              },
              {
                'itag': 137,
                'qualityLabel': '1080p',
                'height': 1080,
                'bitrate': 4200000,
                'mimeType': 'video/mp4; codecs="avc1.640028"',
                'url': 'https://googlevideo.com/1080p_avc1',
              },
              {
                'itag': 136,
                'qualityLabel': '720p',
                'height': 720,
                'bitrate': 1800000,
                'mimeType': 'video/mp4; codecs="avc1.4D401F"',
                'url': 'https://googlevideo.com/720p_avc1',
              },
              {
                'itag': 139,
                'bitrate': 50000,
                'mimeType': 'audio/mp4; codecs="mp4a.40.5"',
                'url': 'https://googlevideo.com/audio_48k',
              },
              {
                'itag': 140,
                'bitrate': 130000,
                'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                'url': 'https://googlevideo.com/audio_128k',
              },
            ],
          },
        };

        final parsed = YouTubeInnerTubeService.parseStreamingData(playerJson);
        expect(parsed.isLiveContent, isFalse);
        expect(parsed.qualityVideoUrls['2160p'], 'https://googlevideo.com/2160p_vp9');
        expect(parsed.qualityVideoUrls['1080p'], 'https://googlevideo.com/1080p_avc1');
        expect(parsed.qualityVideoUrls['720p'], 'https://googlevideo.com/720p_avc1');
        expect(parsed.qualityVideoUrls['360p'], 'https://googlevideo.com/muxed_360p');
        expect(parsed.muxedQualities, contains('360p'));
        expect(parsed.audioUrl, 'https://googlevideo.com/audio_128k');

        final detail = YouTubeVideoDetail(
          video: sampleVideo1,
          description: 'Long doc',
          muxedStreamUrl: parsed.muxedUrl,
          qualityVideoUrls: parsed.qualityVideoUrls,
          muxedQualities: parsed.muxedQualities,
          audioStreamUrl: parsed.audioUrl,
          hlsManifestUrl: parsed.hlsUrl,
        );

        // Auto mode resolves to crisp HD 720p + paired 128k audio
        final autoTarget = detail.resolvePlaybackTarget('Auto');
        expect(autoTarget, isNotNull);
        expect(autoTarget!.resolvedQuality, '720p');
        expect(autoTarget.videoUrl, 'https://googlevideo.com/720p_avc1');
        expect(autoTarget.needsSeparateAudio, isTrue);
        expect(autoTarget.separateAudioUrl, 'https://googlevideo.com/audio_128k');

        // Muxed 360p needs NO separate audio
        final muxedTarget = detail.resolvePlaybackTarget('360p');
        expect(muxedTarget!.isMuxed, isTrue);
        expect(muxedTarget.needsSeparateAudio, isFalse);

        // Fallback chain steps down cleanly from 2160p to 360p
        expect(
          detail.fallbackQualitiesAfter('2160p'),
          equals(['1080p', '720p', '360p']),
        );
      },
    );

    testWidgets(
      'Renders 2-color YouTube progress bar (red played + light-grey buffered ahead) and locks timestamp against 00:00 reset during quality switch',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appLanguageProvider.overrideWith(
                (ref) => AppLanguageNotifier(AppLanguage.id),
              ),
              youtubeVideoDetailProvider(sampleVideo1).overrideWith(
                (ref) => Future.value(
                  const YouTubeVideoDetail(
                    video: sampleVideo1,
                    description: '2-hour documentary test',
                    muxedStreamUrl: 'https://example.com/360.mp4',
                    muxedQualities: {'360p'},
                    audioStreamUrl: 'https://example.com/audio_140.m4a',
                    qualityVideoUrls: {
                      '1080p': 'https://example.com/1080.mp4',
                      '720p': 'https://example.com/720.mp4',
                      '360p': 'https://example.com/360.mp4',
                    },
                  ),
                ),
              ),
            ],
            child: const MaterialApp(
              home: YouTubePlayerScreen(
                videoId: 'vid_1',
                initialVideo: sampleVideo1,
              ),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        final playerState = tester.state<YouTubePlayerScreenState>(
          find.byType(YouTubePlayerScreen),
        );

        // Simulate a 2-hour video played to 30:00 (25%) with buffer preloaded to 54:00 (45%)
        playerState.simulateDurationForTest(const Duration(hours: 2));
        playerState.simulatePositionForTest(const Duration(minutes: 30));
        playerState.simulateBufferedPositionForTest(
          const Duration(minutes: 54),
        );
        await tester.pump();

        // 1. Verify interactive SeekBar uses YouTubeBufferedSliderTrackShape with buffered > played
        final sliderTheme = tester.widget<SliderTheme>(
          find.ancestor(
            of: find.byKey(const Key('yt_player_seek_slider')),
            matching: find.byType(SliderTheme),
          ),
        );
        final trackShape =
            sliderTheme.data.trackShape as YouTubeBufferedSliderTrackShape;
        expect(trackShape.bufferedFraction, closeTo(0.45, 0.01));
        expect(find.text('30:00 / 2:00:00'), findsOneWidget);

        // 2. Open Settings -> Quality -> Switch to 1080p at 30:00
        await tester.tap(find.byKey(const Key('yt_player_settings_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('yt_setting_row_quality')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('1080p'));
        await tester.pumpAndSettle();

        expect(
          playerState.lastQualitySwitchResumePositionForTest,
          const Duration(minutes: 30),
        );
        expect(
          playerState.pendingQualitySeekPositionForTest,
          const Duration(minutes: 30),
        );

        // 3. Simulate transient 00:00 & 00:01 position ticks emitted by media_kit during open()
        //    -> Timeline MUST stay locked at 30:00 (NEVER reset to 0:00!)
        playerState.simulatePlayerPositionEventForTest(Duration.zero);
        playerState.simulatePlayerPositionEventForTest(
          const Duration(seconds: 1),
        );
        await tester.pump();
        expect(playerState.positionForTest, const Duration(minutes: 30));
        expect(find.text('30:00 / 2:00:00'), findsOneWidget);

        // 4. Once the new 1080p stream lands at 30:01 -> lock releases seamlessly!
        playerState.simulatePlayerPositionEventForTest(
          const Duration(minutes: 30, seconds: 1),
        );
        await tester.pump();
        expect(playerState.pendingQualitySeekPositionForTest, isNull);
        expect(
          playerState.positionForTest,
          const Duration(minutes: 30, seconds: 1),
        );

        // 5. Hide controls in portrait (tap empty top-middle area of player) -> verify slim bottom progress bar also renders bright-grey buffered layer ahead of red!
        await tester.tapAt(const Offset(215, 25));
        await tester.pump();
        expect(
          find.byKey(const Key('yt_player_slim_progress_bar')),
          findsOneWidget,
        );
        final slimBuf = tester.widget<FractionallySizedBox>(
          find.byKey(const Key('yt_slim_buffered_bar')),
        );
        final slimPlayed = tester.widget<FractionallySizedBox>(
          find.byKey(const Key('yt_slim_played_bar')),
        );
        expect(slimBuf.widthFactor, closeTo(0.45, 0.01));
        expect(slimPlayed.widthFactor, closeTo(0.25, 0.01));
        expect(slimBuf.widthFactor!, greaterThan(slimPlayed.widthFactor!));
      },
    );

    test(
      'isFatalPrePlaybackError ignores benign libmpv codec/demuxer/EOF warnings so playback never loops auto-downgrading quality',
      () {
        // Benign runtime messages that must NEVER trigger auto quality downgrade
        expect(
          YouTubePlayerScreenState.isFatalPrePlaybackError(
            'lavc/codec: Hardware codec unavailable, falling back to software',
          ),
          isFalse,
        );
        expect(
          YouTubePlayerScreenState.isFatalPrePlaybackError(
            'ffmpeg/demuxer: mov,mp4: sample duration warning',
          ),
          isFalse,
        );
        expect(
          YouTubePlayerScreenState.isFatalPrePlaybackError(
            'stream: End of file reached on range request',
          ),
          isFalse,
        );
        expect(
          YouTubePlayerScreenState.isFatalPrePlaybackError(
            'ffmpeg: transient io error while reconnecting',
          ),
          isFalse,
        );

        // True fatal pre-playback stream open errors MUST be detected
        expect(
          YouTubePlayerScreenState.isFatalPrePlaybackError(
            'Failed to open https://rr1.googlevideo.com/videoplayback',
          ),
          isTrue,
        );
        expect(
          YouTubePlayerScreenState.isFatalPrePlaybackError(
            'Server returned 403 Forbidden (access denied)',
          ),
          isTrue,
        );
        expect(
          YouTubePlayerScreenState.isFatalPrePlaybackError(
            'HTTP error 410 Gone',
          ),
          isTrue,
        );
      },
    );

    test(
      'parseStreamingData extracts exact contentLength for video qualities & audio and propagates to YouTubeResolvedPlaybackTarget',
      () {
        final playerJson = <String, dynamic>{
          'videoDetails': {'title': 'Size Propagation Test', 'isLiveContent': false},
          'streamingData': {
            'adaptiveFormats': [
              {
                'itag': 137,
                'qualityLabel': '1080p',
                'height': 1080,
                'bitrate': 4200000,
                'contentLength': '125829120',
                'mimeType': 'video/mp4; codecs="avc1.640028"',
                'url': 'https://googlevideo.com/1080p_avc1',
              },
              {
                'itag': 140,
                'bitrate': 129500,
                'contentLength': '10485760',
                'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                'url': 'https://googlevideo.com/audio_140',
              },
            ],
          },
        };

        final parsed = YouTubeInnerTubeService.parseStreamingData(playerJson);
        expect(parsed.qualityContentLengths['1080p'], 125829120);
        expect(parsed.audioContentLength, 10485760);

        final detail = YouTubeVideoDetail(
          video: sampleVideo1,
          description: 'Test',
          qualityVideoUrls: parsed.qualityVideoUrls,
          qualityContentLengths: parsed.qualityContentLengths,
          audioStreamUrl: parsed.audioUrl,
          audioContentLength: parsed.audioContentLength,
        );
        final target = detail.resolvePlaybackTarget('1080p');
        expect(target, isNotNull);
        expect(target!.videoContentLength, 125829120);
        expect(target.audioContentLength, 10485760);
      },
    );

    test(
      'YouTubeChunkedStreamProxy translates unbounded GET & open-ended Range into bounded chunks, auto-steps down on 403, and forwards real expired-URL 403',
      () async {
        final previousOverrides = HttpOverrides.current;
        HttpOverrides.global = null;
        addTearDown(() async {
          await YouTubeChunkedStreamProxy.instance.disposeForTest();
          HttpOverrides.global = previousOverrides;
        });

        // Build deterministic 640 KiB binary payload
        const totalSize = 640 * 1024;
        final payload = Uint8List(totalSize);
        for (int i = 0; i < totalSize; i++) {
          payload[i] = (i * 31 + 17) & 0xFF;
        }

        // Mock strict YouTube CDN server:
        // - /video: rejects unbounded GET, open-ended Range: bytes=X-, and chunks > 256 KiB with 403;
        //           serves bounded chunks <= 256 KiB with 206 Partial Content.
        // - /expired: always returns 403 Forbidden.
        const maxAllowedChunk = 256 * 1024;
        final observedRanges = <String>[];
        final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => upstream.close(force: true));

        upstream.listen((req) async {
          if (req.uri.path == '/expired') {
            req.response.statusCode = HttpStatus.forbidden;
            await req.response.close();
            return;
          }

          final range = req.headers.value(HttpHeaders.rangeHeader);
          observedRanges.add(range ?? 'NONE');
          if (range == null || !range.startsWith('bytes=')) {
            req.response.statusCode = HttpStatus.forbidden;
            await req.response.close();
            return;
          }
          final parts = range.substring('bytes='.length).split('-');
          final s = int.tryParse(parts[0]);
          final e = int.tryParse(parts[1]);
          if (s == null || e == null || (e - s + 1) > maxAllowedChunk) {
            req.response.statusCode = HttpStatus.forbidden;
            await req.response.close();
            return;
          }
          final slice = payload.sublist(s, e + 1);
          req.response.statusCode = HttpStatus.partialContent;
          req.response.headers.set(HttpHeaders.contentTypeHeader, 'video/mp4');
          req.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $s-$e/$totalSize',
          );
          req.response.headers.set(HttpHeaders.contentLengthHeader, slice.length);
          req.response.add(slice);
          await req.response.close();
        });

        final upstreamVideoUrl =
            'http://127.0.0.1:${upstream.port}/video';
        final proxiedUrl = await YouTubeChunkedStreamProxy.instance.registerStream(
          upstreamVideoUrl,
          userAgent: 'TestYouTubeAndroid/20.03.02',
          knownContentLength: totalSize,
          isAudio: false,
        );

        final client = HttpClient();
        addTearDown(() => client.close(force: true));

        // 1. Plain unbounded GET (what libmpv sends on open) -> succeeds with 200 OK & exact payload!
        final fullReq = await client.getUrl(Uri.parse(proxiedUrl));
        final fullRes = await fullReq.close();
        expect(fullRes.statusCode, HttpStatus.ok);
        expect(fullRes.contentLength, totalSize);
        expect(
          fullRes.headers.value(HttpHeaders.acceptRangesHeader),
          'bytes',
        );
        final fullBytes = BytesBuilder(copy: false);
        await for (final chunk in fullRes) {
          fullBytes.add(chunk);
        }
        expect(fullBytes.takeBytes(), orderedEquals(payload));
        expect(observedRanges, isNot(contains('NONE')));

        // 2. Open-ended Range seek (`bytes=300000-`, what libmpv sends on seek!) -> 206 Partial Content!
        const seekOffset = 300000;
        final seekReq = await client.getUrl(Uri.parse(proxiedUrl));
        seekReq.headers.set(HttpHeaders.rangeHeader, 'bytes=$seekOffset-');
        final seekRes = await seekReq.close();
        expect(seekRes.statusCode, HttpStatus.partialContent);
        expect(
          seekRes.headers.value(HttpHeaders.contentRangeHeader),
          'bytes $seekOffset-${totalSize - 1}/$totalSize',
        );
        final seekBytes = BytesBuilder(copy: false);
        await for (final chunk in seekRes) {
          seekBytes.add(chunk);
        }
        expect(
          seekBytes.takeBytes(),
          orderedEquals(payload.sublist(seekOffset)),
        );

        // 3. Truly expired upstream URL -> surfaces HTTP 403 cleanly so player can refresh!
        final expiredProxyUrl =
            await YouTubeChunkedStreamProxy.instance.registerStream(
          'http://127.0.0.1:${upstream.port}/expired',
          userAgent: 'TestYouTubeAndroid/20.03.02',
          knownContentLength: totalSize,
          isAudio: true,
        );
        final expReq = await client.getUrl(Uri.parse(expiredProxyUrl));
        final expRes = await expReq.close();
        await expRes.drain<void>();
        expect(expRes.statusCode, HttpStatus.forbidden);
      },
    );

    test(
      'VISIONOS is primary InnerTube client (avoiding 10MB ~2min PO-Token wall) and manual quality selections NEVER allow auto quality override',
      () {
        expect(
          YouTubeInnerTubeService.defaultPlayerClientOrder.first,
          'VISIONOS',
        );
        expect(
          YouTubeInnerTubeService.defaultPlayerClientOrder,
          containsAllInOrder(['VISIONOS', 'ANDROID', 'IOS', 'ANDROID_VR']),
        );

        // Auto mode permits bounded fallback
        expect(
          YouTubePlayerScreenState.shouldAllowAutoQualityFallback('Auto'),
          isTrue,
        );
        expect(
          YouTubePlayerScreenState.shouldAllowAutoQualityFallback('auto'),
          isTrue,
        );
        expect(
          YouTubePlayerScreenState.shouldAllowAutoQualityFallback(''),
          isTrue,
        );

        // Any manual quality chosen by user MUST NEVER be overridden by auto-change
        for (final manual in const [
          '2160p',
          '1440p',
          '1080p',
          '720p',
          '480p',
          '360p',
          '240p',
          '144p',
        ]) {
          expect(
            YouTubePlayerScreenState.shouldAllowAutoQualityFallback(manual),
            isFalse,
            reason: 'Manual selection $manual must never be auto-downgraded',
          );
        }
      },
    );
  });
}
