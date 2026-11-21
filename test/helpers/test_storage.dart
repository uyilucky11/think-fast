import 'dart:io';
import 'dart:typed_data';

import 'package:hive_ce/hive_ce.dart';

int _boxCounter = 0;

/// Initialises Hive in a fresh temporary directory. Returns the directory so
/// tests can delete it in tearDown.
Future<Directory> initTestHive() async {
  final dir = await Directory.systemTemp.createTemp('think_fast_test_');
  Hive.init(dir.path);
  return dir;
}

/// Opens a uniquely named in-memory box. No disk I/O, so it is safe to use
/// inside `testWidgets` fake-async zones.
Future<Box<dynamic>> openMemoryBox() {
  return Hive.openBox<dynamic>(
    'memory_box_${_boxCounter++}',
    bytes: Uint8List(0),
  );
}

Future<void> disposeTestHive(Directory dir) async {
  await Hive.close();
  if (dir.existsSync()) await dir.delete(recursive: true);
}
