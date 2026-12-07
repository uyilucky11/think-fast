// Renders the THINK FAST app icon at every size Google Play, the App Store
// and the web need, as PNG files. Pure Dart, no packages: the artwork (a
// cyan-to-violet brain split by a white lightning bolt, glowing over the
// game's night-blue background) is drawn from shapes.
//
//   dart run tool/generate_icons.dart
//
// test/core/app_icons_test.dart fails if the committed icons no longer match
// this generator.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// What to draw.
enum IconStyle {
  /// Opaque square: iOS, legacy Android launcher, web, store listing.
  full,

  /// Android adaptive-icon foreground: disc and bolt inside the 66/108
  /// safe zone, transparent around it.
  adaptiveForeground,

  /// Android 13+ themed icon: the bolt alone in white, transparent around.
  monochrome,
}

class IconTarget {
  const IconTarget(this.path, this.size, this.style);

  final String path;
  final int size;
  final IconStyle style;
}

List<IconTarget> targets() {
  const ios = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
  const res = 'android/app/src/main/res';
  const densities = {
    'mdpi': 1.0,
    'hdpi': 1.5,
    'xhdpi': 2.0,
    'xxhdpi': 3.0,
    'xxxhdpi': 4.0,
  };
  return [
    for (final (name, px) in const [
      ('Icon-App-20x20@1x.png', 20),
      ('Icon-App-20x20@2x.png', 40),
      ('Icon-App-20x20@3x.png', 60),
      ('Icon-App-29x29@1x.png', 29),
      ('Icon-App-29x29@2x.png', 58),
      ('Icon-App-29x29@3x.png', 87),
      ('Icon-App-40x40@1x.png', 40),
      ('Icon-App-40x40@2x.png', 80),
      ('Icon-App-40x40@3x.png', 120),
      ('Icon-App-60x60@2x.png', 120),
      ('Icon-App-60x60@3x.png', 180),
      ('Icon-App-76x76@1x.png', 76),
      ('Icon-App-76x76@2x.png', 152),
      ('Icon-App-83.5x83.5@2x.png', 167),
      ('Icon-App-1024x1024@1x.png', 1024),
    ])
      IconTarget('$ios/$name', px, IconStyle.full),
    for (final MapEntry(key: d, value: scale) in densities.entries) ...[
      IconTarget(
        '$res/mipmap-$d/ic_launcher.png',
        (48 * scale).round(),
        IconStyle.full,
      ),
      IconTarget(
        '$res/mipmap-$d/ic_launcher_foreground.png',
        (108 * scale).round(),
        IconStyle.adaptiveForeground,
      ),
      IconTarget(
        '$res/mipmap-$d/ic_launcher_monochrome.png',
        (108 * scale).round(),
        IconStyle.monochrome,
      ),
    ],
    // iOS launch screen centre image (120 pt).
    for (final (suffix, scale) in const [('', 1), ('@2x', 2), ('@3x', 3)])
      IconTarget(
        'ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage$suffix.png',
        120 * scale,
        IconStyle.adaptiveForeground,
      ),
    const IconTarget('web/favicon.png', 32, IconStyle.full),
    const IconTarget('web/icons/Icon-192.png', 192, IconStyle.full),
    const IconTarget('web/icons/Icon-512.png', 512, IconStyle.full),
    const IconTarget('web/icons/Icon-maskable-192.png', 192, IconStyle.full),
    const IconTarget('web/icons/Icon-maskable-512.png', 512, IconStyle.full),
    // Google Play listing icon (uploaded in Play Console).
    const IconTarget('docs/store/play-icon-512.png', 512, IconStyle.full),
  ];
}

// ------------------------------------------------------------------ colours

typedef Rgba = (double r, double g, double b, double a);

const Rgba _bgTop = (11, 14, 42, 1); // AppColors.background
const Rgba _bgBottom = (5, 6, 26, 1); // AppColors.backgroundDeep
const Rgba _cyan = (0, 229, 255, 1); // AppColors.accent
const Rgba _violet = (124, 77, 255, 1); // AppColors.primary
const Rgba _white = (255, 255, 255, 1);

