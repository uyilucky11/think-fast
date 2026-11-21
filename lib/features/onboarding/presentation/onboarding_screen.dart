import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/game_button.dart';
import '../../../core/widgets/gradient_background.dart';
import '../data/onboarding_repository.dart';

class _Page {
  const _Page({
    required this.icon,
    required this.color,
    required this.title,
    required this.points,
  });

  final IconData icon;
  final Color color;
  final String title;
  final List<String> points;
}

const _pages = [
  _Page(
    icon: Icons.bolt_rounded,
    color: AppColors.accent,
    title: 'Think fast',
    points: [
      'Maths, logic, trick questions and general knowledge.',
      'Tap the right answer before the timer runs out.',
      'Questions get harder the longer you last.',
    ],
  ),
  _Page(
    icon: Icons.local_fire_department_rounded,
    color: AppColors.highlight,
    title: 'Score big',
    points: [
      'Faster answers earn more points.',
      'Answer 3 in a row for x1.5, 6 for x2, 10 for x3.',
      'A wrong answer or running out of time costs a life.',
    ],
  ),
  _Page(
    icon: Icons.emoji_events_rounded,
    color: AppColors.success,
    title: 'Pick your challenge',
    points: [
      'Classic, Time Attack and Survival, each with its own best score.',
      'A new Daily Challenge every day, the same for everyone.',
      'Earn XP every game and level up.',
    ],
  ),
];

/// First-launch intro. Also reachable from Settings ("How to play").
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  static int get pageCount => _pages.length;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final PageController _controller = PageController();
  int _page = 0;

  bool get _isLast => _page == _pages.length - 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _finish() {
    ref.read(onboardingRepositoryProvider).markDone();
    // Replayed from Settings: go back there. First launch: go home.
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.home);
    }
  }

  void _next() {
    if (_isLast) {
      _finish();
      return;
    }
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      _controller.jumpToPage(_page + 1);
    } else {
      _controller.nextPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: GradientBackground(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSpacing.maxContentWidth,
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                      child: AnimatedOpacity(
                        opacity: _isLast ? 0 : 1,
                        duration: const Duration(milliseconds: 200),
                        child: TextButton(
                          key: const Key('onboarding_skip'),
                          onPressed: _isLast ? null : _finish,
                          child: const Text('Skip'),
                        ),
                      ),
                    ),
                    Expanded(
                      child: PageView.builder(
                        controller: _controller,
                        itemCount: _pages.length,
                        onPageChanged: (page) => setState(() => _page = page),
                        itemBuilder: (context, index) =>
                            _PageView(page: _pages[index]),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _Dots(count: _pages.length, current: _page),
                    const SizedBox(height: AppSpacing.lg),
                    GameButton(
                      key: const Key('onboarding_next'),
                      label: _isLast ? "LET'S PLAY" : 'NEXT',
                      icon: _isLast
                          ? Icons.play_arrow_rounded
                          : Icons.arrow_forward_rounded,
                      onPressed: _next,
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

class _PageView extends StatelessWidget {
  const _PageView({required this.page});

  final _Page page;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 112,
                height: 112,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: page.color.withValues(alpha: 0.15),
                  boxShadow: [
                    BoxShadow(
                      color: page.color.withValues(alpha: 0.35),
                      blurRadius: 40,
                    ),
                  ],
                ),
                child: Icon(page.icon, size: 60, color: page.color),
              ),
              const SizedBox(height: AppSpacing.xl),
              Text(
                page.title,
                textAlign: TextAlign.center,
                style: textTheme.headlineMedium?.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              for (final point in page.points)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          Icons.check_circle_rounded,
                          size: 20,
                          color: page.color,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          point,
                          style: textTheme.bodyLarge?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.current});

  final int count;
  final int current;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Page ${current + 1} of $count',
      excludeSemantics: true,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.symmetric(horizontal: 4),
              width: i == current ? 24 : 8,
              height: 8,
              decoration: BoxDecoration(
                color: i == current ? AppColors.accent : AppColors.outline,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
        ],
      ),
    );
  }
}
