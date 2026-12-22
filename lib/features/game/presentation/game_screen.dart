import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../core/audio/game_feedback.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/game_button.dart';
import '../../../core/widgets/gradient_background.dart';
import '../../questions/domain/question.dart';
import '../../shop/application/wallet_controller.dart';
import '../../shop/domain/power_up.dart';
import '../application/game_controller.dart';
import '../domain/game_mode.dart';
import '../domain/game_state.dart';
import 'widgets/answer_option.dart';
import 'widgets/game_hud.dart';
import 'widgets/last_chance_overlay.dart';
import 'widgets/power_up_bar.dart';
import 'widgets/timer_bar.dart';

/// The in-game screen: question, countdown, answers, lives and score.
class GameScreen extends ConsumerStatefulWidget {
  const GameScreen({required this.mode, super.key});

  final GameMode mode;

  /// Each "3", "2", "1" of the pre-game countdown.
  static const Duration introStep = Duration(milliseconds: 700);

  /// How long "GO!" stays up.
  static const Duration introGo = Duration(milliseconds: 500);

  /// The whole countdown, after which the first question appears.
  static Duration get introDuration => introStep * 3 + introGo;

  @override
  ConsumerState<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends ConsumerState<GameScreen>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  late final AppLifecycleListener _lifecycle;
  Duration _lastTick = Duration.zero;

  /// Time spent in the 3-2-1-GO countdown; the game clock only starts after.
  Duration _introElapsed = Duration.zero;
  int _announcedIntroStage = -1;

  GameMode get _mode => widget.mode;

  bool get _introDone => _introElapsed >= GameScreen.introDuration;

  /// 0, 1, 2 = "3", "2", "1"; 3 = "GO!".
  int get _introStage => min(
    3,
    _introElapsed.inMicroseconds ~/ GameScreen.introStep.inMicroseconds,
  );

  GameFeedback get _feedback => ref.read(gameFeedbackProvider);

  GameController get _controller =>
      ref.read(gameControllerProvider(_mode).notifier);

  @override
  void initState() {
    super.initState();
    _ticker.start();
    // Never let the clock run while the player is away.
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed) _controller.pause();
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _ticker.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final delta = elapsed - _lastTick;
    _lastTick = elapsed;
    final provider = gameControllerProvider(_mode);

    if (!_introDone) {
      if (ref.read(provider).paused) return;
      // Same stall protection as the game clock.
      const maxStep = Duration(milliseconds: 100);
      setState(() => _introElapsed += delta > maxStep ? maxStep : delta);
      _announceIntro();
      return;
    }

