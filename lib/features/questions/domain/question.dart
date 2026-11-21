/// The kinds of challenge the game can ask.
enum QuestionCategory {
  math('Maths'),
  logic('Logic'),
  trick('Trick'),
  knowledge('General Knowledge');

  const QuestionCategory(this.label);

  /// Human-readable name for the UI.
  final String label;

  static QuestionCategory fromName(String name) {
    for (final category in values) {
      if (category.name == name) return category;
    }
    throw FormatException('Unknown question category "$name".');
  }
}

enum Difficulty {
  easy,
  medium,
  hard;

  static Difficulty fromName(String name) {
    for (final difficulty in values) {
      if (difficulty.name == name) return difficulty;
    }
    throw FormatException('Unknown difficulty "$name".');
  }

  /// All difficulties ordered by closeness to this one, starting with itself.
  /// Used to fall back gracefully when a difficulty runs out of questions.
  List<Difficulty> get byCloseness {
    final sorted = [...values]
      ..sort((a, b) {
        final byDistance = (a.index - index).abs().compareTo(
          (b.index - index).abs(),
        );
        // On a tie prefer the easier option.
        return byDistance != 0 ? byDistance : a.index.compareTo(b.index);
      });
    return sorted;
  }
}

/// A single multiple-choice question ready to be shown to the player.
///
/// [options] are already in display order; [correctIndex] points at the right
/// one.
class Question {
  Question({
    required this.id,
    required this.category,
    required this.difficulty,
    required this.prompt,
    required List<String> options,
    required this.correctIndex,
    this.explanation,
  }) : options = List.unmodifiable(options) {
    if (options.length < 2) {
      throw ArgumentError.value(options, 'options', 'Need at least 2 options');
    }
    if (correctIndex < 0 || correctIndex >= options.length) {
      throw RangeError.index(correctIndex, options, 'correctIndex');
    }
    if (options.toSet().length != options.length) {
      throw ArgumentError.value(options, 'options', 'Options must be unique');
    }
  }

  /// Stable identifier. Curated questions use their bank id; generated ones
  /// derive it from their content so duplicates can be detected.
  final String id;
  final QuestionCategory category;
  final Difficulty difficulty;
  final String prompt;
  final List<String> options;
  final int correctIndex;

  /// Optional "why" shown after answering — especially useful for trick
  /// questions.
  final String? explanation;

  String get correctAnswer => options[correctIndex];

  bool isCorrect(int selectedIndex) => selectedIndex == correctIndex;

  @override
  String toString() =>
      'Question($id, ${category.name}/${difficulty.name}: $prompt '
      '$options -> $correctAnswer)';
}
