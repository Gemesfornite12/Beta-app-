import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';

import 'package:stream_chat_flutter/stream_chat_flutter.dart';

import 'chat_poll.dart';
import 'chat_repository.dart';
import 'chat_media_upload.dart';
import 'chat_outbox.dart';
import 'stream_chat_bridge.dart';
import 'firebase_membership_sync_client.dart';


class GroupMemberPermissions {
  const GroupMemberPermissions({this.addUsers = false, this.removeMembers = false, this.managePermissions = false});
  @override
  bool operator ==(Object other) => other is GroupMemberPermissions && other.addUsers == addUsers && other.removeMembers == removeMembers && other.managePermissions == managePermissions;
  @override
  int get hashCode => Object.hash(addUsers, removeMembers, managePermissions);
  final bool addUsers;
  final bool removeMembers;
  final bool managePermissions;

  factory GroupMemberPermissions.fromValue(Object? value) {
    if (value is! Map) return const GroupMemberPermissions();
    return GroupMemberPermissions(
      addUsers: value['addUsers'] == true,
      removeMembers: value['removeMembers'] == true,
      managePermissions: value['managePermissions'] == true,
    );
  }

  Map<String, bool> toMap() => {
    'addUsers': addUsers,
    'removeMembers': removeMembers,
    'managePermissions': managePermissions,
  };
}

class GroupChat {
  const GroupChat({required this.id, required this.name, required this.creatorUid, required this.memberUids, required this.createdAt});
  final String id;
  final String name;
  final String creatorUid;
  final List<String> memberUids;
  final int createdAt;

  factory GroupChat.fromMap(String id, Map<Object?, Object?> map) {
    final name = map['name'];
    final creator = map['creatorUid'];
    final members = map['members'];
    final created = map['createdAt'];
    if (id.trim().isEmpty || name is! String || name.trim().isEmpty || name.length > 80 ||
        creator is! String || creator.isEmpty || members is! Map || created is! num) {
      throw const FormatException('Grupo no válido.');
    }
    final memberUids = members.entries.where((e) => e.value == true && e.key is String)
        .map((e) => e.key as String).toList(growable: false);
    if (!memberUids.contains(creator)) throw const FormatException('El creador debe pertenecer al grupo.');
    return GroupChat(id: id, name: name, creatorUid: creator, memberUids: memberUids, createdAt: created.toInt());
  }
}

class GroupInvitation {
  const GroupInvitation({required this.groupId, required this.inviterUid, required this.inviteeUid, required this.status, required this.createdAt});
  final String groupId;
  final String inviterUid;
  final String inviteeUid;
  final String status;
  final int createdAt;

  factory GroupInvitation.fromMap(Map<Object?, Object?> map) {
    final groupId = map['groupId'], inviter = map['inviterUid'], invitee = map['inviteeUid'];
    final status = map['status'], created = map['createdAt'];
    if (groupId is! String || groupId.isEmpty || inviter is! String || inviter.isEmpty ||
        invitee is! String || invitee.isEmpty || !['pending','accepted','rejected'].contains(status) ||
        created is! num) throw const FormatException('Invitación de grupo no válida.');
    return GroupInvitation(groupId: groupId, inviterUid: inviter, inviteeUid: invitee, status: status as String, createdAt: created.toInt());
  }
}

class GroupChatMessage {
  const GroupChatMessage({
    required this.id, required this.senderUid, required this.text, required this.timestamp,
    this.mediaType = '', this.mediaUrl, this.mediaThumbnail, this.fileName,
    this.audioDurationMs = 0, this.audioWaveform = const [], this.poll,
    this.reactions = '', this.reactionByUid = const {},
  });
  final String id, senderUid, text;
  final int timestamp;
  final String mediaType;
  final String? mediaUrl, mediaThumbnail, fileName;
  final int audioDurationMs;
  final List<double> audioWaveform;
  final Poll? poll;
  final String reactions;
  final Map<String, String> reactionByUid;

