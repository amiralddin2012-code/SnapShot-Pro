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
    double filterStrength = 1.0,
    double effectStrength = 1.0,
    double warmth = 0,
    String? templateId,
    String? stickerId,
    String? effectId,
    double? stickerX,
    double? stickerY,
    double? stickerSizeRatio,
  }) async {
    final sourceBytes = await File(inputPath).readAsBytes();
    final decoded = img.decodeImage(sourceBytes);
    if (decoded == null) throw const FormatException('Unsupported image format');
    // Apply EXIF orientation before filters/overlays so saved output matches preview.
    final output = img.bakeOrientation(decoded);
    _applyFilter(output, filterId, warmth, filterStrength.clamp(0.0, 1.0));
    if (beauty > 0) _applyBeauty(output, beauty.clamp(0.0, 1.0));
    if (effectId != null && effectId != 'none' && effectStrength > 0) {
      final beforeEffect = img.Image.from(output);
      _applyCreativeEffect(output, effectId);
      _blendImages(output, beforeEffect, effectStrength.clamp(0.0, 1.0));
    }
    if (templateId != null && templateId != 'none') _applyFrame(output, templateId);
    if (stickerId != null && stickerId != 'none') {
      _applySticker(output, stickerId, centerX: stickerX, centerY: stickerY, sizeRatio: stickerSizeRatio);
    }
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

  void _blendImages(img.Image output, img.Image original, double strength) {
    final amount = strength.clamp(0.0, 1.0);
    for (var y = 0; y < output.height; y++) {
      for (var x = 0; x < output.width; x++) {
        final a = output.getPixel(x, y), b = original.getPixel(x, y);
        output.setPixelRgb(x, y,
          _clamp8(b.r * (1 - amount) + a.r * amount),
          _clamp8(b.g * (1 - amount) + a.g * amount),
          _clamp8(b.b * (1 - amount) + a.b * amount));
      }
    }
  }

  void _applyFilter(img.Image image, String id, double warmth, double strength) {
    final matrix = _matrixFor(id, warmth);
    if (matrix == null || strength <= 0) return;
    for (var i = 0; i < matrix.length; i++) {
      final identity = i % 5 == 0 ? 1.0 : 0.0;
      matrix[i] = identity + (matrix[i] - identity) * strength;
    }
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
      case 'natural':
        return [1.04,0,0,2, 0,1.03,0,2, 0,0,1.02,1];
      case 'warm':
      case 'vintage':
        return [1.12,0.02,0,8, 0,1.02,0,2, 0,0,0.82,-4];
      case 'retro':
        return [1.10,0.03,0,10, 0.01,0.98,0,3, 0,0,0.78,-2];
      case 'sepia':
        return [0.393,0.769,0.189,0, 0.349,0.686,0.168,0, 0.272,0.534,0.131,0];
      case 'rose':
        return [1.10,0.02,0.04,5, 0.02,0.96,0.02,0, 0.04,0.01,1.08,4];
      case 'teal':
        return [0.92,0.02,0.02,0, 0.02,1.04,0.02,2, 0.02,0.08,1.12,8];
      case 'pastel':
        return [0.92,0.03,0.03,18, 0.03,0.92,0.03,18, 0.03,0.03,0.92,18];
      case 'cinematic':
        return [1.12,0.02,-0.04,-8, -0.02,1.04,0.02,1, 0.02,0.06,0.92,3];
      case 'sunset':
        return [1.18,0.03,0,10, 0.02,1.02,0,2, 0,0,0.82,-8];
      case 'emerald':
        return [0.94,0.04,0.02,0, 0.02,1.12,0.04,4, 0.04,0.08,0.92,0];
      case 'lavender':
        return [1.02,0.02,0.08,4, 0.02,0.94,0.06,0, 0.06,0.02,1.14,8];
      case 'midnight':
        return [0.78,0.02,0.08,-12, 0.02,0.84,0.12,-8, 0.08,0.12,1.18,8];
      case 'cool':
        return [0.94,0,0,0, 0,1.02,0,0, 0,0,1.14,8];
      case 'vivid':
      case 'ins_style':
        return [1.22,-0.08,-0.08,0, -0.08,1.22,-0.08,0, -0.08,-0.08,1.22,0];
      case 'dramatic':
        return [1.28,0,0,-18, 0,1.28,0,-18, 0,0,1.28,-18];
      case 'soft':
        return [1.06,0,0,8, 0,1.06,0,8, 0,0,1.06,8];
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
    if (id == 'sunlight') {
      for (var y = 0; y < height; y++) {
        final vertical = 1 - y / math.max(1, height - 1);
        for (var x = 0; x < width; x++) {
          final p = image.getPixel(x, y);
          final glow = (0.10 + 0.12 * vertical) * (1 - (x / math.max(1, width - 1)) * 0.35);
          image.setPixelRgb(x, y, _clamp8(p.r.toDouble() * (1 - glow) + 255 * glow),
            _clamp8(p.g.toDouble() * (1 - glow) + 218 * glow),
            _clamp8(p.b.toDouble() * (1 - glow) + 150 * glow));
        }
      }
      return;
    }
    if (id == 'dreamy') {
      final blurred = img.gaussianBlur(image, radius: math.max(1, math.min(width, height) ~/ 100));
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final p = image.getPixel(x, y), q = blurred.getPixel(x, y);
          image.setPixelRgb(x, y, _clamp8(p.r * .78 + q.r * .12 + 25),
            _clamp8(p.g * .78 + q.g * .12 + 25), _clamp8(p.b * .78 + q.b * .12 + 25));
        }
      }
      return;
    }
    if (id == 'noir') {
      for (final p in image) {
        final y = (p.r * .2126 + p.g * .7152 + p.b * .0722);
        final contrast = ((y - 128) * 1.22 + 128).clamp(0, 255).round();
        p.r = contrast;
        p.g = contrast;
        p.b = contrast;
      }
      return;
    }
    if (id == 'bloom') {
      final blurred = img.gaussianBlur(image, radius: math.max(2, math.min(width, height) ~/ 75));
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final p = image.getPixel(x, y), q = blurred.getPixel(x, y);
          final luma = (p.r * .2126 + p.g * .7152 + p.b * .0722) / 255;
          final blend = (luma * .34).clamp(0.0, .34);
          image.setPixelRgb(x, y, _clamp8(p.r * (1 - blend) + q.r * blend + 12 * blend),
            _clamp8(p.g * (1 - blend) + q.g * blend + 12 * blend),
            _clamp8(p.b * (1 - blend) + q.b * blend + 12 * blend));
        }
      }
      return;
    }
    if (id == 'light_leak') {
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final p = image.getPixel(x, y);
          final nx = x / math.max(1, width - 1), ny = y / math.max(1, height - 1);
          final glow = (math.max(0.0, 1 - math.sqrt(nx * nx + ny * ny)) * .38).clamp(0.0, .38);
          image.setPixelRgb(x, y, _clamp8(p.r * (1 - glow) + 255 * glow),
            _clamp8(p.g * (1 - glow) + 125 * glow),
            _clamp8(p.b * (1 - glow) + 55 * glow));
        }
      }
      return;
    }
    if (id == 'frost') {
      for (final p in image) {
        p
          ..r = _clamp8(p.r * .91 + 18)
          ..g = _clamp8(p.g * 1.01 + 20)
          ..b = _clamp8(p.b * 1.12 + 30);
      }
      return;
    }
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
    final thickness = math.max(2, (shortSide * 0.008).round());
    final gold = id == 'gold';
    final film = id == 'film';
    final instant = id == 'instant';
    final white = id == 'classic';

    if (gold || white) {
      final color = gold ? [218, 176, 70] : [238, 238, 238];
      final t = gold ? thickness : math.max(1, thickness ~/ 2);
      if (gold) {
        for (var y = 0; y < image.height; y++) {
          for (var x = 0; x < image.width; x++) {
            if (x < t || x >= image.width - t || y < t || y >= image.height - t) {
              image.setPixelRgb(x, y, color[0], color[1], color[2]);
            }
          }
        }
      } else {
        // Classic frame is four small corner brackets, not a white box.
        final length = math.max(12, shortSide ~/ 14);
        for (var i = 0; i < length; i++) {
          for (var j = 0; j < t; j++) {
            for (final x in [t + i, image.width - t - 1 - i]) {
              for (final y in [t + j, image.height - t - 1 - j]) {
                image.setPixelRgb(x, y, color[0], color[1], color[2]);
              }
            }
            for (final y in [t + i, image.height - t - 1 - i]) {
              for (final x in [t + j, image.width - t - 1 - j]) {
                image.setPixelRgb(x, y, color[0], color[1], color[2]);
              }
            }
          }
        }
      }
    } else if (film) {
      final band = math.max(16, shortSide ~/ 22);
      for (var y = 0; y < image.height; y++) {
        if (y < band || y >= image.height - band) {
          for (var x = 0; x < image.width; x++) {
            image.setPixelRgb(x, y, 24, 24, 24);
          }
        }
      }
      final holeH = math.max(3, band ~/ 3);
      final holeW = math.max(5, band ~/ 2);
      for (var x = band; x < image.width - band; x += holeW * 2) {
        for (var y in [band ~/ 3, image.height - band + band ~/ 3]) {
          for (var yy = 0; yy < holeH && y + yy < image.height; yy++) {
            for (var xx = 0; xx < holeW && x + xx < image.width; xx++) {
              image.setPixelRgb(x + xx, y + yy, 245, 245, 245);
            }
          }
        }
      }
    } else if (id == 'corner_gold' || id == 'white_frame') {
      final color = id == 'corner_gold' ? [232, 190, 86] : [248, 248, 248];
      final t = math.max(2, shortSide ~/ 160);
      final length = math.max(20, shortSide ~/ 10);
      for (var i = 0; i < length; i++) {
        for (var j = 0; j < t; j++) {
          for (final x in [t + i, image.width - t - 1 - i]) {
            for (final y in [t + j, image.height - t - 1 - j]) {
              image.setPixelRgb(x, y, color[0], color[1], color[2]);
            }
          }
          for (final y in [t + i, image.height - t - 1 - i]) {
            for (final x in [t + j, image.width - t - 1 - j]) {
              image.setPixelRgb(x, y, color[0], color[1], color[2]);
            }
          }
        }
      }
    } else if (id == 'minimal' || id == 'polaroid' || id == 'neon') {
      final t = id == 'polaroid' ? math.max(3, shortSide ~/ 65) : math.max(2, shortSide ~/ 100);
      if (id == 'polaroid') {
        final bottom = math.max(t * 3, image.height ~/ 7);
        for (var y = 0; y < image.height; y++) {
          for (var x = 0; x < image.width; x++) {
            if (x < t || x >= image.width - t || y < t || y >= image.height - bottom) {
              image.setPixelRgb(x, y, 250, 248, 240);
            }
          }
        }
      } else {
        final outer = id == 'neon' ? [40, 235, 255] : [245, 245, 245];
        final inner = id == 'neon' ? [255, 55, 190] : [210, 210, 210];
        for (var y = 0; y < image.height; y++) {
          for (var x = 0; x < image.width; x++) {
            final edge = x < t || x >= image.width - t || y < t || y >= image.height - t;
            final innerEdge = x < t * 3 || x >= image.width - t * 3 || y < t * 3 || y >= image.height - t * 3;
            if (edge || (id == 'neon' && innerEdge)) {
              final c = edge ? outer : inner;
              image.setPixelRgb(x, y, c[0], c[1], c[2]);
            }
          }
        }
      }
    } else if (instant) {
      final band = math.max(24, shortSide ~/ 8);
      for (var y = image.height - band; y < image.height; y++) {
        for (var x = 0; x < image.width; x++) {
          final p = image.getPixel(x, y);
          image.setPixelRgb(x, y,
            _clamp8(p.r.toDouble() * .72 + 255 * .28),
            _clamp8(p.g.toDouble() * .72 + 255 * .28),
            _clamp8(p.b.toDouble() * .72 + 255 * .28));
        }
      }
    }
  }

  void _applySticker(img.Image image, String id, {double? centerX, double? centerY, double? sizeRatio}) {
    final cx = ((centerX ?? .5) * image.width).round().clamp(0, image.width - 1).toInt();
    final cy = ((centerY ?? .25) * image.height).round().clamp(0, image.height - 1).toInt();
    final unit = (sizeRatio == null
        ? math.max(3, math.min(image.width, image.height) ~/ 42)
        : math.max(2, (image.width * sizeRatio / 14).round())).toInt();
    void disk(int x0, int y0, int radius, List<int> color) {
      for (var y = -radius; y <= radius; y++) {
        for (var x = -radius; x <= radius; x++) {
          if (x * x + y * y <= radius * radius) {
            final x1 = x0 + x, y1 = y0 + y;
            if (x1 >= 0 && y1 >= 0 && x1 < image.width && y1 < image.height) {
              image.setPixelRgb(x1, y1, color[0], color[1], color[2]);
            }
          }
        }
      }
    }
    void line(int x0, int y0, int x1, int y1, List<int> color, int width) {
      var dx = (x1 - x0).abs(), sx = x0 < x1 ? 1 : -1;
      var dy = -(y1 - y0).abs(), sy = y0 < y1 ? 1 : -1;
      var error = dx + dy;
      while (true) {
        disk(x0, y0, width, color);
        if (x0 == x1 && y0 == y1) break;
        final twice = 2 * error;
        if (twice >= dy) { error += dy; x0 += sx; }
        if (twice <= dx) { error += dx; y0 += sy; }
      }
    }
    final dark = [48, 38, 42];
    final white = [255, 255, 255];
    switch (id) {
      case '🐱':
      case '🐶':
      case '🐰':
      case '🐼':
        final fur = switch (id) {
          '🐱' => [255, 177, 91],
          '🐶' => [190, 145, 105],
          '🐰' => [245, 215, 225],
          _ => [235, 235, 235],
        };
        disk(cx, cy, unit * 7, fur);
        if (id == '🐱' || id == '🐰') {
          for (var i = 0; i < unit * 4; i++) {
            for (var x = -i; x <= i; x++) {
              final px = cx + x;
              final py = cy - unit * 5 - i;
              if (px >= 0 && py >= 0 && px < image.width && py < image.height) {
                image.setPixelRgb(px, py, fur[0], fur[1], fur[2]);
              }
            }
          }
        } else if (id == '🐼') {
          disk(cx - unit * 5, cy - unit * 5, unit * 3, dark);
          disk(cx + unit * 5, cy - unit * 5, unit * 3, dark);
        }
        disk(cx - unit * 2, cy - unit, unit, dark);
        disk(cx + unit * 2, cy - unit, unit, dark);
        disk(cx, cy + unit * 2, unit, [245, 115, 135]);
        if (id == '🐶') {
          disk(cx - unit * 4, cy + unit, unit * 3, [245, 205, 180]);
          disk(cx + unit * 4, cy + unit, unit * 3, [245, 205, 180]);
        }
        break;
      case '❤️':
        for (var y = -unit * 7; y <= unit * 7; y++) {
          for (var x = -unit * 8; x <= unit * 8; x++) {
            final nx = x / (unit * 8), ny = y / (unit * 7);
            final shape = math.pow(nx * nx + ny * ny - 1, 3) - nx * nx * math.pow(ny, 3);
            if (shape <= 0) disk(cx + x, cy + y, 0, [238, 45, 85]);
          }
        }
        break;
      case '⭐':
        final points = <math.Point<double>>[];
        for (var i = 0; i < 10; i++) {
          final a = -math.pi / 2 + i * math.pi / 5;
          final r = i.isEven ? unit * 8.0 : unit * 3.5;
          points.add(math.Point(cx + math.cos(a) * r, cy + math.sin(a) * r));
        }
        for (var i = 0; i < points.length; i++) {
          final a = points[i], b = points[(i + 1) % points.length];
          line(a.x.round(), a.y.round(), b.x.round(), b.y.round(), [255, 205, 35], unit);
        }
        break;
      case '🦋':
        disk(cx - unit * 5, cy - unit * 3, unit * 4, [115, 165, 255]);
        disk(cx + unit * 5, cy - unit * 3, unit * 4, [175, 125, 255]);
        disk(cx - unit * 5, cy + unit * 3, unit * 3, [255, 145, 205]);
        disk(cx + unit * 5, cy + unit * 3, unit * 3, [255, 195, 115]);
        disk(cx, cy, unit, dark);
        break;
      case '🌈':
        for (var ring = 0; ring < 5; ring++) {
          final radius = unit * (8 - ring);
          final color = [[245,55,65],[255,155,45],[255,220,55],[70,190,110],[65,135,245]][ring];
          for (var a = 0; a < 180; a += 2) {
            final angle = math.pi + a * math.pi / 180;
            disk(cx + (math.cos(angle) * radius).round(), cy + (math.sin(angle) * radius).round(), math.max(1, unit ~/ 2).toInt(), color);
          }
        }
        break;
      case '🌻':
        for (var petal = 0; petal < 12; petal++) {
          final angle = petal * math.pi / 6;
          disk(cx + (math.cos(angle) * unit * 6).round(), cy + (math.sin(angle) * unit * 6).round(), unit * 2, [255,190,35]);
        }
        disk(cx, cy, unit * 4, [105,65,35]);
        break;
      case '💎':
        for (var y = -unit * 8; y <= unit * 8; y++) {
          final half = (unit * 8 - y.abs()) ~/ 2 + unit * 2;
          for (var x = -half; x <= half; x++) {
            if (cx + x >= 0 && cx + x < image.width && cy + y >= 0 && cy + y < image.height) {
              image.setPixelRgb(cx + x, cy + y, 65, 205, 235);
            }
          }
        }
        line(cx - unit * 6, cy - unit * 3, cx + unit * 6, cy - unit * 3, white, 1);
        break;
      case '🎀':
        disk(cx - unit * 4, cy, unit * 4, [255,105,165]);
        disk(cx + unit * 4, cy, unit * 4, [255,105,165]);
        disk(cx, cy, unit * 2, [245,45,115]);
        break;
      case '🦊':
        disk(cx, cy, unit * 7, [225, 125, 55]);
        disk(cx - unit * 5, cy - unit * 5, unit * 3, [225, 125, 55]);
        disk(cx + unit * 5, cy - unit * 5, unit * 3, [225, 125, 55]);
        disk(cx - unit * 2, cy - unit, unit, dark);
        disk(cx + unit * 2, cy - unit, unit, dark);
        disk(cx, cy + unit * 3, unit * 2, white);
        disk(cx, cy + unit * 2, unit, [48, 38, 42]);
        break;
      case '🐸':
        disk(cx, cy, unit * 7, [105, 205, 95]);
        disk(cx - unit * 4, cy - unit * 5, unit * 3, [125, 225, 115]);
        disk(cx + unit * 4, cy - unit * 5, unit * 3, [125, 225, 115]);
        disk(cx - unit * 4, cy - unit * 5, unit, white);
        disk(cx + unit * 4, cy - unit * 5, unit, white);
        disk(cx - unit * 4, cy - unit * 5, unit ~/ 2, dark);
        disk(cx + unit * 4, cy - unit * 5, unit ~/ 2, dark);
        line(cx - unit * 3, cy + unit * 3, cx + unit * 3, cy + unit * 3, dark, 1);
        break;
      case '🌙':
        disk(cx, cy, unit * 7, [255, 220, 105]);
        disk(cx + unit * 4, cy - unit * 3, unit * 6, [48, 38, 42]);
        break;
      default:
        disk(cx, cy, unit * 6, white);
    }
  }

  int _clamp8(double value) => value.round().clamp(0, 255);
}
