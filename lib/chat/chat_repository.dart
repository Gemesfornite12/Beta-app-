import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';

import 'chat_media_upload.dart';
import 'chat_message_schema.dart';

const omniRealtimeDatabaseUrl =
    'https://omnistudio-caaf5-default-rtdb.firebaseio.com';

class ChatChannel {
  const ChatChannel({
    required this.id,
    required this.name,
    this.description = '',
    this.iconEmoji = '💬',
    this.isDirect = false,
    this.isGroup = false,
    this.lastMessage = '',
    this.lastMessageTimestamp = 0,
    this.lastMessageMediaType = '',
    this.lastMessageMediaUrl,
    this.lastMessageMediaThumbnail,
    String creatorEmail = '',
    List<Object?> members = const [],
    List<String> memberUids = const [],
    String creatorUid = '',
  })  : _membershipCreatorEmail = creatorEmail,
        _membershipMembers = members,
        _memberUids = memberUids,
        _creatorUid = creatorUid;

  final String id;
  final String name;
  final String description;
  final String iconEmoji;
  final bool isDirect;
  final bool isGroup;
  final String lastMessage;
  final int lastMessageTimestamp;
  final String lastMessageMediaType;
  final String? lastMessageMediaUrl;
  final String? lastMessageMediaThumbnail;
  String? get lastMessagePreviewUrl => lastMessageMediaType == 'video'
      ? lastMessageMediaThumbnail
      : (lastMessageMediaType == 'image' || lastMessageMediaType == 'gif')
          ? lastMessageMediaUrl
          : null;
  final String _membershipCreatorEmail;
  final List<Object?> _membershipMembers;
  final List<String> _memberUids;

  List<String> get memberEmails {
    final emails = <String>{
      _membershipCreatorEmail.trim().toLowerCase(),
      for (final member in _membershipMembers)
        if (member is Map && member['email'] is String)
          (member['email'] as String).trim().toLowerCase(),
    };
    emails.removeWhere((email) => email.isEmpty);
    return emails.toList(growable: false);
  }

  factory ChatChannel.fromMap(String key, Map<Object?, Object?> map) =>
      ChatChannel.fromData(key, map);

  bool includesUid(String uid) => uid.isNotEmpty && (_memberUids.contains(uid) || _creatorUid == uid);

  final String _creatorUid;

  bool includesEmail(String email) {
    final normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.isEmpty) return false;
    return _membershipMembers.any((member) {
          if (member is Map) {
            return _string(member['email']).trim().toLowerCase() ==
                normalizedEmail;
          }
          return false;
        }) ||
        _membershipCreatorEmail.trim().toLowerCase() == normalizedEmail;
  }

  static ChatChannel fromData(String key, Map<Object?, Object?> map) {
    final latest = _latestMessageMap(map['messages']);
    final storedPreview = _string(map['lastMessageText']).isNotEmpty
        ? _string(map['lastMessageText'])
        : _string(map['lastMessage']);
    final latestTimestamp = _integer(map['lastMessageTimestamp']);
    return ChatChannel(
      id: _string(map['id']).isEmpty ? key : _string(map['id']),
      name: _string(map['name']),
      description: _string(map['description']),
      iconEmoji: _string(map['iconEmoji']).isEmpty
          ? '💬'
          : _string(map['iconEmoji']),
      isDirect: map['isDirect'] == true,
      isGroup: map['isGroup'] == true,
      lastMessage: storedPreview.isNotEmpty
          ? storedPreview
          : _string(latest?['text']),
      lastMessageTimestamp: latestTimestamp > 0
          ? latestTimestamp
          : _integer(latest?['timestamp']),
      lastMessageMediaType: _string(latest?['mediaType']),
      lastMessageMediaUrl: _nullableString(latest?['mediaUrl']),
      lastMessageMediaThumbnail: _nullableString(latest?['mediaThumbnail']),
      creatorEmail: _string(map['creatorEmail']),
      members: _asMembers(map['members']),
      creatorUid: _string(map['creatorUid']),
      memberUids: _asMemberUids(map['membersByUid']),
    );
  }
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.channelId,
    required this.senderName,
    required this.senderEmail,
    this.senderId = '',
    required this.text,
    required this.timestamp,
    this.mediaType = '',
    this.mediaUrl,
    this.mediaThumbnail,
    this.deliveryStatus = 'enviado',
    this.reactions = '',
    this.audioDurationMs = 0,
    this.audioWaveform = const [],
  });

  final String id;
  final String channelId;
  final String senderName;
  final String senderEmail;
  final String senderId;
  final String text;
  final int timestamp;
  final String mediaType;
  final String? mediaUrl;
  final String? mediaThumbnail;
  final String deliveryStatus;
  final String reactions;
  final int audioDurationMs;
  final List<double> audioWaveform;

  factory ChatMessage.fromMap(
    String key,
    String channelId,
    Map<Object?, Object?> map,
  ) => ChatMessage(
        id: _string(map['firestoreId']).isEmpty
            ? key
            : _string(map['firestoreId']),
        channelId: _string(map['channelId']).isEmpty
            ? channelId
            : _string(map['channelId']),
        senderName: _string(map['senderName']).isEmpty
            ? 'Usuario'
            : _string(map['senderName']),
        senderEmail: _string(map['senderEmail']),
        senderId: _string(map['senderId']),
        text: _string(map['text']),
        timestamp: _integer(map['timestamp']),
        mediaType: _string(map['mediaType']),
        mediaUrl: _nullableString(map['mediaUrl']),
        mediaThumbnail: _nullableString(map['mediaThumbnail']),
        deliveryStatus: _string(map['deliveryStatus']).isEmpty
            ? 'enviado'
            : _string(map['deliveryStatus']),
        reactions: _string(map['reactions']),
        audioDurationMs: _integer(map['audioDurationMs']),
        audioWaveform: _asDoubleList(map['audioWaveform']),
      );
}

