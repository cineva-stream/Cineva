import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/platform/edge_to_edge.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../shared/widgets/github_brand_icon.dart';
import '../../../../shared/widgets/telegram_brand_icon.dart';

/// Clean and minimalist "Info" screen displaying an edge-to-edge seamless poster
/// collage hero banner, transparent gradient blend, application branding, version specs,
/// official Cineva Group GitHub link, developer email contact, and clean architecture pillars.
class AboutInfoScreen extends ConsumerStatefulWidget {
  const AboutInfoScreen({super.key});

  @override
  ConsumerState<AboutInfoScreen> createState() => _AboutInfoScreenState();
}

class _AboutInfoScreenState extends ConsumerState<AboutInfoScreen> {
  String _version = AppConstants.appVersion;
  String _buildNumber = AppConstants.appBuildNumber;

  // High quality curated local poster collection for seamless borderless hero collage
  final List<String> _localPosters = const [
    'assets/images/spiderman_brand_new_day.webp',
    'assets/images/breaking_bad.webp',
    'assets/images/game_of_thrones.webp',
    'assets/images/stranger_things.webp',
    'assets/images/peaky_blinders.webp',
    'assets/images/squid_game.webp',
    'assets/images/house_of_the_dragon.webp',
    'assets/images/chernobyl.webp',
  ];

  @override
  void initState() {
    super.initState();
    _loadPackageInfo();
  }

