import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../core/constants/app_info.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_logo.dart';
import '../../../core/widgets/game_button.dart';
import '../../../core/widgets/gradient_background.dart';
import '../../game/domain/game_mode.dart';
import '../../progress/application/progress_controller.dart';
import '../../progress/domain/player_progress.dart';
import '../../progress/presentation/level_bar.dart';
import '../../shop/application/wallet_controller.dart';

/// Main menu: level, play, daily challenge, leaderboard, stats, settings.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // The calendar day may change while the app sits in the background;
    // refresh so the daily challenge unlocks without a restart.
    _lifecycle = AppLifecycleListener(
      onResume: () => ref.read(progressControllerProvider.notifier).refresh(),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final progress = ref.watch(progressControllerProvider);

    return Scaffold(
      body: GradientBackground(
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.md,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - AppSpacing.md * 2,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppSpacing.maxContentWidth,
                    ),
                    child: IntrinsicHeight(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              // Tapping the level opens the stats screen.
                              Expanded(
                                child: Semantics(
                                  button: true,
                                  child: GestureDetector(
                                    key: const Key('home_level_bar'),
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => context.push(AppRoutes.stats),
                                    child: LevelBar(totalXp: progress.totalXp),
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.md),
                              const _CoinChip(),
                            ],
                          ),
                          const Spacer(),
                          const SizedBox(height: AppSpacing.lg),
                          const Center(child: AppLogo(size: 96)),
                          const SizedBox(height: AppSpacing.md),
                          Text(
                            AppInfo.tagline,
                            textAlign: TextAlign.center,
                            style: textTheme.titleMedium?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const Spacer(flex: 2),
                          const SizedBox(height: AppSpacing.xl),
                          GameButton(
                            label: 'PLAY',
                            icon: Icons.play_arrow_rounded,
                            onPressed: () => context.push(AppRoutes.modes),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          _DailyButton(progress: progress),
                          const SizedBox(height: AppSpacing.md),
                          GameButton(
                            key: const Key('home_leaderboard_button'),
                            label: 'Leaderboard',
                            icon: Icons.emoji_events_rounded,
                            variant: GameButtonVariant.secondary,
                            onPressed: () =>
                                context.push(AppRoutes.leaderboard),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Row(
                            children: [
                              Expanded(
                                child: GameButton(
                                  label: 'Stats',
                                  compact: true,
                                  icon: Icons.bar_chart_rounded,
                                  variant: GameButtonVariant.secondary,
                                  onPressed: () =>
                                      context.push(AppRoutes.stats),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: GameButton(
                                  label: 'Settings',
                                  compact: true,
                                  icon: Icons.settings_rounded,
                                  variant: GameButtonVariant.secondary,
                                  onPressed: () =>
                                      context.push(AppRoutes.settings),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.lg),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DailyButton extends StatelessWidget {
  const _DailyButton({required this.progress});

  final PlayerProgress progress;

  @override
  Widget build(BuildContext context) {
    final played = progress.playedDailyToday;
    final streak = progress.dailyStreak;
    final caption = played
        ? "Today's score: ${progress.todayDailyScore}. "
              'New challenge tomorrow.'
        : streak > 0
        ? 'Streak: $streak ${streak == 1 ? 'day' : 'days'}. '
              'Play today to keep it going!'
        : 'Same 15 questions for everyone today.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GameButton(
          key: const Key('home_daily_button'),
          label: GameMode.daily.label,
          icon: Icons.calendar_today_rounded,
          badge: played ? 'DONE' : (streak > 0 ? '$streak-DAY STREAK' : 'NEW'),
          variant: GameButtonVariant.secondary,
          onPressed: played
              ? null
              : () => context.push(AppRoutes.game(GameMode.daily)),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          caption,
          key: const Key('home_daily_caption'),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.labelMedium
              ?.copyWith(color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

/// The player's coins; opens the shop.
class _CoinChip extends ConsumerWidget {
  const _CoinChip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final coins = ref.watch(
      walletControllerProvider.select((s) => s.wallet.coins),
    );
    return Semantics(
      button: true,
      label: 'Shop, $coins coins',
      child: Material(
        color: AppColors.surface,
        shape: StadiumBorder(
          side: BorderSide(color: AppColors.highlight.withValues(alpha: 0.6)),
        ),
        child: InkWell(
          key: const Key('home_shop_button'),
          customBorder: const StadiumBorder(),
          onTap: () => context.push(AppRoutes.shop),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm + 2,
              vertical: AppSpacing.xs + 2,
            ),
            child: ExcludeSemantics(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.monetization_on_rounded,
                    size: 20,
                    color: AppColors.highlight,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    '$coins',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  const Icon(
                    Icons.add_circle_rounded,
                    size: 18,
                    color: AppColors.accent,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
