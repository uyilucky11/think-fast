import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_bootstrap.dart';
import '../../account/application/account_controller.dart';
import '../data/cloud_progress_store.dart';
import '../data/progress_repository.dart';
import '../domain/progress_merge.dart';
import 'progress_controller.dart';

/// Null when this build is offline (no cloud backup).
final cloudProgressStoreProvider = Provider<CloudProgressStore?>((ref) {
  if (!ref.watch(firebaseReadyProvider)) return null;
  return FirestoreProgressStore(FirebaseFirestore.instance);
});

enum SyncPhase {
  /// This build has no online features.
  unavailable,

  /// Waiting for an account.
  signedOut,
  syncing,
  synced,

  /// The last attempt failed (usually no internet); retried later.
  failed,
}

class SyncStatus {
  const SyncStatus(this.phase, {this.lastSynced, this.error});

  final SyncPhase phase;
  final DateTime? lastSynced;
  final String? error;
}

/// Keeps this device's records and the cloud copy in step.
///
/// Syncs when the player signs in or switches account, after every game,
/// after a reset and when the app comes back to the foreground. The device
/// copy stays the source of truth for gameplay, so the game never waits on
/// the network.
class ProgressSyncController extends Notifier<SyncStatus> {
  bool _running = false;
  bool _again = false;

  @override
  SyncStatus build() {
    final store = ref.watch(cloudProgressStoreProvider);
    if (store == null) return const SyncStatus(SyncPhase.unavailable);
    ref.listen(currentUserProvider.select((user) => user?.uid), (
      previous,
      uid,
    ) {
      if (uid == null) {
        state = const SyncStatus(SyncPhase.signedOut);
      } else if (uid != previous) {
        unawaited(sync());
      }
    });
    final uid = ref.read(currentUserProvider)?.uid;
    if (uid == null) return const SyncStatus(SyncPhase.signedOut);
    Future.microtask(sync);
    return const SyncStatus(SyncPhase.syncing);
  }

  /// Pulls, merges and pushes. Safe to call any time: does nothing offline
  /// or signed out, and calls made during a sync are folded into one more
  /// pass afterwards.
  Future<void> sync() async {
    final store = ref.read(cloudProgressStoreProvider);
    final uid = ref.read(currentUserProvider)?.uid;
    if (store == null || uid == null) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    final lastSynced = state.lastSynced;
    state = SyncStatus(SyncPhase.syncing, lastSynced: lastSynced);
    try {
      do {
        _again = false;
        await _syncOnce(store, uid);
      } while (_again && ref.mounted);
      if (ref.mounted) {
        state = SyncStatus(
          SyncPhase.synced,
          lastSynced: ref.read(clockProvider)(),
        );
      }
    } on Object catch (error, stack) {
      // Usually just no internet: keep playing offline and retry on the
      // next trigger. Logged (not swallowed) and shown in Settings.
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'progress sync',
          silent: true,
        ),
      );
      if (ref.mounted) {
        state = SyncStatus(
          SyncPhase.failed,
          lastSynced: lastSynced,
          error: _describe(error),
        );
      }
    } finally {
      _running = false;
    }
  }

  Future<void> _syncOnce(CloudProgressStore store, String uid) async {
    final remote = await store.fetch(uid);
    if (!ref.mounted) return;
    final repository = ref.read(progressRepositoryProvider);
    // Everything from here to applyRecords runs synchronously, so a game
    // finishing meanwhile can't be lost.
    final local = repository.exportRecords(ref.read(clockProvider)());
    final merged = ProgressMerge.merge(local, remote ?? const {});
    if (!ProgressMerge.sameRecords(merged, local)) {
      final written = repository.applyRecords(merged);
      ref.read(progressControllerProvider.notifier).refresh();
      await written;
    }
    if (remote == null || !ProgressMerge.sameRecords(merged, remote)) {
      await store.save(uid, merged);
    }
  }

  static String _describe(Object error) {
    if (error is FirebaseException) {
      return switch (error.code) {
        'unavailable' => 'No internet connection.',
        'permission-denied' => 'Cloud save was refused.',
        _ => 'Cloud save failed (${error.code}).',
      };
    }
    return 'Cloud save failed.';
  }
}

final progressSyncProvider =
    NotifierProvider<ProgressSyncController, SyncStatus>(
      ProgressSyncController.new,
    );
