import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:think_fast/features/questions/data/question_bank_loader.dart';
import 'package:think_fast/features/questions/domain/question.dart';
import 'package:think_fast/features/questions/domain/question_bank.dart';

String _bankJson(List<Map<String, Object?>> questions) =>
    jsonEncode({'category': 'trick', 'version': 1, 'questions': questions});

Map<String, Object?> _entry({
  String id = 'x_1',
  String difficulty = 'easy',
  Object? wrong = const ['B', 'C', 'D'],
  String answer = 'A',
}) => {
  'id': id,
  'difficulty': difficulty,
  'prompt': 'Prompt?',
  'answer': answer,
  'wrong': wrong,
};

void main() {
  group('bundled question banks', () {
    late QuestionBank bank;
    late List<Map<String, Object?>> rawFiles;

    setUpAll(() {
      final sources = [
        for (final path in QuestionBankLoader.assetPaths)
          File(path).readAsStringSync(),
      ];
      rawFiles = [
        for (final s in sources) jsonDecode(s) as Map<String, Object?>,
      ];
      bank = QuestionBank.fromJsonSources(sources);
    });

    test('every asset is registered in pubspec.yaml', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('assets/questions/'));
      final onDisk = Directory('assets/questions')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .map((f) => 'assets/questions/${f.uri.pathSegments.last}')
          .toSet();
      expect(QuestionBankLoader.assetPaths.toSet(), onDisk);
    });

    test('parse without errors and contain the expected volume', () {
      expect(bank.length, greaterThanOrEqualTo(120));
      expect(
        bank.countFor(QuestionCategory.knowledge),
        greaterThanOrEqualTo(60),
      );
      expect(bank.countFor(QuestionCategory.trick), greaterThanOrEqualTo(30));
      expect(bank.countFor(QuestionCategory.logic), greaterThanOrEqualTo(30));
      expect(bank.countFor(QuestionCategory.math), 0);
    });

    test('every curated category has questions at every difficulty', () {
      for (final category in [
        QuestionCategory.knowledge,
        QuestionCategory.trick,
        QuestionCategory.logic,
      ]) {
        for (final difficulty in Difficulty.values) {
          expect(
            bank.query(category, difficulty).length,
            greaterThanOrEqualTo(8),
            reason: '${category.name}/${difficulty.name}',
          );
        }
      }
    });

    test('ids carry the file prefix of their category', () {
      const prefixes = {
        QuestionCategory.knowledge: 'gk_',
        QuestionCategory.trick: 'tr_',
        QuestionCategory.logic: 'lg_',
      };
      for (final file in rawFiles) {
        final category = QuestionCategory.fromName(file['category']! as String);
        for (final q in file['questions']! as List<Object?>) {
          expect(
            (q! as Map<String, Object?>)['id'],
            startsWith(prefixes[category]!),
          );
        }
      }
    });

    test('no prompt appears twice', () {
      final prompts = <String>[];
      for (final category in QuestionCategory.values) {
        for (final d in Difficulty.values) {
          prompts.addAll(bank.query(category, d).map((q) => q.prompt));
        }
      }
      expect(prompts.toSet(), hasLength(prompts.length));
    });

    test('served questions keep the right answer after shuffling', () {
      final random = Random(1);
      for (final category in QuestionCategory.values) {
        for (final d in Difficulty.values) {
          for (final curated in bank.query(category, d)) {
            final q = curated.toQuestion(random);
            expect(q.correctAnswer, curated.answer);
            expect(q.options.toSet(), {
              curated.answer,
              ...curated.wrongAnswers,
            });
            expect(q.id, curated.id);
          }
        }
      }
    });
  });

  group('validation', () {
    test('accepts a well-formed file', () {
      final bank = QuestionBank.fromJsonSources([
        _bankJson([_entry()]),
      ]);
      expect(bank.byId('x_1')!.category, QuestionCategory.trick);
    });

    test('rejects duplicate ids', () {
      expect(
        () => QuestionBank.fromJsonSources([
          _bankJson([_entry(), _entry()]),
        ]),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('x_1'),
          ),
        ),
      );
    });

    test('rejects the answer listed among wrong options', () {
      expect(
        () => QuestionBank.fromJsonSources([
          _bankJson([
            _entry(wrong: ['A', 'B']),
          ]),
        ]),
        throwsFormatException,
      );
    });

    test('rejects missing, empty, too many or non-string wrong answers', () {
      for (final wrong in <Object?>[
        null,
        <String>[],
        ['B', 'C', 'D', 'E'],
        ['B', 3],
        ['B', 'B'],
        'B',
      ]) {
        expect(
          () => QuestionBank.fromJsonSources([
            _bankJson([_entry(wrong: wrong)]),
          ]),
          throwsFormatException,
          reason: 'wrong: $wrong',
        );
      }
    });

    test('rejects unknown difficulty and category', () {
      expect(
        () => QuestionBank.fromJsonSources([
          _bankJson([_entry(difficulty: 'insane')]),
        ]),
        throwsFormatException,
      );
      expect(
        () => QuestionBank.fromJsonSources([
          jsonEncode({'category': 'sports', 'questions': <Object>[]}),
        ]),
        throwsFormatException,
      );
    });

    test('error message names the broken question', () {
      expect(
        () => QuestionBank.fromJsonSources([
          _bankJson([_entry(id: 'tr_999', answer: '')]),
        ]),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('tr_999'),
          ),
        ),
      );
    });
  });
}
