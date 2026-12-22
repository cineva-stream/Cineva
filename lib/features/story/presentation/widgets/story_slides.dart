import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/localization/app_language.dart';
import '../../../../core/localization/app_strings.dart';
import '../../domain/models/cineva_story_models.dart';
import 'story_ambient_background.dart';

/// Localized period pill label helper.
String storyPeriodLabel(StoryPeriod period, AppStrings s) {
  switch (period) {
    case StoryPeriod.thisMonth:
      return s.storyPeriodThisMonth;
    case StoryPeriod.lastMonth:
      return s.storyPeriodLastMonth;
    case StoryPeriod.thisYear:
      return s.storyPeriodThisYear;
    case StoryPeriod.allTime:
      return s.storyPeriodAllTime;
  }
}

/// Builds the active slide widget for [slideType].
Widget buildStorySlideContent({
  required StorySlideType slideType,
  required CinevaStoryData data,
  required AppStrings s,
  required AppLanguage lang,
}) {
  switch (slideType) {
    case StorySlideType.intro:
      return _SlideIntro(data: data, s: s);
    case StorySlideType.duration:
      return _SlideDuration(data: data, s: s, lang: lang);
    case StorySlideType.chronotype:
      return _SlideChronotype(data: data, s: s, lang: lang);
    case StorySlideType.searchJourney:
      return _SlideSearchJourney(data: data, s: s);
    case StorySlideType.genreDna:
      return _SlideGenreDna(data: data, s: s, lang: lang);
    case StorySlideType.topTitles:
      return _SlideTopTitles(data: data, s: s, lang: lang);
    case StorySlideType.summaryCard:
      return _SlideSummaryCard(data: data, s: s, lang: lang);
  }
}

// ── Shared Minimalist Slide Elements ────────────────────────────────────────

class _KickerBadge extends StatelessWidget {
  final String text;
  final Color accent;
  final IconData? icon;

