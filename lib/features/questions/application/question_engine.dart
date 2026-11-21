import 'dart:math';

import '../domain/generators/math_question_generator.dart';
import '../domain/generators/sequence_question_generator.dart';
import '../domain/question.dart';
import '../domain/question_bank.dart';
import '../domain/question_generator.dart';
import '../domain/question_history.dart';

/// Serves questions for a game session.
///
/// * Maths is always generated, so it never runs out.
/// * Logic mixes generated number sequences with curated puzzles.
/// * Trick and general-knowledge questions come from the curated bank.
///
/// Within a session a question is never repeated while unused alternatives
/// exist. Curated questions seen in recent sessions (via [QuestionHistory])
/// are avoided too, falling back to nearby difficulties before repeating.
class QuestionEngine {
  QuestionEngine({
    required this._bank,
    required this._history,
    Random? random,
    this._mathGenerator = const MathQuestionGenerator(),
    this._sequenceGenerator = const SequenceQuestionGenerator(),
  }) : _random = random ?? Random();

  /// Share of logic questions that are generated sequences (the rest are
  /// curated puzzles).
  static const double generatedLogicShare = 0.5;

  /// Attempts at producing an unused generated question before accepting a
  /// repeat. Generated pools are large, so this is rarely exhausted.
  static const int _maxGenerationAttempts = 25;

  final QuestionBank _bank;
  final QuestionHistory _history;
  final Random _random;
  final QuestionGenerator _mathGenerator;
  final QuestionGenerator _sequenceGenerator;

  final Set<String> _sessionIds = {};
  String? _lastId;

  /// Number of distinct questions served since the last [startSession].
  int get servedThisSession => _sessionIds.length;

  /// Forget what was served in the current session (call when a new game
  /// starts). Cross-session history is kept.
  void startSession() {
    _sessionIds.clear();
    _lastId = null;
  }

  /// Returns the next question from one of [categories] at, or as close as
  /// possible to, [difficulty].
  Question next({
    required Difficulty difficulty,
    Set<QuestionCategory> categories = const {...QuestionCategory.values},
  }) {
    if (categories.isEmpty) {
      throw ArgumentError.value(categories, 'categories', 'Must not be empty');
    }
    // Iterate in enum order so a seeded Random is fully deterministic
    // regardless of how the caller built the set.
    final ordered = QuestionCategory.values.where(categories.contains).toList();
    final category = ordered[_random.nextInt(ordered.length)];

    final question = switch (category) {
      QuestionCategory.math => _generated(_mathGenerator, difficulty),
      QuestionCategory.logic =>
        _random.nextDouble() < generatedLogicShare
            ? _generated(_sequenceGenerator, difficulty)
            : _curated(category, difficulty) ??
                  _generated(_sequenceGenerator, difficulty),
      QuestionCategory.trick || QuestionCategory.knowledge =>
        _curated(category, difficulty) ??
            // Only reachable if a bank file is missing; keep the game going.
            _generated(_mathGenerator, difficulty),
    };

    _sessionIds.add(question.id);
    _lastId = question.id;
    return question;
  }

  Question _generated(QuestionGenerator generator, Difficulty difficulty) {
    late Question question;
    for (var i = 0; i < _maxGenerationAttempts; i++) {
      question = generator.generate(difficulty, _random);
      if (!_sessionIds.contains(question.id)) break;
    }
    return question;
  }

  /// Picks a curated question, relaxing constraints step by step:
  /// 1. unused this session and not recently seen, nearest difficulty first;
  /// 2. unused this session (recently seen allowed), nearest difficulty first;
  /// 3. any question at the nearest difficulty except the one just shown.
  /// Returns null only when the bank has no questions for [category].
  Question? _curated(QuestionCategory category, Difficulty difficulty) {
    final byCloseness = difficulty.byCloseness;

    CuratedQuestion? pick(bool Function(CuratedQuestion) allowed) {
      for (final level in byCloseness) {
        final pool = _bank.query(category, level).where(allowed).toList();
        if (pool.isNotEmpty) return pool[_random.nextInt(pool.length)];
      }
      return null;
    }

    final chosen =
        pick((q) => !_sessionIds.contains(q.id) && !_history.hasSeen(q.id)) ??
        pick((q) => !_sessionIds.contains(q.id)) ??
        pick((q) => q.id != _lastId) ??
        pick((_) => true);
    if (chosen == null) return null;

    _history.markSeen(chosen.id);
    return chosen.toQuestion(_random);
  }
}
