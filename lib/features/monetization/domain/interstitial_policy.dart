/// When a full-screen ad may appear between games.
///
/// Only when leaving the results screen, and only if all of these hold:
/// * the player hasn't bought Remove Ads;
/// * they have finished more than [graceGames] games in total (new players
///   get to enjoy the game first);
/// * at least [gamesBetween] games have finished since the last ad;
/// * at least [minGap] has passed since the last ad.
class InterstitialPolicy {
  const InterstitialPolicy({
    this.gamesBetween = 3,
    this.minGap = const Duration(minutes: 3),
    this.graceGames = 3,
  });

  final int gamesBetween;
  final Duration minGap;
  final int graceGames;

  bool shouldShow({
    required bool removeAds,
    required int lifetimeGames,
    required int gamesSinceLastAd,
    required DateTime? lastShownAt,
    required DateTime now,
  }) {
    if (removeAds || lifetimeGames <= graceGames) return false;
    if (gamesSinceLastAd < gamesBetween) return false;
    return lastShownAt == null || now.difference(lastShownAt) >= minGap;
  }
}