  factory GroupChatMessage.fromMap(String id, Map<Object?, Object?> map) {
    final sender = map['senderUid'], text = map['text'], timestamp = map['timestamp'];
    final mediaType = map['mediaType'] ?? '';
    final mediaUrl = map['mediaUrl'];
    final thumbnail = map['mediaThumbnail'];
    final fileName = map['fileName'];
    final duration = map['audioDurationMs'] ?? 0;
    final waveform = map['audioWaveform'] ?? const [];
    final poll = parseChatPoll(map['poll']);
    final reactions = map['reactions'] is String ? map['reactions'] as String : '';
    final reactionValue = map['reactionByUid'];
    final reactionByUid = <String, String>{};
    if (reactionValue is Map) {
      for (final entry in reactionValue.entries) {
        if (entry.key is String && entry.value is String &&
            (entry.key as String).isNotEmpty && (entry.value as String).isNotEmpty) {
          reactionByUid[entry.key as String] = entry.value as String;
        }
      }
    }
    const mediaTypes = {'image', 'video', 'gif', 'audio', 'document'};
    final hasMedia = mediaType is String && mediaTypes.contains(mediaType) &&
        mediaUrl is String && Uri.tryParse(mediaUrl)?.scheme == 'https';
    if (id.isEmpty || sender is! String || sender.trim().isEmpty || text is! String ||
        (text.trim().isEmpty && !hasMedia && poll == null) || text.length > 4000 ||
        timestamp is! num || timestamp <= 0 || (mediaType != '' && !hasMedia) ||
        (thumbnail != null && (thumbnail is! String || Uri.tryParse(thumbnail)?.scheme != 'https')) ||
        (fileName != null && fileName is! String) || duration is! num || duration < 0 ||
        waveform is! List || waveform.any((v) => v is! num || !v.isFinite || v < 0 || v > 1)) {
      throw const FormatException('Mensaje grupal no válido.');
    }
    return GroupChatMessage(
      id: id, senderUid: sender, text: text, timestamp: timestamp.toInt(),
      mediaType: mediaType as String, mediaUrl: mediaUrl as String?,
      mediaThumbnail: thumbnail as String?, fileName: fileName as String?,
      audioDurationMs: duration.toInt(),
      audioWaveform: waveform.map((v) => (v as num).toDouble()).toList(growable: false),
      poll: poll,
      reactions: reactions,
      reactionByUid: reactionByUid,
    );
  }
}

class GroupChatTyping {
  const GroupChatTyping({required this.isTyping, required this.updatedAt});
  final bool isTyping;
  final int updatedAt;
  factory GroupChatTyping.fromValue(Object? value) {
    if (value is! Map || value['isTyping'] is! bool || value['updatedAt'] is! num) throw const FormatException('Estado de escritura no válido.');
    return GroupChatTyping(isTyping: value['isTyping'] as bool, updatedAt: (value['updatedAt'] as num).toInt());
  }
}

class ChatPresence {
  const ChatPresence({required this.online, required this.lastSeen});
  final bool online;
  final int lastSeen;

  factory ChatPresence.fromMap(Object? value) {
    if (value is! Map || value['online'] is! bool || value['lastSeen'] is! num) {
      throw const FormatException('Presencia no válida.');
    }
    return ChatPresence(online: value['online'] as bool, lastSeen: (value['lastSeen'] as num).toInt());
  }
}

String validateGroupName(String value) {
  final name = value.trim();
  if (name.isEmpty || name.length > 80) throw ArgumentError('El nombre debe tener entre 1 y 80 caracteres.');
  return name;
}

String validateGroupInvitee(String currentUid, String inviteeUid) {
  final uid = inviteeUid.trim();
  if (uid.isEmpty || uid == currentUid) throw ArgumentError('Indica el UID de otro usuario.');
  return uid;
}

Map<String, Object> groupMetaPayload({required String groupId, required String name, required String creatorUid, required int timestamp}) {
  if (groupId.trim().isEmpty || creatorUid.trim().isEmpty || timestamp <= 0) throw ArgumentError('Datos del grupo no válidos.');
  return {'groupId': groupId, 'name': validateGroupName(name), 'creatorUid': creatorUid,
    'admins': {creatorUid: true}, 'members': {creatorUid: true}, 'createdAt': timestamp, 'updatedAt': timestamp};
}

Map<String, Object> groupInvitationPayload({required String groupId, required String inviterUid, required String inviteeUid, required int timestamp}) {
  if (groupId.trim().isEmpty || inviterUid.trim().isEmpty || timestamp <= 0) throw ArgumentError('Invitación no válida.');
  validateGroupInvitee(inviterUid, inviteeUid);
  return {'groupId': groupId, 'inviterUid': inviterUid, 'inviteeUid': inviteeUid, 'status': 'pending', 'createdAt': timestamp, 'updatedAt': timestamp};
}

