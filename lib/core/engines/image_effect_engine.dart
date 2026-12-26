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
    String? effectId,
  }) async {
    final sourceBytes = await File(inputPath).readAsBytes();
    final decoded = img.decodeImage(sourceBytes);
    if (decoded == null) throw const FormatException('Unsupported image format');
    // Apply EXIF orientation before filters/overlays so saved output matches preview.
    final output = img.bakeOrientation(decoded);
    _applyFilter(output, filterId, warmth);
    if (beauty > 0) _applyBeauty(output, beauty.clamp(0.0, 1.0));
    if (effectId != null && effectId != 'none') _applyCreativeEffect(output, effectId);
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

  /// Additional finishing effects applied after the base color filter.
  /// The algorithms are deterministic and bounded to avoid extreme artifacts.
  void _applyCreativeEffect(img.Image image, String id) {
    final width = image.width;
    final height = image.height;
    if (id == 'fade' || id == 'matte') {
      for (final p in image) {
        p
          ..r = _clamp8(p.r * 0.88 + 25)
          ..g = _clamp8(p.g * 0.88 + 25)
          ..b = _clamp8(p.b * 0.88 + 25);
      }
      return;
    }
    if (id == 'glow') {
      final blurred = img.gaussianBlur(image, radius: math.max(2, math.min(width, height) ~/ 90));
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final p = image.getPixel(x, y);
          final q = blurred.getPixel(x, y);
          final luminance = (p.r * 0.2126 + p.g * 0.7152 + p.b * 0.0722) / 255;
          final blend = math.max(0.0, (luminance - 0.48)) * 0.28;
          if (blend <= 0) continue;
          image.setPixelRgb(x, y,
            _clamp8(p.r.toDouble() * (1 - blend) + q.r.toDouble() * blend + 8 * blend),
            _clamp8(p.g.toDouble() * (1 - blend) + q.g.toDouble() * blend + 8 * blend),
            _clamp8(p.b.toDouble() * (1 - blend) + q.b.toDouble() * blend + 8 * blend));
        }
      }
      return;
    }
    if (id == 'vignette') {
      final cx = (width - 1) / 2;
      final cy = (height - 1) / 2;
      final maxDistance = math.sqrt(cx * cx + cy * cy);
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final dx = (x - cx) / maxDistance;
          final dy = (y - cy) / maxDistance;
          final distance = math.sqrt(dx * dx + dy * dy);
          final factor = (1 - 0.42 * math.pow(distance, 1.7)).clamp(0.55, 1.0).toDouble();
          final p = image.getPixel(x, y);
          image.setPixelRgb(x, y, _clamp8(p.r.toDouble() * factor),
            _clamp8(p.g.toDouble() * factor), _clamp8(p.b.toDouble() * factor));
        }
      }
      return;
    }
    if (id == 'grain') {
      // Fixed seed gives consistent output for the same pixel coordinates.
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final noise = (((x * 374761393 + y * 668265263) ^ ((x + y) * 1442695041)) & 31) - 15;
          final p = image.getPixel(x, y);
          image.setPixelRgb(x, y, _clamp8(p.r.toDouble() + noise),
            _clamp8(p.g.toDouble() + noise), _clamp8(p.b.toDouble() + noise));
        }
      }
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
    final shortSide = math.min(image.width, image.height);
    final thickness = math.max(3, (shortSide * 0.014).round());
    final gold = id == 'gold';
    final film = id == 'film';
    final instant = id == 'instant';
    final classic = id == 'classic';
    final edgeR = gold ? 218 : (classic || instant ? 250 : 238);
    final edgeG = gold ? 176 : (classic || instant ? 250 : 238);
    final edgeB = gold ? 70 : (classic || instant ? 250 : 238);

    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        final left = x < thickness;
        final right = x >= image.width - thickness;
        final top = y < thickness;
        final bottom = y >= image.height - (instant ? thickness * 5 : thickness);
        if (left || right || top || bottom) {
          image.setPixelRgb(x, y, edgeR, edgeG, edgeB);
        }
      }
    }
    if (film) {
      final holeHeight = math.max(2, thickness ~/ 2).toInt();
      final holeWidth = math.max(4, thickness).toInt();
      final step = thickness * 3;
      for (var x = thickness * 2; x < image.width - thickness * 2; x += step) {
        for (var yy = 0; yy < holeHeight; yy++) {
          for (var xx = 0; xx < holeWidth; xx++) {
            image.setPixelRgb(x + xx, thickness + yy, 24, 24, 24);
            image.setPixelRgb(x + xx, image.height - thickness - holeHeight + yy, 24, 24, 24);
          }
        }
      }
    }
    if (instant) {
      // A subtle inner keyline makes the Polaroid-style frame read clearly.
      final inner = thickness + math.max(2, thickness ~/ 3).toInt();
      for (var x = inner; x < image.width - inner; x++) {
        image.setPixelRgb(x, inner, 215, 215, 215);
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
