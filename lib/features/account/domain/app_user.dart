/// How the player signed in.
enum SignInMethod { guest, google, apple }

/// The signed-in player, as far as the game cares.
class AppUser {
  const AppUser({
    required this.uid,
    required this.method,
    this.displayName,
    this.email,
  });

  final String uid;
  final SignInMethod method;
  final String? displayName;
  final String? email;

  /// A guest account created automatically on first launch. Progress is
  /// kept when the guest later signs in with Google or Apple.
  bool get isAnonymous => method == SignInMethod.guest;

  /// Name shown on leaderboards: the account's name, otherwise a stable tag
  /// from the account id. The server derives the same name, so a client
  /// can't pick its own.
  String get publicName {
    final name = displayName?.trim();
    if (!isAnonymous && name != null && name.isNotEmpty) return name;
    return fallbackName(uid, isAnonymous: isAnonymous);
  }

  /// "Guest-XXXX" for guests, "Player-XXXX" for accounts without a name
  /// (e.g. Apple accounts that chose not to share it).
  static String fallbackName(String uid, {required bool isAnonymous}) {
    final tag = (uid.length >= 4 ? uid.substring(0, 4) : uid).toUpperCase();
    return '${isAnonymous ? 'Guest' : 'Player'}-$tag';
  }

  @override
  bool operator ==(Object other) =>
      other is AppUser &&
      other.uid == uid &&
      other.method == method &&
      other.displayName == displayName &&
      other.email == email;

  @override
  int get hashCode => Object.hash(uid, method, displayName, email);

  @override
  String toString() => 'AppUser($uid, ${method.name})';
}
