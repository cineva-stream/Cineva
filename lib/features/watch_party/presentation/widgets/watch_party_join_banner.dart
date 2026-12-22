import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/cineva_tokens.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../shared/widgets/tv_focusable.dart';
import '../../../profile/presentation/providers/profile_provider.dart';
import '../providers/watch_party_provider.dart';
import '../screens/watch_party_direct_join_screen.dart';
import 'watch_party_beta_notice_card.dart';

/// Modern minimalist banner displayed on the Home Screen allowing users to join
/// a Watch Party room directly without needing to search for the movie or TV series manually.
///
/// Supports three adaptive presentations:
/// 1. [isCompanion: true]   - Stacked companion card placed beside the Hero Carousel on Tablet, Windows & TV.
/// 2. [isCompactPair: true] - Side-by-side (left-right) Bento card paired with AiringCalendarBanner on Mobile.
/// 3. Default               - Classic full-width horizontal banner.
class WatchPartyJoinBanner extends ConsumerWidget {
  final bool isCompanion;
  final bool isCompactPair;
  final double? height;

  const WatchPartyJoinBanner({
    super.key,
    this.isCompanion = false,
    this.isCompactPair = false,
    this.height,
  });

  void _showJoinModal(BuildContext context, WidgetRef ref) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(
        alpha: AppColors.isLight ? 0.38 : 0.65,
      ),
      builder: (ctx) => const _WatchPartyJoinSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appStringsProvider);

    if (isCompanion) {
      return _buildCompanionCard(context, ref, s);
    }
    if (isCompactPair) {
      return _buildCompactPairCard(context, ref, s);
    }
    return _buildClassicHorizontalBanner(context, ref, s);
  }

  /// Stacked vertical companion card placed beside Hero Carousel on Tablet, Windows & TV.
  Widget _buildCompanionCard(
    BuildContext context,
    WidgetRef ref,
    AppStrings s,
  ) {
    final cardHeight = height ?? 220.0;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final horizontalPad = screenWidth < 960 ? 14.0 : 18.0;
    final isTight = cardHeight < 190;

    return TvFocusable(
      focusedScale: 1.02,
      borderRadius: BorderRadius.circular(CinevaTokens.radiusPanel),
      onTap: () => _showJoinModal(context, ref),
      child: Container(
        height: cardHeight,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(CinevaTokens.radiusPanel),
          color: AppColors.surface,
          border: Border.all(
            color: AppColors.hairline,
            width: 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPad,
            vertical: isTight ? CinevaTokens.s12 : CinevaTokens.s16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Quiet context row with single signature amber dot + monochrome icon
              Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: CinevaTokens.s8),
                  Text(
                    s.tr('Nobar sinkron', 'Sync watch', 'सिंक वॉच'),
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textSecondary,
                      letterSpacing: 0,
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    Iconsax.people,
                    color: AppColors.textMuted,
                    size: 18,
                  ),
                ],
              ),
              SizedBox(height: isTight ? CinevaTokens.s8 : CinevaTokens.s12),
              Text(
                s.watchPartyBannerTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: isTight ? 15 : 16,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                  height: 1.2,
                  letterSpacing: -0.1,
                ),
              ),
              const SizedBox(height: CinevaTokens.s4),
              Flexible(
                child: Text(
                  s.watchPartyBannerDesc,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    color: AppColors.textMuted,
                    height: 1.4,
                  ),
                ),
              ),
              const Spacer(),
              Container(
                width: double.infinity,
                height: isTight ? 36 : 40,
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(CinevaTokens.radiusControl),
                  border: Border.all(
                    color: AppColors.borderFocused,
                    width: 1.0,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.login_rounded,
                      size: 16,
                      color: AppColors.textPrimary,
                    ),
                    const SizedBox(width: CinevaTokens.s8),
                    Flexible(
                      child: Text(
                        s.watchPartyBannerJoinBtn,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Side-by-side (left-right) compact card for Mobile below the Hero Carousel.
  Widget _buildCompactPairCard(
    BuildContext context,
    WidgetRef ref,
    AppStrings s,
  ) {
    final cardHeight = height ?? 138.0;

    return TvFocusable(
      focusedScale: 1.02,
      borderRadius: BorderRadius.circular(CinevaTokens.radiusCard),
      onTap: () => _showJoinModal(context, ref),
      child: Container(
        height: cardHeight,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(CinevaTokens.radiusCard),
          color: AppColors.surface,
          border: Border.all(
            color: AppColors.hairline,
            width: 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        padding: const EdgeInsets.all(CinevaTokens.s12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Iconsax.people,
                  color: AppColors.textSecondary,
                  size: 18,
                ),
                const Spacer(),
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ),
            const SizedBox(height: CinevaTokens.s8),
            Text(
              s.watchPartyBannerTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 2),
            Expanded(
              child: Text(
                s.watchPartyBannerDesc,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  color: AppColors.textMuted,
                  height: 1.3,
                ),
              ),
            ),
            const SizedBox(height: CinevaTokens.s8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 7),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(CinevaTokens.radiusControl - 2),
                border: Border.all(
                  color: AppColors.borderFocused,
                  width: 1.0,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.login_rounded,
                    size: 14,
                    color: AppColors.textPrimary,
                  ),
                  const SizedBox(width: CinevaTokens.s4),
                  Flexible(
                    child: Text(
                      s.watchPartyBannerJoinBtn,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildClassicHorizontalBanner(
    BuildContext context,
    WidgetRef ref,
    AppStrings s,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        CinevaTokens.s16,
        CinevaTokens.s4,
        CinevaTokens.s16,
        CinevaTokens.s8,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(CinevaTokens.radiusCard),
          border: Border.all(
            color: AppColors.hairline,
            width: 1.0,
          ),
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: CinevaTokens.s16,
          vertical: CinevaTokens.s12,
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(CinevaTokens.radiusControl),
                border: Border.all(color: AppColors.hairline, width: 1.0),
              ),
              child: Center(
                child: Icon(
                  Iconsax.people,
                  color: AppColors.textPrimary,
                  size: 18,
                ),
              ),
            ),
            const SizedBox(width: CinevaTokens.s12),

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          s.watchPartyBannerTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                            letterSpacing: 0,
                          ),
                        ),
                      ),
                      const SizedBox(width: CinevaTokens.s8),
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    s.watchPartyBannerDesc,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                      color: AppColors.textMuted,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: CinevaTokens.s12),

            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => _showJoinModal(context, ref),
                borderRadius: BorderRadius.circular(CinevaTokens.radiusControl),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: CinevaTokens.s12,
                    vertical: CinevaTokens.s8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(CinevaTokens.radiusControl),
                    border: Border.all(
                      color: AppColors.borderFocused,
                      width: 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.login_rounded,
                        size: 14,
                        color: AppColors.textPrimary,
                      ),
                      const SizedBox(width: CinevaTokens.s4),
                      Text(
                        s.watchPartyBannerJoinBtn,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact bottom sheet modal for entering the Watch Party room code from the Home Screen.
class _WatchPartyJoinSheet extends ConsumerStatefulWidget {
  const _WatchPartyJoinSheet();

  @override
  ConsumerState<_WatchPartyJoinSheet> createState() =>
      _WatchPartyJoinSheetState();
}

class _WatchPartyJoinSheetState extends ConsumerState<_WatchPartyJoinSheet> {
  final TextEditingController _codeController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _pinController = TextEditingController();
  bool _isSearching = false;
  bool _requiresPin = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    final profile = ref.read(userProfileProvider);
    final defaultName = profile.name.trim().isNotEmpty &&
            profile.name != 'Penikmat Film' &&
            profile.name != 'Movie Enthusiast'
        ? profile.name.trim()
        : '';
    _nameController.text = defaultName;
  }

  @override
  void dispose() {
    _codeController.dispose();
    _nameController.dispose();
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _handleJoin() async {
    final s = ref.read(appStringsProvider);
    final rawCode = _codeController.text.trim();
    if (rawCode.isEmpty) {
      setState(() {
        _errorMessage = s.watchPartyEnterCodePrompt;
      });
      return;
    }

    final code = WatchPartyDirectJoinScreen.extractRoomCode(rawCode);

    final name = _nameController.text.trim().isNotEmpty
        ? _nameController.text.trim()
        : s.watchPartyGuest;

    setState(() {
      _isSearching = true;
      _errorMessage = null;
    });

    final notifier = ref.read(watchPartyProvider.notifier);
    final room = await notifier.fetchRoom(code);

    if (!mounted) return;

    if (room == null) {
      setState(() {
        _isSearching = false;
        _errorMessage = s.watchPartyRoomNotFoundOrNotReady;
      });
      return;
    }

    // Verify PIN if the room is protected
    if (room.isProtectedByPin) {
      final candidatePin = _pinController.text.trim();
      if (candidatePin.isEmpty) {
        setState(() {
          _isSearching = false;
          _requiresPin = true;
          _errorMessage = s.watchPartyPinRequired;
        });
        return;
      } else if (!room.verifyPin(candidatePin)) {
        setState(() {
          _isSearching = false;
          _requiresPin = true;
          _errorMessage = s.watchPartyPinIncorrect;
        });
        return;
      }
    }

    // Join room
    final joinSuccess = await notifier.joinRoom(
      roomCode: code,
      memberName: name,
      pin: _pinController.text.trim().isNotEmpty
          ? _pinController.text.trim()
          : null,
    );

    if (!mounted) return;

    if (joinSuccess) {
      Navigator.of(context).pop();

      // Launch player directly with the host's exact media
      final media = room.media;
      context.push(
        '/player',
        extra: {
          'title': media.title,
          'tmdbId': media.tmdbId,
          'imdbId': media.imdbId,
          'mediaType': media.mediaType,
          'season': media.season,
          'episode': media.episode,
          'episodeTitle': media.episodeTitle,
          'posterPath': media.posterPath,
          'backdropPath': media.backdropPath,
          'streamServer': media.streamServer,
        },
      );
    } else {
      final err = ref.read(watchPartyProvider).errorMessage;
      setState(() {
        _isSearching = false;
        _errorMessage = err ?? s.watchPartyJoinFailed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final keyboardInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(
                alpha: AppColors.isLight ? 0.14 : 0.54,
              ),
              blurRadius: 28,
              offset: const Offset(0, -6),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          bottom: keyboardInset == 0,
          child: SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Modal Handle Bar
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.borderFocused,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            const SizedBox(height: 16),

            // Header Row
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Center(
                    child: Icon(
                      Iconsax.people,
                      color: AppColors.primary,
                      size: 20,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.watchPartyJoinRoom,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        s.watchPartyAutoSearchDesc,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          color: AppColors.textMuted,
                          height: 1.25,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // Room Code Input
            Text(
              s.watchPartyRoomCode,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _codeController,
              textCapitalization: TextCapitalization.characters,
              style: GoogleFonts.jetBrainsMono(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 16,
                letterSpacing: 2.0,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9\-]')),
                LengthLimitingTextInputFormatter(12),
              ],
              decoration: InputDecoration(
                hintText: s.watchPartyRoomCodeHint,
                hintStyle: GoogleFonts.jetBrainsMono(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                  letterSpacing: 1.0,
                ),
                filled: true,
                fillColor: AppColors.subtleFill,
                prefixIcon: Icon(
                  Iconsax.key,
                  size: 18,
                  color: AppColors.primary,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: AppColors.hairline,
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: AppColors.hairline,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: AppColors.primary,
                    width: 1.4,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Room PIN Input (Optional if open, Required if room has PIN)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              children: [
                Text(
                  s.watchPartyPin,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: _requiresPin
                        ? AppColors.primary
                        : AppColors.textPrimary,
                  ),
                ),
                if (!_requiresPin)
                  Text(
                    s.watchPartyPinOptional,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 10.5,
                      color: AppColors.textSecondary.withValues(alpha: 0.7),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _pinController,
              keyboardType: TextInputType.number,
              maxLength: 4,
              textAlign: TextAlign.center,
              style: GoogleFonts.jetBrainsMono(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 15,
                letterSpacing: 6.0,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(4),
              ],
              decoration: InputDecoration(
                counterText: '',
                hintText: s.watchPartyPinHint,
                hintStyle: GoogleFonts.jetBrainsMono(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                  letterSpacing: 1.0,
                ),
                filled: true,
                fillColor: AppColors.subtleFill,
                prefixIcon: Icon(
                  Icons.lock_outline_rounded,
                  size: 18,
                  color: _requiresPin
                      ? const Color(0xFFFFB300)
                      : AppColors.primary,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: _requiresPin
                        ? const Color(0xFFFFB300)
                        : AppColors.hairline,
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: _requiresPin
                        ? const Color(0xFFFFB300)
                        : AppColors.hairline,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: _requiresPin
                        ? const Color(0xFFFFB300)
                        : AppColors.primary,
                    width: 1.4,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Display Name Input
            Text(
              s.watchPartyNickname,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _nameController,
              style: GoogleFonts.plusJakartaSans(color: AppColors.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                hintText: s.watchPartyNicknameHint,
                hintStyle: GoogleFonts.plusJakartaSans(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
                filled: true,
                fillColor: AppColors.subtleFill,
                prefixIcon: Icon(
                  Iconsax.user,
                  size: 18,
                  color: AppColors.textMuted,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: AppColors.hairline,
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: AppColors.hairline,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: AppColors.primary,
                    width: 1.4,
                  ),
                ),
              ),
            ),

            if (_errorMessage != null) ...[
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.redAccent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: Colors.redAccent.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      size: 15,
                      color: Colors.redAccent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 20),

            // Submit Button
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton.icon(
                onPressed: _isSearching ? null : _handleJoin,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 4,
                  shadowColor: AppColors.primary.withValues(alpha: 0.5),
                ),
                icon: _isSearching
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.textPrimary,
                        ),
                      )
                    : const Icon(Icons.play_circle_fill_rounded, size: 20),
                label: Text(
                  _isSearching
                      ? s.watchPartySearchingRoom
                      : s.watchPartyJoinAndStart,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            WatchPartyBetaNoticeCard(strings: s),
          ],
        ),
      ),
    ),
  ),
);
  }
}
