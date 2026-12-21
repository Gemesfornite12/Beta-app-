import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_outbox.dart';

void main() {
  late Directory root;
  late ChatOutboxStore store;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('omni-chat-outbox-');
    store = ChatOutboxStore(directory: root);
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('retains a text message until Stream and Firebase both acknowledge it', () async {
    final entry = await store.enqueueText(
      uid: 'uid-1',
      channelId: 'room-1',
      text: 'Mensaje pendiente',
      timestamp: 100,
    );

    expect((await store.pendingFor('uid-1')).single.id, entry.id);
    await store.markSynced(uid: 'uid-1', id: entry.id, destination: 'stream');
    expect((await store.pendingFor('uid-1')).single.streamSynced, isTrue);
    expect((await store.pendingFor('uid-1')).single.firebaseSynced, isFalse);

    await store.markSynced(uid: 'uid-1', id: entry.id, destination: 'firebase');
    expect(await store.pendingFor('uid-1'), isEmpty);
    final saved = await store.get(uid: 'uid-1', id: entry.id);
    expect(saved?.streamSynced, isTrue);
    expect(saved?.firebaseSynced, isTrue);
  });


  test('persists a thread parent reference across outbox reloads', () async {
    final entry = await store.enqueueText(
      uid: 'uid-thread', channelId: 'private-thread', channelType: 'private',
      text: 'Respuesta', parentId: 'parent-1', timestamp: 800,
    );
    final restored = await store.get(uid: entry.uid, id: entry.id);
    expect(restored?.parentId, 'parent-1');
    expect(restored?.text, 'Respuesta');
  });

  test('watchEntry emits pending, partial and fully synced states live', () async {
    final entry = await store.enqueueText(
      uid: 'uid-watch',
      channelId: 'room-watch',
      text: 'Estado observable',
      timestamp: 600,
    );
    final snapshots = <ChatOutboxEntry?>[];
    final initialSnapshot = Completer<void>();
    final receivedAll = Completer<void>();
    final subscription = store
        .watchEntry(uid: entry.uid, id: entry.id)
        .listen((value) {
      snapshots.add(value);
      if (snapshots.length == 1 && !initialSnapshot.isCompleted) {
        initialSnapshot.complete();
      }
      if (snapshots.length >= 3 && !receivedAll.isCompleted) {
        receivedAll.complete();
      }
    });

    await initialSnapshot.future.timeout(const Duration(seconds: 2));
    await store.markSynced(
      uid: entry.uid,
      id: entry.id,
      destination: 'stream',
    );
    await store.markSynced(
      uid: entry.uid,
      id: entry.id,
      destination: 'firebase',
    );
    await receivedAll.future.timeout(const Duration(seconds: 2));

    expect(snapshots[0]?.fullySynced, isFalse);
    expect(snapshots[0]?.streamSynced, isFalse);
    expect(snapshots[1]?.streamSynced, isTrue);
    expect(snapshots[1]?.firebaseSynced, isFalse);
    expect(snapshots[2]?.fullySynced, isTrue);
    expect(await store.pendingFor(entry.uid), isEmpty);
    await subscription.cancel();
  });

  test('keeps original video bytes and its thumbnail in app storage', () async {
    final source = File('${root.path}/source-video.mp4');
    final thumbnail = File('${root.path}/source-thumb.jpg');
    await source.writeAsBytes([0, 1, 2, 3, 4, 5]);
    await thumbnail.writeAsBytes([9, 8, 7]);

    final entry = await store.enqueueAttachment(
      uid: 'uid-2',
      channelId: 'group-2',
      filePath: source.path,
      fileName: 'original.mp4',
      mimeType: 'video/mp4',
      mediaType: 'video',
      thumbnailPath: thumbnail.path,
      caption: 'Video original',
      timestamp: 200,
    );

    expect(entry.mediaType, 'video');
    expect(await File(entry.localFilePath!).readAsBytes(), [0, 1, 2, 3, 4, 5]);
    expect(await File(entry.localThumbnailPath!).readAsBytes(), [9, 8, 7]);
    expect(entry.fileName, 'original.mp4');
  });

  test('preserves animated GIF bytes and MIME metadata', () async {
    final source = File('${root.path}/animated.gif');
    final gifBytes = [71, 73, 70, 56, 57, 97, 1, 0, 1, 0];
    await source.writeAsBytes(gifBytes);

    final entry = await store.enqueueAttachment(
      uid: 'uid-3',
      channelId: 'room-gif',
      filePath: source.path,
      fileName: 'animated.gif',
      mimeType: 'image/gif',
      mediaType: 'gif',
      caption: '',
      timestamp: 300,
    );

    expect(entry.mimeType, 'image/gif');
    expect(entry.mediaType, 'gif');
    expect(await File(entry.localFilePath!).readAsBytes(), gifBytes);
  });

  test('retains documents as original files without re-encoding', () async {
    final source = File('${root.path}/report.pdf');
    final bytes = [37, 80, 68, 70, 45, 49, 46, 55];
    await source.writeAsBytes(bytes);

    final entry = await store.enqueueAttachment(
      uid: 'uid-4',
      channelId: 'room-files',
      filePath: source.path,
      fileName: 'report.pdf',
      mimeType: 'application/pdf',
      mediaType: 'document',
      caption: 'Informe',
      timestamp: 400,
    );

    expect(entry.mediaType, 'document');
    expect(entry.mimeType, 'application/pdf');
    expect(await File(entry.localFilePath!).readAsBytes(), bytes);
  });


  test('preserves voice-note audio bytes and MIME metadata', () async {
    final source = File('${root.path}/voice-note.ogg');
    final bytes = [79, 103, 103, 83, 0, 2, 4, 6];
    await source.writeAsBytes(bytes);

    final entry = await store.enqueueAttachment(
      uid: 'uid-audio',
      channelId: 'room-audio',
      filePath: source.path,
      fileName: 'voice-note.ogg',
      mimeType: 'audio/ogg',
      mediaType: 'audio',
      caption: '',
      timestamp: 350,
    );

    expect(entry.mediaType, 'audio');
    expect(entry.mimeType, 'audio/ogg');
    expect(await File(entry.localFilePath!).readAsBytes(), bytes);
  });

  test('rejects empty or unsupported attachment metadata', () async {
    final source = File('${root.path}/bad.bin');
    await source.writeAsBytes([1]);
    await expectLater(
      store.enqueueAttachment(
        uid: 'uid-5',
        channelId: 'room-5',
        filePath: source.path,
        fileName: 'bad.bin',
        mimeType: 'application/octet-stream',
        mediaType: 'unsupported',
        caption: '',
        timestamp: 500,
      ),
      throwsArgumentError,
    );
    expect(await store.pendingFor('uid-5'), isEmpty);
  });
}

