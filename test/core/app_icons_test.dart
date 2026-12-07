import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/generate_icons.dart' as icons;

void main() {
  group('every icon', () {
    for (final target in icons.targets()) {
      test('${target.path} is ${target.size}px and up to date', () {
        final file = File(target.path);
        expect(file.existsSync(), isTrue, reason: 'run the generator');
        final (width, height, pixels) = icons.decodePng(file.readAsBytesSync());
        expect((width, height), (target.size, target.size));
        expect(
          pixels,
          icons.render(target.size, target.style),
          reason: 'regenerate with: dart run tool/generate_icons.dart',
        );
      });
    }
  });

  test('iOS: every icon in Contents.json exists at its size, opaque', () {
    const dir = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
    final contents = jsonDecode(
      File('$dir/Contents.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final images = (contents['images'] as List).cast<Map<String, dynamic>>();
    expect(images, isNotEmpty);
    for (final image in images) {
      final points = double.parse((image['size'] as String).split('x').first);
      final scale = int.parse((image['scale'] as String).replaceAll('x', ''));
      final file = File('$dir/${image['filename']}');
      final (width, _, pixels) = icons.decodePng(file.readAsBytesSync());
      expect(width, (points * scale).round(), reason: file.path);
      for (var i = 3; i < pixels.length; i += 4) {
        if (pixels[i] != 255) fail('${file.path} has transparent pixels');
      }
    }
  });

  test('Android adaptive icon is wired up', () {
    final xml = File(
      'android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml',
    ).readAsStringSync();
    expect(xml, contains('@mipmap/ic_launcher_foreground'));
    expect(xml, contains('@mipmap/ic_launcher_monochrome'));
    expect(
      File('android/app/src/main/res/values/colors.xml').readAsStringSync(),
      contains('ic_launcher_background'),
    );
  });

  test('the bolt is visible on the brain (sanity check of the artwork)', () {
    final pixels = icons.render(64, icons.IconStyle.full);
    int at(int x, int y, int channel) => pixels[(y * 64 + x) * 4 + channel];
    // Centre of the bolt is white; a corner is the dark background.
    expect(at(32, 32, 0), greaterThan(240));
    expect(at(1, 62, 0), lessThan(30));
  });
}
