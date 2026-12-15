import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/constants/api_constants.dart';

/// Result of locally caching poster/backdrop/episode-still artwork for an offline download.
class CachedArtworkPaths {
  final String? localPosterPath;
  final String? localBackdropPath;
  final String? localStillPath;

  const CachedArtworkPaths({
    this.localPosterPath,
    this.localBackdropPath,
    this.localStillPath,
  });

  bool get hasAny =>
      localPosterPath != null ||
      localBackdropPath != null ||
      localStillPath != null;
}

/// Downloads and persists lightweight TMDB artwork (~40-80 KB each) inside the
/// offline item's own directory so posters, backdrops, and episode stills remain
/// crisp even when the device is 100% offline or in Airplane Mode.
class OfflineArtworkCacheService {
  OfflineArtworkCacheService._();

  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      responseType: ResponseType.bytes,
      followRedirects: true,
    ),
  );

  static Future<String?> _downloadImageTo({
    required String? tmdbPath,
    required String size,
    required String targetFilePath,
  }) async {
    if (tmdbPath == null || tmdbPath.trim().isEmpty) return null;
    final url = ApiConstants.imageUrl(tmdbPath, size: size);
    if (url.isEmpty) return null;

    try {
      final outFile = File(targetFilePath);
      if (await outFile.exists() && await outFile.length() > 512) {
        return outFile.path;
      }
      final resp = await _dio.get<List<int>>(url);
      final bytes = resp.data;
      if (resp.statusCode == 200 && bytes != null && bytes.length > 512) {
        await outFile.parent.create(recursive: true);
        await outFile.writeAsBytes(bytes, flush: true);
        return outFile.path;
      }
    } catch (_) {
      // Non-fatal: UI gracefully falls back to CachedNetworkImage or sleek placeholder
    }
    return null;
  }

  /// Caches poster, backdrop, and optional episode still into [itemDir].
  static Future<CachedArtworkPaths> cacheItemArtwork({
    required Directory itemDir,
    String? posterPath,
    String? backdropPath,
    String? episodeStillPath,
  }) async {
    final results = await Future.wait<String?>([
      _downloadImageTo(
        tmdbPath: posterPath,
        size: ApiConstants.posterMedium,
        targetFilePath: '${itemDir.path}/poster.jpg',
      ),
      _downloadImageTo(
        tmdbPath: backdropPath,
        size: ApiConstants.backdropMedium,
        targetFilePath: '${itemDir.path}/backdrop.jpg',
      ),
      _downloadImageTo(
        tmdbPath: episodeStillPath,
        size: ApiConstants.backdropSmall,
        targetFilePath: '${itemDir.path}/still.jpg',
      ),
    ]);

    return CachedArtworkPaths(
      localPosterPath: results[0],
      localBackdropPath: results[1],
      localStillPath: results[2],
    );
  }
}

/// Offline-first artwork renderer:
/// 1. Renders directly from [localPath] via `Image.file` if the file exists on disk.
/// 2. Otherwise falls back to [remoteTmdbPath] via `CachedNetworkImage`.
/// 3. Renders a clean dark placeholder when neither is available.
class OfflineAwareArtworkImage extends StatelessWidget {
  final String? localPath;
  final String? remoteTmdbPath;
  final String remoteSize;
  final BoxFit fit;
  final double? width;
  final double? height;
  final IconData fallbackIcon;

  const OfflineAwareArtworkImage({
    super.key,
    this.localPath,
    this.remoteTmdbPath,
    this.remoteSize = ApiConstants.posterMedium,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.fallbackIcon = Iconsax.video_square,
  });

  @override
  Widget build(BuildContext context) {
    if (localPath != null && localPath!.isNotEmpty) {
      final file = File(localPath!);
      if (file.existsSync()) {
        return Image.file(
          file,
          width: width,
          height: height,
          fit: fit,
          errorBuilder: (_, _, _) => _buildRemoteOrFallback(),
        );
      }
    }
    return _buildRemoteOrFallback();
  }

  Widget _buildRemoteOrFallback() {
    if (remoteTmdbPath != null && remoteTmdbPath!.isNotEmpty) {
      final url = ApiConstants.imageUrl(remoteTmdbPath, size: remoteSize);
      if (url.isNotEmpty) {
        return CachedNetworkImage(
          imageUrl: url,
          width: width,
          height: height,
          fit: fit,
          placeholder: (_, _) => _buildPlaceholder(),
          errorWidget: (_, _, _) => _buildPlaceholder(),
        );
      }
    }
    return _buildPlaceholder();
  }

  Widget _buildPlaceholder() {
    return Container(
      width: width,
      height: height,
      color: const Color(0xFF161619),
      alignment: Alignment.center,
      child: Icon(
        fallbackIcon,
        color: AppColors.textMuted.withValues(alpha: 0.65),
        size: 24,
      ),
    );
  }
}