Rgba _mix(Rgba a, Rgba b, double t) => (
  a.$1 + (b.$1 - a.$1) * t,
  a.$2 + (b.$2 - a.$2) * t,
  a.$3 + (b.$3 - a.$3) * t,
  a.$4 + (b.$4 - a.$4) * t,
);

/// Source-over compositing (straight alpha).
Rgba _over(Rgba dst, Rgba src) {
  final a = src.$4 + dst.$4 * (1 - src.$4);
  if (a <= 0) return (0, 0, 0, 0);
  double ch(double s, double d) => (s * src.$4 + d * dst.$4 * (1 - src.$4)) / a;
  return (ch(src.$1, dst.$1), ch(src.$2, dst.$2), ch(src.$3, dst.$3), a);
}

// -------------------------------------------------------------------- shapes
//
// The mark is a brain (two hemispheres, each a union of overlapping lobes)
// split down the middle by a white lightning bolt. Shapes are described as
// signed distances in "mark" space, a unit box centred on the icon.

/// The bolt, in a unit box (original outline).
const List<(double, double)> _bolt = [
  (0.60, 0.04),
  (0.24, 0.56),
  (0.47, 0.56),
  (0.36, 0.96),
  (0.78, 0.40),
  (0.54, 0.40),
  (0.68, 0.04),
];

/// Lobes of the left hemisphere (x, y, radius); the right one mirrors it.
/// They are blended with a smooth union, so the outline stays gently bumpy.
const List<(double, double, double)> _lobes = [
  (0.37, 0.24, 0.15), // top, by the midline
  (0.22, 0.33, 0.15), // frontal
  (0.14, 0.50, 0.14), // side
  (0.22, 0.66, 0.14), // lower side
  (0.37, 0.73, 0.14), // bottom
  (0.36, 0.48, 0.18), // centre filler
];
const double _lobeBlend = 0.035;

/// Folds of the left hemisphere, each a wave y = y0 + amp * sin(x * freq +
/// phase) from x0 to x1; the right hemisphere mirrors them.
const List<(double, double, double, double, double)> _folds = [
  // (x0, x1, y0, amp, phase)
  (0.05, 0.36, 0.34, 0.040, 1.0),
  (0.18, 0.50, 0.51, 0.040, 3.4),
  (0.06, 0.35, 0.67, 0.036, 5.2),
];
const double _foldFreq = 21;

/// Where the bolt sits in mark space, and its size.
const double _boltSize = 0.78;
const double _boltX = 0.5 - _boltSize / 2 + 0.01;
const double _boltY = 0.5 - _boltSize / 2 + 0.02;

/// Width of the dark channel that separates the bolt and midline from the
/// hemispheres, and of the folds.
const double _gap = 0.032;
const double _fold = 0.020;

double _len(double x, double y) => math.sqrt(x * x + y * y);

