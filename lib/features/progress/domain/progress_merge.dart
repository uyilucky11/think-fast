/// Combines two copies of the player's records (this device and the cloud)
/// into one, without ever double-counting.
///
/// Records are the flat key → value pairs the `ProgressRepository` stores
/// (`int` counters and the `daily_last` date string). Rules:
///
/// * The copy with the higher reset epoch wins outright: a "Reset progress"
///   on any device must not be undone by an older copy.
/// * Otherwise every counter takes the larger value. Counters only grow, so
///   the larger one has seen more games. (Two devices playing offline at the
///   same time keep the busier device's numbers rather than a sum, which
///   could count the same game twice.)
/// * The daily streak travels with the more recent `daily_last`.
/// * Daily scores are kept from both copies whatever the epoch, so a reset
///   or sync can never reopen a daily challenge that was already played.
abstract final class ProgressMerge {
  static const String resetEpochKey = 'reset_epoch';
  static const String dailyLastKey = 'daily_last';
  static const String dailyStreakKey = 'daily_streak';
  static const String dailyScorePrefix = 'daily_score_';

  static Map<String, Object> merge(
    Map<String, Object> local,
    Map<String, Object> remote,
  ) {
    final localEpoch = _int(local[resetEpochKey]);
    final remoteEpoch = _int(remote[resetEpochKey]);

    final Map<String, Object> merged;
    if (localEpoch != remoteEpoch) {
      merged = {...(localEpoch > remoteEpoch ? local : remote)};
    } else {
      merged = {};
      for (final key in {...local.keys, ...remote.keys}) {
        if (key == dailyLastKey || key == dailyStreakKey) continue;
        final a = local[key];
        final b = remote[key];
        if (a is int && b is int) {
          merged[key] = a > b ? a : b;
        } else if (a ?? b case final Object value) {
          merged[key] = value;
        }
      }
      final pick = _laterDaily(local, remote);
      if (pick[dailyLastKey] case final String last) {
        merged[dailyLastKey] = last;
        merged[dailyStreakKey] = _int(pick[dailyStreakKey]);
      }
    }

    // Daily attempts are never forgotten.
    for (final source in [local, remote]) {
      for (final MapEntry(:key, :value) in source.entries) {
        if (!key.startsWith(dailyScorePrefix) || value is! int) continue;
        final existing = merged[key];
        if (existing is! int || value > existing) merged[key] = value;
      }
    }
    return merged;
  }

  /// The copy whose last daily is more recent (dates are `yyyy-mm-dd`, so
  /// they compare as strings). On the same day the longer streak wins.
  static Map<String, Object> _laterDaily(
    Map<String, Object> a,
    Map<String, Object> b,
  ) {
    final lastA = a[dailyLastKey];
    final lastB = b[dailyLastKey];
    if (lastA is! String) return b;
    if (lastB is! String) return a;
    final order = lastA.compareTo(lastB);
    if (order != 0) return order > 0 ? a : b;
    return _int(a[dailyStreakKey]) >= _int(b[dailyStreakKey]) ? a : b;
  }

  static int _int(Object? value) => value is int && value >= 0 ? value : 0;

  /// Whether two record maps hold exactly the same values.
  static bool sameRecords(Map<String, Object> a, Map<String, Object> b) {
    if (a.length != b.length) return false;
    for (final MapEntry(:key, :value) in a.entries) {
      if (b[key] != value) return false;
    }
    return true;
  }
}
