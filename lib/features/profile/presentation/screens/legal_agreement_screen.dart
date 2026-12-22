import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../shared/widgets/tv_focusable.dart';
import '../../../settings/data/legal_content.dart';
import '../../../settings/data/settings_service.dart';
import '../providers/profile_provider.dart';

/// Full Legal Agreement Onboarding Screen for Cineva.
///
/// Features:
/// - Displays all legal policies (Terms & Conditions, Privacy Policy, and DMCA Disclaimer)
///   with 100% identical styling to the existing settings legal screen.
/// - ScrollController detection: "Setuju" / "Agree" button is disabled until
///   the user scrolls completely to the bottom.
/// - Dynamic real-time reading progress bar under the AppBar.
/// - Quick scroll-to-bottom action to assist users.
/// - Persists acceptance via [SettingsService.setLegalAccepted] and completes profile onboarding.
class LegalAgreementScreen extends ConsumerStatefulWidget {
  const LegalAgreementScreen({super.key});

  @override
  ConsumerState<LegalAgreementScreen> createState() =>
      _LegalAgreementScreenState();
}

class _LegalAgreementScreenState extends ConsumerState<LegalAgreementScreen> {
  final ScrollController _scrollController = ScrollController();
  bool _hasScrolledToBottom = false;
  double _scrollProgress = 0.0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        if (_scrollController.position.maxScrollExtent <= 20) {
          setState(() {
            _hasScrolledToBottom = true;
            _scrollProgress = 1.0;
          });
        }
      }
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final max = _scrollController.position.maxScrollExtent;
    final current = _scrollController.position.pixels;

    if (max > 0) {
      final progress = (current / max).clamp(0.0, 1.0);
      if ((progress - _scrollProgress).abs() > 0.005) {
        setState(() {
          _scrollProgress = progress;
        });
      }
    }

    if (!_hasScrolledToBottom) {
      if (max <= 20 || current >= max - 40) {
        setState(() {
          _hasScrolledToBottom = true;
          _scrollProgress = 1.0;
        });
      }
    }
  }

  void _scrollToBottom() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _agreeAndProceed() async {
    if (!_hasScrolledToBottom) return;

    await SettingsService.setLegalAccepted(true);
    await ref.read(userProfileProvider.notifier).completeOnboarding();

    if (mounted) {
      context.go('/');
    }
  }

  void _scrollBy(double delta) {
    if (!_scrollController.hasClients) return;
    final target = (_scrollController.offset + delta).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final language = ref.watch(appLanguageProvider);
    final s = AppStrings(language);

    final termsDoc = LegalContentRepository.getDocument(
      LegalDocType.termsAndConditions,
      s.isIndonesian,
      language,
    );
    final privacyDoc = LegalContentRepository.getDocument(
      LegalDocType.privacyPolicy,
      s.isIndonesian,
      language,
    );
    final disclaimerDoc = LegalContentRepository.getDocument(
      LegalDocType.disclaimer,
      s.isIndonesian,
      language,
    );

    return Focus(
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent || event is KeyRepeatEvent) {
          final key = event.logicalKey;
          if (key == LogicalKeyboardKey.arrowDown ||
              key == LogicalKeyboardKey.pageDown) {
            if (!_hasScrolledToBottom) {
              _scrollBy(280);
              return KeyEventResult.handled;
            }
          } else if (key == LogicalKeyboardKey.arrowUp ||
              key == LogicalKeyboardKey.pageUp) {
            if (_scrollController.hasClients && _scrollController.offset > 0) {
              _scrollBy(-280);
              return KeyEventResult.handled;
            }
          }
        }
        return KeyEventResult.ignored;
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.background,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: IconButton(
            icon: Icon(
              Icons.arrow_back_rounded,
              color: AppColors.textPrimary,
              size: 20,
            ),
            onPressed: () {
              if (Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              } else {
                context.pushReplacement('/onboarding-profile');
              }
            },
            tooltip: s.tr('Kembali', 'Back', 'वापस'),
          ),
          title: Text(
            s.legalAgreementTitle,
            style: GoogleFonts.plusJakartaSans(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 20,
              letterSpacing: -0.3,
            ),
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(2.5),
            child: Stack(
              children: [
                Container(
                  height: 2.5,
                  color: AppColors.hairline,
                ),
                FractionallySizedBox(
                  widthFactor: _scrollProgress,
                  child: Container(
                    height: 2.5,
                    decoration: BoxDecoration(
                      gradient: AppColors.primaryGradient,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: SingleChildScrollView(
              controller: _scrollController,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ── Document 1: Terms & Conditions ──
                  _buildLegalDocumentView(termsDoc, s, 1, 3),

                  _buildDocumentDivider(),

                  // ── Document 2: Privacy Policy ──
                  _buildLegalDocumentView(privacyDoc, s, 2, 3),

                  _buildDocumentDivider(),

                  // ── Document 3: DMCA & Content Disclaimer ──
                  _buildLegalDocumentView(disclaimerDoc, s, 3, 3),

                  const SizedBox(height: 28),

                  // ── Confirmation Status Card ──
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 16,
                    ),
                    decoration: BoxDecoration(
                      color: _hasScrolledToBottom
                          ? AppColors.primary.withValues(alpha: 0.12)
                          : AppColors.surfaceVariant.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _hasScrolledToBottom
                            ? AppColors.primary.withValues(alpha: 0.45)
                            : AppColors.hairline,
                        width: _hasScrolledToBottom ? 1.2 : 0.8,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _hasScrolledToBottom
                              ? Icons.check_circle_rounded
                              : Icons.info_outline_rounded,
                          color: _hasScrolledToBottom
                              ? AppColors.primary
                              : AppColors.textMuted,
                          size: 22,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _hasScrolledToBottom
                                ? s.tr(
                                    'Anda telah mencapai akhir dokumen. Silakan tekan tombol Setuju di bawah untuk melanjutkan.',
                                    'You have reached the end of the document. Tap Agree below to proceed.',
                                    'आप दस्तावेज़ के अंत तक पहुँच गए हैं। आगे बढ़ने के लिए नीचे सहमत हैं पर टैप करें।',
                                  )
                                : s.tr(
                                    'Harap gulir ke bawah hingga selesai untuk menyetujui.',
                                    'Please scroll to the bottom to agree.',
                                    'सहमत होने के लिए कृपया नीचे तक स्क्रॉल करें।',
                                  ),
                            style: GoogleFonts.plusJakartaSans(
                              color: _hasScrolledToBottom
                                  ? AppColors.textPrimary
                                  : AppColors.textMuted,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 110),
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar: _buildBottomActionBar(s),
      ),
    );
  }

  Widget _buildLegalDocumentView(
    LegalDocumentData doc,
    AppStrings s,
    int docIndex,
    int totalDocs,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Document Index Badge
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.3),
                width: 0.8,
              ),
            ),
            child: Text(
              s.tr(
                'DOKUMEN $docIndex DARI $totalDocs',
                'DOCUMENT $docIndex OF $totalDocs',
                'दस्तावेज़ $docIndex / $totalDocs',
              ),
              style: GoogleFonts.plusJakartaSans(
                color: AppColors.primary,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),

        // ── Document Main Title (H1 Style) ──
        Text(
          doc.title,
          style: GoogleFonts.plusJakartaSans(
            color: AppColors.textPrimary,
            fontSize: 26,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.5,
            height: 1.25,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          doc.subtitle,
          style: GoogleFonts.plusJakartaSans(
            color: AppColors.textSecondary,
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          s.legalLastUpdated(doc.lastUpdated),
          style: GoogleFonts.jetBrainsMono(
            color: AppColors.primary,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),

        const SizedBox(height: 20),

        // ── Markdown-Style Callout Blockquote ──
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: AppColors.subtleFill,
            borderRadius: const BorderRadius.only(
              topRight: Radius.circular(8),
              bottomRight: Radius.circular(8),
            ),
            border: Border(
              left: BorderSide(color: AppColors.primary, width: 3.5),
            ),
          ),
          child: Text(
            doc.calloutSummary,
            style: GoogleFonts.plusJakartaSans(
              color: AppColors.textPrimary,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              height: 1.55,
            ),
          ),
        ),

        const SizedBox(height: 28),

        // ── Sections (H2 & Paragraphs, Full-Width) ──
        ...doc.sections.map((sec) => _buildLegalSection(sec)),

        const SizedBox(height: 10),

        // ── Concluding Notice & Jurisdiction ──
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surfaceVariant.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: AppColors.subtleFill,
              width: 0.8,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.public_rounded,
                    color: AppColors.primary,
                    size: 16,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.legalJurisdictionNotice,
                      style: GoogleFonts.plusJakartaSans(
                        color: AppColors.textPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                doc.concludingNotice,
                style: GoogleFonts.plusJakartaSans(
                  color: AppColors.textMuted,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLegalSection(LegalSection sec) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section Heading (Markdown H2 style)
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                '§${sec.number}',
                style: GoogleFonts.plusJakartaSans(
                  color: AppColors.primary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  sec.title,
                  style: GoogleFonts.plusJakartaSans(
                    color: AppColors.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            height: 1,
            width: double.infinity,
            color: AppColors.subtleFill,
          ),
          const SizedBox(height: 12),

          // Section Body Paragraph
          Text(
            sec.body,
            style: GoogleFonts.plusJakartaSans(
              color: AppColors.textSecondary,
              fontSize: 13.5,
              height: 1.6,
              fontWeight: FontWeight.w400,
            ),
          ),

          // Bullet Points (if any)
          if (sec.bulletPoints.isNotEmpty) ...[
            const SizedBox(height: 10),
            ...sec.bulletPoints.map(
              (point) => Padding(
                padding: const EdgeInsets.only(left: 6, bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 7),
                      child: Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        point,
                        style: GoogleFonts.plusJakartaSans(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                          height: 1.55,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDocumentDivider() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 1,
              color: AppColors.hairline,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.surfaceVariant,
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.hairline,
                  width: 0.8,
                ),
              ),
              child: Icon(
                Icons.shield_outlined,
                size: 16,
                color: AppColors.primary,
              ),
            ),
          ),
          Expanded(
            child: Container(
              height: 1,
              color: AppColors.hairline,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomActionBar(AppStrings s) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(20, 12, 20, bottomPadding + 14),
      decoration: BoxDecoration(
        color: AppColors.background.withValues(alpha: 0.96),
        border: Border(
          top: BorderSide(
            color: AppColors.hairline,
            width: 1,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: AppColors.isLight ? 0.12 : 0.6,
            ),
            blurRadius: 20,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: Center(
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Hint Row
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _hasScrolledToBottom
                              ? Icons.check_circle_rounded
                              : Icons.arrow_downward_rounded,
                          size: 14,
                          color: _hasScrolledToBottom
                              ? AppColors.primary
                              : AppColors.textMuted,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _hasScrolledToBottom
                              ? s.legalFullyRead
                              : s.legalScrollHint,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: _hasScrolledToBottom
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: _hasScrolledToBottom
                                ? AppColors.primary
                                : AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                    if (!_hasScrolledToBottom)
                      TvFocusable(
                        onTap: _scrollToBottom,
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          child: Row(
                            children: [
                              Text(
                                s.legalScrollToBottom,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.primary,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.keyboard_double_arrow_down_rounded,
                                size: 14,
                                color: AppColors.primary,
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              // Main Action Button: Setuju / Agree (or Scroll to Bottom on first D-Pad press)
              TvFocusable(
                autofocus: true,
                onTap: _hasScrolledToBottom
                    ? _agreeAndProceed
                    : _scrollToBottom,
                borderRadius: BorderRadius.circular(16),
                scaleOnFocus: 1.01,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  width: double.infinity,
                  height: 52,
                  decoration: BoxDecoration(
                    gradient: _hasScrolledToBottom
                        ? AppColors.primaryGradient
                        : null,
                    color: _hasScrolledToBottom
                        ? null
                        : AppColors.surfaceVariant.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(16),
                    border: _hasScrolledToBottom
                        ? null
                        : Border.all(
                            color: AppColors.hairline,
                            width: 1,
                          ),
                    boxShadow: _hasScrolledToBottom
                        ? [
                            BoxShadow(
                              color: AppColors.primary.withValues(alpha: 0.45),
                              blurRadius: 18,
                              offset: const Offset(0, 5),
                            ),
                          ]
                        : null,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _hasScrolledToBottom
                            ? Icons.check_circle_rounded
                            : Icons.lock_outline_rounded,
                        color: _hasScrolledToBottom
                            ? Colors.black
                            : AppColors.textMuted,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        s.legalAgreeButton,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 16,
                          fontWeight: _hasScrolledToBottom
                              ? FontWeight.w600
                              : FontWeight.w600,
                          color: _hasScrolledToBottom
                              ? Colors.black
                              : AppColors.textMuted,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
