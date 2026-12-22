import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../core/audio/game_feedback.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/balloon_burst.dart';
import '../../../core/widgets/confetti_burst.dart';
import '../../../core/widgets/game_button.dart';
import '../../../core/widgets/gradient_background.dart';
import '../../leaderboard/application/score_submitter.dart';
import '../../monetization/application/ads_controller.dart';
import '../../progress/presentation/level_bar.dart';
import '../domain/game_mode.dart';
import '../domain/game_state.dart';
import 'mode_style.dart';
import 'widgets/try_again_popup.dart';

/// End-of-game summary.
///
/// [result] is null if the route is opened without a finished game (e.g. a
/// deep link or a web reload); the screen then just offers a way home.
class ResultsScreen extends ConsumerStatefulWidget {
  const ResultsScreen({required this.result, super.key});

  final GameResult? result;

  /// Whether this result deserves a celebration (sound, confetti and
  /// balloons).
  static bool celebrates(GameResult result) =>
      (result.isNewBest && result.score > 0) || result.leveledUp;

  /// Whether the "Wanna try again?" mascot pops up. Not for the daily
  /// challenge, which has one attempt per day.
  static bool offersTryAgain(GameResult result) =>
      result.mode != GameMode.daily;

  /// How long after the screen opens the mascot pops up: long enough to
  /// see the score first (and the confetti, when there is some).
  static Duration tryAgainDelay(GameResult result) => celebrates(result)
      ? const Duration(milliseconds: 2500)
      : const Duration(milliseconds: 1500);

