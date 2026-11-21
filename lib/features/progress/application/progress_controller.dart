import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../game/domain/game_mode.dart';
import '../../questions/domain/question.dart';
import '../data/progress_repository.dart';
import '../domain/player_progress.dart';

/// Current time. Overridden in tests to control the calendar day.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// The player's progress, kept in sync with storage.
class ProgressController extends Notifier<PlayerProgress> {
  @override
  PlayerProgress build() => ref
      .watch(progressRepositoryProvider)
      .snapshot(ref.watch(clockProvider)());

  /// Saves a finished game and refreshes [state].
  RecordedGame recordGame({
    required GameMode mode,
    required int score,
    required int xp,
    required DateTime day,
    int correct = 0,
    int answered = 0,
    int bestStreak = 0,
    Map<QuestionCategory, CategoryTally> categoryTallies = const {},
  }) {
    final repository = ref.read(progressRepositoryProvider);
    final recorded = repository.recordGame(
      mode: mode,
      score: score,
      xp: xp,
      day: day,
      correct: correct,
      answered: answered,
      bestStreak: bestStreak,
      categoryTallies: categoryTallies,
    );
    state = repository.snapshot(ref.read(clockProvider)());
    return recorded;
  }

  /// Adds bonus XP (rewarded ad) and refreshes [state].
  void addBonusXp(int xp) {
    ref.read(progressRepositoryProvider).addBonusXp(xp);
    refresh();
  }

  /// Deletes all progress and refreshes [state].
  Future<void> reset() async {
    await ref.read(progressRepositoryProvider).reset(ref.read(clockProvider)());
    refresh();
  }

  /// Re-reads storage, e.g. when the calendar day may have changed while
  /// the app sat in the background.
  void refresh() {
    state = ref
        .read(progressRepositoryProvider)
        .snapshot(ref.read(clockProvider)());
  }
}

final progressControllerProvider =
    NotifierProvider<ProgressController, PlayerProgress>(
      ProgressController.new,
    );
