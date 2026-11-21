import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/gradient_background.dart';
import '../../game/domain/game_mode.dart';
import '../../game/presentation/mode_style.dart';
import '../../questions/domain/question.dart';
import '../application/progress_controller.dart';
import '../domain/player_progress.dart';
import 'level_bar.dart';

/// Lifetime statistics.
class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(progressControllerProvider);
    final accuracy = progress.accuracy;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('Stats'),
        leading: BackButton(
          onPressed: () =>
              context.canPop() ? context.pop() : context.go(AppRoutes.home),
        ),
      ),
      body: GradientBackground(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSpacing.maxContentWidth,
              ),
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  _Panel(child: LevelBar(totalXp: progress.totalXp)),
                  const SizedBox(height: AppSpacing.md),
                  _Grid(
                    tiles: [
                      _Tile(
                        icon: Icons.sports_esports_rounded,
                        label: 'Games',
                        value: '${progress.gamesPlayed}',
                      ),
                      _Tile(
                        icon: Icons.track_changes_rounded,
                        label: 'Accuracy',
                        value: accuracy == null
                            ? '–'
                            : '${(accuracy * 100).round()}%',
                      ),
                      _Tile(
                        icon: Icons.check_circle_rounded,
                        label: 'Correct',
                        value: '${progress.totalCorrect}',
                      ),
                      _Tile(
                        icon: Icons.local_fire_department_rounded,
                        label: 'Best streak',
                        value: '${progress.bestStreakEver}',
                      ),
                    ],
                  ),
                  const _SectionLabel('Best scores'),
                  _Panel(
                    child: Column(
                      children: [
                        for (final mode in GameMode.values)
                          _ModeBestRow(
                            mode: mode,
                            best: progress.bestScore(mode),
                          ),
                      ],
                    ),
                  ),
                  const _SectionLabel('Daily Challenge'),
                  _Grid(
                    tiles: [
                      _Tile(
                        icon: Icons.local_fire_department_rounded,
                        label: 'Streak',
                        value: '${progress.dailyStreak}',
                      ),
                      _Tile(
                        icon: Icons.military_tech_rounded,
                        label: 'Longest',
                        value: '${progress.longestDailyStreak}',
                      ),
                      _Tile(
                        icon: Icons.calendar_today_rounded,
                        label: 'Played',
                        value: '${progress.dailiesPlayed}',
                      ),
                      _Tile(
                        icon: Icons.today_rounded,
                        label: 'Today',
                        value: progress.todayDailyScore?.toString() ?? '–',
                      ),
                    ],
                  ),
                  const _SectionLabel('By category'),
                  _Panel(
                    child: Column(
                      children: [
                        for (final category in QuestionCategory.values)
                          _CategoryRow(
                            category: category,
                            tally: progress.tally(category),
                          ),
                      ],
                    ),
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

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xs,
        AppSpacing.lg,
        AppSpacing.xs,
        AppSpacing.sm,
      ),
      child: Text(
        text.toUpperCase(),
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: AppColors.textSecondary, letterSpacing: 1.5),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.outline),
      ),
      child: child,
    );
  }
}

/// Two-by-two grid of tiles.
class _Grid extends StatelessWidget {
  const _Grid({required this.tiles});

  final List<_Tile> tiles;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var row = 0; row < tiles.length; row += 2) ...[
          if (row > 0) const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(child: tiles[row]),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: row + 1 < tiles.length
                    ? tiles[row + 1]
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      label: '$label: $value',
      excludeSemantics: true,
      child: _Panel(
        child: Column(
          children: [
            Icon(icon, color: AppColors.accent),
            const SizedBox(height: AppSpacing.xs),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: textTheme.titleLarge?.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            Text(
              label,
              style: textTheme.labelMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeBestRow extends StatelessWidget {
  const _ModeBestRow({required this.mode, required this.best});

  final GameMode mode;
  final int best;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs + 2),
      child: Row(
        children: [
          Icon(mode.icon, color: mode.color, size: 22),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              mode.label,
              style: textTheme.titleMedium?.copyWith(
                color: AppColors.textPrimary,
              ),
            ),
          ),
          Text(
            best > 0 ? '$best' : '–',
            key: Key('stats_best_${mode.name}'),
            style: textTheme.titleMedium?.copyWith(
              color: AppColors.highlight,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.category, required this.tally});

  final QuestionCategory category;
  final CategoryTally tally;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final fraction = tally.answered == 0 ? 0.0 : tally.correct / tally.answered;
    final percent = tally.answered == 0 ? '–' : '${(fraction * 100).round()}%';
    return Semantics(
      label:
          '${category.label}: ${tally.correct} of ${tally.answered} '
          'correct',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs + 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    category.label,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleSmall?.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                Text(
                  '${tally.correct}/${tally.answered}  ',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                Text(
                  percent,
                  key: Key('stats_category_${category.name}'),
                  style: textTheme.titleSmall?.copyWith(
                    color: AppColors.accent,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: fraction,
                minHeight: 6,
                backgroundColor: AppColors.surfaceHigh,
                color: AppColors.accent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
