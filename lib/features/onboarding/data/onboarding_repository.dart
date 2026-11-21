import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive_ce.dart';

import '../../../core/storage/local_storage.dart';

/// Remembers whether the player has seen the intro.
class OnboardingRepository {
  OnboardingRepository(this._box);

  static const String doneKey = 'onboarding_done';

  final Box<dynamic> _box;

  bool get isDone => _box.get(doneKey) == true;

  void markDone() {
    // Hive updates its in-memory copy synchronously; any write failure
    // surfaces through the zone error handler.
    unawaited(_box.put(doneKey, true));
  }
}

final onboardingRepositoryProvider = Provider<OnboardingRepository>(
  (ref) => OnboardingRepository(ref.watch(settingsBoxProvider)),
);