    final before = ref.read(provider);
    _controller.tick(delta);
    final after = ref.read(provider);
    // A tick each second for the last three seconds.
    if (before.phase == GamePhase.answering &&
        after.phase == GamePhase.answering &&
        !after.paused) {
      final secondsBefore = _shownSeconds(before.remaining);
      final secondsAfter = _shownSeconds(after.remaining);
      if (secondsAfter < secondsBefore && secondsAfter <= 3) {
        _feedback.emit(FeedbackEvent.tick);
      }
    }
  }

  static int _shownSeconds(Duration remaining) =>
      (remaining.inMilliseconds / 1000).ceil();

  void _announceIntro() {
    final stage = _introStage;
    if (stage == _announcedIntroStage) return;
    _announcedIntroStage = stage;
    _feedback.emit(stage < 3 ? FeedbackEvent.countdown : FeedbackEvent.go);
  }

  void _onOutcome(AnswerOutcome outcome) {
    final streak = ref.read(gameControllerProvider(_mode)).streak;
    _feedback.emit(switch (outcome) {
      AnswerOutcome.correct =>
        _isComboTier(streak) ? FeedbackEvent.combo : FeedbackEvent.correct,
      AnswerOutcome.wrong => FeedbackEvent.wrong,
      AnswerOutcome.timeout => FeedbackEvent.timeout,
      AnswerOutcome.skipped => FeedbackEvent.tap,
    });
  }

  void _usePowerUp(PowerUp powerUp) {
    if (_controller.usePowerUp(powerUp)) _feedback.emit(FeedbackEvent.tap);
  }

  /// Out of a power-up mid-game: pause and open the shop.
  void _openShop() {
    _controller.pause();
    context.push(AppRoutes.shop);
  }

  Future<void> _buyAndRevive() async {
    final bought = await ref
        .read(walletControllerProvider.notifier)
        .buy(PowerUp.revive);
    if (!mounted) return;
    if (bought) {
      _controller.revive();
    } else {
      final message = ref.read(walletControllerProvider).message;
      if (message != null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(message)));
      }
    }
  }

  /// Streaks at which the combo multiplier steps up.
  static bool _isComboTier(int streak) =>
      streak == 3 || streak == 6 || streak == 10;

  void _quit() {
    if (_mode == GameMode.daily) {
      // The daily attempt counts once started: quitting ends and records it,
      // and the result listener below opens the results screen.
      _controller.endNow();
    } else {
      context.go(AppRoutes.home);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(gameControllerProvider(_mode).select((s) => s.lastOutcome), (
      previous,
      next,
    ) {
      if (next != null && previous == null) _onOutcome(next);
    });
    ref.listen(gameControllerProvider(_mode).select((s) => s.result), (
      _,
      result,
    ) {
      if (result != null) {
        _ticker.stop();
        context.go(AppRoutes.results, extra: result);
      }
    });

    // Everything except the clock, so the screen only rebuilds when
    // something visible changes; the timer bar listens separately.
    final view = ref.watch(
      gameControllerProvider(_mode).select(
        (s) => (
          totalQuestions: s.totalQuestions,
          phase: s.phase,
          question: s.question,
          questionNumber: s.questionNumber,
          lives: s.lives,
          maxLives: s.maxLives,
          score: s.score,
          streak: s.streak,
          paused: s.paused,
          selectedIndex: s.selectedIndex,
          outcome: s.lastOutcome,
          points: s.lastPoints,
          timeChange: s.lastTimeChange,
          hiddenOptions: s.hiddenOptions,
          questionPowerUps: s.questionPowerUps,
          outOfTime: s.maxLives == null,
        ),
      ),
    );
    final wallet = ref.watch(walletControllerProvider);
    final resolved = view.phase != GamePhase.answering;
    final intro = _introDone
        ? null
        : (_introStage < 3 ? '${3 - _introStage}' : 'GO!');

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _controller.pause();
      },
      child: Scaffold(
        body: GradientBackground(
          child: Stack(
            children: [
              SafeArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppSpacing.maxContentWidth,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.sm,
                        AppSpacing.md,
                        AppSpacing.md,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          GameHud(
                            lives: view.lives,
                            maxLives: view.maxLives,
                            score: view.score,
                            onPause: _controller.pause,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          GameInfoRow(
                            questionNumber: view.questionNumber,
                            totalQuestions: view.totalQuestions,
                            categoryLabel: view.question.category.label,
                            streak: view.streak,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          _LiveTimerBar(mode: _mode),
                          const SizedBox(height: AppSpacing.md),
                          Expanded(
                            child: _QuestionCard(
                              introLabel: intro,
                              question: view.question,
                              outcome: resolved ? view.outcome : null,
                              points: view.points,
                              timeChange: view.timeChange,
                              onContinue: _controller.continueNow,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          PowerUpBar(
                            counts: wallet.wallet.items,
                            enabled: {
                              if (intro == null)
                                for (final p in PowerUp.inQuestion)
                                  if (_controller.canUse(p)) p,
                            },
                            onUse: _usePowerUp,
                            onGetMore: resolved || intro != null
                                ? null
                                : _openShop,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          for (var i = 0; i < view.question.options.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppSpacing.sm,
                              ),
                              // A 50/50 fades two wrong answers out.
                              child: AnimatedOpacity(
                                duration: const Duration(milliseconds: 250),
                                opacity: view.hiddenOptions.contains(i)
                                    ? 0.15
                                    : 1,
                                child: AnswerOption(
                                  // Fresh widgets per question so the previous
                                  // answer's colours never fade into the next.
                                  key: ValueKey('${view.question.id}#$i'),
                                  index: i,
                                  // Hidden until the countdown ends, so nobody
                                  // gets a head start.
                                  text: intro == null
                                      ? view.question.options[i]
                                      : '',
                                  state: _optionState(
                                    index: i,
                                    resolved: resolved,
                                    correctIndex: view.question.correctIndex,
                                    selectedIndex: view.selectedIndex,
                                  ),
                                  onTap:
                                      resolved ||
                                          view.paused ||
                                          intro != null ||
                                          view.hiddenOptions.contains(i)
                                      ? null
                                      : () => _controller.answer(i),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (view.phase == GamePhase.lastChance && !view.paused)
                LastChanceOverlay(
                  outOfTime: view.outOfTime,
                  owned: wallet.wallet.count(PowerUp.revive),
                  coins: wallet.wallet.coins,
                  busy: wallet.busy,
                  onRevive: () => _controller.revive(),
                  onBuyAndRevive: _buyAndRevive,
                  onDecline: _controller.declineRevive,
                ),
              if (view.paused)
                _PauseOverlay(
                  mode: _mode,
                  onResume: _controller.resume,
                  onQuit: _quit,
                ),
            ],
          ),
        ),
      ),
    );
  }

  static AnswerOptionState _optionState({
    required int index,
    required bool resolved,
    required int correctIndex,
    required int? selectedIndex,
  }) {
    if (!resolved) return AnswerOptionState.idle;
    if (index == correctIndex) return AnswerOptionState.correct;
    if (index == selectedIndex) return AnswerOptionState.wrong;
    return AnswerOptionState.dimmed;
  }
}

/// Rebuilds every frame while the clock runs, isolated from the rest.
class _LiveTimerBar extends ConsumerWidget {
  const _LiveTimerBar({required this.mode});

  final GameMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (fraction, remaining, running, frozen) = ref.watch(
      gameControllerProvider(mode).select(
        (s) => (
          s.timeFraction,
          s.remaining,
          s.phase == GamePhase.answering && !s.paused,
          s.isFrozen && s.phase == GamePhase.answering,
        ),
      ),
    );
    final bar = TimerBar(
      fraction: fraction,
      remaining: remaining,
      pulse: running && !frozen,
    );
    if (!frozen) return bar;
    // An icy tint and a snowflake while a time freeze holds the clock.
    return Stack(
      key: const Key('game_timer_frozen'),
      alignment: Alignment.centerLeft,
      children: [
        ColorFiltered(
          colorFilter: const ColorFilter.mode(
            Color(0xFF9BE7FF),
            BlendMode.modulate,
          ),
          child: bar,
        ),
        const Icon(Icons.ac_unit_rounded, size: 18, color: Colors.white),
      ],
    );
  }
}

class _QuestionCard extends StatelessWidget {
  const _QuestionCard({
    required this.introLabel,
    required this.question,
    required this.outcome,
    required this.points,
    required this.timeChange,
    required this.onContinue,
  });

  /// "3", "2", "1" or "GO!" during the countdown; null afterwards.
  final String? introLabel;
  final Question question;

  /// Null while the question is still open.
  final AnswerOutcome? outcome;
  final int points;
  final Duration timeChange;
  final VoidCallback onContinue;

  /// Shorter prompts (sums) get bigger type.
  static double fontSizeFor(String prompt) {
    if (prompt.length <= 18) return 36;
    if (prompt.length <= 48) return 26;
    if (prompt.length <= 90) return 21;
    return 18;
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final outcome = this.outcome;

    final card = AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        border: Border.all(
          color: switch (outcome) {
            null => AppColors.outline,
            AnswerOutcome.correct => AppColors.success,
            AnswerOutcome.wrong || AnswerOutcome.timeout => AppColors.error,
            AnswerOutcome.skipped => AppColors.accent,
          },
          width: 2,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              // Never negative, even in a very short window.
              minHeight: max(0, constraints.maxHeight - AppSpacing.lg * 2),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween<double>(
                        begin: 0.92,
                        end: 1,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: introLabel != null
                      ? Text(
                          introLabel!,
                          key: ValueKey('intro_$introLabel'),
                          textAlign: TextAlign.center,
                          style: textTheme.displayLarge?.copyWith(
                            color: introLabel == 'GO!'
                                ? AppColors.success
                                : AppColors.accent,
                            fontWeight: FontWeight.w900,
                          ),
                        )
                      : Text(
                          question.prompt,
                          key: ValueKey(question.id),
                          textAlign: TextAlign.center,
                          style: textTheme.headlineSmall?.copyWith(
                            color: AppColors.textPrimary,
                            fontSize: fontSizeFor(question.prompt),
                            fontWeight: FontWeight.w800,
                            height: 1.25,
                          ),
                        ),
                ),
                if (outcome != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  _FeedbackBanner(
                    outcome: outcome,
                    emojiSeed: question.id.hashCode,
                    points: points,
                    timeChange: timeChange,
                    explanation:
                        outcome == AnswerOutcome.wrong ||
                            outcome == AnswerOutcome.timeout
                        ? question.explanation
                        : null,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    if (outcome == null) return card;

    final missed =
        outcome == AnswerOutcome.wrong || outcome == AnswerOutcome.timeout;
    final animate = !MediaQuery.disableAnimationsOf(context);
    return GestureDetector(
      key: const Key('game_continue'),
      behavior: HitTestBehavior.opaque,
      onTap: onContinue,
      child: missed && animate
          ? TweenAnimationBuilder<double>(
              key: ValueKey('shake_${question.id}'),
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 420),
              builder: (context, t, child) => Transform.translate(
                // Three decaying side-to-side swings.
                offset: Offset(sin(t * pi * 6) * 10 * (1 - t), 0),
                child: child,
              ),
              child: card,
            )
          : card,
    );
  }
}

class _FeedbackBanner extends StatelessWidget {
  const _FeedbackBanner({
    required this.outcome,
    required this.emojiSeed,
    required this.points,
    required this.timeChange,
    required this.explanation,
  });

  final AnswerOutcome outcome;
  final int points;

  /// Picks which emoji of the set to show, so it varies between questions
  /// but stays the same while one answer is on screen.
  final int emojiSeed;

  static const List<String> happyEmojis = ['😄', '🤩', '😎', '🥳', '😁'];
  static const List<String> sadEmojis = ['😢', '😞', '😭', '😟', '🙁'];

  /// A happy face for a right answer, a sad one for a wrong answer or
  /// running out of time; none for a skip.
  static String? emojiFor(AnswerOutcome outcome, int seed) {
    final set = switch (outcome) {
      AnswerOutcome.correct => happyEmojis,
      AnswerOutcome.wrong || AnswerOutcome.timeout => sadEmojis,
      AnswerOutcome.skipped => null,
    };
    return set?[seed.abs() % set.length];
  }

  /// Change to a shared game clock (Time Attack); zero otherwise.
  final Duration timeChange;
  final String? explanation;

  static String formatTimeChange(Duration change) {
    final seconds = change.inMilliseconds / 1000;
    final text = seconds == seconds.roundToDouble()
        ? seconds.abs().toStringAsFixed(0)
        : seconds.abs().toStringAsFixed(1);
    return '${change.isNegative ? '−' : '+'}${text}s';
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final (title, color) = switch (outcome) {
      AnswerOutcome.correct => ('+$points', AppColors.success),
      AnswerOutcome.wrong => ('Wrong!', AppColors.error),
      AnswerOutcome.timeout => ("Time's up!", AppColors.error),
      AnswerOutcome.skipped => ('Skipped', AppColors.accent),
    };
    final emoji = emojiFor(outcome, emojiSeed);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutBack,
      builder: (context, value, child) => Transform.scale(
        scale: 0.8 + 0.2 * value,
        child: Opacity(opacity: value.clamp(0.0, 1.0), child: child),
      ),
      child: Column(
        children: [
          if (emoji != null)
            ExcludeSemantics(
              child: Text(
                emoji,
                key: const Key('game_feedback_emoji'),
                style: const TextStyle(fontSize: 48, height: 1.1),
              ),
            ),
          Text(
            title,
            key: const Key('game_feedback_title'),
            style: textTheme.headlineSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w900,
            ),
          ),
          if (timeChange != Duration.zero)
            Text(
              formatTimeChange(timeChange),
              key: const Key('game_time_change'),
              style: textTheme.titleMedium?.copyWith(
                color: timeChange.isNegative
                    ? AppColors.error
                    : AppColors.accent,
                fontWeight: FontWeight.w800,
              ),
            ),
          if (explanation != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              explanation!,
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Tap to continue',
            style: textTheme.labelSmall?.copyWith(
              color: AppColors.textDisabled,
            ),
          ),
        ],
      ),
    );
  }
}

class _PauseOverlay extends StatelessWidget {
  const _PauseOverlay({
    required this.mode,
    required this.onResume,
    required this.onQuit,
  });

  final GameMode mode;
  final VoidCallback onResume;
  final VoidCallback onQuit;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Positioned.fill(
      child: ColoredBox(
        key: const Key('game_pause_overlay'),
        // Opaque so pausing cannot be used to think about the
        // question without the clock running.
        color: AppColors.backgroundDeep,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(
                      Icons.pause_circle_filled_rounded,
                      size: 72,
                      color: AppColors.accent,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'PAUSED',
                      textAlign: TextAlign.center,
                      style: textTheme.headlineMedium?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 2,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    GameButton(
                      label: 'Resume',
                      icon: Icons.play_arrow_rounded,
                      onPressed: onResume,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    GameButton(
                      label: mode == GameMode.daily
                          ? 'End challenge'
                          : 'Quit game',
                      icon: Icons.close_rounded,
                      variant: GameButtonVariant.secondary,
                      onPressed: onQuit,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      mode == GameMode.daily
                          ? "Quitting ends today's challenge with your "
                                'current score. There is one attempt per day.'
                          : 'Quitting ends this game without saving the score.',
                      textAlign: TextAlign.center,
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
