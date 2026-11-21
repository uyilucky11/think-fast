import 'dart:io';
import 'dart:math';

import 'package:think_fast/features/questions/application/question_engine.dart';
import 'package:think_fast/features/questions/data/question_bank_files.dart';
import 'package:think_fast/features/questions/domain/question_bank.dart';
import 'package:think_fast/features/questions/domain/question_history.dart';

/// The real bundled question banks, read straight from disk.
QuestionBank loadTestBank() => QuestionBank.fromJsonSources([
  for (final path in questionBankFiles) File(path).readAsStringSync(),
]);

/// A deterministic engine over [bank].
QuestionEngine testEngine(QuestionBank bank, {int seed = 7}) => QuestionEngine(
  bank: bank,
  history: InMemoryQuestionHistory(),
  random: Random(seed),
);
