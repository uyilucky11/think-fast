import 'package:flutter_test/flutter_test.dart';
import 'package:think_fast/features/questions/domain/question.dart';

void main() {
  group('Question', () {
    Question build({List<String>? options, int correctIndex = 0}) => Question(
      id: 'q',
      category: QuestionCategory.math,
      difficulty: Difficulty.easy,
      prompt: '1 + 1 = ?',
      options: options ?? ['2', '3', '4', '5'],
      correctIndex: correctIndex,
    );

    test('exposes the correct answer and checks selections', () {
      final q = build(correctIndex: 2, options: ['1', '3', '2', '4']);
      expect(q.correctAnswer, '2');
      expect(q.isCorrect(2), isTrue);
      expect(q.isCorrect(0), isFalse);
    });

    test('rejects invalid configurations', () {
      expect(() => build(options: ['2']), throwsArgumentError);
      expect(() => build(correctIndex: 4), throwsRangeError);
      expect(() => build(correctIndex: -1), throwsRangeError);
      expect(() => build(options: ['2', '2', '3']), throwsArgumentError);
    });

    test('options cannot be modified after creation', () {
      expect(() => build().options.add('6'), throwsUnsupportedError);
    });
  });

  group('Difficulty.byCloseness', () {
    test('starts with itself and prefers easier on ties', () {
      expect(Difficulty.easy.byCloseness, [
        Difficulty.easy,
        Difficulty.medium,
        Difficulty.hard,
      ]);
      expect(Difficulty.medium.byCloseness, [
        Difficulty.medium,
        Difficulty.easy,
        Difficulty.hard,
      ]);
      expect(Difficulty.hard.byCloseness, [
        Difficulty.hard,
        Difficulty.medium,
        Difficulty.easy,
      ]);
    });
  });

  test('fromName parses known names and rejects unknown ones', () {
    expect(QuestionCategory.fromName('trick'), QuestionCategory.trick);
    expect(Difficulty.fromName('hard'), Difficulty.hard);
    expect(() => QuestionCategory.fromName('sports'), throwsFormatException);
    expect(() => Difficulty.fromName('insane'), throwsFormatException);
  });
}
