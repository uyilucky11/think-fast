import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../core/constants/app_info.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/gradient_background.dart';
import '../../account/application/account_controller.dart';
import '../../account/application/online_services.dart';
import '../../account/domain/app_user.dart';
import '../../account/domain/auth_repository.dart';
import '../../monetization/application/ads_controller.dart';
import '../../monetization/application/purchase_controller.dart';
import '../../progress/application/progress_controller.dart';
import '../../progress/application/progress_sync.dart';
import '../application/settings_controller.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsControllerProvider);
    final controller = ref.read(settingsControllerProvider.notifier);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('Settings'),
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
                  const _SectionLabel('Account'),
                  const _AccountCard(),
                  const SizedBox(height: AppSpacing.lg),
                  if (ref.watch(monetizationEnabledProvider)) ...[
                    const _SectionLabel('Ads'),
                    const _AdsCard(),
                    const SizedBox(height: AppSpacing.lg),
                  ],
                  const _SectionLabel('Gameplay'),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        SwitchListTile(
                          key: const Key('settings_sound_switch'),
                          secondary: const Icon(Icons.volume_up_rounded),
                          title: const Text('Sound effects'),
                          value: settings.soundEnabled,
                          onChanged: controller.setSoundEnabled,
                        ),
                        const Divider(),
                        SwitchListTile(
                          key: const Key('settings_haptics_switch'),
                          secondary: const Icon(Icons.vibration_rounded),
                          title: const Text('Vibration'),
                          subtitle: const Text('Haptic feedback on taps'),
                          value: settings.hapticsEnabled,
                          onChanged: controller.setHapticsEnabled,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  const _SectionLabel('Help'),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      key: const Key('settings_how_to_play'),
                      leading: const Icon(Icons.help_outline_rounded),
                      title: const Text('How to play'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => context.push(AppRoutes.onboarding),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  const _SectionLabel('Data'),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      key: const Key('settings_reset_progress'),
                      leading: const Icon(
                        Icons.delete_forever_rounded,
                        color: AppColors.error,
                      ),
                      title: const Text('Reset progress'),
                      subtitle: const Text(
                        'Best scores, XP, levels, stats and daily streak',
                      ),
                      onTap: () => _confirmReset(context, ref),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  const _SectionLabel('About'),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      key: const Key('settings_privacy_policy'),
                      leading: const Icon(Icons.policy_outlined),
                      title: const Text('Privacy policy'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => context.push(AppRoutes.privacy),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.bolt_rounded),
                      title: const Text(AppInfo.name),
                      subtitle: Text(
                        AppInfo.tagline,
                        style: textTheme.bodySmall,
                      ),
                      trailing: Text(
                        'v${AppInfo.version}',
                        style: textTheme.bodyMedium,
                      ),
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

Future<void> _confirmReset(BuildContext context, WidgetRef ref) async {
  final signedIn = ref.read(currentUserProvider) != null;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Reset all progress?'),
      content: Text(
        'This permanently deletes your best scores, XP and level, stats and '
        'daily streak ${signedIn ? 'on this device and in your cloud save' : 'on this device'}. '
        "It cannot be undone. Today's daily challenge stays completed. "
        'Scores already on the leaderboards stay there.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const Key('settings_reset_confirm'),
          style: TextButton.styleFrom(foregroundColor: AppColors.error),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Reset'),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  await ref.read(progressControllerProvider.notifier).reset();
  // The reset outranks the cloud copy (see ProgressMerge), so this replaces
  // it instead of restoring the old records.
  unawaited(ref.read(progressSyncProvider.notifier).sync());
  if (context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Progress reset')));
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(
        left: AppSpacing.xs,
        bottom: AppSpacing.sm,
      ),
      child: Text(
        text.toUpperCase(),
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(letterSpacing: 1.5, fontWeight: FontWeight.w800),
      ),
    );
  }
}

/// Who is playing, Google sign-in / sign-out and cloud-save status.
class _AccountCard extends ConsumerWidget {
  const _AccountCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final available = ref.watch(authRepositoryProvider).isAvailable;
    if (!available) {
      return const Card(
        child: ListTile(
          key: Key('settings_account_offline'),
          leading: Icon(Icons.cloud_off_rounded),
          title: Text('Playing offline'),
          subtitle: Text(
            'Accounts, cloud save and leaderboards are not available in '
            'this version of the game.',
          ),
        ),
      );
    }

    final user = ref.watch(currentUserProvider);
    final account = ref.watch(accountControllerProvider);
    final sync = ref.watch(progressSyncProvider);

    final appleAvailable = ref
        .watch(authRepositoryProvider)
        .supportsAppleSignIn;
    final Widget header;
    final List<Widget> actions;
    if (user == null) {
      header = const ListTile(
        key: Key('settings_account_connecting'),
        leading: Icon(Icons.wifi_off_rounded),
        title: Text('Not connected'),
        subtitle: Text(
          'Connect to the internet for cloud save and leaderboards.',
        ),
      );
      actions = [
        OutlinedButton(
          key: const Key('settings_account_retry'),
          onPressed: account.busy
              ? null
              : () => unawaited(ref.read(onlineServicesProvider).refresh()),
          child: const Text('Try again'),
        ),
      ];
    } else if (user.isAnonymous) {
      header = ListTile(
        key: const Key('settings_account_guest'),
        leading: const Icon(Icons.person_outline_rounded),
        title: Text('Guest player (${user.publicName})'),
        subtitle: const Text(
          'Sign in to keep your progress safe across devices and show '
          'your name on the leaderboards.',
        ),
      );
      actions = [
        // Apple's button comes first where it is offered (App Store
        // guideline 4.8 asks for it to be at least as prominent).
        if (appleAvailable) ...[
          FilledButton.icon(
            key: const Key('settings_apple_sign_in'),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: Colors.black,
            ),
            icon: const Icon(Icons.apple),
            label: const Text('Sign in with Apple'),
            onPressed: account.busy
                ? null
                : () => _signIn(context, ref, apple: true),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        FilledButton.icon(
          key: const Key('settings_google_sign_in'),
          icon: const Icon(Icons.login_rounded),
          label: const Text('Sign in with Google'),
          onPressed: account.busy ? null : () => _signIn(context, ref),
        ),
      ];
    } else {
      final via = user.method == SignInMethod.apple ? 'Apple' : 'Google';
      header = ListTile(
        key: Key('settings_account_${user.method.name}'),
        leading: Icon(
          user.method == SignInMethod.apple
              ? Icons.apple
              : Icons.account_circle_rounded,
        ),
        title: Text(user.publicName),
        subtitle: Text(
          user.email != null ? '${user.email} · $via' : 'Signed in with $via',
        ),
      );
      actions = [
        OutlinedButton.icon(
          key: const Key('settings_sign_out'),
          icon: const Icon(Icons.logout_rounded),
          label: const Text('Sign out'),
          onPressed: account.busy
              ? null
              : () => unawaited(
                  ref.read(accountControllerProvider.notifier).signOut(),
                ),
        ),
      ];
    }

    final syncText = switch (sync.phase) {
      SyncPhase.syncing => 'Cloud save: saving…',
      SyncPhase.synced => 'Cloud save: up to date',
      SyncPhase.failed => 'Cloud save: ${sync.error ?? 'failed'} Will retry.',
      SyncPhase.signedOut || SyncPhase.unavailable => null,
    };

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              0,
              AppSpacing.md,
              AppSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (account.busy)
                  const Padding(
                    padding: EdgeInsets.only(bottom: AppSpacing.sm),
                    child: LinearProgressIndicator(),
                  ),
                ...actions,
                if (account.error != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    account.error!,
                    key: const Key('settings_account_error'),
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.error,
                    ),
                  ),
                ],
                if (syncText != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    syncText,
                    key: const Key('settings_sync_status'),
                    style: textTheme.bodySmall,
                  ),
                ],
                if (user != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      key: const Key('settings_delete_account'),
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.error,
                        padding: EdgeInsets.zero,
                      ),
                      onPressed: account.busy
                          ? null
                          : () => _confirmDelete(context, ref),
                      child: const Text('Delete account'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete your account?'),
        content: const Text(
          'This permanently deletes your account, your cloud save and your '
          'scores on the leaderboards. It cannot be undone. Progress stored '
          'on this device stays (use Reset progress to clear it too).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const Key('settings_delete_account_confirm'),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final deleted = await ref
        .read(accountControllerProvider.notifier)
        .deleteAccount();
    if (deleted && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Account deleted')));
    }
  }

  Future<void> _signIn(
    BuildContext context,
    WidgetRef ref, {
    bool apple = false,
  }) async {
    final controller = ref.read(accountControllerProvider.notifier);
    final outcome = await (apple
        ? controller.signInWithApple()
        : controller.signInWithGoogle());
    if (outcome == null || !context.mounted) return;
    final message = switch (outcome) {
      SignInOutcome.linked => 'Signed in. Your progress is kept.',
      SignInOutcome.switchedAccount =>
        'Signed in. Progress on this device was merged into your account.',
      SignInOutcome.cancelled => null,
    };
    if (message != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }
}

/// Remove Ads purchase, restore, and the ad privacy choices.
class _AdsCard extends ConsumerWidget {
  const _AdsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final purchase = ref.watch(purchaseControllerProvider);
    final privacy = ref.watch(
      adsControllerProvider.select((a) => a.privacyOptionsRequired),
    );
    final controller = ref.read(purchaseControllerProvider.notifier);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (purchase.removeAds)
            const ListTile(
              key: Key('settings_ads_removed'),
              leading: Icon(Icons.verified_rounded, color: AppColors.success),
              title: Text('Ads removed'),
              subtitle: Text('Thank you for supporting THINK FAST!'),
            )
          else
            ListTile(
              leading: const Icon(Icons.block_rounded),
              title: const Text('Remove ads'),
              subtitle: Text(
                purchase.storeAvailable
                    ? 'One-time purchase. No more ads between games. '
                          'Double XP videos stay available if you want them.'
                    : 'The store is not available right now.',
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              0,
              AppSpacing.md,
              AppSpacing.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (purchase.busy)
                  const Padding(
                    padding: EdgeInsets.only(bottom: AppSpacing.sm),
                    child: LinearProgressIndicator(),
                  ),
                if (!purchase.removeAds)
                  FilledButton(
                    key: const Key('settings_remove_ads'),
                    onPressed: purchase.busy || purchase.price == null
                        ? null
                        : () => unawaited(controller.buyRemoveAds()),
                    child: Text(
                      purchase.price == null
                          ? 'Remove ads'
                          : 'Remove ads for ${purchase.price}',
                    ),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    key: const Key('settings_restore_purchases'),
                    onPressed: purchase.busy
                        ? null
                        : () => unawaited(controller.restore()),
                    child: const Text('Restore purchases'),
                  ),
                ),
                if (purchase.message != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Text(
                      purchase.message!,
                      key: const Key('settings_purchase_message'),
                      style: textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
          if (privacy) ...[
            const Divider(),
            ListTile(
              key: const Key('settings_privacy_options'),
              leading: const Icon(Icons.privacy_tip_outlined),
              title: const Text('Ad privacy choices'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => unawaited(
                ref.read(adsControllerProvider.notifier).showPrivacyOptions(),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
