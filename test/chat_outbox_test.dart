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

  test('persists text until both Stream and Firebase confirm it', () async {
    final entry = await store.enqueueText(
      uid: 'uid-1',
      channelId: 'room-1',
      text: 'Mensaje que no se debe perder',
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

  test('copies original video and thumbnail into durable app storage', () async {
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
    expect((await store.pendingFor('uid-2')).single.id, entry.id);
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

  test('rejects unsupported media and does not create an outbox record', () async {
    final source = File('${root.path}/bad.bin');
    await source.writeAsBytes([1]);
    await expectLater(
      store.enqueueAttachment(
        uid: 'uid-4',
        channelId: 'room-4',
        filePath: source.path,
        fileName: 'bad.bin',
        mimeType: 'application/octet-stream',
        mediaType: 'document',
        caption: '',
        timestamp: 400,
      ),
      throwsArgumentError,
    );
    expect(await store.pendingFor('uid-4'), isEmpty);
  });
}
