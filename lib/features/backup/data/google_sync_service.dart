import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/platform/device_form_factor.dart';
import '../../profile/presentation/providers/profile_provider.dart';
import '../../settings/data/settings_service.dart';
import '../domain/models/cineva_backup_payload.dart';
import 'backup_restore_service.dart';

/// Direction decided when comparing remote cloud backup metadata against local device state.
enum CloudSyncDirection {
  /// No action needed; local state is already up to date with the remote snapshot.
  none,

  /// Remote backup is genuinely newer than both the last sync and any local edits.
  pullFromCloud,

  /// Local preferences were modified more recently than the remote cloud snapshot.
  pushToCloud,
}

/// State of Google Cloud Sync.
class GoogleSyncState {
  final bool isSupported;
  final bool isLoading;
  final bool isSignedIn;
  final String? email;
  final String? displayName;
  final String? photoUrl;
  final DateTime? lastSyncedAt;
  final String? errorMessage;

  const GoogleSyncState({
    required this.isSupported,
    this.isLoading = false,
    this.isSignedIn = false,
    this.email,
    this.displayName,
    this.photoUrl,
    this.lastSyncedAt,
    this.errorMessage,
  });

  GoogleSyncState copyWith({
    bool? isSupported,
    bool? isLoading,
    bool? isSignedIn,
    String? email,
    String? displayName,
    String? photoUrl,
    DateTime? lastSyncedAt,
    String? errorMessage,
    bool clearError = false,
  }) {
    return GoogleSyncState(
      isSupported: isSupported ?? this.isSupported,
      isLoading: isLoading ?? this.isLoading,
      isSignedIn: isSignedIn ?? this.isSignedIn,
      email: email ?? this.email,
      displayName: displayName ?? this.displayName,
      photoUrl: photoUrl ?? this.photoUrl,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Service managing Google Sign-In and Firebase Realtime Database cloud synchronization.
class GoogleSyncService extends StateNotifier<GoogleSyncState> {
  final Ref? _ref;
  final GoogleSignIn _googleSignIn = GoogleSignIn(
    scopes: ['email', 'profile'],
  );

  StreamSubscription<DatabaseEvent>? _cloudListenerSub;
  Timer? _debounceTimer;
  bool _isSyncing = false;

  GoogleSyncService([this._ref])
      : super(GoogleSyncState(
          isSupported: !kIsWeb && (Platform.isAndroid || Platform.isIOS),
        )) {
    _initAuthState();
  }

  /// Pure conflict-resolution helper that prevents stale cloud snapshots from
  /// ever overwriting newer local preference changes on cold app launch.
  static CloudSyncDirection resolveSyncDirection({
    required DateTime? remoteExportedAt,
    required DateTime? lastCloudSyncedAt,
    required DateTime? localPreferencesUpdatedAt,
    Duration clockSkewTolerance = const Duration(seconds: 3),
  }) {
    if (remoteExportedAt == null) {
      return localPreferencesUpdatedAt != null
          ? CloudSyncDirection.pushToCloud
          : CloudSyncDirection.none;
    }

    // If the user modified local preferences AFTER the remote cloud snapshot
    // (e.g. switched Content Preference to All (Global) and closed the app
    // before the debounce synced, or while offline), push local -> cloud
    // instead of letting the stale cloud snapshot revert the user's choice.
    if (localPreferencesUpdatedAt != null &&
        localPreferencesUpdatedAt.isAfter(
          remoteExportedAt.add(clockSkewTolerance),
        )) {
      return CloudSyncDirection.pushToCloud;
    }

    // Determine the newest known local watermark across persisted syncs and local edits.
    DateTime? localWatermark = lastCloudSyncedAt;
    if (localPreferencesUpdatedAt != null &&
        (localWatermark == null ||
            localPreferencesUpdatedAt.isAfter(localWatermark))) {
      localWatermark = localPreferencesUpdatedAt;
    }

    if (localWatermark == null ||
        remoteExportedAt.isAfter(localWatermark.add(clockSkewTolerance))) {
      return CloudSyncDirection.pullFromCloud;
    }

    return CloudSyncDirection.none;
  }

  void _initAuthState() {
    if (!state.isSupported) return;

    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser != null) {
        final persistedLastSync = SettingsService.getLastCloudSyncedAt();
        state = state.copyWith(
          isSignedIn: true,
          email: currentUser.email,
          displayName: currentUser.displayName,
          photoUrl: currentUser.photoURL,
          lastSyncedAt: persistedLastSync,
        );
        _startCloudListener(currentUser.uid);
      }
    } catch (e) {
      debugPrint('[GoogleSyncService] Auth init check: $e');
    }
  }

  /// Listens to remote cloud updates in realtime and auto-pulls newer data
  /// (or pushes newer local preference edits instead of overwriting them).
  void _startCloudListener(String uid) {
    _cloudListenerSub?.cancel();
    if (!state.isSupported) return;

    try {
      final cloudRef =
          FirebaseDatabase.instance.ref('users/$uid/backup/exportedAt');
      _cloudListenerSub = cloudRef.onValue.listen((event) async {
        if (_isSyncing) return;
        final val = event.snapshot.value;
        DateTime? remoteTime;
        if (val is String) {
          remoteTime = DateTime.tryParse(val);
        } else if (val is int) {
          remoteTime = DateTime.fromMillisecondsSinceEpoch(val);
        }

        final persistedLastSync =
            state.lastSyncedAt ?? SettingsService.getLastCloudSyncedAt();
        final localPrefsUpdatedAt =
            SettingsService.getLocalPreferencesUpdatedAt();

        final direction = resolveSyncDirection(
          remoteExportedAt: remoteTime,
          lastCloudSyncedAt: persistedLastSync,
          localPreferencesUpdatedAt: localPrefsUpdatedAt,
        );

        if (direction == CloudSyncDirection.pullFromCloud) {
          debugPrint(
            '[GoogleSyncService] Remote update detected ($remoteTime > $persistedLastSync). Auto-pulling cloud data...',
          );
          await syncFromCloud(_ref, true);
        } else if (direction == CloudSyncDirection.pushToCloud) {
          debugPrint(
            '[GoogleSyncService] Local preferences ($localPrefsUpdatedAt) are newer than cloud ($remoteTime). Auto-pushing local state...',
          );
          await syncToCloud(_ref, true);
        }
      }, onError: (e) {
        debugPrint('[GoogleSyncService] Cloud listener error: $e');
      });
    } catch (e) {
      debugPrint('[GoogleSyncService] Setup cloud listener failed: $e');
    }
  }

  /// Schedules automatic debounced synchronization to the cloud (5-second debounce).
  void scheduleAutoSync([dynamic ref]) {
    if (!state.isSupported || !state.isSignedIn || _isSyncing) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(seconds: 5), () {
      syncToCloud(ref ?? _ref, true);
    });
  }