bool _inBolt(double x, double y) {
  var inside = false;
  for (var i = 0, j = _bolt.length - 1; i < _bolt.length; j = i++) {
    final (xi, yi) = _bolt[i];
    final (xj, yj) = _bolt[j];
    if ((yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi) {
      inside = !inside;
    }
  }
  return inside;
}

/// Signed distance to the bolt (negative inside), in mark space.
double _boltDistance(double x, double y) {
  final bx = (x - _boltX) / _boltSize;
  final by = (y - _boltY) / _boltSize;
  var best = double.infinity;
  for (var i = 0, j = _bolt.length - 1; i < _bolt.length; j = i++) {
    final (ax, ay) = _bolt[j];
    final (cx, cy) = _bolt[i];
    final ex = cx - ax, ey = cy - ay;
    final t = (((bx - ax) * ex + (by - ay) * ey) / (ex * ex + ey * ey))
        .clamp(0.0, 1.0);
    best = math.min(best, _len(bx - ax - ex * t, by - ay - ey * t));
  }
  return (_inBolt(bx, by) ? -best : best) * _boltSize;
}

/// Polynomial smooth minimum: blends two distance fields over [k].
double _smin(double a, double b, double k) {
  final h = (0.5 + 0.5 * (b - a) / k).clamp(0.0, 1.0);
  return b + (a - b) * h - k * h * (1 - h);
}

/// Signed distance to the brain silhouette (negative inside), in mark
/// space, and the distance to the nearest fold line.
(double, double) _brain(double x, double y) {
  // Fold the right hemisphere onto the left one.
  final lx = x > 0.5 ? 1 - x : x;
  var outline = double.infinity;
  for (final (cx, cy, r) in _lobes) {
    final d = _len(lx - cx, y - cy) - r;
    outline = outline.isInfinite ? d : _smin(outline, d, _lobeBlend);
  }
  var fold = double.infinity;
  if (outline > 0) return (outline, fold); // folds only matter inside
  for (final (x0, x1, y0, amp, phase) in _folds) {
    const steps = 16;
    double fy(double fx) => y0 + amp * math.sin(fx * _foldFreq + phase);
    var px = x0, py = fy(x0);
    for (var i = 1; i <= steps; i++) {
      final qx = x0 + (x1 - x0) * i / steps, qy = fy(qx);
      final ex = qx - px, ey = qy - py;
      final t = (((lx - px) * ex + (y - py) * ey) / (ex * ex + ey * ey))
          .clamp(0.0, 1.0);
      fold = math.min(fold, _len(lx - px - ex * t, y - py - ey * t));
      px = qx;
      py = qy;
    }
  }
  return (outline, fold);
}

/// Colour of the icon at (x, y) in 0..1 coordinates.
Rgba _sample(double x, double y, IconStyle style) {
  // Mark size: the full icon fills most of the square; the adaptive
  // foreground keeps the mark inside Android's 66/108 safe circle.
  final markSize = style == IconStyle.full ? 0.74 : 0.56;
  final mx = (x - 0.5) / markSize + 0.5;
  final my = (y - 0.5) / markSize + 0.5;

  final boltD = _boltDistance(mx, my);
  final (brainD, foldD) = _brain(mx, my);
  // The bolt and the midline cut a channel through the brain.
  final channel = math.min(boltD, (mx - 0.5).abs() - _gap * 0.35);
  final onBrain = brainD <= 0 && channel > _gap;
  final onFold = onBrain && foldD < _fold / 2 && brainD < -_fold;
  final onBolt = boltD <= 0;

  if (style == IconStyle.monochrome) {
    return (onBrain && !onFold) || onBolt ? _white : (0, 0, 0, 0);
  }

  Rgba colour = style == IconStyle.full
      ? _over(
          _mix(_bgTop, _bgBottom, y),
          // Soft violet light from the top right.
          (
            _violet.$1,
            _violet.$2,
            _violet.$3,
            0.25 * math.max(0, 1 - _len(x - 0.85, y - 0.1) / 0.75),
          ),
        )
      : (0, 0, 0, 0);

  if (style == IconStyle.full && brainD > 0 && brainD < 0.16) {
    // Cyan glow around the brain.
    final t = 1 - brainD / 0.16;
    colour = _over(colour, (_cyan.$1, _cyan.$2, _cyan.$3, 0.30 * t * t));
  }
  if (onBrain) {
    final t = ((mx - 0.05) + (my - 0.12)) / 1.6;
    var fill = _mix(_cyan, _violet, t.clamp(0.0, 1.0));
    // A soft highlight on the upper lobes gives the brain some volume.
    final shine = math.max(0, 1 - _len(mx - 0.32, my - 0.22) / 0.32);
    fill = _over(fill, (255, 255, 255, 0.22 * shine));
    colour = _over(colour, fill);
    if (onFold) {
      colour = _over(colour, (_bgBottom.$1, _bgBottom.$2, _bgBottom.$3, 0.55));
    }
  }
  if (onBolt) {
    // Warm the bolt's tip slightly with the game's gold.
    final t = ((my - _boltY) / _boltSize).clamp(0.0, 1.0);
    colour = _over(colour, _mix(_white, (255, 224, 130, 1), t * 0.8));
  }
  return colour;
}

/// RGBA pixels of a [size]×[size] icon, anti-aliased by supersampling.
Uint8List render(int size, IconStyle style) {
  final ss = size <= 256 ? 4 : 3;
  final pixels = Uint8List(size * size * 4);
  for (var py = 0; py < size; py++) {
    for (var px = 0; px < size; px++) {
      var r = 0.0, g = 0.0, b = 0.0, a = 0.0;
      for (var sy = 0; sy < ss; sy++) {
        for (var sx = 0; sx < ss; sx++) {
          final c = _sample(
            (px + (sx + 0.5) / ss) / size,
            (py + (sy + 0.5) / ss) / size,
            style,
          );
          // Average premultiplied colour so edges don't darken.
          r += c.$1 * c.$4;
          g += c.$2 * c.$4;
          b += c.$3 * c.$4;
          a += c.$4;
        }
      }
      final n = ss * ss;
      final alpha = a / n;
      final i = (py * size + px) * 4;
      pixels[i] = alpha == 0 ? 0 : (r / a).round().clamp(0, 255);
      pixels[i + 1] = alpha == 0 ? 0 : (g / a).round().clamp(0, 255);
      pixels[i + 2] = alpha == 0 ? 0 : (b / a).round().clamp(0, 255);
      // Opaque styles must be exactly opaque (iOS rejects transparency).
      pixels[i + 3] = style == IconStyle.full
          ? 255
          : (alpha * 255).round().clamp(0, 255);
    }
  }
  return pixels;
}

// ----------------------------------------------------------------- PNG I/O

final List<int> _crcTable = List.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
  }
  return c;
});

