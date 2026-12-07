import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/constants/app_info.dart';
import '../core/theme/app_theme.dart';
import '../features/account/application/online_services.dart';
import '../features/leaderboard/application/score_submitter.dart';
import '../features/monetization/application/ads_controller.dart';
import '../features/monetization/application/purchase_controller.dart';
import '../features/progress/application/progress_sync.dart';
import '../features/shop/application/wallet_controller.dart';
import 'router.dart';

/// Root widget. Expects to be placed inside a [ProviderScope].
class ThinkFastApp extends ConsumerStatefulWidget {
  const ThinkFastApp({super.key});

  @override
  ConsumerState<ThinkFastApp> createState() => _ThinkFastAppState();
}

class _ThinkFastAppState extends ConsumerState<ThinkFastApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(onlineServicesProvider).start());
    // Purchases first so a Remove Ads owner never gets an ad preloaded.
    unawaited(
      ref
          .read(purchaseControllerProvider.notifier)
          .start()
          .whenComplete(() => ref.read(adsControllerProvider.notifier).start()),
    );
    _lifecycle = AppLifecycleListener(
      onResume: () {
        unawaited(ref.read(onlineServicesProvider).refresh());
        unawaited(ref.read(walletControllerProvider.notifier).refresh());
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Keep the background services alive for the whole session (they react
    // to sign-ins) without rebuilding the app when their status changes.
    ref
      ..listen(progressSyncProvider, (_, _) {})
      ..listen(scoreSubmitterProvider, (_, _) {})
      ..listen(purchaseControllerProvider, (_, _) {})
      ..listen(walletControllerProvider, (_, _) {})
      ..listen(adsControllerProvider, (_, _) {});
    return MaterialApp.router(
      title: AppInfo.name,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.dark,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