  @override
  ConsumerState<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends ConsumerState<ResultsScreen> {
  Timer? _tryAgainTimer;
  bool _showTryAgain = false;

  @override
  void initState() {
    super.initState();
    final result = widget.result;
    if (result != null && ResultsScreen.offersTryAgain(result)) {
      _tryAgainTimer = Timer(ResultsScreen.tryAgainDelay(result), () {
        if (mounted) setState(() => _showTryAgain = true);
      });
    }
    if (result != null) {
      // After the first frame, so the sound lines up with the screen.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref
            .read(gameFeedbackProvider)
            .emit(
              ResultsScreen.celebrates(result)
                  ? FeedbackEvent.celebrate
                  : FeedbackEvent.gameOver,
            );
      });
    }
  }

  @override
  void dispose() {
    _tryAgainTimer?.cancel();
    super.dispose();
  }

  void _closeTryAgain() => setState(() => _showTryAgain = false);

  @override
  Widget build(BuildContext context) {
    final result = widget.result;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        // Back closes the mascot first, then leaves.
        if (_showTryAgain) {
          _closeTryAgain();
        } else {
          unawaited(_leave(context, ref, AppRoutes.home));
        }
      },
      child: Scaffold(
        body: GradientBackground(
          child: Stack(
            children: [
              SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: AppSpacing.maxContentWidth,
                      ),
                      child: result == null
                          ? const _NoResult()
                          : _ResultBody(result: result),
                    ),
                  ),
                ),
              ),
              if (result != null && ResultsScreen.celebrates(result)) ...[
                const Positioned.fill(child: ConfettiBurst()),
                const Positioned.fill(child: BalloonBurst()),
              ],
              if (result != null && _showTryAgain)
                TryAgainPopup(
                  onPlayAgain: () {
                    _closeTryAgain();
                    unawaited(
                      _leave(context, ref, AppRoutes.game(result.mode)),
                    );
                  },
                  onDismiss: _closeTryAgain,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Leaves the results screen, first showing a between-game ad if one is due
/// (and waiting for it to close, so a new game never starts underneath it).
Future<void> _leave(BuildContext context, WidgetRef ref, String route) async {
  await ref.read(adsControllerProvider.notifier).maybeShowInterstitial();
  if (context.mounted) context.go(route);
}

class _ResultBody extends ConsumerWidget {
  const _ResultBody({required this.result});

  final GameResult result;

  static String formatSeconds(Duration d) =>
      '${(d.inMilliseconds / 1000).toStringAsFixed(1)}s';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final isDaily = result.mode == GameMode.daily;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(result.mode.icon, color: result.mode.color, size: 18),
            const SizedBox(width: AppSpacing.xs),
            Text(
              result.mode.label.toUpperCase(),
              key: const Key('results_mode'),
              style: textTheme.labelLarge?.copyWith(
                color: result.mode.color,
                letterSpacing: 1.5,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          isDaily ? 'CHALLENGE DONE' : 'GAME OVER',
          textAlign: TextAlign.center,
          style: textTheme.headlineMedium?.copyWith(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w900,
            letterSpacing: 2,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (result.isNewBest) ...[
          const Center(child: _NewBestBadge()),
          const SizedBox(height: AppSpacing.sm),
        ],
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: result.score.toDouble()),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (context, value, _) => ShaderMask(
            shaderCallback: (bounds) =>
                AppColors.accentGradient.createShader(bounds),
            child: Text(
              '${value.round()}',
              key: const Key('results_score'),
              textAlign: TextAlign.center,
              style: textTheme.displayMedium?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
        Text(
          'Best: ${result.bestScore}',
          key: const Key('results_best'),
          textAlign: TextAlign.center,
          style: textTheme.titleMedium?.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        const _SubmissionLine(),
        const SizedBox(height: AppSpacing.xl),
        Row(
          children: [
            Expanded(
              child: _StatTile(
                icon: Icons.check_circle_rounded,
                label: 'Correct',
                value: '${result.correctCount} / ${result.answeredCount}',
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: _StatTile(
                icon: Icons.track_changes_rounded,
                label: 'Accuracy',
                value: '${(result.accuracy * 100).round()}%',
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            Expanded(
              child: _StatTile(
                icon: Icons.local_fire_department_rounded,
                label: 'Best streak',
                value: '${result.bestStreak}',
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: _StatTile(
                icon: Icons.speed_rounded,
                label: 'Avg. time',
                value: formatSeconds(result.averageAnswerTime),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        _ProgressCard(result: result),
        _DoubleXpOffer(xp: result.xpGained),
        const SizedBox(height: AppSpacing.xl),
        if (!isDaily) ...[
          GameButton(
            label: 'PLAY AGAIN',
            icon: Icons.replay_rounded,
            onPressed: () =>
                unawaited(_leave(context, ref, AppRoutes.game(result.mode))),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        GameButton(
          label: 'Home',
          icon: Icons.home_rounded,
          variant: isDaily
              ? GameButtonVariant.primary
              : GameButtonVariant.secondary,
          onPressed: () => unawaited(_leave(context, ref, AppRoutes.home)),
        ),
      ],
    );
  }
}

/// XP earned, level progress and (for the daily challenge) the streak.
class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.result});

  final GameResult result;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final streak = result.dailyStreak;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '+${result.xpGained} XP',
                key: const Key('results_xp'),
                style: textTheme.titleLarge?.copyWith(
                  color: AppColors.accent,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const Spacer(),
              if (result.leveledUp)
                Container(
                  key: const Key('results_level_up'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xs,
                  ),
                  decoration: BoxDecoration(
                    gradient: AppColors.primaryGradient,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                  ),
                  child: Text(
                    'LEVEL UP!',
                    style: textTheme.labelLarge?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          LevelBar(totalXp: result.xpAfter),
          if (streak != null) ...[
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                const Icon(
                  Icons.local_fire_department_rounded,
                  color: AppColors.highlight,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Daily streak: $streak ${streak == 1 ? 'day' : 'days'}. '
                    'Come back tomorrow for a new challenge!',
                    key: const Key('results_daily_streak'),
                    style: textTheme.bodyMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _NewBestBadge extends StatelessWidget {
  const _NewBestBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('results_new_best'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: AppColors.highlight.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
        border: Border.all(color: AppColors.highlight),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.emoji_events_rounded,
            color: AppColors.highlight,
            size: 18,
          ),
          const SizedBox(width: AppSpacing.xs),
          Text(
            'NEW BEST!',
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: AppColors.highlight,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      label: '$label: $value',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          border: Border.all(color: AppColors.outline),
        ),
        child: Column(
          children: [
            Icon(icon, color: AppColors.accent),
            const SizedBox(height: AppSpacing.xs),
            Text(
              value,
              style: textTheme.titleLarge?.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w900,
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

class _NoResult extends StatelessWidget {
  const _NoResult();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'No game to show',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(color: AppColors.textPrimary),
        ),
        const SizedBox(height: AppSpacing.lg),
        GameButton(
          label: 'Home',
          icon: Icons.home_rounded,
          onPressed: () => context.go(AppRoutes.home),
        ),
      ],
    );
  }
}

/// Where this game's score stands on the online leaderboard. Shows nothing
/// in offline builds or for games that aren't submitted (score 0).
class _SubmissionLine extends ConsumerWidget {
  const _SubmissionLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(scoreSubmitterProvider);
    if (status == null) return const SizedBox.shrink();
    final (icon, text, color) = switch (status.phase) {
      SubmissionPhase.sending => (
        Icons.cloud_upload_rounded,
        'Sending to the leaderboard…',
        AppColors.textSecondary,
      ),
      SubmissionPhase.submitted => (
        Icons.emoji_events_rounded,
        status.rank != null
            ? 'Leaderboard rank #${status.rank}'
            : 'Score added to the leaderboard',
        AppColors.highlight,
      ),
      SubmissionPhase.queued => (
        Icons.cloud_queue_rounded,
        "Saved. It will reach the leaderboard when you're online.",
        AppColors.textSecondary,
      ),
      SubmissionPhase.rejected => (
        Icons.cloud_off_rounded,
        status.message ?? 'The leaderboard did not accept this score.',
        AppColors.error,
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              text,
              key: const Key('results_leaderboard_status'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// Optional rewarded ad: watch it to double this game's XP (once). Scores
/// and leaderboards are not affected.
class _DoubleXpOffer extends ConsumerStatefulWidget {
  const _DoubleXpOffer({required this.xp});

  final int xp;

  @override
  ConsumerState<_DoubleXpOffer> createState() => _DoubleXpOfferState();
}

class _DoubleXpOfferState extends ConsumerState<_DoubleXpOffer> {
  bool _busy = false;
  bool _claimed = false;

  Future<void> _watch() async {
    setState(() => _busy = true);
    final earned = await ref
        .read(adsControllerProvider.notifier)
        .watchForBonusXp(widget.xp);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _claimed = earned;
    });
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    if (_claimed) {
      return Padding(
        padding: const EdgeInsets.only(top: AppSpacing.md),
        child: Text(
          'XP doubled! +${widget.xp} bonus XP',
          key: const Key('results_double_xp_done'),
          textAlign: TextAlign.center,
          style: textTheme.titleMedium?.copyWith(
            color: AppColors.highlight,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
    }
    final ready = ref.watch(
      adsControllerProvider.select((a) => a.rewardedReady),
    );
    if (!ready || widget.xp <= 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: OutlinedButton.icon(
        key: const Key('results_double_xp'),
        icon: const Icon(Icons.ondemand_video_rounded),
        label: Text('Watch an ad: double XP (+${widget.xp})'),
        onPressed: _busy ? null : () => unawaited(_watch()),
      ),
    );
  }
}