List<String> groupChatMemberUids(Object? value, String uid) {
  if (uid.trim().isEmpty || value is! Map || value[uid] != true) {
    throw StateError('No perteneces a este grupo.');
  }
  return value.entries
      .where((entry) => entry.value == true && entry.key is String)
      .map((entry) => entry.key as String)
      .toList(growable: false);
}

Map<String, Object> groupMessagePayload({
  required String senderUid, required String text, required int timestamp,
  String mediaType = '', String? mediaUrl, String? mediaThumbnail, String? fileName,
  int audioDurationMs = 0, List<num> audioWaveform = const [],
}) {
  final message = text.trim();
  const mediaTypes = {'image', 'video', 'gif', 'audio', 'document'};
  final hasMedia = mediaTypes.contains(mediaType) && mediaUrl != null &&
      Uri.tryParse(mediaUrl.trim())?.scheme == 'https';
  if (senderUid.trim().isEmpty || (message.isEmpty && !hasMedia) ||
      (mediaType.isNotEmpty && !hasMedia) || message.length > 4000 ||
      timestamp <= 0 || audioDurationMs < 0 ||
      audioWaveform.any((v) => !v.isFinite || v < 0 || v > 1) ||
      (mediaThumbnail != null && Uri.tryParse(mediaThumbnail.trim())?.scheme != 'https')) {
    throw ArgumentError('El mensaje o archivo grupal no es válido.');
  }
  return {
    'senderUid': senderUid.trim(), 'text': message, 'timestamp': timestamp,
    if (hasMedia) 'mediaType': mediaType, if (hasMedia) 'mediaUrl': mediaUrl.trim(),
    if (mediaThumbnail != null) 'mediaThumbnail': mediaThumbnail.trim(),
    if (fileName != null && fileName.trim().isNotEmpty) 'fileName': fileName.trim(),
    if (audioDurationMs > 0) 'audioDurationMs': audioDurationMs,
    if (audioWaveform.isNotEmpty) 'audioWaveform': audioWaveform,
  };
}

abstract interface class GroupChatRepository {
  Future<String> createGroup({required String uid, required String name});
  Future<void> invite({required String uid, required String groupId, required String inviteeUid});
  Stream<List<GroupChat>> watchGroups(String uid);
  Stream<List<GroupInvitation>> watchInvitations(String uid);
  Future<void> respondToInvitation({required String uid, required GroupInvitation invitation, required bool accept});
  Stream<List<GroupChatMessage>> watchMessages({required String uid, required String groupId});
  Future<void> createPoll({required String uid, required String groupId, required String channelName, required ChatPollDraft draft});
  Future<void> castPollVote({required String uid, required String groupId, required String messageId, required String pollId, required String optionId});
  Future<void> sendMessage({required String uid, required String groupId, required String text});
  Stream<Map<String, ChatPresence>> watchPresence({required String uid, required String groupId});
  Stream<Map<String, GroupChatTyping>> watchTyping({required String uid, required String groupId});
  Future<void> setTyping({required String uid, required String groupId, required bool isTyping});
  Stream<Map<String, GroupMemberPermissions>> watchPermissions({required String uid, required String groupId});
  Future<void> setMemberPermissions({required String uid, required String groupId, required String memberUid, required GroupMemberPermissions permissions});
  Future<void> removeMember({required String uid, required String groupId, required String memberUid});
  Future<void> setOnline({required String uid, required String groupId});
  Future<void> setOffline({required String uid, required String groupId});
}