  /// Triggers Google Sign-In flow, then pulls cloud data or pushes initial snapshot.
  Future<bool> signInWithGoogle([dynamic ref]) async {
    if (!state.isSupported) {
      state = state.copyWith(
        errorMessage:
            'Sinkronisasi Google Cloud saat ini aktif di Android. Gunakan Cadangan File .cineva di PC.',
      );
      return false;
    }

    state = state.copyWith(isLoading: true, clearError: true);

    try {
      final GoogleSignInAccount? googleUser = await _googleSignIn.signIn();
      if (googleUser == null) {
        // User cancelled picker
        state = state.copyWith(isLoading: false);
        return false;
      }

      final GoogleSignInAuthentication googleAuth =
          await googleUser.authentication;
      final AuthCredential credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );

      final UserCredential userCredential =
          await FirebaseAuth.instance.signInWithCredential(credential);
      final User? user = userCredential.user;

      if (user == null) {
        state = state.copyWith(
          isLoading: false,
          errorMessage: 'Gagal mendapatkan akun Google.',
        );
        return false;
      }

      state = state.copyWith(
        isSignedIn: true,
        email: user.email ?? googleUser.email,
        displayName: user.displayName ?? googleUser.displayName,
        photoUrl: user.photoURL ?? googleUser.photoUrl,
      );

      final effectiveRef = ref ?? _ref;

      // 1. Download and set avatar from Google profile if photoURL exists
      String? downloadedAvatarPath;
      final photoUrl = user.photoURL ?? googleUser.photoUrl;
      if (photoUrl != null && photoUrl.isNotEmpty) {
        try {
          final client = HttpClient()
            ..connectionTimeout = const Duration(seconds: 5);
          final request = await client.getUrl(Uri.parse(photoUrl));
          final response =
              await request.close().timeout(const Duration(seconds: 6));
          if (response.statusCode == HttpStatus.ok) {
            final bytes = await consolidateHttpClientResponseBytes(response);
            final appDir = await getApplicationDocumentsDirectory();
            final avatarFile = File(
              '${appDir.path}/cineva_avatar_google_${DateTime.now().millisecondsSinceEpoch}.png',
            );
            await avatarFile.writeAsBytes(bytes, flush: true);
            downloadedAvatarPath = avatarFile.path;
          }
          client.close();
        } catch (e) {
          debugPrint(
              '[GoogleSyncService] Failed downloading Google profile photo: $e');
        }
      }

      // 2. Derive default Nickname and Username from Google account
      final googleDisplayName = user.displayName ?? googleUser.displayName;
      final defaultName = (googleDisplayName != null &&
              googleDisplayName.trim().isNotEmpty)
          ? googleDisplayName.trim()
          : 'Penikmat Film';

      final userEmail = user.email ?? googleUser.email;
      String defaultUsername = 'cineva_fan';
      if (userEmail.contains('@')) {
        final emailPrefix = userEmail.split('@').first.toLowerCase();
        defaultUsername = emailPrefix.replaceAll(RegExp(r'[^a-z0-9_]'), '_');
        if (defaultUsername.isEmpty) defaultUsername = 'cineva_fan';
      } else if (googleDisplayName != null &&
          googleDisplayName.trim().isNotEmpty) {
        defaultUsername = googleDisplayName
            .trim()
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9_]'), '_');
      }

