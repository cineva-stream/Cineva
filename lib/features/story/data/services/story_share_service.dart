import 'dart:io';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Captures a clean 9:16 vertical Cineva Story slide (via [RepaintBoundary])
/// into Ultra-HD PNG bytes and shares it via Android's native Share Sheet or
/// saves it cleanly on Windows Desktop.
class StoryShareService {
  StoryShareService._();

  static const MethodChannel _shareChannel = MethodChannel(
    'com.cinevagroup.cinevastream/share',
  );

  /// Captures the widget tree at [boundaryKey] into a high-resolution PNG.
  static Future<Uint8List?> captureSlidePng(
    GlobalKey boundaryKey, {
    double pixelRatio = 3.0,
  }) async {
    try {
      final context = boundaryKey.currentContext;
      if (context == null) return null;
      final boundary = context.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return null;

      final image = await boundary.toImage(pixelRatio: pixelRatio);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      return byteData?.buffer.asUint8List();
    } catch (e) {
      debugPrint('[StoryShareService] captureSlidePng error: $e');
      return null;
    }
  }

  /// Shares (Android) or saves (Windows/Desktop) the captured Story slide PNG.
  static Future<bool> shareSlide({
    required GlobalKey boundaryKey,
    required String captionText,
    required String fileTag,
  }) async {
    final pngBytes = await captureSlidePng(boundaryKey);
    if (pngBytes == null) return false;

    try {
      await Clipboard.setData(ClipboardData(text: captionText));
    } catch (_) {}

    final safeTag = fileTag.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final fileName = 'Cineva_Story_$safeTag.png';

    if (!kIsWeb && Platform.isAndroid) {
      try {
        final tempDir = await getTemporaryDirectory();
        final file = File('${tempDir.path}/$fileName');
        await file.writeAsBytes(pngBytes, flush: true);

        await _shareChannel.invokeMethod('shareImageWithText', {
          'filePath': file.path,
          'text': captionText,
          'title': 'Cineva Story',
        });
        return true;
      } catch (e) {
        debugPrint('[StoryShareService] Android native share failed: $e');
        return false;
      }
    }

    try {
      final uri = await FilePicker.saveFile(
        dialogTitle: 'Simpan Cineva Story (PNG)',
        fileName: fileName,
        bytes: pngBytes,
      );
      return uri != null;
    } catch (e) {
      debugPrint('[StoryShareService] Desktop save failed: $e');
      return false;
    }
  }
}