class FirebaseGroupChatRepository implements GroupChatRepository {
  FirebaseGroupChatRepository({FirebaseAuth? auth, FirebaseDatabase? database, int Function()? clock, ChatOutboxStore? outboxStore, ChatMediaUploadGateway? mediaUploadGateway, StreamChatBridge? streamChatBridge, FirebaseMembershipSyncClient? membershipSyncClient})
      : _auth = auth ?? FirebaseAuth.instance,
        _database = database ?? FirebaseDatabase.instanceFor(app: (auth ?? FirebaseAuth.instance).app, databaseURL: omniRealtimeDatabaseUrl),
        _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch),
        _outboxStore = outboxStore ?? ChatOutboxStore(),
        _mediaUploadGateway = mediaUploadGateway ?? FirebaseChatMediaUploadGateway(auth: auth ?? FirebaseAuth.instance),
        _streamChatBridge = streamChatBridge ?? StreamChatBridge.instance,
        _membershipSyncClientOverride = membershipSyncClient;
  final FirebaseAuth _auth;
  final FirebaseDatabase _database;
  final int Function() _clock;
  final ChatOutboxStore _outboxStore;
  final ChatMediaUploadGateway _mediaUploadGateway;
  final StreamChatBridge _streamChatBridge;
  final FirebaseMembershipSyncClient? _membershipSyncClientOverride;
  late final FirebaseMembershipSyncClient _membershipSyncClient =
      _membershipSyncClientOverride ?? FirebaseMembershipSyncClient(
        currentUidProvider: () => _auth.currentUser?.uid,
        tokenProvider: () async => await _auth.currentUser?.getIdToken(),
      );

  void _requireUid(String uid) {
    if (uid.trim().isEmpty || _auth.currentUser?.uid != uid) throw StateError('La sesión cambió; vuelve a abrir el chat.');
  }

  @override
  Future<String> createGroup({required String uid, required String name}) async {
    _requireUid(uid);
    final ref = _database.ref('groupChats').push();
    final id = ref.key;
    if (id == null) throw StateError('Firebase no pudo generar el ID del grupo.');
    final payload = groupMetaPayload(groupId: id, name: name, creatorUid: uid, timestamp: _clock());
    await ref.child('meta').set(payload);
    await _database.ref('social_test/groupChatsByUser/$uid/$id').set(true);
    _requireUid(uid);
    return id;
  }

  @override
  Future<void> invite({required String uid, required String groupId, required String inviteeUid}) async {
    _requireUid(uid);
    final target = validateGroupInvitee(uid, inviteeUid);
    final invitation = groupInvitationPayload(groupId: groupId, inviterUid: uid, inviteeUid: target, timestamp: _clock());
    await _database.ref('groupChats/$groupId/invitations/$target').set(invitation);
    await _database.ref('social_test/groupInvitations/$target/$groupId').set(true);
    _requireUid(uid);
  }

  @override
  Stream<List<GroupChat>> watchGroups(String uid) async* {
    _requireUid(uid);
    await for (final event in _database.ref('social_test/groupChatsByUser/$uid').onValue) {
      _requireUid(uid);
      final ids = event.snapshot.children.where((c) => c.key != null && c.value == true).map((c) => c.key!).toList();
      final groups = <GroupChat>[];
      for (final id in ids) {
        final snap = await _database.ref('groupChats/$id/meta').get();
        if (snap.value is Map) {
          try { groups.add(GroupChat.fromMap(id, Map<Object?, Object?>.from(snap.value as Map))); } on FormatException { }
        }
      }
      groups.sort((a,b) => b.createdAt.compareTo(a.createdAt));
      yield groups;
    }
  }

  @override
  Stream<List<GroupInvitation>> watchInvitations(String uid) async* {
    _requireUid(uid);
    await for (final event in _database.ref('social_test/groupInvitations/$uid').onValue) {
      _requireUid(uid);
      final invitations = <GroupInvitation>[];
      for (final child in event.snapshot.children) {
        if (child.key == null || child.value != true) continue;
        final snap = await _database.ref('groupChats/${child.key}/invitations/$uid').get();
        if (snap.value is Map) {
          try {
            final invitation = GroupInvitation.fromMap(Map<Object?, Object?>.from(snap.value as Map));
            if (invitation.status == 'pending' && invitation.inviteeUid == uid) invitations.add(invitation);
          } on FormatException { }
        }
      }
      invitations.sort((a,b) => b.createdAt.compareTo(a.createdAt));
      yield invitations;
    }
  }

  @override
  Future<void> respondToInvitation({required String uid, required GroupInvitation invitation, required bool accept}) async {
    _requireUid(uid);
    if (invitation.inviteeUid != uid || invitation.status != 'pending') throw StateError('La invitación ya no está pendiente.');
    if (accept) {
      await _membershipSyncClient.apply(
        uid: uid,
        groupId: invitation.groupId,
        memberUid: uid,
        eventType: 'membership_added',
      );
      _requireUid(uid);
      return;
    }
    final ref = _database.ref('groupChats/${invitation.groupId}/invitations/$uid');
    final result = await ref.runTransaction((current) {
      if (current is! Map) return Transaction.abort();
      final map = Map<Object?, Object?>.from(current);
      if (map['status'] != 'pending' || map['inviteeUid'] != uid) return Transaction.abort();
      return Transaction.success({...map, 'status': 'rejected', 'updatedAt': _clock()});
    }, applyLocally: false);
    if (!result.committed) throw StateError('La invitación cambió; actualiza la lista.');
    await _database.ref('social_test/groupInvitations/$uid/${invitation.groupId}').remove();
    _requireUid(uid);
  }

  @override
  Stream<List<GroupChatMessage>> watchMessages({
    required String uid,
    required String groupId,
  }) async* {
    _requireUid(uid);
    final user = _auth.currentUser;
    if (user == null || user.uid != uid) {
      throw StateError('La sesión Firebase cambió.');
    }

    List<GroupChatMessage> firebaseMessages = const [];
    List<GroupChatMessage> firebasePollMessages = const [];
    List<GroupChatMessage> streamMessages = const [];
    final controller = StreamController<List<GroupChatMessage>>();

    void emitMerged() {
      final byId = <String, GroupChatMessage>{};
      for (final message in [...firebaseMessages, ...firebasePollMessages, ...streamMessages]) {
        final existing = byId[message.id];
        if (existing == null || message.timestamp >= existing.timestamp) {
          byId[message.id] = message;
        }
      }
      final merged = byId.values.toList()
        ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
      if (!controller.isClosed) controller.add(merged);
    }

    final firebaseSubscription = _database
        .ref('groupChats/$groupId/messages')
        .onValue
        .listen(
      (event) {
        try {
          _requireUid(uid);
          final messages = <GroupChatMessage>[];
          for (final child in event.snapshot.children) {
            if (child.key == null || child.value is! Map) continue;
            try {
              messages.add(GroupChatMessage.fromMap(
                child.key!,
                Map<Object?, Object?>.from(child.value as Map),
              ));
            } on FormatException {
              // Ignore malformed records without dropping the live stream.
            }
          }
          firebaseMessages = messages;
          emitMerged();
        } catch (_) {
          // Stream remains available when RTDB is disconnected.
        }
      },
      onError: (_) {},
    );

    final pollSubscription = _database
        .ref('groupChats/$groupId/polls')
        .onValue
        .listen((event) {
      try {
        _requireUid(uid);
        final messages = <GroupChatMessage>[];
        for (final child in event.snapshot.children) {
          if (child.value is! Map) continue;
          final value = Map<Object?, Object?>.from(child.value as Map);
          final poll = chatPollFromRtdbPayload(value);
          final messageId = value['messageId'];
          final createdBy = value['createdBy'];
          final createdAt = value['createdAt'];
          if (poll == null || messageId is! String ||
              createdBy is! String || createdAt is! num) continue;
          try {
            messages.add(GroupChatMessage.fromMap(messageId, {
              'senderUid': createdBy,
              'text': '',
              'timestamp': createdAt,
              'poll': poll.toJson(),
            }));
          } on FormatException {
            // Ignore malformed poll mirrors without dropping chat updates.
          }
        }
        firebasePollMessages = messages;
        emitMerged();
      } catch (_) {
        // Stream remains available when RTDB is disconnected.
      }
    }, onError: (_) {});

    StreamSubscription<List<Map<String, Object?>>>? streamSubscription;
    try {
      final stream = await _streamChatBridge.watchExistingMessages(
        uid: uid,
        displayName: user.displayName?.trim().isNotEmpty == true
            ? user.displayName!.trim()
            : (user.email?.split('@').first ?? uid),
        channelId: groupId,
      );
      streamSubscription = stream.listen(
        (items) {
          streamMessages = items.map((item) => GroupChatMessage.fromMap(
            item['id'] as String? ?? '',
            {
              'senderUid': item['senderId'],
              'text': item['text'],
              'timestamp': item['timestamp'],
              'mediaType': item['mediaType'],
              'mediaUrl': item['mediaUrl'],
              'mediaThumbnail': item['mediaThumbnail'],
              'fileName': item['fileName'],
              'audioDurationMs': item['audioDurationMs'],
              'audioWaveform': item['audioWaveform'],
              'poll': item['poll'],
              'reactions': item['reactions'],
              'reactionByUid': item['reactionByUid'],
            },
          )).toList(growable: false);
          emitMerged();
        },
        onError: (_) {},
      );
    } catch (_) {
      // Keep the RTDB source active if Stream is unavailable.
    }

    try {
      await for (final messages in controller.stream) {
        yield messages;
      }
    } finally {
      await firebaseSubscription.cancel();
      await pollSubscription.cancel();
      await streamSubscription?.cancel();
      await controller.close();
    }
  }


  /// Delivers a group attachment only after RTDB confirms current membership.
  Future<void> sendAttachment({
    required String uid,
    required String groupId,
    required String filePath,
    required String fileName,
    required String mimeType,
    required String mediaType,
    String? thumbnailPath,
    String caption = '',
    int audioDurationMs = 0,
    List<double> audioWaveform = const [],
  }) async {
    _requireUid(uid);
    const allowed = {'image', 'video', 'gif', 'document', 'audio'};
    if (!allowed.contains(mediaType)) throw ArgumentError.value(mediaType, 'mediaType');
    if (mediaType == 'video' && (thumbnailPath == null || thumbnailPath.isEmpty)) {
      throw StateError('No se pudo preparar una miniatura real del video.');
    }
    if (mediaType == 'audio' && (audioDurationMs <= 0 || audioWaveform.length > 48 ||
        audioWaveform.any((v) => !v.isFinite || v < 0 || v > 1))) {
      throw const FormatException('Metadatos de nota de voz no válidos.');
    }
    final membersSnapshot = await _database.ref('groupChats/$groupId/meta/members').get();
    final memberUids = groupChatMemberUids(membersSnapshot.value, uid);
    _requireUid(uid);
    final timestamp = _clock();
    final queued = await _outboxStore.enqueueAttachment(
      uid: uid, channelId: groupId, channelType: 'group',
      filePath: filePath, fileName: fileName, mimeType: mimeType,
      mediaType: mediaType, thumbnailPath: thumbnailPath,
      caption: caption, timestamp: timestamp,
    );
    final uploaded = await _mediaUploadGateway.upload(
      uid: uid, filePath: queued.localFilePath!, fileName: fileName,
      mimeType: mimeType, mediaType: mediaType,
    );
    String? thumbnailUrl;
    if (mediaType == 'video') {
      final preview = await _mediaUploadGateway.upload(
        uid: uid, filePath: queued.localThumbnailPath!,
        fileName: 'video-preview.jpg', mimeType: 'image/jpeg', mediaType: 'image',
      );
      thumbnailUrl = preview.publicUrl;
    } else if (mediaType == 'image') {
      thumbnailUrl = uploaded.publicUrl;
    }
    await _outboxStore.saveUploadedMedia(
      uid: uid, id: queued.id, mediaUrl: uploaded.publicUrl,
      thumbnailUrl: thumbnailUrl,
    );
    final user = _auth.currentUser;
    if (user == null || user.uid != uid) throw StateError('La sesión cambió durante la subida.');
    final displayName = user.displayName?.trim().isNotEmpty == true
        ? user.displayName!.trim() : (user.email?.split('@').first ?? uid);
    final payload = groupMessagePayload(
      senderUid: uid, text: caption, timestamp: timestamp,
      mediaType: mediaType, mediaUrl: uploaded.publicUrl,
      mediaThumbnail: thumbnailUrl, fileName: fileName,
      audioDurationMs: audioDurationMs, audioWaveform: audioWaveform,
    );
    var streamDelivered = false;
    try {
      await _streamChatBridge.sendAttachment(
        uid: uid, displayName: displayName, channelId: groupId,
        channelName: 'Grupo', memberUids: memberUids, messageId: queued.id,
        caption: caption.trim(), mediaType: mediaType,
        mediaUrl: uploaded.publicUrl, mimeType: mimeType,
        thumbnailUrl: thumbnailUrl, fileName: fileName,
        audioDurationMs: audioDurationMs, audioWaveform: audioWaveform,
      );
      streamDelivered = true;
    } catch (_) {
      // Keep the Firebase destination independently retryable.
    }
    if (streamDelivered) {
      await _outboxStore.markSynced(uid: uid, id: queued.id, destination: 'stream');
    }
    var firebaseDelivered = false;
    try {
      await _database.ref('groupChats/$groupId/messages').child(queued.id).set(payload);
      await _outboxStore.markSynced(uid: uid, id: queued.id, destination: 'firebase');
      firebaseDelivered = true;
    } catch (_) {
      if (!streamDelivered) rethrow;
    }
    if (!streamDelivered && !firebaseDelivered) {
      throw StateError('El archivo quedó pendiente en el almacenamiento local.');
    }
    _requireUid(uid);
  }

  @override
  Future<void> createPoll({
    required String uid,
    required String groupId,
    required String channelName,
    required ChatPollDraft draft,
  }) async {
    _requireUid(uid);
    final membersSnapshot = await _database.ref('groupChats/$groupId/meta/members').get();
    final memberUids = groupChatMemberUids(membersSnapshot.value, uid);
    _requireUid(uid);
    final user = _auth.currentUser;
    if (user == null || user.uid != uid) throw StateError('La sesión Firebase cambió.');
    final messageId = _database.ref('groupChats/$groupId/messages').push().key;
    if (messageId == null) throw StateError('Firebase no pudo generar el ID de la encuesta.');
    final displayName = user.displayName?.trim().isNotEmpty == true
        ? user.displayName!.trim()
        : (user.email?.split('@').first ?? uid);
    final poll = await _streamChatBridge.createPoll(
      uid: uid,
      displayName: displayName,
      channelId: groupId,
      channelName: channelName,
      memberUids: memberUids,
      messageId: messageId,
      draft: draft,
    );
    _requireUid(uid);
    try {
      final payload = chatPollRtdbPayload(
        poll: poll,
        messageId: messageId,
        createdBy: uid,
        createdAt: _clock(),
      );
      await _database.ref('groupChats/$groupId/polls/${poll.id}').set(payload);
      _requireUid(uid);
    } catch (error) {
      throw StateError('Encuesta creada en Stream, pero Firebase no confirmó su copia. Sincronización parcial; detalle: $error');
    }
  }

  @override
  Future<void> castPollVote({
    required String uid,
    required String groupId,
    required String messageId,
    required String pollId,
    required String optionId,
  }) async {
    _requireUid(uid);
    final membersSnapshot = await _database.ref('groupChats/$groupId/meta/members').get();
    groupChatMemberUids(membersSnapshot.value, uid);
    _requireUid(uid);
    final pollSnapshot = await _database.ref('groupChats/$groupId/polls/$pollId').get();
    final pollValue = pollSnapshot.value;
    if (pollValue is! Map || pollValue['messageId'] != messageId ||
        pollValue['options'] is! Map ||
        !(pollValue['options'] as Map).containsKey(optionId)) {
      throw StateError('La encuesta u opción no existe en Firebase.');
    }
    await _streamChatBridge.castPollVote(
      uid: uid,
      channelId: groupId,
      messageId: messageId,
      pollId: pollId,
      optionId: optionId,
    );
    _requireUid(uid);
    try {
      await _database.ref('groupChats/$groupId/polls/$pollId/votes/$uid').set(
        chatPollVoteRtdbPayload(optionId: optionId, votedAt: _clock()),
      );
      _requireUid(uid);
    } catch (error) {
      throw StateError('Voto confirmado en Stream, pero Firebase no confirmó su copia. Sincronización parcial; detalle: $error');
    }
  }

  @override
  Future<void> sendMessage({
    required String uid,
    required String groupId,
    required String text,
  }) async {
    _requireUid(uid);

    final normalized = text.trim();
    if (normalized.isEmpty) throw ArgumentError('Escribe un mensaje.');
    // Fail closed: verify RTDB membership before creating an outbox item
    // or asking Stream to create/send to a channel.
    final membersSnapshot =
        await _database.ref('groupChats/$groupId/meta/members').get();
    final memberUids = groupChatMemberUids(membersSnapshot.value, uid);
    _requireUid(uid);
    final timestamp = _clock();
    final queued = await _outboxStore.enqueueText(
      uid: uid,
      channelId: groupId,
      channelType: 'group',
      text: normalized,
      timestamp: timestamp,
    );
    final user = _auth.currentUser;
    if (user == null || user.uid != uid) {
      throw StateError('La sesión cambió; vuelve a abrir el grupo.');
    }
    final displayName = user.displayName?.trim().isNotEmpty == true
        ? user.displayName!.trim()
        : (user.email?.split('@').first ?? uid);
    var streamDelivered = false;
    try {
      await _streamChatBridge.sendText(
        uid: uid,
        displayName: displayName,
        channelId: groupId,
        channelName: 'Grupo',
        memberUids: memberUids,
        messageId: queued.id,
        text: normalized,
      );
      streamDelivered = true;
    } catch (_) {
      // Keep the local item and attempt the Firebase backup.
    }
    if (streamDelivered) {
      await _outboxStore.markSynced(
        uid: uid,
        id: queued.id,
        destination: 'stream',
      );
    }
    final ref = _database
        .ref('groupChats/$groupId/messages')
        .child(queued.id);
    var firebaseDelivered = false;
    try {
      await ref.set(groupMessagePayload(
        senderUid: uid,
        text: normalized,
        timestamp: timestamp,
      ));
      await _outboxStore.markSynced(
        uid: uid,
        id: queued.id,
        destination: 'firebase',
      );
      firebaseDelivered = true;
    } catch (_) {
      if (!streamDelivered) rethrow;
    }
    if (!streamDelivered && !firebaseDelivered) {
      throw StateError('El mensaje quedó pendiente en el almacenamiento local.');
    }
    _requireUid(uid);
  }

  @override
  Stream<Map<String, ChatPresence>> watchPresence({required String uid, required String groupId}) async* {
    _requireUid(uid);
    await for (final event in _database.ref('groupChats/$groupId/presence').onValue) {
      _requireUid(uid);
      final result = <String, ChatPresence>{};
      for (final child in event.snapshot.children) {
        if (child.key == null) continue;
        try { result[child.key!] = ChatPresence.fromMap(child.value); } on FormatException { }
      }
      yield result;
    }
  }

  @override
  Stream<Map<String, GroupChatTyping>> watchTyping({required String uid, required String groupId}) async* {
    _requireUid(uid);
    await for (final event in _database.ref('groupChats/$groupId/typing').onValue) {
      _requireUid(uid);
      final result = <String, GroupChatTyping>{};
      for (final child in event.snapshot.children) {
        if (child.key == null) continue;
        try {
          final state = GroupChatTyping.fromValue(child.value);
          if (state.isTyping && _clock() - state.updatedAt <= 10000) result[child.key!] = state;
        } on FormatException {}
      }
      yield result;
    }
  }

  @override
  Future<void> setTyping({required String uid, required String groupId, required bool isTyping}) async {
    _requireUid(uid);
    final ref = _database.ref('groupChats/$groupId/typing/$uid');
    if (isTyping) {
      await ref.onDisconnect().set({'isTyping': false, 'updatedAt': ServerValue.timestamp});
      await ref.set({'isTyping': true, 'updatedAt': ServerValue.timestamp});
    } else {
      await ref.set({'isTyping': false, 'updatedAt': ServerValue.timestamp});
    }
    _requireUid(uid);
  }

  @override
  Stream<Map<String, GroupMemberPermissions>> watchPermissions({required String uid, required String groupId}) async* {
    _requireUid(uid);
    await for (final event in _database.ref('groupChats/$groupId/permissions').onValue) {
      _requireUid(uid);
      final result = <String, GroupMemberPermissions>{};
      for (final child in event.snapshot.children) {
        if (child.key == null) continue;
        result[child.key!] = GroupMemberPermissions.fromValue(child.value);
      }
      yield result;
    }
  }

  @override
  Future<void> setMemberPermissions({required String uid, required String groupId, required String memberUid, required GroupMemberPermissions permissions}) async {
    _requireUid(uid);
    if (memberUid.trim().isEmpty || memberUid == uid) throw ArgumentError('No puedes editar tus propios permisos desde aquí.');
    await _database.ref('groupChats/$groupId/permissions/$memberUid').set(permissions.toMap());
    _requireUid(uid);
  }

  @override
  Future<void> removeMember({required String uid, required String groupId, required String memberUid}) async {
    _requireUid(uid);
    if (memberUid.trim().isEmpty || memberUid == uid) throw ArgumentError('No puedes quitarte desde este control.');
    await _membershipSyncClient.apply(
      uid: uid,
      groupId: groupId,
      memberUid: memberUid,
      eventType: 'membership_removed',
    );
    _requireUid(uid);
  }

  @override
  Future<void> setOnline({required String uid, required String groupId}) async {
    _requireUid(uid);
    final ref = _database.ref('groupChats/$groupId/presence/$uid');
    await ref.onDisconnect().set({'online': false, 'lastSeen': ServerValue.timestamp});
    await ref.set({'online': true, 'lastSeen': ServerValue.timestamp});
    _requireUid(uid);
  }

  @override
  Future<void> setOffline({required String uid, required String groupId}) async {
    if (_auth.currentUser?.uid != uid) return;
    await _database.ref('groupChats/$groupId/presence/$uid').set({'online': false, 'lastSeen': ServerValue.timestamp});
  }
}
