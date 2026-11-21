import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/local_storage.dart';
import '../data/hive_question_history.dart';
import '../domain/question_bank.dart';
import '../domain/question_history.dart';
import 'question_engine.dart';

/// Curated questions, loaded once at start-up in `main` and injected as an
/// override so gameplay never waits on asset loading.
final questionBankProvider = Provider<QuestionBank>(
  (ref) => throw UnimplementedError(
    'questionBankProvider must be overridden with a loaded QuestionBank.',
  ),
);

final questionHistoryProvider = Provider<QuestionHistory>(
  (ref) => HiveQuestionHistory(ref.watch(questionHistoryBoxProvider)),
);

/// App-wide engine. Call [QuestionEngine.startSession] when a game begins.
final questionEngineProvider = Provider<QuestionEngine>(
  (ref) => QuestionEngine(
    bank: ref.watch(questionBankProvider),
    history: ref.watch(questionHistoryProvider),
  ),
);
