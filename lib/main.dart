import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';

import 'app/think_fast_app.dart';
import 'core/firebase/firebase_bootstrap.dart';
import 'core/firebase/firebase_config.dart';
import 'core/storage/local_storage.dart';
import 'core/theme/app_colors.dart';
import 'features/monetization/application/purchase_controller.dart';
import 'features/questions/application/question_providers.dart';
import 'features/questions/data/question_bank_loader.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: AppColors.backgroundDeep,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  // All local and fast; doing them up front keeps gameplay synchronous.
  // Firebase start-up needs no network, and failure just means offline.
  const firebaseConfig = FirebaseConfig.fromEnvironment();
  final (_, questionBank, firebaseReady) = await (
    LocalStorage.init(),
    QuestionBankLoader.load(rootBundle),
    FirebaseBootstrap.init(firebaseConfig),
  ).wait;

  runApp(
    ProviderScope(
      overrides: [
        settingsBoxProvider.overrideWithValue(
          Hive.box<dynamic>(StorageBoxes.settings),
        ),
        questionHistoryBoxProvider.overrideWithValue(
          Hive.box<dynamic>(StorageBoxes.questionHistory),
        ),
        statsBoxProvider.overrideWithValue(
          Hive.box<dynamic>(StorageBoxes.stats),
        ),
        questionBankProvider.overrideWithValue(questionBank),
        firebaseReadyProvider.overrideWithValue(firebaseReady),
        // Ads and in-app purchases exist only on the phone platforms.
        monetizationEnabledProvider.overrideWithValue(
          !kIsWeb &&
              (defaultTargetPlatform == TargetPlatform.android ||
                  defaultTargetPlatform == TargetPlatform.iOS),
        ),
      ],
      child: const ThinkFastApp(),
    ),
  );
}
