import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cineva/core/localization/app_language.dart';
import 'package:cineva/core/localization/app_language_provider.dart';
import 'package:cineva/core/utils/tmdb_genres.dart';
import 'package:cineva/features/home/domain/entities/movie.dart';
import 'package:cineva/features/home/presentation/widgets/movie_card.dart';
import 'package:cineva/features/home/presentation/widgets/section_header.dart';
import 'package:cineva/app/theme/app_colors.dart';

void main() {
  group('TmdbGenres utility tests', () {
    test('Correctly maps well-known movie genre IDs to Indonesian names', () {
      expect(TmdbGenres.getGenreName(28), equals('Aksi'));
      expect(TmdbGenres.getGenreName(12), equals('Petualangan'));
      expect(TmdbGenres.getGenreName(878), equals('Sci-Fi'));
      expect(TmdbGenres.getGenreName(18), equals('Drama'));
      expect(TmdbGenres.getGenreName(27), equals('Horor'));
      expect(TmdbGenres.getGenreName(99999), isEmpty);
    });

    test('Correctly formats multiple genres with separator', () {
      final formatted = TmdbGenres.getFormattedGenres([28, 878, 12], limit: 2);
      expect(formatted, equals('Aksi • Sci-Fi'));
    });

    test('Returns primary genre with fallback', () {
      expect(TmdbGenres.getPrimaryGenre([878, 28]), equals('Sci-Fi'));
      expect(TmdbGenres.getPrimaryGenre([], fallback: 'Film'), equals('Film'));
    });
  });

  group('AppColors Graphite Screening Room alignment tests', () {
    test('Primary color is Tungsten Amber and background matches black chromeRail seamlessly', () {
      expect(AppColors.primary, equals(const Color(0xFFF59E0B)));
      expect(AppColors.chromeRail, equals(const Color(0xFF0C0C0D)));
      expect(AppColors.background, equals(const Color(0xFF0C0C0D)));
      expect(AppColors.background, equals(AppColors.chromeRail));
      expect(AppColors.surface, equals(const Color(0xFF18181B)));
      expect(AppColors.primaryActionBg, equals(const Color(0xFFF2F0EC)));
    });
  });

  group('SectionHeader widget tests', () {
    testWidgets('Renders title, indicator bar, and action button', (tester) async {
      bool seeAllTapped = false;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appLanguageProvider.overrideWith((ref) => AppLanguageNotifier(AppLanguage.id)),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SectionHeader(
                title: 'Film Populer',
                icon: Icons.local_fire_department,
                onSeeAll: () => seeAllTapped = true,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Film Populer'), findsOneWidget);
      expect(find.text('Lihat Semua'), findsOneWidget);

      await tester.tap(find.text('Lihat Semua'));
      expect(seeAllTapped, isTrue);
    });
  });

  group('MovieCard and Top10MovieCard tests', () {
    const testMovie = Movie(
      id: 12345,
      title: 'Dune: Part Two',
      overview: 'Paul Atreides unites with Chani and the Fremen...',
      posterPath: '/8cdWjvZQUExUUTzyp4t6EDMubfO.jpg',
      backdropPath: '/xOMo8BRK7PfcJv9JCnx7s5200.jpg',
      voteAverage: 8.5,
      releaseDate: '2024-03-01',
      genreIds: [878, 12],
    );

    testWidgets('MovieCard renders clean poster with rating, title, and genre', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: MovieCard(movie: testMovie),
            ),
          ),
        ),
      );

      expect(find.text('Dune: Part Two'), findsOneWidget);
      expect(find.text('8.5'), findsOneWidget);
      expect(find.text('4K'), findsNothing);
      expect(find.text('Sci-Fi'), findsOneWidget);
    });

    testWidgets('MovieCard with isTv: true navigates to TV details or triggers custom onTap', (tester) async {
      bool tapped = false;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: MovieCard(
                movie: testMovie,
                isTv: true,
                onTap: () {
                  tapped = true;
                },
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byType(MovieCard));
      await tester.pumpAndSettle();

      expect(tapped, isTrue);
    });

    testWidgets('Top10MovieCard displays rank badge and rank number', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Top10MovieCard(movie: testMovie, rank: 1),
            ),
          ),
        ),
      );

      expect(find.text('1'), findsOneWidget);
      expect(find.text('#1'), findsOneWidget);
      expect(find.text('Dune: Part Two'), findsOneWidget);
    });
  });
}
