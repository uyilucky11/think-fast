import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/gradient_background.dart';
import '../../account/application/account_controller.dart';
import '../../account/application/online_services.dart';
import '../../game/domain/game_mode.dart';
import '../../game/presentation/mode_style.dart';
import '../../progress/application/progress_controller.dart';
import '../application/score_submitter.dart';
import '../domain/leaderboard.dart';

/// One board's top scores plus the player's own entry. Re-fetched every
/// time the board is opened (and on pull-to-refresh).
final leaderboardPageProvider = FutureProvider.autoDispose
    .family<LeaderboardPage, String>((ref, boardId) {
      final repository = ref.watch(leaderboardRepositoryProvider);
      if (repository == null) {
        throw StateError('Leaderboards are not available in this build.');
      }
      final uid = ref.watch(currentUserProvider.select((user) => user?.uid));
      return repository.load(boardId, uid: uid);
    });

/// Top scores per mode: all-time for the free-play modes and today's board
/// for the daily challenge.
class LeaderboardScreen extends ConsumerWidget {
  const LeaderboardScreen({super.key});

  static const List<GameMode> tabs = [
    GameMode.classic,
    GameMode.timeAttack,
    GameMode.survival,
    GameMode.daily,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final available = ref.watch(leaderboardRepositoryProvider) != null;
    final user = ref.watch(currentUserProvider);
    final today = ref.watch(clockProvider)();

    final Widget body;
    if (!available) {
      body = const _Message(
        key: Key('leaderboard_unavailable'),
        icon: Icons.cloud_off_rounded,
        title: 'Leaderboards are offline',
        text:
            'This version of the game has no online features. Everything '
            'else works as normal.',
      );
    } else if (user == null) {
      body = _Message(
        key: const Key('leaderboard_signed_out'),
        icon: Icons.wifi_off_rounded,
        title: 'Not connected',
        text:
            ref.watch(accountControllerProvider).error ??
            'Connect to the internet to see the leaderboards.',
        actionLabel: 'Try again',
        onAction: () => unawaited(ref.read(onlineServicesProvider).refresh()),
      );
    } else {
      body = TabBarView(
        children: [
          for (final mode in tabs)
            _BoardView(
              boardId: LeaderboardBoards.forGame(mode, today),
              myUid: user.uid,
              isDaily: mode == GameMode.daily,
            ),
        ],
      );
    }

    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Leaderboard'),
          backgroundColor: AppColors.background,
          leading: BackButton(
            onPressed: () =>
                context.canPop() ? context.pop() : context.go(AppRoutes.home),
          ),
          bottom: available && user != null
              ? TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [
                    for (final mode in tabs)
                      Tab(
                        key: Key('leaderboard_tab_${mode.name}'),
                        icon: Icon(mode.icon, color: mode.color, size: 20),
                        text: mode == GameMode.daily ? 'Today' : mode.label,
                      ),
                  ],
                )
              : null,
        ),
        body: GradientBackground(
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSpacing.maxContentWidth,
                ),
                child: body,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BoardView extends ConsumerWidget {
  const _BoardView({
    required this.boardId,
    required this.myUid,
    required this.isDaily,
  });

  final String boardId;
  final String myUid;
  final bool isDaily;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(leaderboardPageProvider(boardId));
    Future<void> reload() =>
        ref.refresh(leaderboardPageProvider(boardId).future);

    return switch (page) {
      AsyncData(:final value) => _BoardList(
        page: value,
        myUid: myUid,
        isDaily: isDaily,
        onRefresh: reload,
      ),
      AsyncError() => _Message(
        key: const Key('leaderboard_error'),
        icon: Icons.error_outline_rounded,
        title: "Couldn't load the leaderboard",
        text: 'Check your internet connection and try again.',
        actionLabel: 'Retry',
        onAction: () => unawaited(reload()),
      ),
      _ => const Center(
        child: CircularProgressIndicator(key: Key('leaderboard_loading')),
      ),
    };
  }
}

class _BoardList extends StatelessWidget {
  const _BoardList({
    required this.page,
    required this.myUid,
    required this.isDaily,
    required this.onRefresh,
  });

  final LeaderboardPage page;
  final String myUid;
  final bool isDaily;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final mine = page.mine;
    final mineListed = page.entries.any((entry) => entry.uid == myUid);

    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: onRefresh,
            child: page.entries.isEmpty
                ? ListView(
                    // Scrollable so pull-to-refresh still works.
                    children: [
                      _Message(
                        key: const Key('leaderboard_empty'),
                        icon: Icons.emoji_events_outlined,
                        title: 'No scores yet',
                        text: isDaily
                            ? "Be the first on today's board!"
                            : 'Play a game to set the first score.',
                      ),
                    ],
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    itemCount: page.entries.length,
                    itemBuilder: (context, index) {
                      final entry = page.entries[index];
                      return _EntryRow(
                        entry: entry,
                        isMine: entry.uid == myUid,
                      );
                    },
                  ),
          ),
        ),
        if (mine != null && !mineListed)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              0,
              AppSpacing.md,
              AppSpacing.md,
            ),
            child: _EntryRow(
              key: const Key('leaderboard_my_rank'),
              entry: mine,
              isMine: true,
            ),
          ),
      ],
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry, required this.isMine, super.key});

  final LeaderboardEntry entry;
  final bool isMine;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final medal = switch (entry.rank) {
      1 => AppColors.highlight,
      2 => const Color(0xFFC0C6E8),
      3 => const Color(0xFFD08A4E),
      _ => null,
    };

    return Container(
      key: isMine ? const Key('leaderboard_row_mine') : null,
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm + 4,
      ),
      decoration: BoxDecoration(
        color: isMine ? AppColors.primary.withValues(alpha: 0.28) : null,
        border: Border.all(
          color: isMine ? AppColors.primary : AppColors.outline,
        ),
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Text(
              '#${entry.rank}',
              style: textTheme.titleMedium?.copyWith(
                color: medal ?? AppColors.textSecondary,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          Expanded(
            child: Text(
              isMine ? '${entry.name} (you)' : entry.name,
              overflow: TextOverflow.ellipsis,
              style: textTheme.titleMedium,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            '${entry.score}',
            style: textTheme.titleMedium?.copyWith(
              color: AppColors.accent,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.text,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  final IconData icon;
  final String title;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: AppColors.textSecondary),
            const SizedBox(height: AppSpacing.md),
            Text(
              title,
              style: textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              text,
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            if (actionLabel != null) ...[
              const SizedBox(height: AppSpacing.lg),
              FilledButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}
