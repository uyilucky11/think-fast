import 'dart:convert';
import 'dart:math';

import 'answer_options.dart';
import 'question.dart';

/// A hand-written question as stored in a bank file.
///
/// Stores the answer separately from the wrong options so authors cannot get
/// the correct index wrong; options are shuffled when the question is served.
class CuratedQuestion {
  CuratedQuestion({
    required this.id,
    required this.category,
    required this.difficulty,
    required this.prompt,
    required this.answer,
    required List<String> wrongAnswers,
    this.explanation,
    this.keepOrder = false,
  }) : wrongAnswers = List.unmodifiable(wrongAnswers) {
    _check(id.trim().isNotEmpty, 'id must not be empty');
    _check(prompt.trim().isNotEmpty, 'prompt must not be empty');
    _check(answer.trim().isNotEmpty, 'answer must not be empty');
    _check(
      wrongAnswers.isNotEmpty && wrongAnswers.length <= 3,
      'needs 1 to 3 wrong answers (has ${wrongAnswers.length})',
    );
    _check(
      wrongAnswers.every((w) => w.trim().isNotEmpty),
      'wrong answers must not be empty',
    );
    _check(!wrongAnswers.contains(answer), 'answer is also listed as wrong');
    _check(
      wrongAnswers.toSet().length == wrongAnswers.length,
      'wrong answers must be unique',
    );
  }

  /// Parses one entry of a bank file. Throws [FormatException] naming the
  /// question id when the entry is malformed.
  factory CuratedQuestion.fromJson(
    Map<String, Object?> json, {
    required QuestionCategory category,
  }) {
    final id = json['id'];
    final label = id is String ? id : '<missing id>';
    try {
      final wrong = json['wrong'];
      if (wrong is! List<Object?> || wrong.any((w) => w is! String)) {
        throw const FormatException('"wrong" must be a list of strings');
      }
      return CuratedQuestion(
        id: _string(json, 'id'),
        category: category,
        difficulty: Difficulty.fromName(_string(json, 'difficulty')),
        prompt: _string(json, 'prompt'),
        answer: _string(json, 'answer'),
        wrongAnswers: wrong.cast<String>(),
        explanation: json['explanation'] as String?,
        keepOrder: json['keepOrder'] as bool? ?? false,
      );
    } on FormatException catch (e) {
      throw FormatException('Question $label: ${e.message}');
    } on TypeError catch (e) {
      throw FormatException('Question $label: wrong field type ($e)');
    }
  }

  final String id;
  final QuestionCategory category;
  final Difficulty difficulty;
  final String prompt;
  final String answer;
  final List<String> wrongAnswers;
  final String? explanation;

  /// Show options in authored order instead of shuffling.
  final bool keepOrder;

  Question toQuestion(Random random) {
    final options = buildAnswerOptions(
      answer: answer,
      distractors: wrongAnswers,
      random: random,
      keepOrder: keepOrder,
    );
    return Question(
      id: id,
      category: category,
      difficulty: difficulty,
      prompt: prompt,
      options: options.options,
      correctIndex: options.correctIndex,
      explanation: explanation,
    );
  }

  void _check(bool condition, String message) {
    if (!condition) throw FormatException('Question $id: $message');
  }

  static String _string(Map<String, Object?> json, String key) {
    final value = json[key];
    if (value is! String) {
      throw FormatException('"$key" must be a string');
    }
    return value;
  }
}

/// All curated questions available offline, indexed for fast lookup.
class QuestionBank {
  QuestionBank(Iterable<CuratedQuestion> questions) {
    for (final question in questions) {
      if (_byId.containsKey(question.id)) {
        throw FormatException('Duplicate question id "${question.id}".');
      }
      _byId[question.id] = question;
      _index
          .putIfAbsent(question.category, () => {})
          .putIfAbsent(question.difficulty, () => [])
          .add(question);
    }
  }

  /// Builds a bank from the JSON text of one or more bank files.
  ///
  /// Each file looks like:
  /// `{"category": "trick", "version": 1, "questions": [ ... ]}`
  factory QuestionBank.fromJsonSources(Iterable<String> sources) {
    final questions = <CuratedQuestion>[];
    for (final source in sources) {
      final decoded = jsonDecode(source);
      if (decoded is! Map<String, Object?>) {
        throw const FormatException('Bank file must be a JSON object.');
      }
      final categoryName = decoded['category'];
      if (categoryName is! String) {
        throw const FormatException('Bank file is missing "category".');
      }
      final category = QuestionCategory.fromName(categoryName);
      final entries = decoded['questions'];
      if (entries is! List<Object?>) {
        throw FormatException('Bank "$categoryName" is missing "questions".');
      }
      for (final entry in entries) {
        if (entry is! Map<String, Object?>) {
          throw FormatException(
            'Bank "$categoryName" contains a non-object entry.',
          );
        }
        questions.add(CuratedQuestion.fromJson(entry, category: category));
      }
    }
    return QuestionBank(questions);
  }

  static final QuestionBank empty = QuestionBank(const []);

  final Map<String, CuratedQuestion> _byId = {};
  final Map<QuestionCategory, Map<Difficulty, List<CuratedQuestion>>> _index =
      {};

  int get length => _byId.length;

  CuratedQuestion? byId(String id) => _byId[id];

  List<CuratedQuestion> query(
    QuestionCategory category,
    Difficulty difficulty,
  ) => List.unmodifiable(_index[category]?[difficulty] ?? const []);

  int countFor(QuestionCategory category) =>
      _index[category]?.values.fold<int>(0, (sum, list) => sum + list.length) ??
      0;
}
