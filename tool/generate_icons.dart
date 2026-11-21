// Renders the THINK FAST app icon at every size Google Play, the App Store
// and the web need, as PNG files. Pure Dart, no packages: the artwork (a
// white lightning bolt on a glowing cyan-to-violet disc over the game's
// night-blue background) is drawn from shapes, like the in-app logo.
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

/// Colour of the icon at (x, y) in 0..1 coordinates.
Rgba _sample(double x, double y, IconStyle style) {
  final discR = style == IconStyle.full ? 0.36 : 0.27;
  const cx = 0.5;
  const cy = 0.5;
  final boltSize = discR * 2 * 0.66;
  final bx = (x - (cx - boltSize / 2)) / boltSize;
  final by = (y - (cy - boltSize / 2)) / boltSize;
  final onBolt = bx >= 0 && bx <= 1 && by >= 0 && by <= 1 && _inBolt(bx, by);

  if (style == IconStyle.monochrome) {
    return onBolt ? _white : (0, 0, 0, 0);
  }

  Rgba colour = style == IconStyle.full
      ? _over(
          _mix(_bgTop, _bgBottom, y),
          // Soft violet light from the top right.
          (
            _violet.$1,
            _violet.$2,
            _violet.$3,
            0.22 *
                math.max(
                  0,
                  1 -
                      math.sqrt(math.pow(x - 0.85, 2) + math.pow(y - 0.1, 2)) /
                          0.7,
                ),
          ),
        )
      : (0, 0, 0, 0);

  final d = math.sqrt(math.pow(x - cx, 2) + math.pow(y - cy, 2));
  if (style == IconStyle.full && d > discR && d < discR * 1.45) {
    // Cyan glow around the disc.
    final t = 1 - (d - discR) / (discR * 0.45);
    colour = _over(colour, (_cyan.$1, _cyan.$2, _cyan.$3, 0.38 * t * t));
  }
  if (d <= discR) {
    final t = ((x - (cx - discR)) + (y - (cy - discR))) / (4 * discR);
    colour = _over(colour, _mix(_cyan, _violet, t.clamp(0.0, 1.0)));
  }
  if (onBolt) colour = _over(colour, _white);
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
