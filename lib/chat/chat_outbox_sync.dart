import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/widgets.dart';

import 'chat_media_upload.dart';
import 'chat_outbox.dart';
import 'chat_repository.dart';
import 'stream_chat_bridge.dart';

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

/// Production delivery adapters for the durable outbox. Each remote
/// destination is independent; the runner records its acknowledgement only
/// after the write/send has completed.
class FirebaseStreamChatOutboxDelivery {
  FirebaseStreamChatOutboxDelivery({
    FirebaseAuth? auth,
    FirebaseDatabase? database,
    ChatMediaUploadGateway? mediaUpload,
    StreamChatBridge? streamBridge,
    required ChatOutboxStore store,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _database = database ??
            FirebaseDatabase.instanceFor(
              app: (auth ?? FirebaseAuth.instance).app,
              databaseURL: omniRealtimeDatabaseUrl,
            ),
        _mediaUpload = mediaUpload ?? FirebaseChatMediaUploadGateway(
          auth: auth ?? FirebaseAuth.instance,
        ),
        _streamBridge = streamBridge ?? StreamChatBridge.instance,
        _store = store;

  final FirebaseAuth _auth;
  final FirebaseDatabase _database;
  final ChatMediaUploadGateway _mediaUpload;
  final StreamChatBridge _streamBridge;
  final ChatOutboxStore _store;

  User _requireUser(ChatOutboxEntry entry) {
    final user = _auth.currentUser;
    if (user == null || user.uid != entry.uid) {
      throw StateError('La sesión cambió; el mensaje permanece pendiente.');
    }
    return user;
  }

  String _displayName(User user) {
    final display = user.displayName?.trim() ?? '';
    if (display.isNotEmpty) return display;
    final emailName = user.email?.split('@').first.trim() ?? '';
    return emailName.isNotEmpty ? emailName : user.uid;
  }

  Future<void> deliverToStream(ChatOutboxEntry entry) async {
    final user = _requireUser(entry);
    final displayName = _displayName(user);
    if (entry.kind == 'text') {
      await _streamBridge.sendText(
        uid: entry.uid,
        displayName: displayName,
        channelId: entry.channelId,
        channelName: '',
        memberUids: const [],
        messageId: entry.id,
        text: entry.text,
        parentId: entry.parentId,
      );
      return;
    }
    if (entry.kind != 'attachment' || entry.localFilePath == null) {
      throw StateError('Tipo de mensaje local no compatible.');
    }

    var current = await _store.get(uid: entry.uid, id: entry.id) ?? entry;
    var mediaUrl = current.uploadedMediaUrl;
    var thumbnailUrl = current.uploadedThumbnailUrl;
    if (mediaUrl == null || mediaUrl.isEmpty) {
      final uploaded = await _mediaUpload.upload(
        uid: entry.uid,
        filePath: current.localFilePath!,
        fileName: current.fileName,
        mimeType: current.mimeType,
        mediaType: current.mediaType,
      );
      mediaUrl = uploaded.publicUrl;
      await _store.saveUploadedMedia(
        uid: entry.uid,
        id: entry.id,
        mediaUrl: mediaUrl,
        thumbnailUrl: thumbnailUrl,
      );
    }
    if (current.localThumbnailPath != null &&
        current.localThumbnailPath!.isNotEmpty &&
        (thumbnailUrl == null || thumbnailUrl.isEmpty)) {
      final uploadedThumbnail = await _mediaUpload.upload(
        uid: entry.uid,
        filePath: current.localThumbnailPath!,
        fileName: 'thumbnail.jpg',
        mimeType: 'image/jpeg',
        mediaType: 'image',
      );
      thumbnailUrl = uploadedThumbnail.publicUrl;
      await _store.saveUploadedMedia(
        uid: entry.uid,
        id: entry.id,
        mediaUrl: mediaUrl,
        thumbnailUrl: thumbnailUrl,
      );
    }
    await _streamBridge.sendAttachment(
      uid: entry.uid,
      displayName: displayName,
      channelId: entry.channelId,
      channelName: '',
      memberUids: const [],
      messageId: entry.id,
      caption: entry.caption,
      mediaType: entry.mediaType,
      mediaUrl: mediaUrl,
      mimeType: entry.mimeType,
      thumbnailUrl: thumbnailUrl,
      fileName: entry.fileName,
    );
  }

  Future<void> deliverToFirebase(ChatOutboxEntry entry) async {
    final user = _requireUser(entry);
    final path = switch (entry.channelType) {
      'private' => 'privateChats/${entry.channelId}/messages',
      'group' => 'groupChats/${entry.channelId}/messages',
      _ => 'chats/${entry.channelId}/messages',
    };
    final isAttachment = entry.kind == 'attachment';
    var mediaUrl = entry.uploadedMediaUrl;
    var thumbnailUrl = entry.uploadedThumbnailUrl;
    if (isAttachment && (mediaUrl == null || mediaUrl.isEmpty)) {
      final uploaded = await _mediaUpload.upload(
        uid: entry.uid,
        filePath: entry.localFilePath!,
        fileName: entry.fileName,
        mimeType: entry.mimeType,
        mediaType: entry.mediaType,
      );
      mediaUrl = uploaded.publicUrl;
      await _store.saveUploadedMedia(
        uid: entry.uid,
        id: entry.id,
        mediaUrl: mediaUrl,
        thumbnailUrl: thumbnailUrl,
      );
    }
    if (isAttachment &&
        entry.localThumbnailPath != null &&
        (thumbnailUrl == null || thumbnailUrl.isEmpty)) {
      final uploadedThumbnail = await _mediaUpload.upload(
        uid: entry.uid,
        filePath: entry.localThumbnailPath!,
        fileName: 'thumbnail.jpg',
        mimeType: 'image/jpeg',
        mediaType: 'image',
      );
      thumbnailUrl = uploadedThumbnail.publicUrl;
      await _store.saveUploadedMedia(
        uid: entry.uid,
        id: entry.id,
        mediaUrl: mediaUrl!,
        thumbnailUrl: thumbnailUrl,
      );
    }
    final timestamp = entry.timestamp;
    final text = entry.kind == 'text' ? entry.text : entry.caption;
    final payload = entry.channelType == 'private' && entry.kind == 'text'
        ? <String, Object?>{
            'senderUid': user.uid,
            'text': text,
            'timestamp': timestamp,
            if (entry.parentId != null) 'parentId': entry.parentId,
          }
        : <String, Object?>{
            'id': entry.id,
            'firestoreId': entry.id,
            'channelId': entry.channelId,
            'senderId': user.uid,
            'senderUid': user.uid,
            'senderName': _displayName(user),
            'senderEmail': user.email ?? '',
            'text': text,
            'timestamp': timestamp,
            'sentTimestamp': timestamp,
            'mediaType': isAttachment ? entry.mediaType : '',
            'mediaUrl': isAttachment ? mediaUrl : null,
            'mediaThumbnail': isAttachment ? thumbnailUrl : null,
            'mediaFileName': isAttachment ? entry.fileName : null,
            'deliveryStatus': 'enviado',
            'reactions': '',
          };
    await _database.ref(path).child(entry.id).set(payload);

    if (entry.channelType == 'channel') {
      await _database.ref('chats/${entry.channelId}').update({
        'lastMessageText': text,
        'lastMessageTimestamp': timestamp,
        'lastMessageMediaType': isAttachment ? entry.mediaType : '',
        'lastMessageMediaUrl': isAttachment ? mediaUrl : null,
        'lastMessageMediaThumbnail': isAttachment ? thumbnailUrl : null,
      });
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

