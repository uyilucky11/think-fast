/// Calendar-day helpers for the daily challenge. Days are the player's
/// local calendar days.
abstract final class DailyDate {
  /// Midnight of [time]'s local day.
  static DateTime dayOf(DateTime time) =>
      DateTime(time.year, time.month, time.day);

  /// Stable storage key, e.g. `2026-11-20`.
  static String key(DateTime time) {
    final mm = time.month.toString().padLeft(2, '0');
    final dd = time.day.toString().padLeft(2, '0');
    return '${time.year}-$mm-$dd';
  }

  /// Seed shared by every player on the same day, e.g. 20261120.
  static int seed(DateTime time) =>
      time.year * 10000 + time.month * 100 + time.day;

  /// Whether [later] falls on the calendar day right after [earlier].
  static bool isNextDay(DateTime earlier, DateTime later) {
    // Calendar arithmetic, not +24 h, so DST changes cannot break streaks.
    final next = DateTime(earlier.year, earlier.month, earlier.day + 1);
    return dayOf(later) == next;
  }
}
