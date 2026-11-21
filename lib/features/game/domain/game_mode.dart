/// The ways a game can be played. Each mode has its own rules
/// (see `GameRules.forMode`) and its own best score.
enum GameMode {
  classic('Classic', '3 lives. Questions get harder as you go.'),
  timeAttack(
    'Time Attack',
    '60 seconds on the clock. Right answers add time, wrong ones cost it.',
  ),
  survival('Survival', 'One life. The clock gets shorter every question.'),
  daily(
    'Daily Challenge',
    '15 questions, the same for everyone today. One attempt per day.',
  );

  const GameMode(this.label, this.description);

  final String label;
  final String description;

  /// Modes offered on the mode-select screen (the daily challenge has its
  /// own entry on the home screen).
  static const List<GameMode> freePlay = [classic, timeAttack, survival];

  /// Parses a route parameter; null for anything unknown.
  static GameMode? tryParse(String? name) {
    for (final mode in values) {
      if (mode.name == name) return mode;
    }
    return null;
  }
}
