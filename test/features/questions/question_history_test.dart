import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:think_fast/features/questions/data/hive_question_history.dart';
import 'package:think_fast/features/questions/domain/question_history.dart';

import '../../helpers/test_storage.dart';

void main() {
  group('InMemoryQuestionHistory', () {
    test('remembers ids and forgets the oldest beyond capacity', () {
      final history = InMemoryQuestionHistory(capacity: 3)
        ..markSeen('a')
        ..markSeen('b')
        ..markSeen('c')
        ..markSeen('d');
      expect(history.hasSeen('a'), isFalse);
      expect(history.ids, ['b', 'c', 'd']);
    });

    test('seeing an id again refreshes it', () {
      final history = InMemoryQuestionHistory(capacity: 3)
        ..markSeen('a')
        ..markSeen('b')
        ..markSeen('a')
        ..markSeen('c')
        ..markSeen('d');
      expect(history.ids, ['a', 'c', 'd']);
    });
  });

  group('HiveQuestionHistory', () {
    late Directory dir;

    setUp(() async => dir = await initTestHive());
    tearDown(() => disposeTestHive(dir));

    test('persists across app restarts', () async {
      var box = await Hive.openBox<dynamic>('question_history');
      HiveQuestionHistory(box)
        ..markSeen('gk_001')
        ..markSeen('tr_002');
      await box.close();

      box = await Hive.openBox<dynamic>('question_history');
      final restored = HiveQuestionHistory(box);
      expect(restored.hasSeen('gk_001'), isTrue);
      expect(restored.hasSeen('tr_002'), isTrue);
      expect(restored.hasSeen('lg_003'), isFalse);
    });

    test('ignores corrupted stored data', () async {
      final box = await Hive.openBox<dynamic>('question_history');
      await box.put('recent_ids', 'not a list');
      expect(HiveQuestionHistory(box).hasSeen('not a list'), isFalse);

      await box.put('recent_ids', ['gk_001', 42, null]);
      final history = HiveQuestionHistory(box);
      expect(history.hasSeen('gk_001'), isTrue);
    });

    test('respects capacity when persisting', () async {
      final box = await Hive.openBox<dynamic>('question_history');
      final history = HiveQuestionHistory(box, capacity: 2)
        ..markSeen('a')
        ..markSeen('b')
        ..markSeen('c');
      expect(history.hasSeen('a'), isFalse);
      expect(box.get('recent_ids'), ['b', 'c']);
    });
  });
}
