import 'dart:math';

import 'question.dart';

/// Produces an endless supply of questions procedurally.
///
/// Implementations must be pure: all randomness comes from [random], so the
/// same seed always yields the same question (needed for daily challenges
/// and reproducible tests).
abstract interface class QuestionGenerator {
  QuestionCategory get category;

  Question generate(Difficulty difficulty, Random random);
}
