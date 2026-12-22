import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/cineva_tokens.dart';
import '../../../../core/platform/edge_to_edge.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../../core/platform/device_form_factor.dart';
import '../../../../shared/widgets/tv_focusable.dart';
import '../../../watchlist/data/watchlist_repository.dart';
import '../../data/models/airing_show_model.dart';
import '../../data/models/upcoming_media_model.dart';
import '../providers/calendar_providers.dart';

class AiringCalendarScreen extends ConsumerStatefulWidget {
  const AiringCalendarScreen({super.key});

  @override
  ConsumerState<AiringCalendarScreen> createState() =>
      _AiringCalendarScreenState();
}

class _AiringCalendarScreenState extends ConsumerState<AiringCalendarScreen> {
  final ScrollController _dateScrollController = ScrollController();
  final ScrollController _upcomingDateScrollController = ScrollController();

  // Generate 14 days around today: 3 days in the past, today, 10 days in future
  late final List<DateTime> _dates;
  late final List<DateTime> _upcomingDates;
  late final DateTime _today;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _today = DateTime(now.year, now.month, now.day);
    _dates = List.generate(14, (i) {
      return _today.add(Duration(days: i - 3));
    });
    // For Coming Soon: 14 days starting from today into the future
    _upcomingDates = List.generate(14, (i) {
      return _today.add(Duration(days: i));
    });