int _crc(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >>> 8);
  }
  return c ^ 0xFFFFFFFF;
}

List<int> _chunk(String type, List<int> data) {
  final typeBytes = type.codeUnits;
  final length = ByteData(4)..setUint32(0, data.length);
  final crc = ByteData(4)..setUint32(0, _crc([...typeBytes, ...data]));
  return [
    ...length.buffer.asUint8List(),
    ...typeBytes,
    ...data,
    ...crc.buffer.asUint8List(),
  ];
}

/// 8-bit RGBA PNG.
Uint8List encodePng(int size, Uint8List rgba) {
  final header = ByteData(13)
    ..setUint32(0, size)
    ..setUint32(4, size)
    ..setUint8(8, 8) // bit depth
    ..setUint8(9, 6) // RGBA
    ..setUint8(10, 0)
    ..setUint8(11, 0)
    ..setUint8(12, 0);
  final raw = BytesBuilder();
  for (var y = 0; y < size; y++) {
    raw
      ..addByte(0) // no filter
      ..add(rgba.sublist(y * size * 4, (y + 1) * size * 4));
  }
  return Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
    ..._chunk('IHDR', header.buffer.asUint8List()),
    ..._chunk('IDAT', ZLibCodec(level: 9).encode(raw.toBytes())),
    ..._chunk('IEND', const []),
  ]);
}

/// Width, height and RGBA pixels of a PNG written by [encodePng] (8-bit
/// RGBA, filter type 0). Used by the tests.
(int, int, Uint8List) decodePng(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  var offset = 8;
  var width = 0, height = 0;
  final idat = BytesBuilder();
  while (offset < bytes.length) {
    final length = data.getUint32(offset);
    final type = String.fromCharCodes(bytes.sublist(offset + 4, offset + 8));
    final body = bytes.sublist(offset + 8, offset + 8 + length);
    if (type == 'IHDR') {
      width = ByteData.sublistView(body).getUint32(0);
      height = ByteData.sublistView(body).getUint32(4);
      if (body[8] != 8 || body[9] != 6) {
        throw const FormatException('Not an 8-bit RGBA PNG');
      }
    } else if (type == 'IDAT') {
      idat.add(body);
    }
    offset += 12 + length;
  }
  final raw = ZLibCodec().decode(idat.toBytes());
  final pixels = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    final row = y * (width * 4 + 1);
    if (raw[row] != 0) throw const FormatException('Unsupported PNG filter');
    pixels.setRange(y * width * 4, (y + 1) * width * 4, raw, row + 1);
  }
  return (width, height, pixels);
}

void main() {
  for (final target in targets()) {
    final file = File(target.path)..parent.createSync(recursive: true);
    file.writeAsBytesSync(
      encodePng(target.size, render(target.size, target.style)),
    );
    stdout.writeln('${target.path} (${target.size}px)');
  }
}
