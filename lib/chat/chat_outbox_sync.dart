import 'dart:async';

import 'package:flutter/widgets.dart';

import 'chat_outbox.dart';

typedef ChatOutboxDelivery = Future<void> Function(ChatOutboxEntry entry);

/// Retries each destination independently. A successful acknowledgement is
/// persisted before moving on, so a later retry never resends an acknowledged
/// destination and never changes the stable message ID.
class ChatOutboxSyncRunner {
  ChatOutboxSyncRunner({
    required ChatOutboxStore store,
    required ChatOutboxDelivery deliverToStream,
    required ChatOutboxDelivery deliverToFirebase,
  })  : _store = store,
        _deliverToStream = deliverToStream,
        _deliverToFirebase = deliverToFirebase;

  final ChatOutboxStore _store;
  final ChatOutboxDelivery _deliverToStream;
  final ChatOutboxDelivery _deliverToFirebase;
  final Set<String> _activeUids = <String>{};

  Future<void> syncPending(String uid) async {
    if (uid.trim().isEmpty || !_activeUids.add(uid)) return;
    try {
      final entries = await _store.pendingFor(uid);
      for (final entry in entries) {
        var current = await _store.get(uid: uid, id: entry.id);
        if (current == null) continue;

        if (!current.streamSynced) {
          try {
            await _deliverToStream(current);
            await _store.markSynced(
              uid: uid,
              id: current.id,
              destination: 'stream',
            );
          } catch (_) {
            // Continue: Firebase is an independent backup destination.
          }
        }

        current = await _store.get(uid: uid, id: entry.id);
        if (current == null || current.firebaseSynced) continue;
        try {
          await _deliverToFirebase(current);
          await _store.markSynced(
            uid: uid,
            id: current.id,
            destination: 'firebase',
          );
        } catch (_) {
          // Keep the item and original media in the durable local outbox.
        }
      }
    } finally {
      _activeUids.remove(uid);
    }
  }
}

/// Runs retries while the app is active and immediately when it resumes.
/// The outbox itself remains on disk across process/device restarts.
class ChatOutboxSyncService with WidgetsBindingObserver {
  ChatOutboxSyncService({
    required ChatOutboxSyncRunner runner,
    this.interval = const Duration(seconds: 30),
  }) : _runner = runner;

  final ChatOutboxSyncRunner _runner;
  final Duration interval;
  Timer? _timer;
  String? _uid;
  bool _started = false;

  void start(String uid) {
    if (uid.trim().isEmpty) return;
    if (_started && _uid == uid) {
      unawaited(_runner.syncPending(uid));
      return;
    }
    stop();
    _uid = uid;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_runner.syncPending(uid));
    _timer = Timer.periodic(interval, (_) {
      final activeUid = _uid;
      if (activeUid != null) unawaited(_runner.syncPending(activeUid));
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final activeUid = _uid;
      if (activeUid != null) unawaited(_runner.syncPending(activeUid));
    }
  }

  void stop() {
    if (_started) WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _timer = null;
    _uid = null;
    _started = false;
  }

  void dispose() => stop();
}
