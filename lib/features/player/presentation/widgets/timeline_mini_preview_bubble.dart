import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Minimalist 16:9 floating seek preview rendered directly above the seek bar
/// during touch hold/scrubbing (Android/Mobile) or mouse hover (Windows/Desktop).
///
/// Intentionally clean & distraction-free:
/// - Top: Real-time 16:9 video frame decoded at the seeked/hovered timestamp.
/// - Bottom: Seeked duration timestamp (`HH:MM:SS` or `MM:SS`) centered cleanly
///   directly below the preview image.
class TimelineMiniPreviewBubble extends StatelessWidget {
  final Duration targetTime;
  final Duration currentTime;
  final Duration totalDuration;
  final String? backdropUrl;
  final String? title;
  final double pointerPositionX;
  final double trackWidth;
  final VideoController? previewVideoController;
  final bool hasLivePreviewFrame;

  static const double bubbleWidth = 160.0;
  static const double bubbleHeight = 90.0;

  const TimelineMiniPreviewBubble({
    super.key,
    required this.targetTime,
    required this.currentTime,
    required this.totalDuration,
    this.backdropUrl,
    this.title,
    required this.pointerPositionX,
    required this.trackWidth,
    this.previewVideoController,
    this.hasLivePreviewFrame = true,
  });

  /// Formats duration into digital timecode format (HH:MM:SS or MM:SS).
  static String formatTimestamp(Duration d, {bool forceHours = false}) {
    final hours = d.inHours;
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0 || forceHours) {
      return '${hours.toString().padLeft(2, '0')}:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }

  /// Formats delta duration compared to current playback position (+05:30 / -02:15).
  static String formatDelta(Duration target, Duration current) {
    final diffMs = target.inMilliseconds - current.inMilliseconds;
    if (diffMs.abs() < 1000) return '00:00';
    final sign = diffMs > 0 ? '+' : '-';
    final absDuration = Duration(milliseconds: diffMs.abs());
    return '$sign${formatTimestamp(absDuration, forceHours: absDuration.inHours > 0)}';
  }

  @override
  Widget build(BuildContext context) {
    if (trackWidth <= 0) return const SizedBox.shrink();

    // Clamp horizontally so the preview never clips past left or right edges.
    final rawLeft = pointerPositionX - (bubbleWidth / 2);
    final maxLeft = math.max(0.0, trackWidth - bubbleWidth);
    final clampedLeft = rawLeft.clamp(0.0, maxLeft);

    final hasHours = totalDuration.inHours > 0 || targetTime.inHours > 0;
    final formattedTime = formatTimestamp(targetTime, forceHours: hasHours);

    return Positioned(
      left: clampedLeft,
      bottom: 24,
      child: IgnorePointer(
        child: SizedBox(
          width: bubbleWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // 1. Clean 16:9 Real-Time Preview Frame (zero clutter overlay)
              Container(
                key: const Key('timeline_preview_frame'),
                width: bubbleWidth,
                height: bubbleHeight,
                decoration: BoxDecoration(
                  color: const Color(0xFF111113),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.22),
                    width: 1.0,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.75),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(7),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Subtle fallback base until live frame renders
                      if (backdropUrl != null && backdropUrl!.trim().isNotEmpty)
                        CachedNetworkImage(
                          imageUrl: backdropUrl!,
                          fit: BoxFit.cover,
                          placeholder: (_, _) =>
                              const ColoredBox(color: Color(0xFF111113)),
                          errorWidget: (_, _, _) =>
                              const ColoredBox(color: Color(0xFF111113)),
                        )
                      else
                        const ColoredBox(color: Color(0xFF111113)),

                      // Real-time decoded video frame at the seeked/hovered position
                      if (previewVideoController != null && hasLivePreviewFrame)
                        Positioned.fill(
                          child: ValueListenableBuilder<int?>(
                            valueListenable: previewVideoController!.id,
                            builder: (context, textureId, _) {
                              if (textureId == null) {
                                return const SizedBox.shrink();
                              }
                              return Video(
                                controller: previewVideoController!,
                                controls: NoVideoControls,
                                subtitleViewConfiguration:
                                    const SubtitleViewConfiguration(
                                      visible: false,
                                    ),
                                fit: BoxFit.cover,
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 6),

              // 2. Minimalist Seeked Duration Timestamp Directly Below Image
              Text(
                formattedTime,
                key: const Key('timeline_preview_timestamp'),
                style: GoogleFonts.plusJakartaSans(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.2,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  shadows: [
                    Shadow(
                      color: Colors.black.withValues(alpha: 0.92),
                      blurRadius: 6,
                      offset: const Offset(0, 1),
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
}
