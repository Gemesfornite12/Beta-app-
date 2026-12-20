import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_outbox.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_outbox_sync.dart';

Future<File> _makeFile(Directory root) async {\n  final file = File('${root.path}/photo.jpg');\n  await file.writeAsBytes([1, 2, 3]);\n  return file;\n}\n\nvoid main() {
  late Directory root;
  late ChatOutboxStore store;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('omni-chat-sync-');
    store = ChatOutboxStore(directory: root);
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('persists channel scope and uploaded media URLs for safe replay', () async {
    final entry = await store.enqueueAttachment(
      uid: 'uid-scope',
      channelId: 'private-room',
      channelType: 'private',
      filePath: (await _makeFile(root)).path,
      fileName: 'photo.jpg',
      mimeType: 'image/jpeg',
      mediaType: 'image',
      caption: 'Hola',
      timestamp: 40,
    );
    await store.saveUploadedMedia(
      uid: entry.uid,
      id: entry.id,
      mediaUrl: 'https://media.example/photo.jpg',
      thumbnailUrl: 'https://media.example/thumb.jpg',
    );
    final restored = await store.get(uid: entry.uid, id: entry.id);
    expect(restored?.channelType, 'private');
    expect(restored?.uploadedMediaUrl, 'https://media.example/photo.jpg');
    expect(restored?.uploadedThumbnailUrl, 'https://media.example/thumb.jpg');
  });

  test('retries only the destination that has not acknowledged the stable ID', () async {
    final entry = await store.enqueueText(
      uid: 'uid-1',
      channelId: 'room-1',
      text: 'Persistente',
      timestamp: 10,
    );
    var streamAttempts = 0;
    var firebaseAttempts = 0;
    final sync = ChatOutboxSyncRunner(
      store: store,
      deliverToStream: (_) async { streamAttempts++; },
      deliverToFirebase: (_) async { firebaseAttempts++; },
    );

    await sync.syncPending('uid-1');
    await sync.syncPending('uid-1');

    expect(streamAttempts, 1);
    expect(firebaseAttempts, 1);
    expect(await store.pendingFor('uid-1'), isEmpty);
    expect((await store.get(uid: 'uid-1', id: entry.id))?.fullySynced, isTrue);
  });

  test('keeps a message pending and retries after a destination recovers', () async {
    final entry = await store.enqueueText(
      uid: 'uid-2',
      channelId: 'room-2',
      text: 'No perder',
      timestamp: 20,
    );
    var firebaseAvailable = false;
    var streamAttempts = 0;
    final sync = ChatOutboxSyncRunner(
      store: store,
      deliverToStream: (_) async { streamAttempts++; },
      deliverToFirebase: (_) async {
        if (!firebaseAvailable) throw StateError('offline');
      },
    );

    await sync.syncPending('uid-2');
    final pending = (await store.pendingFor('uid-2')).single;
    expect(pending.streamSynced, isTrue);
    expect(pending.firebaseSynced, isFalse);

    firebaseAvailable = true;
    await sync.syncPending('uid-2');
    expect(await store.pendingFor('uid-2'), isEmpty);
    expect(streamAttempts, 1);
    expect((await store.get(uid: 'uid-2', id: entry.id))?.fullySynced, isTrue);
  });

  test('retains the original attachment until both remote destinations acknowledge', () async {
    final source = File('${root.path}/original.gif');
    final bytes = [71, 73, 70, 56, 57, 97, 1, 0, 1, 0];
    await source.writeAsBytes(bytes);
    final entry = await store.enqueueAttachment(
      uid: 'uid-3',
      channelId: 'room-3',
      filePath: source.path,
      fileName: 'original.gif',
      mimeType: 'image/gif',
      mediaType: 'gif',
      caption: 'GIF',
      timestamp: 30,
    );
    final sync = ChatOutboxSyncRunner(
      store: store,
      deliverToStream: (_) async {},
      deliverToFirebase: (_) async => throw StateError('Firebase offline'),
    );

    await sync.syncPending('uid-3');
    expect(await File(entry.localFilePath!).readAsBytes(), bytes);
    expect((await store.pendingFor('uid-3')).single.streamSynced, isTrue);
  });
}
