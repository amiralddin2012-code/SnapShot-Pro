import 'dart:io';
import 'dart:math' as math;
import 'package:image/image.dart' as img;

/// CPU image pipeline used after capture. Live preview uses the matching
/// ColorFilter matrix in CameraScreen; this pipeline applies effects to output.
class ImageEffectEngine {
  const ImageEffectEngine();

  Future<String> process({
    required String inputPath,
    required String filterId,
    double beauty = 0,
    double warmth = 0,
    String? templateId,
    String? stickerId,
  }) async {
    final sourceBytes = await File(inputPath).readAsBytes();
    final decoded = img.decodeImage(sourceBytes);
    if (decoded == null) throw const FormatException('Unsupported image format');
    // Apply EXIF orientation before filters/overlays so saved output matches preview.
    final output = img.bakeOrientation(decoded);
    _applyFilter(output, filterId, warmth);
    if (beauty > 0) _applyBeauty(output, beauty.clamp(0.0, 1.0));
    if (templateId != null && templateId != 'none') _applyFrame(output, templateId);
    if (stickerId != null && stickerId != 'none') _applySticker(output, stickerId);
    final separator = inputPath.lastIndexOf(Platform.pathSeparator);
    final extension = inputPath.lastIndexOf('.');
    final basePath = extension > separator
        ? inputPath.substring(0, extension)
        : inputPath;
    final outputPath = basePath + '_edited_' +
        DateTime.now().microsecondsSinceEpoch.toString() + '.jpg';
    await File(outputPath).writeAsBytes(img.encodeJpg(output, quality: 94), flush: true);
    return outputPath;
  }

  void _applyFilter(img.Image image, String id, double warmth) {
    final matrix = _matrixFor(id, warmth);
    if (matrix == null) return;
    for (final p in image) {
      final r = p.r.toDouble(), g = p.g.toDouble(), b = p.b.toDouble();
      final nr = _clamp8(matrix[0] * r + matrix[1] * g + matrix[2] * b + matrix[3]);
      final ng = _clamp8(matrix[4] * r + matrix[5] * g + matrix[6] * b + matrix[7]);
      final nb = _clamp8(matrix[8] * r + matrix[9] * g + matrix[10] * b + matrix[11]);
      p
        ..r = nr
        ..g = ng
        ..b = nb;
    }
  }

  List<double>? _matrixFor(String id, double warmth) {
    // Keep these coefficients aligned with CameraScreen._filterColor so the
    // live preview and exported JPEG have the same color treatment.
    switch (id) {
      case 'bw':
        return [0.213,0.715,0.072,0, 0.213,0.715,0.072,0, 0.213,0.715,0.072,0];
      case 'warm':
      case 'vintage':
      case 'retro':
        return [1.12,0.02,0,8, 0,1.02,0,2, 0,0,0.82,-4];
      case 'cool':
        return [0.94,0,0,0, 0,1.02,0,0, 0,0,1.14,8];
      case 'vivid':
      case 'ins_style':
        return [1.22,-0.08,-0.08,0, -0.08,1.22,-0.08,0, -0.08,-0.08,1.22,0];
      case 'dramatic':
        return [1.28,0,0,-18, 0,1.28,0,-18, 0,0,1.28,-18];
      case 'soft':
        return [1.06,0,0,8, 0,1.06,0,8, 0,0,1.06,8];
      case 'natural':
      case 'original':
        return null;
      default:
        if (warmth == 0) return null;
        return [1,0,0,warmth*18, 0,1,0,warmth*5, 0,0,1,-warmth*12];
    }
  }

  /// Conservative skin-tone selective smoothing. It preserves non-skin areas
  /// and blends a low-radius Gaussian image only where skin-color heuristics match.
  void _applyBeauty(img.Image image, double amount) {
    final radius = math.max(1, (amount * 3).round());
    final softened = img.gaussianBlur(image, radius: radius);
    final strength = amount * 0.48;
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        final original = image.getPixel(x, y);
        final r = original.r.toDouble(), g = original.g.toDouble(), b = original.b.toDouble();
        final maxC = math.max(r, math.max(g, b));
        final minC = math.min(r, math.min(g, b));
        final skinLike = r > 45 && g > 25 && b > 15 &&
            r >= g * 0.88 && r >= b * 1.02 &&
            (maxC - minC) > 8 && (maxC - minC) < 150;
        if (!skinLike) continue;
        final blur = softened.getPixel(x, y);
        image.setPixelRgb(
          x, y,
          _clamp8(r * (1-strength) + blur.r * strength),
          _clamp8(g * (1-strength) + blur.g * strength),
          _clamp8(b * (1-strength) + blur.b * strength),
        );
      }
    }
  }


  void _applyFrame(img.Image image, String id) {
    final thickness = math.max(3, (math.min(image.width, image.height) * 0.012).round());
    final gold = id == 'gold';
    final film = id == 'film';
    final r = gold ? 225 : 245;
    final g = gold ? 184 : 245;
    final b = gold ? 72 : 245;
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        final edge = x < thickness || y < thickness ||
            x >= image.width - thickness || y >= image.height - thickness;
        if (edge) image.setPixelRgb(x, y, r, g, b);
      }
    }
    if (film) {
      final hole = math.max(2, thickness ~/ 3);
      final step = thickness * 2;
      for (var x = thickness; x < image.width - thickness; x += step) {
        for (var y = 0; y < hole; y++) {
          image.setPixelRgb(x, y + thickness, 25, 25, 25);
          image.setPixelRgb(x, image.height - thickness + y, 25, 25, 25);
        }
      }
    }
  }

  void _applySticker(img.Image image, String id) {
    final cx = image.width ~/ 2;
    final cy = image.height ~/ 4;
    final radius = math.max(10, math.min(image.width, image.height) ~/ 22);
    final color = switch (id) {
      '❤️' => [235, 45, 80],
      '⭐' => [255, 210, 45],
      '🦋' => [100, 160, 255],
      '🐱' => [255, 180, 90],
      '🐶' => [190, 145, 95],
      '🐰' => [245, 210, 220],
      '🐼' => [235, 235, 235],
      _ => [255, 255, 255],
    };
    // A compact visible badge; real face-anchored AR tracking is a separate
    // ML pipeline and is deliberately not simulated by this static overlay.
    for (var y = -radius; y <= radius; y++) {
      for (var x = -radius; x <= radius; x++) {
        if (x * x + y * y <= radius * radius) {
          final px = cx + x, py = cy + y;
          if (px >= 0 && py >= 0 && px < image.width && py < image.height) {
            image.setPixelRgb(px, py, color[0], color[1], color[2]);
          }
        }
      }
    }
  }

  int _clamp8(double value) => value.round().clamp(0, 255);
}