      // 3. Save Google profile defaults locally
      if (effectiveRef != null) {
        await effectiveRef.read(userProfileProvider.notifier).save(
              name: defaultName,
              username: defaultUsername,
              avatarId: downloadedAvatarPath != null ? 'custom' : 'avatar_popcorn',
              customAvatarPath: downloadedAvatarPath,
            );
      }

      // 4. Check for remote cloud backup
      final rtdb = FirebaseDatabase.instance.ref('users/${user.uid}/backup');
      final snapshot = await rtdb.get();

      if (snapshot.exists && snapshot.value is Map) {
        // Restore existing cloud data
        final rawMap = (snapshot.value as Map).cast<String, dynamic>();
        final payload = CinevaBackupPayload.fromJson(rawMap);
        if (effectiveRef != null) {
          await BackupRestoreService.applyPayload(effectiveRef, payload);

          // Ensure downloaded Google avatar/name is retained if cloud was default
          final currentProfile = effectiveRef.read(userProfileProvider);
          if (downloadedAvatarPath != null ||
              currentProfile.name == 'Penikmat Film') {
            await effectiveRef.read(userProfileProvider.notifier).save(
                  name: currentProfile.name != 'Penikmat Film'
                      ? currentProfile.name
                      : defaultName,
                  username: currentProfile.username != 'cineva_fan'
                      ? currentProfile.username
                      : defaultUsername,
                  avatarId: downloadedAvatarPath != null
                      ? 'custom'
                      : currentProfile.avatarId,
                  customAvatarPath:
                      downloadedAvatarPath ?? currentProfile.customAvatarPath,
                );
          }
        }

        await SettingsService.setLastCloudSyncedAt(payload.exportedAt);
        await _upsertUserDirectory(
          user: user,
          name: effectiveRef != null
              ? effectiveRef.read(userProfileProvider).name
              : payload.profile.name,
          username: effectiveRef != null
              ? effectiveRef.read(userProfileProvider).username
              : payload.profile.username,
          totalWatchedCount: payload.watchHistory.length,
        );
        state = state.copyWith(
          isLoading: false,
          lastSyncedAt: payload.exportedAt,
        );
      } else {
        // No remote data yet: initial sync local -> cloud
        await syncToCloud(effectiveRef);
        state = state.copyWith(isLoading: false);
      }

