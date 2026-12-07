import '../../game/domain/game_mode.dart';
import '../../game/domain/run_log.dart';
import '../../progress/domain/daily_date.dart';

/// Which leaderboard a game belongs to: one all-time board per free-play
/// mode, and a fresh board for every daily challenge.
abstract final class LeaderboardBoards {
  static const String dailyPrefix = 'daily-';

  static String forGame(GameMode mode, DateTime day) =>
      mode == GameMode.daily ? '$dailyPrefix${DailyDate.key(day)}' : mode.name;

  /// The board's date for a daily board (`yyyy-mm-dd`), else null.
  static String? dailyKeyOf(String boardId) => boardId.startsWith(dailyPrefix)
      ? boardId.substring(dailyPrefix.length)
      : null;
}

/// A finished game sent to the server for verification.
class RunSubmission {
  const RunSubmission({
    required this.mode,
    required this.day,
    required this.score,
    required this.answers,
    this.gameId,
    this.revivedAt = const [],
  });

  factory RunSubmission.fromJson(Map<String, Object?> json) {
    final mode = GameMode.tryParse(json['mode'] as String?);
    final day = json['day'];
    final score = json['score'];
    final answers = json['answers'];
    final gameId = json['gameId'];
    final revivedAt = json['revivedAt'] ?? const <Object?>[];
    if (mode == null ||
        day is! String ||
        score is! int ||
        answers is! List ||
        (gameId != null && gameId is! String) ||
        revivedAt is! List ||
        revivedAt.any((index) => index is! int)) {
      throw FormatException('Invalid run submission: $json');
    }
    return RunSubmission(
      mode: mode,
      day: day,
      score: score,
      answers: [
        for (final answer in answers)
          RunAnswer.fromJson((answer as Map).cast<String, Object?>()),
      ],
      gameId: gameId as String?,
      revivedAt: revivedAt.cast<int>(),
    );
  }

  final GameMode mode;

  /// The local calendar day the game started on (`yyyy-mm-dd`); decides
  /// the daily board.
  final String day;

  /// The score the app computed; the server must arrive at the same.
  final int score;
  final List<RunAnswer> answers;

  /// Ties the run to the power-ups it used (reported to the server first).
  final String? gameId;

  /// Answers given when each Extra life was used.
  final List<int> revivedAt;

  String get boardId => mode == GameMode.daily
      ? '${LeaderboardBoards.dailyPrefix}$day'
      : mode.name;

  Map<String, Object?> toJson() => {
    'mode': mode.name,
    'day': day,
    'score': score,
    'answers': [for (final answer in answers) answer.toJson()],
    'gameId': ?gameId,
    if (revivedAt.isNotEmpty) 'revivedAt': revivedAt,
  };
}

/// The server accepted the run.
class SubmitResult {
  const SubmitResult({required this.best, this.rank});

  /// The player's best on that board (this score, or an older better one).
  final int best;

  /// 1-based position of [best] on the board, when the server reports it.
  final int? rank;
}

/// Why a submission didn't go through.
class LeaderboardFailure implements Exception {
  const LeaderboardFailure(this.message, {required this.retryable});

  final String message;

  /// True for temporary problems (no internet, server busy); the run is
  /// kept and sent again later. False when the server refused the run.
  final bool retryable;

  @override
  String toString() => 'LeaderboardFailure($message, retryable: $retryable)';
}

class LeaderboardEntry {
  const LeaderboardEntry({
    required this.uid,
    required this.name,
    required this.score,
    required this.rank,
  });

  final String uid;
  final String name;
  final int score;

  /// 1-based.
  final int rank;
}

/// The top of a board plus the player's own position.
class LeaderboardPage {
  const LeaderboardPage({required this.entries, this.mine});

  final List<LeaderboardEntry> entries;

  /// The player's entry; null if they have no score on this board.
  final LeaderboardEntry? mine;
}