abstract interface class ChatRepository {
  Future<List<ChatChannel>> loadChannels(String uid);
  Future<List<ChatMessage>> loadMessages(String uid, String channelId);
  Stream<List<ChatMessage>> watchMessages(String uid, String channelId);
  Future<void> sendText(String uid, String channelId, String text);
  @override
  Future<void> sendVoiceNote({required String uid, required String channelId, required String filePath, required String mimeType, required int durationMs, required List<double> waveform}) async {
    await _requireUidChannelMembership(uid, channelId);
    final normalizedMime = mimeType.split(';').first.trim().toLowerCase();
    if (!const {'audio/ogg', 'audio/opus', 'audio/mp4'}.contains(normalizedMime)) throw const FormatException('Formato de nota de voz no admitido.');
    if (durationMs <= 0 || waveform.length > 48 || waveform.any((x) => !x.isFinite || x < 0 || x > 1)) throw const FormatException('Duración o forma de onda no válida.');
    final user = _requireUserForUid(uid);
    final email = user.email?.trim() ?? '';
    if (email.isEmpty) throw StateError('La cuenta autenticada no tiene un correo disponible.');
    final extension = normalizedMime == 'audio/mp4' ? 'm4a' : 'ogg';
    final uploaded = await _mediaUploadGateway.upload(uid: uid, filePath: filePath, fileName: 'voice-note.$extension', mimeType: normalizedMime, mediaType: 'audio');
    await _requireUidChannelMembership(uid, channelId);
    final currentUser = _requireUserForUid(uid);
    final currentEmail = currentUser.email?.trim() ?? '';
    if (currentEmail.isEmpty || currentEmail.toLowerCase() != email.toLowerCase()) throw StateError('La cuenta cambió durante la subida. Vuelve a abrir Chat.');
    final senderName = currentUser.displayName?.trim().isNotEmpty == true ? currentUser.displayName!.trim() : email.split('@').first;
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final messageRef = _realtimeDatabase.ref('chats/$channelId/messages').push();
    final messageId = messageRef.key;
    if (messageId == null) throw StateError('Firebase no pudo generar el identificador del mensaje.');
    final payload = betaChatVoiceNoteMessage(messageId: messageId, channelId: channelId, senderId: currentUser.uid, senderName: senderName, senderEmail: email, timestamp: timestamp, mediaUrl: uploaded.publicUrl, durationMs: durationMs, waveform: waveform);
    await messageRef.set(payload);
    await _updateChannelPreview(uid: uid, channelId: channelId, text: payload['text'] as String, timestamp: timestamp, senderName: senderName);
  }