      _startCloudListener(user.uid);
      return true;
    } catch (e) {
      debugPrint('[GoogleSyncService] Sign in error: $e');
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Gagal masuk dengan Google: $e',
      );
      return false;
    }
  }

  /// Synchronizes local data to Firebase Realtime Database (`users/{uid}/backup`).
  Future<bool> syncToCloud([dynamic ref, bool isAutoSync = false]) async {
    if (!state.isSupported) return false;

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (!isAutoSync) {
        state = state.copyWith(errorMessage: 'Belum masuk ke akun Google.');
      }
      return false;
    }

    if (!isAutoSync) {
      state = state.copyWith(isLoading: true, clearError: true);
    }
    _isSyncing = true;

    try {
      final effectiveRef = ref ?? _ref;
      if (effectiveRef == null) {
        _isSyncing = false;
        if (!isAutoSync) state = state.copyWith(isLoading: false);
        return false;
      }

      final payload = await BackupRestoreService.createPayload(effectiveRef);
      final rtdb = FirebaseDatabase.instance.ref('users/${user.uid}/backup');
      await rtdb.set(payload.toJson());
      await _upsertUserDirectory(
        user: user,
        name: payload.profile.name,
        username: payload.profile.username,
        totalWatchedCount: payload.watchHistory.length,
      );

      final now = payload.exportedAt;
      await SettingsService.setLastCloudSyncedAt(now);
      state = state.copyWith(
        isLoading: false,
        lastSyncedAt: now,
      );
      _isSyncing = false;
      return true;
    } catch (e) {
      debugPrint('[GoogleSyncService] Cloud upload error: $e');
      _isSyncing = false;
      if (!isAutoSync) {
        state = state.copyWith(
          isLoading: false,
          errorMessage: 'Gagal mengunggah cadangan ke cloud: $e',
        );
      }
      return false;
    }
  }

  /// Pure helper constructing the lightweight `user_directory/$uid` record (~300 bytes)
  /// used by `cineva-admin` for fast, low-bandwidth Google user monitoring.
  static Map<String, dynamic> buildUserDirectoryEntry({
    required String uid,
    required String name,
    required String username,
    required String email,
    required String platform,
    required String appVersion,
    required int totalWatchedCount,
    DateTime? now,
  }) {
    final ts = (now ?? DateTime.now()).toUtc().toIso8601String();
    return {
      'uid': uid,
      'name': name.trim().isEmpty ? 'Penikmat Film' : name.trim(),
      'username': username.trim().isEmpty ? 'cineva_fan' : username.trim(),
      'email': email.trim(),
      'platform': platform,
      'appVersion': appVersion,
      'totalWatchedCount': totalWatchedCount < 0 ? 0 : totalWatchedCount,
      'lastActiveAt': ts,
    };
  }

  Future<void> _upsertUserDirectory({
    required User user,
    required String name,
    required String username,
    required int totalWatchedCount,
  }) async {
    try {
      final platform = kIsWeb
          ? 'Web'
          : (gIsTv
              ? 'Android TV'
              : (Platform.isAndroid
                  ? 'Android'
                  : (Platform.isWindows
                      ? 'Windows'
                      : Platform.operatingSystem)));
      final entry = buildUserDirectoryEntry(
        uid: user.uid,
        name: name,
        username: username,
        email: user.email ?? '',
        platform: platform,
        appVersion: '${AppConstants.appVersion}+${AppConstants.appBuildNumber}',
        totalWatchedCount: totalWatchedCount,
      );
      await FirebaseDatabase.instance
          .ref('user_directory/${user.uid}')
          .set(entry);
    } catch (e) {
      debugPrint('[GoogleSyncService] user_directory update skipped: $e');
    }
  }

  /// Pulls remote backup from Firebase Realtime Database and restores locally.
  Future<bool> syncFromCloud([dynamic ref, bool isAutoSync = false]) async {
    if (!state.isSupported) return false;

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;

    if (!isAutoSync) {
      state = state.copyWith(isLoading: true, clearError: true);
    }
    _isSyncing = true;

    try {
      final effectiveRef = ref ?? _ref;
      if (effectiveRef == null) {
        _isSyncing = false;
        if (!isAutoSync) state = state.copyWith(isLoading: false);
        return false;
      }

      final rtdb = FirebaseDatabase.instance.ref('users/${user.uid}/backup');
      final snapshot = await rtdb.get();

      if (snapshot.exists && snapshot.value is Map) {
        final rawMap = (snapshot.value as Map).cast<String, dynamic>();
        final payload = CinevaBackupPayload.fromJson(rawMap);
        await BackupRestoreService.applyPayload(effectiveRef, payload);
        await SettingsService.setLastCloudSyncedAt(payload.exportedAt);
        await _upsertUserDirectory(
          user: user,
          name: effectiveRef != null
              ? effectiveRef.read(userProfileProvider).name
              : payload.profile.name,
          username: effectiveRef != null
              ? effectiveRef.read(userProfileProvider).username
              : payload.profile.username,
          totalWatchedCount: payload.watchHistory.length,
        );
        state = state.copyWith(
          isLoading: false,
          lastSyncedAt: payload.exportedAt,
        );
        _isSyncing = false;
        return true;
      }

      _isSyncing = false;
      if (!isAutoSync) {
        state = state.copyWith(
          isLoading: false,
          errorMessage: 'Tidak ditemukan data cadangan di akun Google ini.',
        );
      }
      return false;
    } catch (e) {
      debugPrint('[GoogleSyncService] Cloud pull error: $e');
      _isSyncing = false;
      if (!isAutoSync) {
        state = state.copyWith(
          isLoading: false,
          errorMessage: 'Gagal mengunduh cadangan: $e',
        );
      }
      return false;
    }
  }

  /// Disconnects Google account without wiping local data.
  Future<void> signOut() async {
    _cloudListenerSub?.cancel();
    _debounceTimer?.cancel();

    try {
      if (state.isSupported) {
        await _googleSignIn.signOut();
        await FirebaseAuth.instance.signOut();
      }
    } catch (e) {
      debugPrint('[GoogleSyncService] Sign out error: $e');
    }

    await SettingsService.setLastCloudSyncedAt(null);
    state = state.copyWith(
      isSignedIn: false,
      email: null,
      displayName: null,
      photoUrl: null,
      lastSyncedAt: null,
      clearError: true,
    );
  }

  @override
  void dispose() {
    _cloudListenerSub?.cancel();
    _debounceTimer?.cancel();
    super.dispose();
  }
}
