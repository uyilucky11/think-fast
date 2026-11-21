import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:think_fast/app/think_fast_app.dart';
import 'package:think_fast/core/constants/app_info.dart';
import 'package:think_fast/core/audio/sound_player.dart';
import 'package:think_fast/core/storage/local_storage.dart';
import 'package:think_fast/core/widgets/game_button.dart';
import 'package:think_fast/features/onboarding/data/onboarding_repository.dart';
import 'package:think_fast/features/splash/presentation/splash_screen.dart';

import 'helpers/test_storage.dart';

void main() {
  late Directory dir;
  late Box<dynamic> box;
  late Box<dynamic> statsBox;

  setUp(() async {
    dir = await initTestHive();
    box = await openMemoryBox();
    statsBox = await openMemoryBox();
    // Returning player: onboarding has its own tests.
    await box.put(OnboardingRepository.doneKey, true);
  });
  tearDown(() => disposeTestHive(dir));

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsBoxProvider.overrideWithValue(box),
          statsBoxProvider.overrideWithValue(statsBox),
          soundPlayerProvider.overrideWithValue(const SilentSoundPlayer()),
        ],
        child: const ThinkFastApp(),
      ),
    );
  }

  Future<void> skipSplash(WidgetTester tester) async {
    await tester.pump(AppInfo.splashDuration);
    await tester.pumpAndSettle();
  }

  testWidgets('shows splash with branding, then navigates to home', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.pump();

    expect(find.text(AppInfo.name), findsOneWidget);
    expect(find.text(AppInfo.tagline), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('PLAY'), findsNothing);

    await skipSplash(tester);

    expect(find.text('PLAY'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.byType(SplashScreen), findsNothing);
  });

  testWidgets('every home entry is enabled; only the daily has a badge', (
    tester,
  ) async {
    await pumpApp(tester);
    await skipSplash(tester);

    final play = tester.widget<GameButton>(
      find.widgetWithText(GameButton, 'PLAY'),
    );
    expect(play.onPressed, isNotNull);
    expect(play.badge, isNull);

    final daily = tester.widget<GameButton>(
      find.widgetWithText(GameButton, 'Daily Challenge'),
    );
    expect(daily.onPressed, isNotNull);
    expect(daily.badge, 'NEW');

    for (final label in ['Leaderboard', 'Stats']) {
      final button = tester.widget<GameButton>(
        find.widgetWithText(GameButton, label),
      );
      expect(button.onPressed, isNotNull, reason: '$label should be enabled');
      expect(button.badge, isNull);
    }
    expect(
      tester
          .widget<GameButton>(find.widgetWithText(GameButton, 'Settings'))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('settings toggles persist and back returns home', (tester) async {
    await pumpApp(tester);
    await skipSplash(tester);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Sound effects'), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings_sound_switch')));
    await tester.tap(find.byKey(const Key('settings_haptics_switch')));
    await tester.pumpAndSettle();

    expect(box.get('sound_enabled'), isFalse);
    expect(box.get('haptics_enabled'), isFalse);
    expect(
      tester
          .widget<SwitchListTile>(
            find.byKey(const Key('settings_sound_switch')),
          )
          .value,
      isFalse,
    );

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('PLAY'), findsOneWidget);
  });

  testWidgets('home layout does not overflow on a small phone', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsBoxProvider.overrideWithValue(box),
          statsBoxProvider.overrideWithValue(statsBox),
          soundPlayerProvider.overrideWithValue(const SilentSoundPlayer()),
        ],
        child: const ThinkFastApp(),
      ),
    );
    await skipSplash(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('PLAY'), findsOneWidget);
  });
}