    // Auto-scroll to today after layout
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_dateScrollController.hasClients) {
        _dateScrollController.animateTo(
          210.0,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  void dispose() {
    _dateScrollController.dispose();
    _upcomingDateScrollController.dispose();
    super.dispose();
  }

  String _getDayName(DateTime date, AppStrings s) {
    const enDays = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    const idDays = ['SEN', 'SEL', 'RAB', 'KAM', 'JUM', 'SAB', 'MIN'];
    const hiDays = ['सोम', 'मंगल', 'बुध', 'गुरु', 'शुक्र', 'शनि', 'रवि'];
    final idx = date.weekday - 1;
    return s.tr(idDays[idx], enDays[idx], hiDays[idx]);
  }

  String _getMonthName(DateTime date, AppStrings s) {
    const enMonths = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    const idMonths = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'Mei',
      'Jun',
      'Jul',
      'Agu',
      'Sep',
      'Okt',
      'Nov',
      'Des',
    ];
    const hiMonths = [
      'जन',
      'फ़र',
      'मार्च',
      'अप्रैल',
      'मई',
      'जून',
      'जुल',
      'अग',
      'सित',
      'अक्टू',
      'नव',
      'दिस',
    ];
    final idx = date.month - 1;
    return s.tr(idMonths[idx], enMonths[idx], hiMonths[idx]);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final activeTab = ref.watch(calendarActiveTabProvider);
    final selectedDate = ref.watch(selectedCalendarDateProvider);
    final selectedUpcomingDate = ref.watch(selectedUpcomingDateProvider);
    final selectedCategory = ref.watch(selectedCalendarCategoryProvider);
    final upcomingCategory = ref.watch(upcomingCategoryFilterProvider);
    final scheduleAsync = ref.watch(calendarScheduleProvider);
    final upcomingAsync = ref.watch(upcomingMediaListProvider);

    final isSelectedDateToday =
        selectedDate.year == _today.year &&
        selectedDate.month == _today.month &&
        selectedDate.day == _today.day;

    final isUpcomingDateToday =
        selectedUpcomingDate != null &&
        selectedUpcomingDate.year == _today.year &&
        selectedUpcomingDate.month == _today.month &&
        selectedUpcomingDate.day == _today.day;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Top Header Bar ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () =>
                        context.canPop() ? context.pop() : context.go('/'),
                    icon: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceVariant,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.hairline,
                        ),
                      ),
                      child: Icon(
                        Icons.arrow_back_rounded,
                        color: AppColors.textPrimary,
                        size: 20,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          activeTab == 0 ? s.calendarTitle : s.upcomingTitle,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                            letterSpacing: -0.3,
                          ),
                        ),
                        Text(
                          activeTab == 0
                              ? '${selectedDate.day} ${_getMonthName(selectedDate, s)} ${selectedDate.year}${isSelectedDateToday ? ' • ${s.calendarToday}' : ''}'
                              : (selectedUpcomingDate == null
                                    ? s.upcomingSubtitle
                                    : '${selectedUpcomingDate.day} ${_getMonthName(selectedUpcomingDate, s)} ${selectedUpcomingDate.year}${isUpcomingDateToday ? ' • ${s.calendarToday}' : ''}'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (activeTab == 0 && !isSelectedDateToday)
                    TextButton.icon(
                      onPressed: () {
                        ref.read(selectedCalendarDateProvider.notifier).state =
                            _today;
                        if (_dateScrollController.hasClients) {
                          _dateScrollController.animateTo(
                            210.0,
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeOutCubic,
                          );
                        }
                      },
                      style: TextButton.styleFrom(
                        backgroundColor: AppColors.primary.withValues(
                          alpha: 0.15,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                          side: BorderSide(
                            color: AppColors.primary,
                            width: 1,
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                      ),
                      icon: Icon(
                        Iconsax.calendar_1,
                        size: 14,
                        color: AppColors.primary,
                      ),
                      label: Text(
                        s.calendarToday,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    )
                  else if (activeTab == 1 && selectedUpcomingDate != null)
                    TextButton.icon(
                      onPressed: () {
                        ref.read(selectedUpcomingDateProvider.notifier).state =
                            null;
                      },
                      style: TextButton.styleFrom(
                        backgroundColor: AppColors.primary.withValues(
                          alpha: 0.15,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                          side: BorderSide(
                            color: AppColors.primary,
                            width: 1,
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                      ),
                      icon: Icon(
                        Iconsax.calendar_tick,
                        size: 14,
                        color: AppColors.primary,
                      ),
                      label: Text(
                        s.upcomingFilterAll,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                ],
              ),
            ),

            // ── Minimalist 2-Tab Switcher ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: AppColors.surfaceVariant.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _buildTopTabItem(
                        context,
                        ref,
                        index: 0,
                        icon: Iconsax.calendar_1,
                        label: s.calendarTabWeekly,
                        isActive: activeTab == 0,
                      ),
                    ),
                    Expanded(
                      child: _buildTopTabItem(
                        context,
                        ref,
                        index: 1,
                        icon: Iconsax.timer_1,
                        label: s.calendarTabUpcoming,
                        isActive: activeTab == 1,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 10),

            // ── TAB CONTENT ──
            if (activeTab == 0) ...[
              // ── TAB 1: WEEKLY AIRING SCHEDULE ──
              // Horizontal Date Ribbon
              SizedBox(
                height: 74,
                child: ListView.separated(
                  controller: _dateScrollController,
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _dates.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    final date = _dates[index];
                    final isSelected =
                        date.year == selectedDate.year &&
                        date.month == selectedDate.month &&
                        date.day == selectedDate.day;
                    final isDateToday =
                        date.year == _today.year &&
                        date.month == _today.month &&
                        date.day == _today.day;

                    return TvFocusable(
                      onTap: () {
                        ref.read(selectedCalendarDateProvider.notifier).state =
                            date;
                      },
                      borderRadius: BorderRadius.circular(
                        CinevaTokens.radiusControl,
                      ),
                      child: AnimatedContainer(
                        duration: CinevaTokens.durationMedium,
                        curve: CinevaTokens.curve,
                        width: 58,
                        decoration: BoxDecoration(
                          color: isSelected
                              ? AppColors.primaryActionBg
                              : AppColors.surface,
                          borderRadius: BorderRadius.circular(
                            CinevaTokens.radiusControl,
                          ),
                          border: Border.all(
                            color: isSelected
                                ? AppColors.primaryActionBg
                                : (isDateToday
                                      ? AppColors.primary.withValues(alpha: 0.5)
                                      : AppColors.hairline),
                            width: 1.0,
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              _getDayName(date, s),
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                fontWeight: isSelected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: isSelected
                                    ? AppColors.primaryActionFg
                                    : (isDateToday
                                          ? AppColors.primary
                                          : AppColors.textMuted),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              date.day.toString(),
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 19,
                                fontWeight: FontWeight.w600,
                                color: isSelected
                                    ? AppColors.primaryActionFg
                                    : AppColors.textPrimary,
                              ),
                            ),
                            if (isDateToday && !isSelected)
                              Container(
                                margin: const EdgeInsets.only(top: 2),
                                width: 4,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: AppColors.primary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),

              const SizedBox(height: 12),

              // Category Filter Chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    _buildCategoryChip(
                      context,
                      ref,
                      id: 'all',
                      label: s.calendarFilterAll,
                      isSelected: selectedCategory == 'all',
                    ),
                    const SizedBox(width: 8),
                    _buildCategoryChip(
                      context,
                      ref,
                      id: 'anime',
                      label: s.calendarFilterAnime,
                      isSelected: selectedCategory == 'anime',
                    ),
                    const SizedBox(width: 8),
                    _buildCategoryChip(
                      context,
                      ref,
                      id: 'kdrama',
                      label: s.calendarFilterKdrama,
                      isSelected: selectedCategory == 'kdrama',
                    ),
                    const SizedBox(width: 8),
                    _buildCategoryChip(
                      context,
                      ref,
                      id: 'western',
                      label: s.calendarFilterWestern,
                      isSelected: selectedCategory == 'western',
                    ),
                    const SizedBox(width: 8),
                    _buildCategoryChip(
                      context,
                      ref,
                      id: 'indonesian',
                      label: s.calendarFilterIndonesian,
                      isSelected: selectedCategory == 'indonesian',
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 8),

              // Airing Show List
              Expanded(
                child: scheduleAsync.when(
                  data: (shows) {
                    if (shows.isEmpty) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Iconsax.calendar_remove,
                                size: 56,
                                color: AppColors.textMuted,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                s.calendarNoShows,
                                textAlign: TextAlign.center,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                s.calendarNoShowsSub,
                                textAlign: TextAlign.center,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    return LayoutBuilder(
                      builder: (context, constraints) {
                        final gridCols = adaptiveHorizontalCardGridColumns(
                          constraints.maxWidth,
                          isTv: gIsTv,
                        );
                        if (gridCols >= 2) {
                          return GridView.builder(
                            padding: EdgeInsets.fromLTRB(
                              20,
                              8,
                              20,
                              CinevaEdgeToEdge.scrollBottomPadding(context),
                            ),
                            physics: const BouncingScrollPhysics(),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: gridCols,
                                  mainAxisExtent: 132,
                                  crossAxisSpacing: 14,
                                  mainAxisSpacing: 12,
                                ),
                            itemCount: shows.length,
                            itemBuilder: (context, index) {
                              final show = shows[index];
                              return _AiringShowListItem(
                                show: show,
                                index: index,
                                s: s,
                                isGridCard: true,
                              );
                            },
                          );
                        }
                        return ListView.separated(
                          padding: EdgeInsets.fromLTRB(
                            16,
                            4,
                            16,
                            CinevaEdgeToEdge.scrollBottomPadding(context),
                          ),
                          physics: const BouncingScrollPhysics(),
                          itemCount: shows.length,
                          separatorBuilder: (_, _) => Divider(
                            color: AppColors.hairline,
                            height: 1,
                            thickness: 0.8,
                          ),
                          itemBuilder: (context, index) {
                            final show = shows[index];
                            return _AiringShowListItem(
                              show: show,
                              index: index,
                              s: s,
                              isGridCard: false,
                            );
                          },
                        );
                      },
                    );
                  },
                  loading: () => Center(
                    child: CircularProgressIndicator(color: AppColors.primary),
                  ),
                  error: (error, stack) => Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Iconsax.warning_2,
                          size: 48,
                          color: AppColors.textMuted,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          s.tr(
                            'Gagal memuat jadwal tayang',
                            'Failed to load schedule',
                            'प्रसारण समय-सारणी लोड करने में विफल',
                          ),
                          style: GoogleFonts.plusJakartaSans(
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        ElevatedButton(
                          onPressed: () =>
                              ref.invalidate(calendarScheduleProvider),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.black,
                          ),
                          child: Text(s.detailRetry),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ] else ...[
              // ── TAB 2: COMING SOON / RELEASE RADAR ──
              // Horizontal Date Ribbon (Identical UX to Weekly Schedule with "SEMUA" option)
              SizedBox(
                height: 74,
                child: ListView.separated(
                  controller: _upcomingDateScrollController,
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _upcomingDates.length + 1,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      final isAllSelected = selectedUpcomingDate == null;
                      return TvFocusable(
                        onTap: () {
                          ref
                                  .read(selectedUpcomingDateProvider.notifier)
                                  .state =
                              null;
                        },
                        borderRadius: BorderRadius.circular(
                          CinevaTokens.radiusControl,
                        ),
                        child: AnimatedContainer(
                          duration: CinevaTokens.durationMedium,
                          curve: CinevaTokens.curve,
                          width: 62,
                          decoration: BoxDecoration(
                            color: isAllSelected
                                ? AppColors.primaryActionBg
                                : AppColors.surface,
                            borderRadius: BorderRadius.circular(
                              CinevaTokens.radiusControl,
                            ),
                            border: Border.all(
                              color: isAllSelected
                                  ? AppColors.primaryActionBg
                                  : AppColors.hairline,
                              width: 1.0,
                            ),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Iconsax.calendar_tick,
                                size: 18,
                                color: isAllSelected
                                    ? AppColors.primaryActionFg
                                    : AppColors.textSecondary,
                              ),
                              const SizedBox(height: 5),
                              Text(
                                s.upcomingFilterAll,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: isAllSelected
                                      ? AppColors.primaryActionFg
                                      : AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    final date = _upcomingDates[index - 1];
                    final isSelected =
                        selectedUpcomingDate != null &&
                        date.year == selectedUpcomingDate.year &&
                        date.month == selectedUpcomingDate.month &&
                        date.day == selectedUpcomingDate.day;
                    final isDateToday =
                        date.year == _today.year &&
                        date.month == _today.month &&
                        date.day == _today.day;

                    return TvFocusable(
                      onTap: () {
                        ref.read(selectedUpcomingDateProvider.notifier).state =
                            date;
                      },
                      borderRadius: BorderRadius.circular(
                        CinevaTokens.radiusControl,
                      ),
                      child: AnimatedContainer(
                        duration: CinevaTokens.durationMedium,
                        curve: CinevaTokens.curve,
                        width: 58,
                        decoration: BoxDecoration(
                          color: isSelected
                              ? AppColors.primaryActionBg
                              : AppColors.surface,
                          borderRadius: BorderRadius.circular(
                            CinevaTokens.radiusControl,
                          ),
                          border: Border.all(
                            color: isSelected
                                ? AppColors.primaryActionBg
                                : (isDateToday
                                      ? AppColors.primary.withValues(alpha: 0.5)
                                      : AppColors.hairline),
                            width: 1.0,
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              _getDayName(date, s),
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                fontWeight: isSelected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: isSelected
                                    ? AppColors.primaryActionFg
                                    : (isDateToday
                                          ? AppColors.primary
                                          : AppColors.textMuted),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              date.day.toString(),
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 19,
                                fontWeight: FontWeight.w600,
                                color: isSelected
                                    ? AppColors.primaryActionFg
                                    : AppColors.textPrimary,
                              ),
                            ),
                            if (isDateToday && !isSelected)
                              Container(
                                margin: const EdgeInsets.only(top: 2),
                                width: 4,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: AppColors.primary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),

              const SizedBox(height: 12),

              // Upcoming Category Chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    _buildUpcomingChip(
                      context,
                      ref,
                      id: 'all',
                      label: s.upcomingFilterAll,
                      isSelected: upcomingCategory == 'all',
                    ),
                    const SizedBox(width: 8),
                    _buildUpcomingChip(
                      context,
                      ref,
                      id: 'movie',
                      label: s.upcomingFilterMovies,
                      isSelected: upcomingCategory == 'movie',
                    ),
                    const SizedBox(width: 8),
                    _buildUpcomingChip(
                      context,
                      ref,
                      id: 'tv',
                      label: s.upcomingFilterTv,
                      isSelected: upcomingCategory == 'tv',
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 8),

              // Upcoming Media List
              Expanded(
                child: upcomingAsync.when(
                  data: (items) {
                    if (items.isEmpty) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Iconsax.clock,
                                size: 56,
                                color: AppColors.textMuted,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                s.upcomingNoMedia,
                                textAlign: TextAlign.center,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                s.upcomingNoMediaSub,
                                textAlign: TextAlign.center,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13,
                                  color: AppColors.textMuted,
                                ),
                              ),
                              if (selectedUpcomingDate != null) ...[
                                const SizedBox(height: 16),
                                ElevatedButton.icon(
                                  onPressed: () {
                                    ref
                                            .read(
                                              selectedUpcomingDateProvider
                                                  .notifier,
                                            )
                                            .state =
                                        null;
                                  },
                                  icon: const Icon(
                                    Iconsax.calendar_tick,
                                    size: 16,
                                  ),
                                  label: Text(
                                    s.tr(
                                      'Tampilkan Semua Rilis Mendatang',
                                      'Show All Upcoming Releases',
                                      'सभी आगामी रिलीज़ दिखाएं',
                                    ),
                                    style: GoogleFonts.plusJakartaSans(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.primary,
                                    foregroundColor: Colors.black,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 10,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    }

                    return LayoutBuilder(
                      builder: (context, constraints) {
                        final gridCols = adaptiveHorizontalCardGridColumns(
                          constraints.maxWidth,
                          isTv: gIsTv,
                        );
                        if (gridCols >= 2) {
                          return GridView.builder(
                            padding: EdgeInsets.fromLTRB(
                              20,
                              8,
                              20,
                              CinevaEdgeToEdge.scrollBottomPadding(context),
                            ),
                            physics: const BouncingScrollPhysics(),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: gridCols,
                                  mainAxisExtent: 132,
                                  crossAxisSpacing: 14,
                                  mainAxisSpacing: 12,
                                ),
                            itemCount: items.length,
                            itemBuilder: (context, index) {
                              final media = items[index];
                              return _UpcomingMediaListItem(
                                media: media,
                                index: index,
                                s: s,
                                isGridCard: true,
                              );
                            },
                          );
                        }
                        return ListView.separated(
                          padding: EdgeInsets.fromLTRB(
                            16,
                            4,
                            16,
                            CinevaEdgeToEdge.scrollBottomPadding(context),
                          ),
                          physics: const BouncingScrollPhysics(),
                          itemCount: items.length,
                          separatorBuilder: (_, _) => Divider(
                            color: AppColors.hairline,
                            height: 1,
                            thickness: 0.8,
                          ),
                          itemBuilder: (context, index) {
                            final media = items[index];
                            return _UpcomingMediaListItem(
                              media: media,
                              index: index,
                              s: s,
                              isGridCard: false,
                            );
                          },
                        );
                      },
                    );
                  },
                  loading: () => Center(
                    child: CircularProgressIndicator(color: AppColors.primary),
                  ),
                  error: (error, stack) => Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Iconsax.warning_2,
                          size: 48,
                          color: AppColors.textMuted,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          s.tr(
                            'Gagal memuat daftar rilis mendatang',
                            'Failed to load upcoming releases',
                            'आगामी रिलीज़ सूची लोड करने में विफल',
                          ),
                          style: GoogleFonts.plusJakartaSans(
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        ElevatedButton(
                          onPressed: () =>
                              ref.invalidate(upcomingMediaListProvider),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.black,
                          ),
                          child: Text(s.detailRetry),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTopTabItem(
    BuildContext context,
    WidgetRef ref, {
    required int index,
    required IconData icon,
    required String label,
    required bool isActive,
  }) {
    return TvFocusable(
      onTap: () {
        ref.read(calendarActiveTabProvider.notifier).state = index;
      },
      borderRadius: BorderRadius.circular(11),
      scaleOnFocus: 1.01,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: isActive ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 14,
              color: isActive ? Colors.black : AppColors.textSecondary,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12.5,
                fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                color: isActive ? Colors.black : AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryChip(
    BuildContext context,
    WidgetRef ref, {
    required String id,
    required String label,
    required bool isSelected,
  }) {
    return TvFocusable(
      onTap: () {
        ref.read(selectedCalendarCategoryProvider.notifier).state = id;
      },
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : AppColors.surfaceVariant,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected
                ? AppColors.primary
                : AppColors.hairline,
            width: 1,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? Colors.black : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildUpcomingChip(
    BuildContext context,
    WidgetRef ref, {
    required String id,
    required String label,
    required bool isSelected,
  }) {
    return TvFocusable(
      onTap: () {
        ref.read(upcomingCategoryFilterProvider.notifier).state = id;
      },
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : AppColors.surfaceVariant,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected
                ? AppColors.primary
                : AppColors.hairline,
            width: 1,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? Colors.black : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _AiringShowListItem extends StatelessWidget {
  final AiringShowModel show;
  final int index;
  final AppStrings s;
  final bool isGridCard;

  const _AiringShowListItem({
    required this.show,
    required this.index,
    required this.s,
    this.isGridCard = false,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
          borderRadius: BorderRadius.circular(isGridCard ? 14 : 10),
          scaleOnFocus: isGridCard ? 1.02 : 1.01,
          onTap: () => context.push('/tv/${show.id}'),
          child: Container(
            padding: EdgeInsets.symmetric(
              vertical: 12,
              horizontal: isGridCard ? 14 : 2,
            ),
            decoration: isGridCard
                ? BoxDecoration(
                    color: AppColors.surface.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColors.hairline,
                    ),
                  )
                : null,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Poster
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: show.posterPath != null
                      ? CachedNetworkImage(
                          imageUrl: ApiConstants.imageUrl(
                            show.posterPath,
                            size: ApiConstants.posterSmall,
                          ),
                          width: 72,
                          height: 104,
                          fit: BoxFit.cover,
                          placeholder: (_, _) => Container(
                            width: 72,
                            height: 104,
                            color: AppColors.surfaceVariant,
                          ),
                        )
                      : Container(
                          width: 72,
                          height: 104,
                          color: AppColors.surfaceVariant,
                          child: Icon(
                            Icons.tv,
                            color: AppColors.textMuted,
                          ),
                        ),
                ),
                const SizedBox(width: 14),

                // Info
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: AppColors.primary.withValues(alpha: 0.4),
                                width: 0.8,
                              ),
                            ),
                            child: Text(
                              show.regionBadge,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.primary,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Icon(
                            Icons.star_rounded,
                            size: 15,
                            color: AppColors.star,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            show.voteAverage > 0
                                ? show.voteAverage.toStringAsFixed(1)
                                : 'N/A',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        show.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        show.overview.isNotEmpty
                            ? show.overview
                            : 'No overview available.',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          color: AppColors.textMuted,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            Iconsax.play_circle,
                            size: 14,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            s.tr('Lihat Serial', 'View Series', 'सीरीज़ देखें'),
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          ),
                          const Spacer(),
                          Icon(
                            Icons.arrow_forward_ios_rounded,
                            size: 11,
                            color: AppColors.textMuted,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        )
        .animate()
        .fadeIn(delay: Duration(milliseconds: (index.clamp(0, 10)) * 25))
        .slideY(begin: 0.04, end: 0);
  }
}

class _UpcomingMediaListItem extends ConsumerWidget {
  final UpcomingMediaModel media;
  final int index;
  final AppStrings s;
  final bool isGridCard;

  const _UpcomingMediaListItem({
    required this.media,
    required this.index,
    required this.s,
    this.isGridCard = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isMovie = media.mediaType == 'movie';

    return TvFocusable(
          borderRadius: BorderRadius.circular(isGridCard ? 14 : 10),
          scaleOnFocus: isGridCard ? 1.02 : 1.01,
          onTap: () {
            if (isMovie) {
              context.push('/movie/${media.id}');
            } else {
              context.push('/tv/${media.id}');
            }
          },
          child: Container(
            padding: EdgeInsets.symmetric(
              vertical: 12,
              horizontal: isGridCard ? 14 : 2,
            ),
            decoration: isGridCard
                ? BoxDecoration(
                    color: AppColors.surface.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColors.hairline,
                    ),
                  )
                : null,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Poster
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: media.posterPath != null
                      ? CachedNetworkImage(
                          imageUrl: ApiConstants.imageUrl(
                            media.posterPath,
                            size: ApiConstants.posterSmall,
                          ),
                          width: 72,
                          height: 104,
                          fit: BoxFit.cover,
                          placeholder: (_, _) => Container(
                            width: 72,
                            height: 104,
                            color: AppColors.surfaceVariant,
                          ),
                        )
                      : Container(
                          width: 72,
                          height: 104,
                          color: AppColors.surfaceVariant,
                          child: Icon(
                            isMovie ? Icons.movie : Icons.tv,
                            color: AppColors.textMuted,
                          ),
                        ),
                ),
                const SizedBox(width: 14),

                // Info
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          // Countdown Pill
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: AppColors.primary.withValues(alpha: 0.5),
                                width: 0.8,
                              ),
                            ),
                            child: Text(
                              media.countdownLabel(s),
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          // Type tag (MOVIE / TV)
                          Text(
                            isMovie ? 'FILM' : 'SERIAL',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textMuted,
                              letterSpacing: 0.5,
                            ),
                          ),
                          const Spacer(),
                          // Watchlist Quick Bookmark Icon
                          Consumer(
                            builder: (context, ref, _) {
                              final isInWatchlist = ref.watch(
                                isInWatchlistProvider((
                                  id: media.id,
                                  type: media.mediaType,
                                )),
                              );
                              return GestureDetector(
                                onTap: () async {
                                  final item = WatchlistItem(
                                    id: media.id,
                                    title: media.title,
                                    posterPath: media.posterPath,
                                    voteAverage: media.voteAverage,
                                    type: media.mediaType,
                                    addedAt: DateTime.now(),
                                  );
                                  final added = await ref
                                      .read(watchlistProvider.notifier)
                                      .toggle(item);
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          added
                                              ? s.detailAddedToWatchlist
                                              : s.detailRemovedFromWatchlist,
                                        ),
                                        backgroundColor:
                                            AppColors.surfaceVariant,
                                        duration: const Duration(seconds: 2),
                                      ),
                                    );
                                  }
                                },
                                child: Icon(
                                  isInWatchlist
                                      ? Icons.bookmark_rounded
                                      : Icons.bookmark_border_rounded,
                                  color: isInWatchlist
                                      ? AppColors.primary
                                      : AppColors.textMuted,
                                  size: 20,
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        media.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      if (media.formattedDate.isNotEmpty)
                        Text(
                          'Rilis: ${media.formattedDate}',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primaryLight,
                          ),
                        ),
                      const SizedBox(height: 3),
                      Text(
                        media.overview.isNotEmpty
                            ? media.overview
                            : 'No synopsis available yet.',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          color: AppColors.textMuted,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        )
        .animate()
        .fadeIn(delay: Duration(milliseconds: (index.clamp(0, 10)) * 25))
        .slideY(begin: 0.04, end: 0);
  }
}
