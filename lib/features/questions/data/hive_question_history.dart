import 'dart:async';

import 'package:hive_ce/hive_ce.dart';

import '../domain/question_history.dart';

/// [QuestionHistory] persisted in a Hive box so "recently seen" survives app
/// restarts.
class HiveQuestionHistory implements QuestionHistory {
  HiveQuestionHistory(this._box, {int capacity = 300})
    : _memory = InMemoryQuestionHistory(
        capacity: capacity,
        initial: _readIds(_box),
      );

  static const String _key = 'recent_ids';

  final Box<dynamic> _box;
  final InMemoryQuestionHistory _memory;

  @override
  bool hasSeen(String questionId) => _memory.hasSeen(questionId);

  @override
  void markSeen(String questionId) {
    _memory.markSeen(questionId);
    // Fire-and-forget: Hive updates its in-memory copy synchronously and the
    // disk write must never stall gameplay.
    unawaited(_box.put(_key, _memory.ids));
  }

  static List<String> _readIds(Box<dynamic> box) {
    final stored = box.get(_key);
    if (stored is! List) return const [];
    return [
      for (final id in stored)
        if (id is String) id,
    ];
  }
}