  Future<void> _loadPackageInfo() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) {
        setState(() {
          if (info.version.isNotEmpty) _version = info.version;
          if (info.buildNumber.isNotEmpty) {
            _buildNumber = AppConstants.normalizeBuildNumber(info.buildNumber);
          }
        });
      }
    } catch (_) {
      // Fallback to defaults
    }
  }

  Future<void> _launchUrl(String url) async {
    final uri = Uri.parse(url);
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        await launchUrl(uri);
      }
    } catch (e) {
      debugPrint('[AboutInfoScreen] Error launching $url: $e');
    }
  }

  Future<void> _launchEmail(String email) async {
    final s = ref.read(appStringsProvider);
    final fallbackMsg = s.tr(
      'Email disalin ke papan klip',
      'Email copied to clipboard',
      'ईमेल क्लिपबोर्ड पर कॉपी किया गया',
    );
    final mailUri = Uri.parse(
      'mailto:$email?subject=Cineva%20Feedback%20%2F%20Bug%20Report',
    );
    try {
      final launched = await launchUrl(mailUri);
      if (!launched) {
        _copyToClipboard(email, fallbackMsg);
      }
    } catch (_) {
      _copyToClipboard(email, fallbackMsg);
    }
  }

  void _copyToClipboard(String text, String message) {
    Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: AppColors.primary,
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final language = ref.watch(appLanguageProvider);
    final s = AppStrings(language);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          // ── 1. Sliver App Bar with Seamless Poster Collage ──
          SliverAppBar(
            expandedHeight: 280,
            pinned: true,
            backgroundColor: AppColors.background,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            leading: Padding(
              padding: const EdgeInsets.all(8.0),
              child: CircleAvatar(
                backgroundColor: AppColors.isLight
                    ? AppColors.surface.withValues(alpha: 0.9)
                    : Colors.black.withValues(alpha: 0.6),
                child: IconButton(
                  icon: Icon(
                    Icons.arrow_back_ios_new_rounded,
                    color: AppColors.textPrimary,
                    size: 18,
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                  tooltip: s.tr('Kembali', 'Back', 'वापस'),
                ),
              ),
            ),
            flexibleSpace: FlexibleSpaceBar(
              collapseMode: CollapseMode.parallax,
              background: Stack(
                fit: StackFit.expand,
                children: [
                  // Poster Collage Mosaic (Borderless & Seamless)
                  _buildPosterMosaic(),

                  // Multi-stop Gradient to OLED Black
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.45),
                            Colors.transparent,
                            AppColors.background.withValues(alpha: 0.5),
                            AppColors.background.withValues(alpha: 0.88),
                            AppColors.background,
                          ],
                          stops: const [0.0, 0.25, 0.65, 0.85, 1.0],
                        ),
                      ),
                    ),
                  ),

                  // Vignette overlay
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment.center,
                          radius: 1.1,
                          colors: [
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.35),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // ── 2. Content ──
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // App Icon & Header Title
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.primary.withValues(alpha: 0.35),
                              blurRadius: 20,
                              offset: const Offset(0, 4),
                            ),
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.6),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: Image.asset(
                            'assets/images/cineva_icon.png',
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppConstants.appName,
                              style: GoogleFonts.plusJakartaSans(
                                color: AppColors.textPrimary,
                                fontSize: 30,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.5,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              s.aboutTagline,
                              style: GoogleFonts.plusJakartaSans(
                                color: AppColors.primaryLight,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 16),

                  // Minimalist Clean Badges
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _buildCleanBadge(
                        icon: Icons.verified_rounded,
                        label: 'v$_version (Build $_buildNumber)',
                        isPrimary: true,
                      ),
                      _buildCleanBadge(
                        icon: Icons.gavel_rounded,
                        label: 'GPL-3.0 License',
                        isPrimary: false,
                      ),
                    ],
                  ),

                  const SizedBox(height: 24),

                  // ── 3. Developer & Community Connect Cards ──
                  Text(
                    s.tr(
                      'Komunitas & Pengembang',
                      'Community & Developer',
                      'समुदाय और डेवलपर',
                    ),
                    style: GoogleFonts.plusJakartaSans(
                      color: AppColors.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),

                  // GitHub Card: Cineva Group -> https://github.com/cineva-stream
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () =>
                          _launchUrl('https://github.com/cineva-stream'),
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceVariant.withValues(
                            alpha: 0.45,
                          ),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: AppColors.hairline,
                                shape: BoxShape.circle,
                              ),
                              child: Center(
                                child: GithubBrandIcon(
                                  size: 22,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        'Cineva Group',
                                        style: GoogleFonts.plusJakartaSans(
                                          color: AppColors.textPrimary,
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.primary.withValues(
                                            alpha: 0.18,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Text(
                                          'GitHub',
                                          style: GoogleFonts.plusJakartaSans(
                                            color: AppColors.primaryLight,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'https://github.com/cineva-stream',
                                    style: GoogleFonts.plusJakartaSans(
                                      color: AppColors.textSecondary,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.north_east_rounded,
                              color: AppColors.primaryLight,
                              size: 18,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 10),

                  // Telegram Channel Card: Join Our Channel -> https://t.me/cineva_platform
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => _launchUrl('https://t.me/cineva_platform'),
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceVariant.withValues(
                            alpha: 0.45,
                          ),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFF2AABEE,
                                ).withValues(alpha: 0.15),
                                shape: BoxShape.circle,
                              ),
                              child: const Center(
                                child: TelegramBrandIcon(
                                  size: 22,
                                  color: Color(0xFF2AABEE),
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          s.aboutJoinTelegramTitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.plusJakartaSans(
                                            color: AppColors.textPrimary,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(
                                            0xFF2AABEE,
                                          ).withValues(alpha: 0.18),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Text(
                                          'Telegram',
                                          style: GoogleFonts.plusJakartaSans(
                                            color: const Color(0xFF54C1FF),
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'https://t.me/cineva_platform',
                                    style: GoogleFonts.plusJakartaSans(
                                      color: const Color(0xFF54C1FF),
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    s.aboutJoinTelegramDesc,
                                    style: GoogleFonts.plusJakartaSans(
                                      color: AppColors.textSecondary,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.north_east_rounded,
                              color: Color(0xFF54C1FF),
                              size: 18,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 10),

                  // Developer Email Card: cineva.dev@gmail.com
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => _launchEmail('cineva.dev@gmail.com'),
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceVariant.withValues(
                            alpha: 0.45,
                          ),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: AppColors.primary.withValues(
                                  alpha: 0.14,
                                ),
                                shape: BoxShape.circle,
                              ),
                              child: Center(
                                child: Icon(
                                  Iconsax.sms,
                                  color: AppColors.primary,
                                  size: 22,
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    s.tr(
                                      'Email Pengembang',
                                      'Developer Contact',
                                      'डेवलपर संपर्क',
                                    ),
                                    style: GoogleFonts.plusJakartaSans(
                                      color: AppColors.textPrimary,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'cineva.dev@gmail.com',
                                    style: GoogleFonts.plusJakartaSans(
                                      color: AppColors.primaryLight,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    s.tr(
                                      'Hubungi kami jika memiliki rekomendasi fitur atau laporan bug',
                                      'Contact us for recommendations or bug reports',
                                      'फ़ीचर सुझावों या बग रिपोर्ट के लिए हमसे संपर्क करें',
                                    ),
                                    style: GoogleFonts.plusJakartaSans(
                                      color: AppColors.textSecondary,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: Icon(
                                Icons.copy_rounded,
                                color: AppColors.textMuted,
                                size: 18,
                              ),
                              tooltip: s.tr(
                                'Salin Email',
                                'Copy Email',
                                'ईमेल कॉपी करें',
                              ),
                              onPressed: () => _copyToClipboard(
                                'cineva.dev@gmail.com',
                                s.tr(
                                  'Email cineva.dev@gmail.com disalin',
                                  'Email cineva.dev@gmail.com copied',
                                  'ईमेल cineva.dev@gmail.com कॉपी किया गया',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 26),

                  // ── 4. App Description ──
                  Text(
                    s.tr(
                      'Tentang Aplikasi',
                      'About the Application',
                      'ऐप के बारे में',
                    ),
                    style: GoogleFonts.plusJakartaSans(
                      color: AppColors.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    s.aboutDescription,
                    style: GoogleFonts.plusJakartaSans(
                      color: AppColors.textSecondary,
                      fontSize: 13.5,
                      height: 1.6,
                      fontWeight: FontWeight.w400,
                    ),
                  ),

                  const SizedBox(height: 26),

                  // ── 5. Clean Architecture Pillars ──
                  Text(
                    s.tr(
                      'Fitur & Keunggulan',
                      'Features & Architecture',
                      'विशेषताएं और आर्किटेक्चर',
                    ),
                    style: GoogleFonts.plusJakartaSans(
                      color: AppColors.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),

                  _buildCleanFeatureTile(
                    icon: Icons.hub_rounded,
                    title: s.aboutFeatureP2PTitle,
                    description: s.aboutFeatureP2PDesc,
                  ),
                  _buildCleanFeatureTile(
                    icon: Icons.speed_rounded,
                    title: s.aboutFeatureHwTitle,
                    description: s.aboutFeatureHwDesc,
                  ),
                  _buildCleanFeatureTile(
                    icon: Icons.subtitles_rounded,
                    title: s.aboutFeatureSubTitle,
                    description: s.aboutFeatureSubDesc,
                  ),
                  _buildCleanFeatureTile(
                    icon: Icons.offline_pin_rounded,
                    title: s.aboutFeatureDownloadTitle,
                    description: s.aboutFeatureDownloadDesc,
                  ),
                  _buildCleanFeatureTile(
                    icon: Icons.volunteer_activism_rounded,
                    title: s.aboutFeatureFreeTitle,
                    description: s.aboutFeatureFreeDesc,
                  ),

                  const SizedBox(height: 20),

                  // ── 6. Open Source & Ecosystem Credits ──
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceVariant.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.favorite_rounded,
                              color: AppColors.primary,
                              size: 16,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              s.aboutCreditsTitle,
                              style: GoogleFonts.plusJakartaSans(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          s.aboutCreditsDesc,
                          style: GoogleFonts.plusJakartaSans(
                            color: AppColors.textSecondary,
                            fontSize: 12.5,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 32),

                  // ── 7. Clean Minimalist Footer ──
                  Center(
                    child: Column(
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Text(
                              'Made with ',
                              style: GoogleFonts.plusJakartaSans(
                                color: AppColors.textMuted,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Icon(
                              Icons.favorite_rounded,
                              color: AppColors.primary,
                              size: 15,
                            ),
                            Text(
                              ' by Cineva Group',
                              style: GoogleFonts.plusJakartaSans(
                                color: AppColors.textMuted,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          s.tr(
                            'Hak cipta seluruh konten film & TV series adalah milik masing-masing studio pembuatnya.',
                            'All film and TV series intellectual properties remain with their respective studios.',
                            'सभी फ़िल्म और टीवी सीरीज़ के बौद्धिक संपदा अधिकार उनके संबंधित स्टूडियो के पास सुरक्षित हैं।',
                          ),
                          textAlign: TextAlign.center,
                          style: GoogleFonts.plusJakartaSans(
                            color: AppColors.textMuted.withValues(alpha: 0.6),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),

                  SizedBox(
                    height: CinevaEdgeToEdge.scrollBottomPadding(
                      context,
                      extra: 32,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
          const StatusBarProtection(),
        ],
      ),
    );
  }

  /// Builds a tight, seamless movie poster mosaic without borders or spacing.
  Widget _buildPosterMosaic() {
    return Column(
      children: [
        Expanded(
          child: Row(
            children: List.generate(4, (index) {
              final posterIndex = index % _localPosters.length;
              return Expanded(
                child: Image.asset(
                  _localPosters[posterIndex],
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                ),
              );
            }),
          ),
        ),
        Expanded(
          child: Row(
            children: List.generate(4, (index) {
              final posterIndex = (index + 4) % _localPosters.length;
              return Expanded(
                child: Image.asset(
                  _localPosters[posterIndex],
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                ),
              );
            }),
          ),
        ),
      ],
    );
  }

  Widget _buildCleanBadge({
    required IconData icon,
    required String label,
    required bool isPrimary,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: isPrimary
            ? AppColors.primary.withValues(alpha: 0.16)
            : AppColors.surfaceVariant.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 13,
            color: isPrimary ? AppColors.primaryLight : AppColors.textSecondary,
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: GoogleFonts.plusJakartaSans(
              color: isPrimary
                  ? AppColors.primaryLight
                  : AppColors.textSecondary,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCleanFeatureTile({
    required IconData icon,
    required String title,
    required String description,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surfaceVariant.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: AppColors.primaryLight, size: 18),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.plusJakartaSans(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    description,
                    style: GoogleFonts.plusJakartaSans(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                      height: 1.45,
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
}
