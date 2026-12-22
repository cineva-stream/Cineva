import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/platform/edge_to_edge.dart';
import '../../../../shared/widgets/google_brand_icon.dart';
import '../../../../shared/widgets/tv_focusable.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../backup/presentation/providers/backup_providers.dart';
import '../../domain/models/avatar_catalog.dart';
import '../providers/profile_provider.dart';
import '../widgets/avatar_display.dart';
import 'avatar_crop_screen.dart';

/// Dedicated Edit Profile Screen in Cineva.
///
/// Features:
/// - AppBar with title "Edit Profile" / "Ubah Profil" and back button.
/// - Centered avatar preview with 10 cartoon presets + custom gallery picker with 1:1 cropper.
/// - Nickname input with automatic first-letter capitalization.
/// - Username input restricted to lowercase letters, numbers, underscores (no spaces).
/// - Clean save button without glow.
class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _usernameController;
  final ImagePicker _picker = ImagePicker();

  String _selectedAvatarId = 'avatar_popcorn';
  String? _customAvatarPath;

  @override
  void initState() {
    super.initState();
    final profile = ref.read(userProfileProvider);
    _nameController = TextEditingController(text: profile.name);
    _usernameController = TextEditingController(text: profile.username);
    _selectedAvatarId = profile.avatarId;
    _customAvatarPath = profile.customAvatarPath;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _usernameController.dispose();
    super.dispose();
  }

  Future<void> _pickFromGallery() async {
    try {
      final XFile? picked = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 2048,
        maxHeight: 2048,
      );

      if (picked != null && mounted) {
        final croppedPath = await Navigator.of(context).push<String>(
          PageRouteBuilder(
            pageBuilder: (context, animation, secondaryAnimation) =>
                AvatarCropScreen(imagePath: picked.path),
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) {
              return FadeTransition(opacity: animation, child: child);
            },
          ),
        );

        if (croppedPath != null && mounted) {
          setState(() {
            _selectedAvatarId = 'custom';
            _customAvatarPath = croppedPath;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        final s = ref.read(appStringsProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.surfaceElevated,
            content: Text(
              '${s.profileGalleryError}: $e',
              style: GoogleFonts.plusJakartaSans(color: AppColors.textPrimary),
            ),
          ),
        );
      }
    }
  }

  Future<void> _saveChanges(AppStrings s) async {
    final name = _nameController.text.trim().isNotEmpty
        ? _nameController.text.trim()
        : s.profileDefaultName;
    final username = _usernameController.text.trim().isNotEmpty
        ? _usernameController.text.trim().replaceAll('@', '')
        : 'cineva_fan';

    await ref.read(userProfileProvider.notifier).save(
          name: name,
          username: username,
          avatarId: _selectedAvatarId,
          customAvatarPath: _customAvatarPath,
        );

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.surfaceElevated,
          content: Row(
            children: [
              Icon(Icons.check_circle_rounded,
                  color: AppColors.primary, size: 20),
              const SizedBox(width: 10),
              Text(
                s.profileUpdatedSuccess,
                style: GoogleFonts.plusJakartaSans(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      );
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);

    return Scaffold(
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
          onPressed: () => Navigator.of(context).pop(),
          tooltip: s.isIndonesian ? 'Kembali' : 'Back',
        ),
        title: Text(
          s.profileEditTitle,
          style: GoogleFonts.plusJakartaSans(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w700,
            fontSize: 20,
            letterSpacing: -0.3,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(
            color: AppColors.hairline,
            height: 0.8,
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                24,
                20,
                24,
                CinevaEdgeToEdge.scrollBottomPadding(context, extra: 28),
              ),
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
              const SizedBox(height: 10),

              // ── Big Avatar Preview ──
              Center(
                child: Stack(
                  alignment: Alignment.bottomRight,
                  children: [
                    AvatarDisplay(
                      avatarId: _selectedAvatarId,
                      customAvatarPath: _customAvatarPath,
                      size: 96,
                      borderWidth: 2.5,
                      borderColor: AppColors.primary,
                      showGlow: false,
                    ),
                    GestureDetector(
                      onTap: _pickFromGallery,
                      child: Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.background,
                            width: 2.5,
                          ),
                        ),
                        child: const Icon(
                          Iconsax.camera,
                          size: 15,
                          color: Colors.black,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 28),

              // ── Avatar Selector Label ──
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  s.profileChooseAvatar,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                    color: AppColors.primary,
                  ),
                ),
              ),

              const SizedBox(height: 12),

              // ── Horizontal Avatar Selection List (10 Cartoon Presets + Gallery) ──
              SizedBox(
                height: 72,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  children: [
                    // Option 0: Pick from Gallery item
                    _buildGalleryPickerItem(s),

                    // 10 Cartoon Presets
                    ...AvatarCatalog.presets.map((preset) {
                      final isSelected = _selectedAvatarId == preset.id;
                      return Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: TvFocusable(
                          onTap: () {
                            setState(() {
                              _selectedAvatarId = preset.id;
                              _customAvatarPath = null;
                            });
                          },
                          borderRadius: BorderRadius.circular(36),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            padding: const EdgeInsets.all(2.5),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isSelected
                                    ? AppColors.primary
                                    : AppColors.hairline,
                                width: isSelected ? 2.5 : 1.2,
                              ),
                            ),
                            child: AvatarDisplay(
                              avatarId: preset.id,
                              size: 54,
                              borderWidth: 0,
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              ),

              const SizedBox(height: 28),

              // ── Name Input Field (Capitalized) ──
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  s.profileNickname,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _buildInputField(
                controller: _nameController,
                hintText: s.profileNicknameHint,
                icon: Iconsax.user,
                textCapitalization: TextCapitalization.words,
              ),

              const SizedBox(height: 18),

              // ── Username Input Field (Lowercase, No Spaces) ──
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  s.profileUsername,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _buildInputField(
                controller: _usernameController,
                hintText: s.profileUsernameHint,
                icon: Icons.alternate_email_rounded,
                prefixText: '@',
                textCapitalization: TextCapitalization.none,
                inputFormatters: [
                  FilteringTextInputFormatter.deny(RegExp(r'\s')),
                  TextInputFormatter.withFunction(
                    (oldValue, newValue) => newValue.copyWith(
                      text: newValue.text.toLowerCase(),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 24),

              // ── Google Cloud Sync Integration ──
              _buildGoogleCloudSyncCard(s),

              const SizedBox(height: 28),

              // ── Save Changes Button (No Glow) ──
              Container(
                width: double.infinity,
                height: 52,
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: ElevatedButton(
                  onPressed: () => _saveChanges(s),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        s.profileSaveChanges,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Colors.black,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(
                        Icons.check_rounded,
                        color: Colors.black,
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    ),
  ),
),
);
  }

  Widget _buildGalleryPickerItem(AppStrings s) {
    final isCustomSelected = _selectedAvatarId == 'custom';
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: GestureDetector(
        onTap: _pickFromGallery,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 59,
          height: 59,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isCustomSelected
                ? AppColors.primary.withValues(alpha: 0.15)
                : AppColors.surfaceVariant,
            border: Border.all(
              color: isCustomSelected
                  ? AppColors.primary
                  : AppColors.borderFocused,
              width: isCustomSelected ? 2.5 : 1.2,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Iconsax.gallery_add,
                size: 20,
                color: isCustomSelected ? AppColors.primary : AppColors.textPrimary,
              ),
              const SizedBox(height: 2),
              Text(
                s.profileGallery,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                  color: isCustomSelected
                      ? AppColors.primary
                      : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInputField({
    required TextEditingController controller,
    required String hintText,
    required IconData icon,
    String? prefixText,
    TextCapitalization textCapitalization = TextCapitalization.none,
    List<TextInputFormatter>? inputFormatters,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: AppColors.hairline,
          width: 1,
        ),
      ),
      child: TextField(
        controller: controller,
        textCapitalization: textCapitalization,
        inputFormatters: inputFormatters,
        style: GoogleFonts.plusJakartaSans(
          color: AppColors.textPrimary,
          fontSize: 14.5,
          fontWeight: FontWeight.w500,
        ),
        decoration: InputDecoration(
          border: InputBorder.none,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          prefixIcon: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 14, right: 8),
                child: Icon(icon, color: AppColors.primary, size: 20),
              ),
              if (prefixText != null)
                Text(
                  prefixText,
                  style: GoogleFonts.plusJakartaSans(
                    color: AppColors.textMuted,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          hintText: hintText,
          hintStyle: GoogleFonts.plusJakartaSans(
            color: AppColors.textMuted,
            fontSize: 13.5,
          ),
        ),
      ),
    );
  }

  Widget _buildGoogleCloudSyncCard(AppStrings s) {
    final googleSync = ref.watch(googleSyncProvider);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: googleSync.isSignedIn
              ? const Color(0xFF34A853).withValues(alpha: 0.35)
              : AppColors.hairline,
          width: 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const GoogleBrandIcon(size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  googleSync.isSignedIn
                      ? s.googleConnectedStatus
                      : s.googleConnectTitle,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              if (googleSync.isSignedIn)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFF34A853).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: const Color(0xFF34A853).withValues(alpha: 0.4),
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.check_circle_rounded,
                        color: Color(0xFF34A853),
                        size: 12,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Cloud Sync',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF34A853),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            googleSync.isSignedIn
                ? s.googleConnectedAs(googleSync.email ?? '')
                : s.googleConnectDesc,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              fontWeight: FontWeight.w400,
              color: AppColors.textSecondary,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 14),
          if (googleSync.isLoading)
            Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 4),
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.primary,
                  ),
                ),
              ),
            )
          else if (!googleSync.isSignedIn)
            SizedBox(
              width: double.infinity,
              height: 42,
              child: ElevatedButton.icon(
                onPressed: () async {
                  final ok = await ref
                      .read(googleSyncProvider.notifier)
                      .signInWithGoogle(ref);
                  if (ok && mounted) {
                    final p = ref.read(userProfileProvider);
                    _nameController.text = p.name;
                    _usernameController.text = p.username;
                    _selectedAvatarId = p.avatarId;
                    _customAvatarPath = p.customAvatarPath;
                    setState(() {});
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        backgroundColor: AppColors.surfaceElevated,
                        content: Text(
                          s.googleSyncSuccess,
                          style: GoogleFonts.plusJakartaSans(color: AppColors.textPrimary),
                        ),
                      ),
                    );
                  }
                },
                icon: const GoogleBrandIcon(size: 18),
                label: Text(
                  s.googleSignInTitle,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.surfaceVariant,
                  foregroundColor: AppColors.textPrimary,
                  elevation: 0,
                  side: BorderSide(color: AppColors.hairline),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 38,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final ok = await ref
                            .read(googleSyncProvider.notifier)
                            .syncToCloud(ref);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              backgroundColor: AppColors.surfaceElevated,
                              content: Text(
                                ok ? s.googleSyncSuccess : s.googleSyncFailed,
                                style: GoogleFonts.plusJakartaSans(color: AppColors.textPrimary),
                              ),
                            ),
                          );
                        }
                      },
                      icon: Icon(Icons.sync_rounded,
                          size: 16, color: AppColors.primary),
                      label: Text(
                        s.googleSyncNow,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(
                            color: AppColors.hairline),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  height: 38,
                  child: TextButton.icon(
                    onPressed: () => _confirmDisconnectGoogle(s),
                    icon: Icon(Icons.link_off_rounded,
                        size: 16, color: AppColors.error),
                    label: Text(
                      s.googleDisconnect,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.error,
                      ),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  void _confirmDisconnectGoogle(AppStrings s) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(
          s.googleDisconnectConfirmTitle,
          style: GoogleFonts.plusJakartaSans(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: Text(
          s.googleDisconnectConfirmDesc,
          style: GoogleFonts.plusJakartaSans(
            color: AppColors.textSecondary,
            fontSize: 13,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              s.scannerCancelBtn,
              style: GoogleFonts.plusJakartaSans(color: AppColors.textMuted),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              await ref.read(googleSyncProvider.notifier).signOut();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
            ),
            child: Text(
              s.googleDisconnectBtn,
              style: GoogleFonts.plusJakartaSans(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
