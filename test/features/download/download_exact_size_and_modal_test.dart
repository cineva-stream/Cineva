import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:cineva/app/theme/app_colors.dart';
import 'package:cineva/core/constants/app_constants.dart';
import 'package:cineva/core/localization/app_language.dart';
import 'package:cineva/core/localization/app_language_provider.dart';
import 'package:cineva/features/download/data/services/exact_stream_size_estimator.dart';
import 'package:cineva/features/download/data/services/video_download_service.dart';
import 'package:cineva/features/download/presentation/widgets/download_options_modal.dart';
import 'package:cineva/features/player/data/services/subtitle_service.dart';

void main() {
  group('ExactStreamSizeEstimator 4-Tier 99%-100% Accuracy Tests', () {
    HttpOverrides? savedOverrides;

    setUp(() {
      savedOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
    });

    tearDown(() {
      HttpOverrides.global = savedOverrides;
    });

    test(
      'Tier 1: Direct MP4 probe reads 100.00% exact size from HEAD and Range Content-Range fallback',
      () async {
        const exactFileSize = 1524713390; // 1.42 GB
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(server.close);

        server.listen((req) {
          if (req.uri.path == '/head_ok.mp4') {
            req.response.headers.set(
              HttpHeaders.contentLengthHeader,
              exactFileSize,
            );
            req.response.statusCode = HttpStatus.ok;
            req.response.close();
            return;
          }
          if (req.uri.path == '/range_only.mp4') {
            if (req.method == 'HEAD') {
              req.response.statusCode = HttpStatus.methodNotAllowed;
              req.response.close();
              return;
            }
            req.response.statusCode = HttpStatus.partialContent;
            req.response.headers.set(
              'content-range',
              'bytes 0-0/$exactFileSize',
            );
            req.response.add(const [0x00]);
            req.response.close();
            return;
          }
          req.response.statusCode = HttpStatus.notFound;
          req.response.close();
        });

        final estimator = ExactStreamSizeEstimator(Dio());
        final base = 'http://127.0.0.1:${server.port}';

        final headBytes = await estimator.probeExactResourceBytes(
          '$base/head_ok.mp4',
        );
        expect(headBytes, exactFileSize);

        final rangeBytes = await estimator.probeExactResourceBytes(
          '$base/range_only.mp4',
        );
        expect(rangeBytes, exactFileSize);

        expect(
          ExactStreamSizeEstimator.formatBytes(exactFileSize, isExact: true),
          '1.42 GB',
        );
        expect(
          ExactStreamSizeEstimator.formatBytes(exactFileSize, isExact: false),
          '~1.42 GB',
        );
      },
    );

    test(
      'Tier 2: HLS #EXT-X-BYTERANGE + #EXT-X-MAP calculates 100.00% exact byte sum',
      () async {
        final sb = StringBuffer()
          ..writeln('#EXTM3U')
          ..writeln('#EXT-X-VERSION:7')
          ..writeln('#EXT-X-MAP:URI="movie.mp4",BYTERANGE="1024@0"');
        int expectedTotal = 1024;
        int offset = 1024;
        for (int i = 0; i < 60; i++) {
          final segLen = 900000 + (i % 7) * 45000;
          expectedTotal += segLen;
          sb.writeln('#EXTINF:4.000,');
          sb.writeln('#EXT-X-BYTERANGE:$segLen@$offset');
          sb.writeln('movie.mp4');
          offset += segLen;
        }
        sb.writeln('#EXT-X-ENDLIST');

        final estimator = ExactStreamSizeEstimator(Dio());
        final est = await estimator.estimateMediaPlaylistBytes(
          playlistUrl: 'http://127.0.0.1/video.m3u8',
          preFetchedContent: sb.toString(),
        );

        expect(est, isNotNull);
        expect(est!.method, ExactSizeMethod.hlsByteRangeExact);
        expect(est.isExact, isTrue);
        expect(est.bytes, expectedTotal);
        expect(est.durationSeconds, closeTo(240.0, 0.01));
      },
    );

    test(
      'Tier 3A & 3B: Full Sweep (100% exact) and Stratified 24-Point Probe (>=99% exact on 180 VBR segments)',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(server.close);

        // Tier 3A: 20-segment playlist -> 100% exact full parallel HEAD sweep
        final shortSizes = List<int>.generate(
          20,
          (i) => 1200000 + (i * 31337) % 400000,
        );
        final shortExpected = shortSizes.reduce((a, b) => a + b);

        // Tier 3B: 180-segment realistic VBR movie -> >= 99.0% exact via stratified 24-point probing
        final longSizes = List<int>.generate(180, (i) {
          final t = i / 179.0;
          final envelope = 0.72 + 0.48 * math.sin(t * math.pi);
          final sceneRipple = 1.0 + 0.05 * math.cos(i * 1.7);
          return (1800000 * envelope * sceneRipple).round();
        });
        final longExpected = longSizes.reduce((a, b) => a + b);

        final shortM3u8 = StringBuffer('#EXTM3U\n#EXT-X-VERSION:3\n');
        for (int i = 0; i < shortSizes.length; i++) {
          shortM3u8.writeln('#EXTINF:4.000,\n/short_$i.ts');
        }
        shortM3u8.writeln('#EXT-X-ENDLIST');

        final longM3u8 = StringBuffer('#EXTM3U\n#EXT-X-VERSION:3\n');
        for (int i = 0; i < longSizes.length; i++) {
          longM3u8.writeln('#EXTINF:4.000,\n/long_$i.ts');
        }
        longM3u8.writeln('#EXT-X-ENDLIST');

        server.listen((req) {
          final path = req.uri.path;
          if (path == '/short.m3u8') {
            req.response.write(shortM3u8.toString());
            req.response.close();
            return;
          }
          if (path == '/long.m3u8') {
            req.response.write(longM3u8.toString());
            req.response.close();
            return;
          }
          final shortMatch = RegExp(r'^/short_(\d+)\.ts$').firstMatch(path);
          if (shortMatch != null) {
            final idx = int.parse(shortMatch.group(1)!);
            req.response.headers.set(
              HttpHeaders.contentLengthHeader,
              shortSizes[idx],
            );
            req.response.statusCode = HttpStatus.ok;
            req.response.close();
            return;
          }
          final longMatch = RegExp(r'^/long_(\d+)\.ts$').firstMatch(path);
          if (longMatch != null) {
            final idx = int.parse(longMatch.group(1)!);
            req.response.headers.set(
              HttpHeaders.contentLengthHeader,
              longSizes[idx],
            );
            req.response.statusCode = HttpStatus.ok;
            req.response.close();
            return;
          }
          req.response.statusCode = HttpStatus.notFound;
          req.response.close();
        });

        final estimator = ExactStreamSizeEstimator(Dio());
        final base = 'http://127.0.0.1:${server.port}';

        // Tier 3A: 100.00% exact
        final shortEst = await estimator.estimateMediaPlaylistBytes(
          playlistUrl: '$base/short.m3u8',
        );
        expect(shortEst, isNotNull);
        expect(shortEst!.method, ExactSizeMethod.hlsFullSweepExact);
        expect(shortEst.bytes, shortExpected);

        // Tier 3B: >= 99.0% accurate (relative error < 1.0%)
        final longEst = await estimator.estimateMediaPlaylistBytes(
          playlistUrl: '$base/long.m3u8',
          maxStratifiedSamples: 24,
          fullSweepThreshold: 48,
        );
        expect(longEst, isNotNull);
        expect(longEst!.method, ExactSizeMethod.hlsStratifiedExact);
        expect(longEst.isExact, isTrue);
        final relError = (longEst.bytes - longExpected).abs() / longExpected;
        expect(relError, lessThan(0.01));
      },
    );

    test(
      'Tier 4: computeLiveExactTotalBytes converges cleanly to 100.00% exact size',
      () {
        const trueVideoBytes = 1200000000;
        const trueAudioBytes = 120000000;
        const initBytes = 2048;
        const trueTotal = trueVideoBytes + trueAudioBytes + initBytes;

        final midTotal = ExactStreamSizeEstimator.computeLiveExactTotalBytes(
          downloadedVideoBytes: 600000000,
          downloadedVideoDurationSec: 3600,
          totalVideoDurationSec: 7200,
          downloadedAudioBytes: 60000000,
          downloadedAudioDurationSec: 3600,
          totalAudioDurationSec: 7200,
          initBytes: initBytes,
          initialEstimateBytes: 1300000000,
          completedSegments: 500,
          totalSegments: 1000,
        );
        expect(midTotal, trueTotal);

        final finalTotal = ExactStreamSizeEstimator.computeLiveExactTotalBytes(
          downloadedVideoBytes: trueVideoBytes,
          downloadedVideoDurationSec: 7200,
          totalVideoDurationSec: 7200,
          downloadedAudioBytes: trueAudioBytes,
          downloadedAudioDurationSec: 7200,
          totalAudioDurationSec: 7200,
          initBytes: initBytes,
          initialEstimateBytes: 1300000000,
          completedSegments: 1000,
          totalSegments: 1000,
        );
        expect(finalTotal, trueTotal);
      },
    );
  });

  group(
    'DownloadOptionsModal Minimalist Flat-List & Consistent Background Widget Tests',
    () {
      late Directory hiveTempDir;

      setUp(() async {
        hiveTempDir = await Directory.systemTemp.createTemp('cineva_dl_modal_');
        Hive.init(hiveTempDir.path);
        if (!Hive.isBoxOpen(AppConstants.settingsBox)) {
          await Hive.openBox(AppConstants.settingsBox);
        }
      });

      tearDown(() async {
        await Hive.close();
        if (await hiveTempDir.exists()) {
          await hiveTempDir.delete(recursive: true);
        }
      });

      testWidgets(
        'Renders minimalist flat-list Select Download Quality (no cards, no quality descriptions, exact sizes) and Select Subtitle on unified AppColors.background',
        (tester) async {
          const mockResolutions = [
            ResolutionOption(
              label: '1080p',
              title: '1080p Full HD',
              description: 'Full HD • Best & sharpest quality',
              estimatedSizeBytes: 1524713390,
              formattedSize: '1.42 GB',
              isExactSize: true,
              streamUrl: 'https://example.com/1080.m3u8',
            ),
            ResolutionOption(
              label: '720p',
              title: '720p HD',
              description: 'HD • Balanced clarity & storage',
              estimatedSizeBytes: 784334848,
              formattedSize: '748 MB',
              isExactSize: true,
              streamUrl: 'https://example.com/720.m3u8',
            ),
          ];

          final mockSubtitles = [
            SubtitleInfo(
              id: 'sub_id_1',
              language: 'id',
              languageName: 'Indonesian',
              fileName: 'Movie.2026.ID.srt',
              downloadCount: 1500,
              downloadUrl: 'https://example.com/id.vtt',
            ),
            SubtitleInfo(
              id: 'sub_en_1',
              language: 'en',
              languageName: 'English',
              fileName: 'Movie.2026.EN.srt',
              downloadCount: 2400,
              downloadUrl: 'https://example.com/en.vtt',
            ),
          ];

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                appLanguageProvider.overrideWith(
                  (ref) => AppLanguageNotifier(AppLanguage.en),
                ),
              ],
              child: MaterialApp(
                home: Scaffold(
                  body: DownloadOptionsModal(
                    tmdbId: 999,
                    mediaType: 'movie',
                    title: 'Inception',
                    releaseYear: '2010',
                    initialResolutionsForTest: mockResolutions,
                    initialSubtitlesForTest: mockSubtitles,
                  ),
                ),
              ),
            ),
          );

          await tester.pumpAndSettle();

          // 1. Consistent single Cineva black background on sheet root (no 2-tone AppColors.surface footer!)
          final rootBox = tester.widget<ColoredBox>(
            find.byKey(const Key('download_options_sheet_root')),
          );
          expect(rootBox.color, AppColors.background);

          // No Container in Step 1 should use card fill AppColors.surfaceVariant or footer AppColors.surface
          for (final c in tester.widgetList<Container>(find.byType(Container))) {
            final dec = c.decoration;
            final color = c.color ?? (dec is BoxDecoration ? dec.color : null);
            expect(color, isNot(AppColors.surface));
            expect(color, isNot(AppColors.surfaceVariant));
          }

          // 2. Step 1 ("Select Download Quality"): minimalist flat list with radio + label + exact size, NO descriptions!
          expect(find.text('Select Download Quality'), findsOneWidget);
          expect(find.text('1080p'), findsOneWidget);
          expect(find.text('1.42 GB'), findsOneWidget);
          expect(find.text('720p'), findsOneWidget);
          expect(find.text('748 MB'), findsOneWidget);
          expect(find.textContaining('Best & sharpest'), findsNothing);
          expect(find.textContaining('Balanced clarity'), findsNothing);
          expect(find.byType(Divider), findsWidgets);

          // 3. Advance to Step 2 ("Select Subtitle")
          await tester.tap(find.byKey(const Key('download_quality_next_btn')));
          await tester.pumpAndSettle();

          expect(find.text('Select Subtitle'), findsOneWidget);
          expect(
            find.byKey(const Key('download_subtitle_row_sub_id_1')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('download_subtitle_row_sub_en_1')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('download_subtitle_row_none')),
            findsOneWidget,
          );
          expect(find.text('Download (1.42 GB)'), findsOneWidget);
          expect(find.byType(Divider), findsWidgets);

          // No Container in Step 2 should use 2-tone AppColors.surface or card AppColors.surfaceVariant
          for (final c in tester.widgetList<Container>(find.byType(Container))) {
            final dec = c.decoration;
            final color = c.color ?? (dec is BoxDecoration ? dec.color : null);
            expect(color, isNot(AppColors.surface));
            expect(color, isNot(AppColors.surfaceVariant));
          }
        },
      );
    },
  );
}
