import 'dart:collection';

/// Remembers which curated questions a player has seen recently, so they are
/// not repeated across games until the pool runs low.
abstract interface class QuestionHistory {
  bool hasSeen(String questionId);

  void markSeen(String questionId);
}

/// Non-persistent history. Used by tools, tests and as a building block for
/// persistent implementations.
class InMemoryQuestionHistory implements QuestionHistory {
  InMemoryQuestionHistory({
    this.capacity = 300,
    Iterable<String> initial = const [],
  }) {
    initial.forEach(_add);
  }

  /// Maximum number of ids remembered; the oldest are forgotten first.
  final int capacity;

  // Insertion-ordered: first element is the oldest.
  final LinkedHashSet<String> _ids = LinkedHashSet<String>();

  List<String> get ids => List.unmodifiable(_ids);

  @override
  bool hasSeen(String questionId) => _ids.contains(questionId);

  @override
  void markSeen(String questionId) => _add(questionId);

  void _add(String id) {
    _ids
      ..remove(id) // re-adding moves it to the "newest" end
      ..add(id);
    while (_ids.length > capacity) {
      _ids.remove(_ids.first);
    }
  }
}
