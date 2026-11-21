import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '../domain/leaderboard.dart';

/// Online leaderboards.
abstract interface class LeaderboardRepository {
  /// Sends a finished game to the server, which replays it and only records
  /// the score if the answers really earn it. Throws [LeaderboardFailure].
  Future<SubmitResult> submit(RunSubmission run);

  /// The top [limit] scores of [boardId] and, when [uid] is given, that
  /// player's own entry and rank.
  Future<LeaderboardPage> load(String boardId, {String? uid, int limit = 50});
}

/// Leaderboards stored in Firestore at
/// `leaderboards/{boardId}/entries/{uid}`. Clients can only read them; the
/// `submitScore` Cloud Function is the only writer.
class FirebaseLeaderboardRepository implements LeaderboardRepository {
  FirebaseLeaderboardRepository({
    required this._firestore,
    required this._functions,
  });

  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;

  CollectionReference<Map<String, dynamic>> _entries(String boardId) =>
      _firestore.collection('leaderboards').doc(boardId).collection('entries');

  @override
  Future<SubmitResult> submit(RunSubmission run) async {
    try {
      final result = await _functions
          .httpsCallable(
            'submitScore',
            options: HttpsCallableOptions(timeout: const Duration(seconds: 20)),
          )
          .call<Map<String, dynamic>>(run.toJson());
      final data = result.data;
      final best = data['best'];
      final rank = data['rank'];
      return SubmitResult(
        best: best is int ? best : run.score,
        rank: rank is int ? rank : null,
      );
    } on FirebaseFunctionsException catch (e) {
      throw switch (e.code) {
        'unavailable' ||
        'deadline-exceeded' ||
        'internal' ||
        'unauthenticated' ||
        'resource-exhausted' ||
        'unknown' => LeaderboardFailure(
          'Could not reach the leaderboard (${e.code}).',
          retryable: true,
        ),
        _ => LeaderboardFailure(
          e.message ?? 'The leaderboard refused this score (${e.code}).',
          retryable: false,
        ),
      };
    }
  }

  @override
  Future<LeaderboardPage> load(
    String boardId, {
    String? uid,
    int limit = 50,
  }) async {
    final top = await _entries(boardId)
        .orderBy('score', descending: true)
        .limit(limit)
        .get();
    final entries = <LeaderboardEntry>[];
    for (final (index, doc) in top.docs.indexed) {
      if (_entryFrom(doc.id, doc.data(), index + 1) case final entry?) {
        entries.add(entry);
      }
    }

    LeaderboardEntry? mine;
    if (uid != null) {
      for (final entry in entries) {
        if (entry.uid == uid) mine = entry;
      }
      if (mine == null) {
        final doc = await _entries(boardId).doc(uid).get();
        final data = doc.data();
        final score = data?['score'];
        if (data != null && score is int) {
          final above = await _entries(boardId)
              .where('score', isGreaterThan: score)
              .count()
              .get();
          mine = _entryFrom(uid, data, (above.count ?? 0) + 1);
        }
      }
    }
    return LeaderboardPage(entries: entries, mine: mine);
  }

  static LeaderboardEntry? _entryFrom(
    String uid,
    Map<String, dynamic> data,
    int rank,
  ) {
    final name = data['name'];
    final score = data['score'];
    if (name is! String || score is! int) return null;
    return LeaderboardEntry(uid: uid, name: name, score: score, rank: rank);
  }
}