  const _KickerBadge({
    required this.text,
    required this.accent,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: accent.withValues(alpha: 0.32), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: accent),
            const SizedBox(width: 6),
          ],
          Text(
            text,
            style: GoogleFonts.plusJakartaSans(
              color: accent,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatGlassTile extends StatelessWidget {
  final String label;
  final String value;
  final Color accent;

  const _StatGlassTile({
    required this.label,
    required this.value,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              color: AppColors.textSecondary,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: GoogleFonts.plusJakartaSans(
              color: accent,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Slide 1: Intro Personal ─────────────────────────────────────────────────

class _SlideIntro extends StatelessWidget {
  final CinevaStoryData data;
  final AppStrings s;

  const _SlideIntro({required this.data, required this.s});

  @override
  Widget build(BuildContext context) {
    final accent = StorySlidePalette.forSlide(StorySlideType.intro).accent;
    final periodText = storyPeriodLabel(data.period, s).toUpperCase();

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 72, 28, 92),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _KickerBadge(
            text: '${s.storyTitle.toUpperCase()} • $periodText',
            accent: accent,
            icon: Iconsax.video_play,
          )
              .animate()
              .fadeIn(duration: 380.ms)
              .slideY(begin: 0.25, end: 0, curve: Curves.easeOutCubic),
          const SizedBox(height: 28),
          Text(
            s.storyIntroGreeting(data.userName),
            style: GoogleFonts.plusJakartaSans(
              color: AppColors.textSecondary,
              fontSize: 22,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.3,
            ),
          )
              .animate(delay: 140.ms)
              .fadeIn(duration: 420.ms)
              .slideY(begin: 0.2, end: 0),
          const SizedBox(height: 10),
          Text(
            s.storyIntroHeadline,
            style: GoogleFonts.plusJakartaSans(
              color: Colors.white,
              fontSize: 36,
              height: 1.12,
              fontWeight: FontWeight.w800,
              letterSpacing: -1.0,
            ),
          )
              .animate(delay: 260.ms)
              .fadeIn(duration: 480.ms)
              .slideY(begin: 0.18, end: 0, curve: Curves.easeOutCubic),
          const SizedBox(height: 22),
          Text(
            s.storyIntroBody(data.totalWatchedEntries),
            style: GoogleFonts.plusJakartaSans(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 15.5,
              height: 1.55,
              fontWeight: FontWeight.w400,
            ),
          )
              .animate(delay: 420.ms)
              .fadeIn(duration: 460.ms)
              .slideY(begin: 0.15, end: 0),
          const SizedBox(height: 36),
          Row(
            children: [
              _MiniIntroPill(
                icon: Iconsax.video_square,
                value: '${data.moviesCount}',
                label: s.tr('Film', 'Movies', 'फ़िल्में'),
              ),
              const SizedBox(width: 10),
              _MiniIntroPill(
                icon: Iconsax.monitor,
                value: '${data.episodesCount}',
                label: s.tr('Episode', 'Episodes', 'एपिसोड'),
              ),
              const SizedBox(width: 10),
              _MiniIntroPill(
                icon: Iconsax.calendar_1,
                value: '${data.activeDaysCount}',
                label: s.tr('Hari Aktif', 'Active Days', 'सक्रिय दिन'),
              ),
            ],
          )
              .animate(delay: 560.ms)
              .fadeIn(duration: 460.ms)
              .slideY(begin: 0.16, end: 0),
        ],
      ),
    );
  }
}

class _MiniIntroPill extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;

  const _MiniIntroPill({
    required this.icon,
    required this.value,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.055),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 15, color: AppColors.primary),
            const SizedBox(height: 8),
            Text(
              value,
              style: GoogleFonts.plusJakartaSans(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                color: AppColors.textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Slide 2: Total & Average Watch Duration ─────────────────────────────────

class _SlideDuration extends StatelessWidget {
  final CinevaStoryData data;
  final AppStrings s;
  final AppLanguage lang;

  const _SlideDuration({
    required this.data,
    required this.s,
    required this.lang,
  });

  @override
  Widget build(BuildContext context) {
    final accent = StorySlidePalette.forSlide(StorySlideType.duration).accent;

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 72, 28, 92),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _KickerBadge(
            text: s.storyDurationKicker,
            accent: accent,
            icon: Iconsax.clock,
          ).animate().fadeIn(duration: 350.ms).slideY(begin: 0.2, end: 0),
          const SizedBox(height: 22),
          Text(
            s.storyDurationHeadline,
            style: GoogleFonts.plusJakartaSans(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 18,
              height: 1.35,
              fontWeight: FontWeight.w600,
            ),
          ).animate(delay: 120.ms).fadeIn(duration: 420.ms),
          const SizedBox(height: 18),
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0.0, end: 1.0),
            duration: const Duration(milliseconds: 1150),
            curve: Curves.easeOutExpo,
            builder: (context, progress, _) {
              final scaledMins =
                  math.max(1, (data.totalMinutes * progress).round());
              final h = scaledMins ~/ 60;
              final m = scaledMins % 60;
              final bigText = h > 0
                  ? (lang.isIndonesian
                      ? '${h}j ${m}m'
                      : (lang.isHindi ? '$hघं $mमि' : '${h}h ${m}m'))
                  : (lang.isIndonesian
                      ? '$m mnt'
                      : (lang.isHindi ? '$m मि' : '$m min'));
              return FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  bigText,
                  style: GoogleFonts.plusJakartaSans(
                    color: Colors.white,
                    fontSize: 64,
                    height: 1.0,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -2.0,
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 28),
          Row(
            children: [
              Expanded(
                child: _StatGlassTile(
                  label: s.storyAvgPerDayLabel,
                  value: data.formattedMinutes(
                    data.avgMinutesPerActiveDay,
                    lang,
                  ),
                  accent: accent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _StatGlassTile(
                  label: s.storyAvgPerSessionLabel,
                  value: data.formattedMinutes(
                    data.avgMinutesPerSession,
                    lang,
                  ),
                  accent: Colors.white,
                ),
              ),
            ],
          )
              .animate(delay: 380.ms)
              .fadeIn(duration: 450.ms)
              .slideY(begin: 0.2, end: 0),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: accent.withValues(alpha: 0.25)),
            ),
            child: Row(
              children: [
                Icon(Iconsax.ticket_star, size: 18, color: accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    s.storyTicketsSavedNote(data.estimatedTicketsSaved),
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.white.withValues(alpha: 0.9),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          )
              .animate(delay: 540.ms)
              .fadeIn(duration: 450.ms)
              .slideY(begin: 0.16, end: 0),
        ],
      ),
    );
  }
}

// ── Slide 3: Chronotype & Weekly Rhythm ─────────────────────────────────────

class _SlideChronotype extends StatelessWidget {
  final CinevaStoryData data;
  final AppStrings s;
  final AppLanguage lang;

  const _SlideChronotype({
    required this.data,
    required this.s,
    required this.lang,
  });

  IconData _chronotypeIcon(WatchChronotype c) {
    switch (c) {
      case WatchChronotype.earlyBird:
        return Iconsax.sun_1;
      case WatchChronotype.afternoonBinger:
        return Iconsax.sun_fog;
      case WatchChronotype.primeTimeWatcher:
        return Iconsax.star_1;
      case WatchChronotype.nightOwl:
        return Iconsax.moon;
      case WatchChronotype.midnightMarathoner:
        return Iconsax.flash_1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = StorySlidePalette.forSlide(StorySlideType.chronotype).accent;
    final maxBar = data.weeklyMinutesByWeekday.fold<int>(
      1,
      (prev, val) => val > prev ? val : prev,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 72, 28, 92),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _KickerBadge(
            text: s.storyChronotypeKicker,
            accent: accent,
            icon: _chronotypeIcon(data.chronotype),
          ).animate().fadeIn(duration: 350.ms).slideY(begin: 0.2, end: 0),
          const SizedBox(height: 22),
          Text(
            data.chronotype.localizedTitle(lang),
            style: GoogleFonts.plusJakartaSans(
              color: Colors.white,
              fontSize: 36,
              height: 1.1,
              fontWeight: FontWeight.w900,
              letterSpacing: -1.0,
            ),
          )
              .animate(delay: 140.ms)
              .fadeIn(duration: 450.ms)
              .slideY(begin: 0.18, end: 0),
          const SizedBox(height: 12),
          Text(
            data.chronotype.localizedSubtitle(lang),
            style: GoogleFonts.plusJakartaSans(
              color: Colors.white.withValues(alpha: 0.8),
              fontSize: 15,
              height: 1.5,
            ),
          ).animate(delay: 260.ms).fadeIn(duration: 440.ms),
          const SizedBox(height: 20),
          Text(
            s.storyPeakHourLabel(
              data.formattedPeakHour,
              data.peakHourSharePercent,
            ),
            style: GoogleFonts.plusJakartaSans(
              color: accent,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ).animate(delay: 340.ms).fadeIn(duration: 420.ms),
          const SizedBox(height: 24),
          // 7-day animated rhythm chart
          Container(
            padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.045),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              children: [
                SizedBox(
                  height: 96,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: List.generate(7, (i) {
                      final mins = i < data.weeklyMinutesByWeekday.length
                          ? data.weeklyMinutesByWeekday[i]
                          : 0;
                      final ratio =
                          maxBar > 0 ? (mins / maxBar).clamp(0.08, 1.0) : 0.08;
                      final isFav = i == data.favoriteWeekdayIndex;
                      return Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: TweenAnimationBuilder<double>(
                                    tween: Tween(begin: 0.0, end: ratio),
                                    duration: Duration(
                                      milliseconds: 520 + (i * 80),
                                    ),
                                    curve: Curves.easeOutCubic,
                                    builder: (context, hRatio, _) {
                                      return FractionallySizedBox(
                                        heightFactor: hRatio,
                                        widthFactor: 0.72,
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: isFav
                                                ? accent
                                                : Colors.white
                                                    .withValues(alpha: 0.2),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                s.storyWeekdayShort(i),
                                style: GoogleFonts.plusJakartaSans(
                                  color: isFav
                                      ? Colors.white
                                      : AppColors.textSecondary,
                                  fontSize: 11,
                                  fontWeight:
                                      isFav ? FontWeight.w700 : FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  s.storyFavoriteDayNote(
                    s.storyWeekdayFull(data.favoriteWeekdayIndex),
                    data.longestStreakDays,
                  ),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(
                    color: Colors.white.withValues(alpha: 0.78),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ).animate(delay: 420.ms).fadeIn(duration: 460.ms),
        ],
      ),
    );
  }
}

// ── Slide 4: Search Journey ─────────────────────────────────────────────────

class _SlideSearchJourney extends StatelessWidget {
  final CinevaStoryData data;
  final AppStrings s;

  const _SlideSearchJourney({required this.data, required this.s});

  @override
  Widget build(BuildContext context) {
    final accent =
        StorySlidePalette.forSlide(StorySlideType.searchJourney).accent;
    final top = data.topSearches.isNotEmpty ? data.topSearches.first : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 72, 28, 92),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _KickerBadge(
            text: s.storySearchKicker,
            accent: accent,
            icon: Iconsax.search_normal_1,
          ).animate().fadeIn(duration: 350.ms).slideY(begin: 0.2, end: 0),
          const SizedBox(height: 22),
          Text(
            s.storySearchHeadline(data.totalSearchesCount),
            style: GoogleFonts.plusJakartaSans(
              color: Colors.white,
              fontSize: 28,
              height: 1.18,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.7,
            ),
          )
              .animate(delay: 140.ms)
              .fadeIn(duration: 450.ms)
              .slideY(begin: 0.18, end: 0),
          if (top != null) ...[
            const SizedBox(height: 26),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: accent.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.storyTopSearchBadge,
                    style: GoogleFonts.plusJakartaSans(
                      color: accent,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.0,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '“${top.displayTerm}”',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                    ),
                  ),
                  if (top.count > 1) ...[
                    const SizedBox(height: 4),
                    Text(
                      '${top.count}×',
                      style: GoogleFonts.plusJakartaSans(
                        color: accent,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            )
                .animate(delay: 280.ms)
                .fadeIn(duration: 460.ms)
                .scale(begin: const Offset(0.95, 0.95), end: const Offset(1, 1)),
          ],
          const SizedBox(height: 22),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: List.generate(data.topSearches.length, (i) {
              final item = data.topSearches[i];
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: i == 0 ? 0.12 : 0.06),
                  borderRadius: BorderRadius.circular(100),
                  border: Border.all(
                    color: i == 0
                        ? accent.withValues(alpha: 0.5)
                        : Colors.white.withValues(alpha: 0.1),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.displayTerm,
                      style: GoogleFonts.plusJakartaSans(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (item.count > 1) ...[
                      const SizedBox(width: 6),
                      Text(
                        '${item.count}×',
                        style: GoogleFonts.plusJakartaSans(
                          color: accent,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ],
                ),
              )
                  .animate(delay: Duration(milliseconds: 380 + i * 75))
                  .fadeIn(duration: 360.ms)
                  .slideY(begin: 0.2, end: 0);
            }),
          ),
        ],
      ),
    );
  }
}

// ── Slide 5: Genre DNA ──────────────────────────────────────────────────────

class _SlideGenreDna extends StatelessWidget {
  final CinevaStoryData data;
  final AppStrings s;
  final AppLanguage lang;

  const _SlideGenreDna({
    required this.data,
    required this.s,
    required this.lang,
  });

  @override
  Widget build(BuildContext context) {
    final accent = StorySlidePalette.forSlide(StorySlideType.genreDna).accent;
    final topGenre = data.topGenres.isNotEmpty
        ? data.topGenres.first.localizedLabel(lang)
        : 'Cinema';

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 72, 28, 92),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _KickerBadge(
            text: s.storyGenreKicker,
            accent: accent,
            icon: Iconsax.heart,
          ).animate().fadeIn(duration: 350.ms).slideY(begin: 0.2, end: 0),
          const SizedBox(height: 22),
          Text(
            s.storyGenreHeadline(topGenre),
            style: GoogleFonts.plusJakartaSans(
              color: Colors.white,
              fontSize: 30,
              height: 1.15,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.7,
            ),
          )
              .animate(delay: 140.ms)
              .fadeIn(duration: 460.ms)
              .slideY(begin: 0.18, end: 0),
          const SizedBox(height: 28),
          ...List.generate(math.min(4, data.topGenres.length), (i) {
            final g = data.topGenres[i];
            final pct = (g.percentage * 100).round().clamp(1, 100);
            final isTop = i == 0;
            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          g.localizedLabel(lang),
                          style: GoogleFonts.plusJakartaSans(
                            color: isTop
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.8),
                            fontSize: isTop ? 16 : 14.5,
                            fontWeight:
                                isTop ? FontWeight.w800 : FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        '$pct%',
                        style: GoogleFonts.plusJakartaSans(
                          color: isTop ? accent : AppColors.textSecondary,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(100),
                    child: Container(
                      height: isTop ? 11 : 8,
                      width: double.infinity,
                      color: Colors.white.withValues(alpha: 0.09),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(
                          begin: 0.0,
                          end: g.percentage.clamp(0.06, 1.0),
                        ),
                        duration: Duration(milliseconds: 650 + i * 140),
                        curve: Curves.easeOutCubic,
                        builder: (context, val, _) {
                          return FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: val,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: isTop
                                    ? LinearGradient(
                                        colors: [accent, AppColors.primary],
                                      )
                                    : null,
                                color: isTop
                                    ? null
                                    : Colors.white.withValues(alpha: 0.42),
                                borderRadius: BorderRadius.circular(100),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}

// ── Slide 6: Top Movies & Series ────────────────────────────────────────────

class _SlideTopTitles extends StatelessWidget {
  final CinevaStoryData data;
  final AppStrings s;
  final AppLanguage lang;

  const _SlideTopTitles({
    required this.data,
    required this.s,
    required this.lang,
  });

  @override
  Widget build(BuildContext context) {
    final accent = StorySlidePalette.forSlide(StorySlideType.topTitles).accent;
    final top1 = data.topTitles.isNotEmpty ? data.topTitles.first : null;
    final runnersUp =
        data.topTitles.length > 1 ? data.topTitles.sublist(1) : const [];

    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 70, 26, 90),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _KickerBadge(
            text: s.storyTopTitlesKicker,
            accent: accent,
            icon: Iconsax.crown_1,
          ).animate().fadeIn(duration: 350.ms).slideY(begin: 0.2, end: 0),
          const SizedBox(height: 14),
          Text(
            s.storyTopTitlesHeadline,
            style: GoogleFonts.plusJakartaSans(
              color: Colors.white,
              fontSize: 24,
              height: 1.2,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
            ),
          ).animate(delay: 120.ms).fadeIn(duration: 420.ms),
          if (top1 != null) ...[
            const SizedBox(height: 22),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.065),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: accent.withValues(alpha: 0.42)),
              ),
              child: Row(
                children: [
                  _StoryPosterThumb(
                    posterPath: top1.posterPath,
                    width: 82,
                    height: 118,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '#1',
                            style: GoogleFonts.plusJakartaSans(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          top1.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          top1.formattedSubtitle(lang),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          top1.formattedDuration(lang),
                          style: GoogleFonts.plusJakartaSans(
                            color: accent,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            )
                .animate(delay: 240.ms)
                .fadeIn(duration: 460.ms)
                .scale(begin: const Offset(0.95, 0.95), end: const Offset(1, 1)),
          ],
          if (runnersUp.isNotEmpty) ...[
            const SizedBox(height: 14),
            ...List.generate(runnersUp.length, (idx) {
              final item = runnersUp[idx];
              final rank = idx + 2;
              return Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.045),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: Row(
                    children: [
                      Text(
                        '#$rank',
                        style: GoogleFonts.plusJakartaSans(
                          color: AppColors.textSecondary,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 12),
                      _StoryPosterThumb(
                        posterPath: item.posterPath,
                        width: 40,
                        height: 56,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                color: Colors.white,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              item.formattedSubtitle(lang),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                color: AppColors.textSecondary,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        item.formattedDuration(lang),
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                )
                    .animate(delay: Duration(milliseconds: 380 + idx * 110))
                    .fadeIn(duration: 420.ms)
                    .slideX(begin: 0.08, end: 0),
              );
            }),
          ],
        ],
      ),
    );
  }
}

class _StoryPosterThumb extends StatelessWidget {
  final String? posterPath;
  final double width;
  final double height;

  const _StoryPosterThumb({
    required this.posterPath,
    required this.width,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    final hasPoster = posterPath != null && posterPath!.isNotEmpty;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: width,
        height: height,
        child: hasPoster
            ? CachedNetworkImage(
                imageUrl: ApiConstants.imageUrl(
                  posterPath,
                  size: ApiConstants.posterMedium,
                ),
                fit: BoxFit.cover,
                errorWidget: (_, _, _) => _fallbackBox(),
                placeholder: (_, _) => _fallbackBox(),
              )
            : _fallbackBox(),
      ),
    );
  }

  Widget _fallbackBox() {
    return Container(
      color: AppColors.surfaceElevated,
      alignment: Alignment.center,
      child: Icon(
        Iconsax.video_square,
        color: AppColors.textMuted,
        size: 22,
      ),
    );
  }
}

// ── Slide 7: Persona & Shareable Summary Card ───────────────────────────────

class _SlideSummaryCard extends StatelessWidget {
  final CinevaStoryData data;
  final AppStrings s;
  final AppLanguage lang;

  const _SlideSummaryCard({
    required this.data,
    required this.s,
    required this.lang,
  });

  @override
  Widget build(BuildContext context) {
    final top1 = data.topTitles.isNotEmpty ? data.topTitles.first : null;
    final topGenre = data.topGenres.isNotEmpty
        ? data.topGenres.first.localizedLabel(lang)
        : '—';
    final topSearch =
        data.topSearches.isNotEmpty ? data.topSearches.first.displayTerm : null;
    final periodText = storyPeriodLabel(data.period, s);

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 68, 24, 92),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _KickerBadge(
            text: '${s.storySummaryKicker} • ${periodText.toUpperCase()}',
            accent: AppColors.primary,
            icon: Iconsax.award,
          ).animate().fadeIn(duration: 350.ms),
          const SizedBox(height: 16),
          // Consolidated 9:16 cinema summary poster card
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF141417).withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.38),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.14),
                  blurRadius: 32,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // User identity & persona badge
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            data.userName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                            ),
                          ),
                          Text(
                            '@${data.username}',
                            style: GoogleFonts.plusJakartaSans(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        data.personaTitle,
                        style: GoogleFonts.plusJakartaSans(
                          color: AppColors.primary,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Divider(
                  color: Colors.white.withValues(alpha: 0.08),
                  height: 1,
                ),
                const SizedBox(height: 16),
                // Key 2x2 summary grid
                Row(
                  children: [
                    Expanded(
                      child: _SummaryMetricCell(
                        label: s.tr('Total Waktu', 'Total Time', 'कुल समय'),
                        value: data.formattedTotalDuration(lang),
                        highlight: true,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _SummaryMetricCell(
                        label: s.storyAvgPerDayLabel,
                        value: data.formattedMinutes(
                          data.avgMinutesPerActiveDay,
                          lang,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _SummaryMetricCell(
                        label: s.tr('Genre #1', '#1 Genre', '#1 जॉनर'),
                        value: topGenre,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _SummaryMetricCell(
                        label: s.tr('Ritme', 'Rhythm', 'समय'),
                        value: data.chronotype.localizedTitle(lang),
                      ),
                    ),
                  ],
                ),
                if (top1 != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.045),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        _StoryPosterThumb(
                          posterPath: top1.posterPath,
                          width: 38,
                          height: 54,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.tr(
                                  'Tontonan #1',
                                  '#1 Top Watch',
                                  '#1 पसंदीदा',
                                ),
                                style: GoogleFonts.plusJakartaSans(
                                  color: AppColors.primary,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                top1.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (topSearch != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(
                        Iconsax.search_normal_1,
                        size: 13,
                        color: AppColors.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${s.tr('Pencarian #1', 'Top Search', 'टॉप खोज')}: “$topSearch”',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          )
              .animate(delay: 160.ms)
              .fadeIn(duration: 480.ms)
              .scale(begin: const Offset(0.96, 0.96), end: const Offset(1, 1)),
        ],
      ),
    );
  }
}

class _SummaryMetricCell extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;

  const _SummaryMetricCell({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.plusJakartaSans(
            color: AppColors.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.plusJakartaSans(
            color: highlight ? AppColors.primary : Colors.white,
            fontSize: highlight ? 20 : 15,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}