  @override
  Future<void> sendAttachment({
    required String uid,
    required String channelId,
    required String filePath,
    required String fileName,
    required String mimeType,
    required String mediaType,
    required String? thumbnailPath,
    required String caption,
  }) async {
    if (mediaType != 'image' && mediaType != 'video' && mediaType != 'gif') {
      throw ArgumentError.value(mediaType, 'mediaType', 'Solo se admiten imágenes, videos y GIFs.');
    }
    if (mediaType == 'video' && (thumbnailPath == null || thumbnailPath.isEmpty)) {
      throw StateError('No se pudo preparar una miniatura real del video.');
    }
    await _requireChannelMembership(uid, channelId);
    final user = _requireUserForUid(uid);
    final email = user.email?.trim() ?? '';
    if (email.isEmpty) {
      throw StateError('La cuenta autenticada no tiene un correo disponible.');
    }

    final uploaded = await _mediaUploadGateway.upload(
      uid: uid,
      filePath: filePath,
      fileName: fileName,
      mimeType: mimeType,
      mediaType: mediaType,
    );
    var mediaThumbnail = mediaType == 'image' ? uploaded.publicUrl : null;
    if (mediaType == 'video') {
      final uploadedThumbnail = await _mediaUploadGateway.upload(
        uid: uid,
        filePath: thumbnailPath!,
        fileName: 'video-preview.jpg',
        mimeType: 'image/jpeg',
        mediaType: 'image',
      );
      mediaThumbnail = uploadedThumbnail.publicUrl;
    }

    // Do not target a different account if sign-out/account switching occurred during upload.
    final currentUser = _requireUserForUid(uid);
    final currentEmail = currentUser.email?.trim() ?? '';
    if (currentEmail.isEmpty || currentEmail.toLowerCase() != email.toLowerCase()) {
      throw StateError('La cuenta cambió durante la subida. Vuelve a abrir Chat.');
    }

    final captionText = caption.trim();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final senderName = currentUser.displayName?.trim().isNotEmpty == true
        ? currentUser.displayName!.trim()
        : email.split('@').first;
    final messageRef = _realtimeDatabase
        .ref('chats/$channelId/messages')
        .push();
    final messageId = messageRef.key;
    if (messageId == null) {
      throw StateError('Firebase no pudo generar el identificador del mensaje.');
    }

    final message = betaChatAttachmentMessage(
      messageId: messageId,
      channelId: channelId,
      senderName: senderName,
      senderEmail: email,
      caption: captionText,
      timestamp: timestamp,
      mediaType: mediaType,
      mediaUrl: uploaded.publicUrl,
      mediaThumbnail: mediaThumbnail ?? '',
    );
    // RTDB is the primary write. Upload completion alone is not success; await set().
    await messageRef.set(message);
    await _updateChannelPreview(
      uid: uid,
      channelId: channelId,
      text: message['text'] as String,
      timestamp: timestamp,
      senderName: senderName,
    );
  }
}

String _string(Object? value) => value is String ? value : '';
String? _nullableString(Object? value) => value is String ? value : null;
int _integer(Object? value) => value is num ? value.toInt() : 0;
List<String> _asMemberUids(Object? value) => value is Map ? value.keys.whereType<String>().toList(growable: false) : const [];
List<Object?> _asMembers(Object? value) => value is List ? value.cast<Object?>() : const [];
List<double> _asDoubleList(Object? value) => value is List ? value.whereType<num>().map((x) => x.toDouble()).where((x) => x.isFinite && x >= 0 && x <= 1).take(48).toList() : const [];

Map<Object?, Object?>? _latestMessageMap(Object? value) {
  if (value is! Map) return null;
  Map<Object?, Object?>? latest;
  var latestTimestamp = -1;
  for (final candidate in value.values) {
    if (candidate is! Map) continue;
    final message = Map<Object?, Object?>.from(candidate);
    final timestamp = _integer(message['timestamp']);
    if (timestamp >= latestTimestamp) {
      latest = message;
      latestTimestamp = timestamp;
    }
  }
  return latest;
}
