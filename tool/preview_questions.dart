// Prints sample questions from the engine so content can be reviewed without
// running the app.
//
// Usage (from the project root):
//   dart run tool/preview_questions.dart            # 3 per category/difficulty
//   dart run tool/preview_questions.dart 5 2026     # 5 each, seed 2026
import 'dart:io';
import 'dart:math';

import 'package:think_fast/features/questions/application/question_engine.dart';
import 'package:think_fast/features/questions/data/question_bank_files.dart';
import 'package:think_fast/features/questions/domain/question.dart';
import 'package:think_fast/features/questions/domain/question_bank.dart';
import 'package:think_fast/features/questions/domain/question_history.dart';

void main(List<String> args) {
  final perGroup = args.isNotEmpty ? int.parse(args[0]) : 3;
  final seed = args.length > 1
      ? int.parse(args[1])
      : DateTime.now().millisecond;

  final bank = QuestionBank.fromJsonSources([
    for (final path in questionBankFiles) File(path).readAsStringSync(),
  ]);
  final engine = QuestionEngine(
    bank: bank,
    history: InMemoryQuestionHistory(),
    random: Random(seed),
  );

  stdout.writeln('THINK FAST question preview — seed $seed');
  stdout.writeln('Curated questions in bank: ${bank.length}\n');

  for (final category in QuestionCategory.values) {
    for (final difficulty in Difficulty.values) {
      stdout.writeln('=== ${category.label} · ${difficulty.name} ===');
      for (var i = 0; i < perGroup; i++) {
        final q = engine.next(difficulty: difficulty, categories: {category});
        stdout.writeln(q.prompt.replaceAll('\n', '  '));
        for (var o = 0; o < q.options.length; o++) {
          final marker = o == q.correctIndex ? '✔' : ' ';
          stdout.writeln(
            '   $marker ${String.fromCharCode(65 + o)}) ${q.options[o]}',
          );
        }
        if (q.explanation != null) stdout.writeln('   ↳ ${q.explanation}');
        stdout.writeln();
      }
    }
  }
}
