import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/game/domain/game_mode.dart';
import '../features/game/domain/game_state.dart';
import '../features/game/presentation/game_screen.dart';
import '../features/game/presentation/mode_select_screen.dart';
import '../features/game/presentation/results_screen.dart';
import '../features/home/presentation/home_screen.dart';
import '../features/leaderboard/presentation/leaderboard_screen.dart';
import '../features/onboarding/presentation/onboarding_screen.dart';
import '../features/progress/application/progress_controller.dart';
import '../features/progress/data/progress_repository.dart';
import '../features/progress/presentation/stats_screen.dart';
import '../features/settings/presentation/privacy_policy_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/shop/presentation/shop_screen.dart';
import '../features/splash/presentation/splash_screen.dart';

/// Every route path in the app. Navigate with these, never raw strings.
abstract final class AppRoutes {
  static const String splash = '/';
  static const String home = '/home';
  static const String settings = '/settings';
  static const String modes = '/modes';
  static const String onboarding = '/onboarding';
  static const String stats = '/stats';
  static const String leaderboard = '/leaderboard';
  static const String privacy = '/privacy';
  static const String shop = '/shop';

  /// Route pattern for a game; build paths with [game].
  static const String gamePattern = '/game/:mode';

  static String game(GameMode mode) => '/game/${mode.name}';

  /// Expects the finished game's `GameResult` as `extra`.
  static const String results = '/results';
}

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: AppRoutes.splash,
    routes: [
      GoRoute(
        path: AppRoutes.splash,
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: AppRoutes.home,
        builder: (context, state) => const HomeScreen(),
      ),
      GoRoute(
        path: AppRoutes.settings,
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: AppRoutes.stats,
        builder: (context, state) => const StatsScreen(),
      ),
      GoRoute(
        path: AppRoutes.privacy,
        builder: (context, state) => const PrivacyPolicyScreen(),
      ),
      GoRoute(
        path: AppRoutes.shop,
        builder: (context, state) => const ShopScreen(),
      ),
      GoRoute(
        path: AppRoutes.leaderboard,
        builder: (context, state) => const LeaderboardScreen(),
      ),
      GoRoute(
        path: AppRoutes.modes,
        builder: (context, state) => const ModeSelectScreen(),
      ),
      GoRoute(
        path: AppRoutes.gamePattern,
        redirect: (context, state) {
          final mode = GameMode.tryParse(state.pathParameters['mode']);
          if (mode == null) return AppRoutes.home;
          if (mode == GameMode.daily) {
            // One attempt per day: read storage directly so the check is
            // always current, even if the date changed in the background.
            final today = ref.read(clockProvider)();
            final played =
                ref.read(progressRepositoryProvider).dailyScore(today) != null;
            if (played) return AppRoutes.home;
          }
          return null;
        },
        builder: (context, state) => GameScreen(
          // Validated by the redirect above.
          mode: GameMode.tryParse(state.pathParameters['mode'])!,
        ),
      ),
      GoRoute(
        path: AppRoutes.results,
        builder: (context, state) {
          final extra = state.extra;
          return ResultsScreen(result: extra is GameResult ? extra : null);
        },
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
