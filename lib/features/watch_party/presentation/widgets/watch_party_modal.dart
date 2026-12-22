import 'dart:ui';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../profile/presentation/providers/profile_provider.dart';
import '../../domain/models/watch_party_room.dart';
import '../providers/watch_party_provider.dart';
import 'watch_party_beta_notice_card.dart';

/// Modal dialog allowing users to Create a Watch Party room or Join an existing room with a code.
/// Supports Host permission configuration and Guest Mode with custom display names.
class WatchPartyModal extends ConsumerStatefulWidget {
  final WatchPartyMedia? media;

  const WatchPartyModal({
    super.key,
    this.media,
  });

  static Future<void> show(BuildContext context, {WatchPartyMedia? media}) {
    return showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(
        alpha: AppColors.isLight ? 0.38 : 0.78,
      ),
      builder: (ctx) => WatchPartyModal(media: media),
    );
  }

  @override
  ConsumerState<WatchPartyModal> createState() => _WatchPartyModalState();
}

class _WatchPartyModalState extends ConsumerState<WatchPartyModal>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _hostNameController = TextEditingController();
  final TextEditingController _roomCodeController = TextEditingController();
  final TextEditingController _guestNameController = TextEditingController();
  final TextEditingController _createPinController = TextEditingController();
  final TextEditingController _joinPinController = TextEditingController();

  bool _allowGuestControl = false;
  bool _usePin = false;
  bool _joinRequiresPin = false;
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    final initialIndex = widget.media != null ? 0 : 1;
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: initialIndex,
    );

    final profile = ref.read(userProfileProvider);
    final defaultName =
        profile.name.isNotEmpty &&
                profile.name != 'Penikmat Film' &&
                profile.name != 'Movie Enthusiast'
            ? profile.name
            : '';
    _hostNameController.text = defaultName;
    _guestNameController.text = defaultName;
  }

  @override
  void dispose() {
    _tabController.dispose();
    _hostNameController.dispose();
    _roomCodeController.dispose();
    _guestNameController.dispose();
    _createPinController.dispose();
    _joinPinController.dispose();
    super.dispose();
  }

  Future<void> _handleCreateRoom() async {
    if (widget.media == null) return;
    final s = ref.read(appStringsProvider);
    final hostName = _hostNameController.text.trim().isNotEmpty
        ? _hostNameController.text.trim()
        : s.watchPartyHost;

    if (_usePin) {
      final pin = _createPinController.text.trim();
      if (pin.length != 4 || int.tryParse(pin) == null) {
        setState(() {
          _errorMessage = s.watchPartyPinDigitsRequirement;
        });
        return;
      }
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    final roomCode = await ref.read(watchPartyProvider.notifier).createRoom(
          hostName: hostName,
          media: widget.media!,
          allowGuestControl: _allowGuestControl,
          pin: _usePin ? _createPinController.text.trim() : null,
        );

    if (!mounted) return;

    if (roomCode != null) {
      ref.read(watchPartyProvider.notifier).toggleChatPanel(true);
      Navigator.of(context).pop();

      // Launch PlayerScreen for the host
      context.push(
        '/player',
        extra: {
          'title': widget.media!.title,
          'tmdbId': widget.media!.tmdbId,
          'imdbId': widget.media!.imdbId,
          'mediaType': widget.media!.mediaType,
          'season': widget.media!.season,
          'episode': widget.media!.episode,
          'episodeTitle': widget.media!.episodeTitle,
          'posterPath': widget.media!.posterPath,
          'backdropPath': widget.media!.backdropPath,
        },
      );
    } else {
      setState(() {
        _isSubmitting = false;
        _errorMessage = s.watchPartyCreateFailed;
      });
    }
  }

  Future<void> _handleJoinRoom() async {
    final s = ref.read(appStringsProvider);
    final code = _roomCodeController.text.trim();
    if (code.isEmpty) {
      setState(() {
        _errorMessage = s.watchPartyEnterCodePrompt;
      });
      return;
    }

    final guestName = _guestNameController.text.trim().isNotEmpty
        ? _guestNameController.text.trim()
        : s.watchPartyGuest;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    final notifier = ref.read(watchPartyProvider.notifier);
    final room = await notifier.fetchRoom(code);

    if (room != null && room.isProtectedByPin) {
      final pinCandidate = _joinPinController.text.trim();
      if (pinCandidate.isEmpty) {
        setState(() {
          _isSubmitting = false;
          _joinRequiresPin = true;
          _errorMessage = s.watchPartyPinRequired;
        });
        return;
      } else if (!room.verifyPin(pinCandidate)) {
        setState(() {
          _isSubmitting = false;
          _joinRequiresPin = true;
          _errorMessage = s.watchPartyPinIncorrect;
        });
        return;
      }
    }

    final success = await notifier.joinRoom(
      roomCode: code,
      memberName: guestName,
      pin: _joinPinController.text.trim().isNotEmpty
          ? _joinPinController.text.trim()
          : null,
    );

    if (!mounted) return;

    if (success) {
      final room = ref.read(watchPartyProvider).room;
      ref.read(watchPartyProvider.notifier).toggleChatPanel(true);
      Navigator.of(context).pop();

      if (room != null) {
        // Launch PlayerScreen for the guest with room media
        context.push(
          '/player',
          extra: {
            'title': room.media.title,
            'tmdbId': room.media.tmdbId,
            'imdbId': room.media.imdbId,
            'mediaType': room.media.mediaType,
            'season': room.media.season,
            'episode': room.media.episode,
            'episodeTitle': room.media.episodeTitle,
            'posterPath': room.media.posterPath,
            'backdropPath': room.media.backdropPath,
            'initialPositionMs': (room.playback.positionSeconds * 1000).toInt(),
          },
        );
      }
    } else {
      final err = ref.read(watchPartyProvider).errorMessage;
      final isPinErr = err != null && err.toLowerCase().contains('pin');
      setState(() {
        _isSubmitting = false;
        _errorMessage = isPinErr
            ? s.watchPartyPinIncorrect
            : (err ?? s.watchPartyRoomNotFound);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            width: 460,
            constraints: const BoxConstraints(maxHeight: 640),
            decoration: BoxDecoration(
              color: AppColors.surface.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.4),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.18),
                  blurRadius: 28,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 12, 10),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.16),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Iconsax.people,
                          size: 20,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.watchPartyTitle,
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              s.watchPartySubheader,
                              style: TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(Icons.close_rounded,
                            color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),

                // Tab Bar
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 20),
                  decoration: BoxDecoration(
                    color: AppColors.subtleFill,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: TabBar(
                    controller: _tabController,
                    dividerColor: Colors.transparent,
                    dividerHeight: 0,
                    indicator: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    indicatorSize: TabBarIndicatorSize.tab,
                    labelColor: Colors.black,
                    unselectedLabelColor: AppColors.textSecondary,
                    labelStyle: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                    tabs: [
                      Tab(text: s.watchPartyCreateRoom),
                      Tab(text: s.watchPartyJoinRoom),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // Error Banner
                if (_errorMessage != null)
                  Container(
                    margin:
                        const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.red.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: Colors.red.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline_rounded,
                            color: Colors.redAccent, size: 16),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: const TextStyle(
                              color: Colors.redAccent,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                // Tab Views
                Flexible(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildCreateRoomTab(s),
                      _buildJoinRoomTab(s),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCreateRoomTab(AppStrings s) {
    if (widget.media == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Text(
            s.watchPartyOpenMediaFirst,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
        ),
      );
    }

    final media = widget.media!;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Media Summary Card
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.subtleFill,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.hairline),
            ),
            child: Builder(
              builder: (context) {
                final imageUrl = _resolveImageUrl(media);
                final episodeSubtitle = _formattedEpisodeSubtitle(media);

                return Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 44,
                        height: 64,
                        child: imageUrl != null
                            ? CachedNetworkImage(
                                imageUrl: imageUrl,
                                fit: BoxFit.cover,
                                placeholder: (_, _) => Container(
                                  color: AppColors.surfaceVariant,
                                  child: Center(
                                    child: SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ),
                                ),
                                errorWidget: (_, _, _) => Container(
                                  color: AppColors.surfaceVariant,
                                  child: Icon(
                                    Icons.movie_rounded,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              )
                            : Container(
                                color: AppColors.surfaceVariant,
                                child: Icon(
                                  Icons.movie_rounded,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            media.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          if (media.episode != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              episodeSubtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppColors.primary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          const SizedBox(height: 2),
                          Text(
                            media.mediaType == 'tv'
                                ? s.watchPartyTvSeries
                                : s.watchPartyMovie,
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),

          const SizedBox(height: 16),

          // Host Display Name
          Text(
            s.watchPartyNickname,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _hostNameController,
            style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
            decoration: InputDecoration(
              hintText: s.watchPartyNicknameHint,
              hintStyle: TextStyle(color: AppColors.textSecondary),
              filled: true,
              fillColor: AppColors.subtleFill,
              prefixIcon: Icon(Iconsax.user, size: 16, color: AppColors.primary),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            ),
          ),

          const SizedBox(height: 14),

          // Host Permission Toggle Checkbox (User requested!)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.subtleFill,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _allowGuestControl
                    ? AppColors.primary.withValues(alpha: 0.5)
                    : AppColors.hairline,
              ),
            ),
            child: Material(
              color: Colors.transparent,
              child: CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                activeColor: AppColors.primary,
                checkColor: Colors.white,
                title: Text(
                  s.watchPartyAllowGuestControl,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  s.watchPartyAllowGuestControlSubtitle,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                  ),
                ),
                value: _allowGuestControl,
                onChanged: (val) {
                  setState(() => _allowGuestControl = val ?? false);
                },
              ),
            ),
          ),

          const SizedBox(height: 12),

          // Optional Room PIN Security Toggle (User Requested!)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.subtleFill,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _usePin
                    ? Colors.amber.withValues(alpha: 0.5)
                    : AppColors.hairline,
              ),
            ),
            child: Column(
              children: [
                Material(
                  color: Colors.transparent,
                  child: CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    activeColor: const Color(0xFFFFB300),
                    checkColor: Colors.black,
                    secondary: Icon(
                      Icons.lock_outline_rounded,
                      size: 20,
                      color: _usePin
                          ? const Color(0xFFFFB300)
                          : AppColors.textSecondary,
                    ),
                    title: Text(
                      s.watchPartyUsePin,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      s.watchPartyUsePinDesc,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 10.5,
                      ),
                    ),
                    value: _usePin,
                    onChanged: (val) {
                      setState(() => _usePin = val ?? false);
                    },
                  ),
                ),
                if (_usePin) ...[
                  const SizedBox(height: 6),
                  TextField(
                    controller: _createPinController,
                    keyboardType: TextInputType.number,
                    maxLength: 4,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 6.0,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(4),
                    ],
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: s.watchPartyPinHint,
                      hintStyle: TextStyle(
                        color: AppColors.textSecondary,
                        letterSpacing: 1.0,
                        fontSize: 12,
                      ),
                      filled: true,
                      fillColor: AppColors.subtleFill,
                      prefixIcon: const Icon(
                        Icons.pin_rounded,
                        size: 16,
                        color: Color(0xFFFFB300),
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
              ],
            ),
          ),

          const SizedBox(height: 20),

          // Action Button
          SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton.icon(
              onPressed: _isSubmitting ? null : _handleCreateRoom,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                elevation: 4,
                shadowColor: AppColors.primary.withValues(alpha: 0.5),
              ),
              icon: _isSubmitting
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.textPrimary,
                      ),
                    )
                  : const Icon(Icons.play_arrow_rounded, size: 20),
              label: Text(
                _isSubmitting
                    ? s.watchPartyCreatingRoom
                    : s.watchPartyCreateAndStart,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          WatchPartyBetaNoticeCard(strings: s),
        ],
      ),
    );
  }

  Widget _buildJoinRoomTab(AppStrings s) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Room Code Input
          Text(
            s.watchPartyRoomCode,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _roomCodeController,
            textCapitalization: TextCapitalization.characters,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.bold,
              letterSpacing: 3.5,
            ),
            decoration: InputDecoration(
              hintText: s.watchPartyRoomCodeHint,
              hintStyle: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
                letterSpacing: 1.0,
              ),
              filled: true,
              fillColor: AppColors.subtleFill,
              prefixIcon: Icon(Iconsax.key, size: 18, color: AppColors.primary),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            ),
          ),

          const SizedBox(height: 16),

          // Room PIN Input (Optional if room has no PIN, Required if protected)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            children: [
              Text(
                s.watchPartyPin,
                style: TextStyle(
                  color: _joinRequiresPin
                      ? AppColors.primary
                      : AppColors.textPrimary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (!_joinRequiresPin)
                Text(
                  s.watchPartyPinOptional,
                  style: TextStyle(
                    color: AppColors.textSecondary.withValues(alpha: 0.7),
                    fontSize: 10.5,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _joinPinController,
            keyboardType: TextInputType.number,
            maxLength: 4,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.bold,
              letterSpacing: 6.0,
            ),
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            decoration: InputDecoration(
              counterText: '',
              hintText: s.watchPartyPinHint,
              hintStyle: TextStyle(
                color: AppColors.textSecondary,
                letterSpacing: 1.0,
                fontSize: 12,
              ),
              filled: true,
              fillColor: AppColors.subtleFill,
              prefixIcon: Icon(
                Icons.lock_outline_rounded,
                size: 16,
                color: _joinRequiresPin
                    ? const Color(0xFFFFB300)
                    : AppColors.primary,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: _joinRequiresPin
                    ? const BorderSide(color: Color(0xFFFFB300))
                    : BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 14,
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Guest Mode / Display Name Input
          Text(
            '${s.watchPartyNickname} (${s.watchPartyGuestMode})',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _guestNameController,
            style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
            decoration: InputDecoration(
              hintText: s.watchPartyNicknameHint,
              hintStyle: TextStyle(color: AppColors.textSecondary),
              filled: true,
              fillColor: AppColors.subtleFill,
              prefixIcon: Icon(Iconsax.user, size: 16, color: AppColors.info),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            ),
          ),

          const SizedBox(height: 10),

          // Guest Mode notice
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.info.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppColors.info.withValues(alpha: 0.25),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline_rounded,
                    size: 16, color: AppColors.info),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    s.watchPartyGuestPrompt,
                    style: TextStyle(
                      color: AppColors.info,
                      fontSize: 11,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // Action Button
          SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton.icon(
              onPressed: _isSubmitting ? null : _handleJoinRoom,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                elevation: 4,
                shadowColor: AppColors.primary.withValues(alpha: 0.5),
              ),
              icon: _isSubmitting
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.textPrimary,
                      ),
                    )
                  : const Icon(Icons.login_rounded, size: 20),
              label: Text(
                _isSubmitting
                    ? s.watchPartyJoiningRoom
                    : s.watchPartyJoinAndStart,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          WatchPartyBetaNoticeCard(strings: s),
        ],
      ),
    );
  }

  String? _resolveImageUrl(WatchPartyMedia media) {
    final p = media.posterPath?.trim();
    final b = media.backdropPath?.trim();
    if (p != null && p.isNotEmpty) {
      return p.startsWith('http')
          ? p
          : ApiConstants.imageUrl(p, size: ApiConstants.posterMedium);
    }
    if (b != null && b.isNotEmpty) {
      return b.startsWith('http')
          ? b
          : ApiConstants.imageUrl(b, size: ApiConstants.backdropSmall);
    }
    return null;
  }

  String _formattedEpisodeSubtitle(WatchPartyMedia media) {
    final base = 'Season ${media.season ?? 1} - Episode ${media.episode}';
    final epName = _cleanEpisodeName(media.episodeTitle);
    if (epName.isNotEmpty) {
      return '$base ($epName)';
    }
    return base;
  }

  String _cleanEpisodeName(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    var cleaned = raw.trim();
    cleaned = cleaned.replaceFirst(
      RegExp(r'^S\d+\s*:\s*E\d+\s*[-:•]?\s*', caseSensitive: false),
      '',
    );
    cleaned = cleaned.replaceFirst(
      RegExp(
        r'^Season\s+\d+\s*(?:[-:•]\s*)?Episode\s+\d+\s*[-:•]?\s*',
        caseSensitive: false,
      ),
      '',
    );
    cleaned = cleaned.replaceFirst(
      RegExp(r'^Episode\s+\d+\s*[-:•]?\s*', caseSensitive: false),
      '',
    );
    if (cleaned.startsWith('(') && cleaned.endsWith(')')) {
      cleaned = cleaned.substring(1, cleaned.length - 1).trim();
    }
    if (RegExp(r'^\d+$').hasMatch(cleaned)) return '';
    return cleaned.trim();
  }
}

