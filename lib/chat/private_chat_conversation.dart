import 'package:stream_chat_flutter/stream_chat_flutter.dart';
import 'chat_poll.dart';
import 'private_chat_request.dart';
import 'chat_repository.dart';

String privateChatConversationId(String firstUid, String secondUid) {
  final first = firstUid.trim();
  final second = secondUid.trim();
  if (first.isEmpty || second.isEmpty || first == second) {
    throw ArgumentError('Los participantes deben ser dos UID distintos.');
  }
  final participants = [first, second]..sort();
  return '${participants[0]}__${participants[1]}';
}

Map<String, Object> privateChatConversationMetaPayload({
  required PrivateChatRequest request,
  required int timestamp,
}) {
  if (request.status != PrivateChatRequestStatus.accepted) {
    throw StateError('Solo una solicitud aceptada puede crear un chat privado.');
  }
  if (timestamp <= 0) {
    throw ArgumentError.value(timestamp, 'timestamp', 'Debe ser positivo.');
  }
  final participants = [request.requesterUid, request.targetUid]..sort();
  return {
    'participantA': participants[0],
    'participantB': participants[1],
    'members': {participants[0]: true, participants[1]: true},
    'createdAt': timestamp,
    'updatedAt': timestamp,
  };
}

List<String> privateChatMemberUids(Object? value, String uid) {
  if (uid.trim().isEmpty || value is! Map || value[uid] != true) {
    throw StateError('No eres participante de esta conversación privada.');
  }
  return value.entries
      .where((entry) => entry.value == true && entry.key is String)
      .map((entry) => entry.key as String)
      .toList(growable: false);
}

Map<String, Object> privateChatMessagePayload({
  required String senderUid,
  required String text,
  required int timestamp,
  String? parentId,
  String mediaType = '',
  String? mediaUrl,
  String? mediaThumbnail,
  String? fileName,
  int audioDurationMs = 0,
  List<num> audioWaveform = const [],
}) {
  final normalizedUid = senderUid.trim();
  final normalizedText = text.trim();
  const mediaTypes = {'image', 'video', 'gif', 'audio', 'document'};
  final normalizedMediaType = mediaType.trim();
  final normalizedMediaUrl = mediaUrl?.trim();
  final hasMedia = normalizedMediaType.isNotEmpty &&
      mediaTypes.contains(normalizedMediaType) &&
      normalizedMediaUrl != null &&
      Uri.tryParse(normalizedMediaUrl)?.scheme == 'https';
  if (normalizedUid.isEmpty || (normalizedText.isEmpty && !hasMedia)) {
    throw ArgumentError('El remitente y el texto o archivo son obligatorios.');
  }
  if (normalizedMediaType.isNotEmpty && !hasMedia) {
    throw ArgumentError('Los datos del archivo no son válidos.');
  }
  if (normalizedText.length > 4000 || audioDurationMs < 0 ||
      audioWaveform.any((sample) => !sample.isFinite || sample < 0 || sample > 1)) {
    throw ArgumentError('El contenido multimedia no es válido.');
  }
  if (mediaThumbnail != null &&
      Uri.tryParse(mediaThumbnail.trim())?.scheme != 'https') {
    throw ArgumentError.value(mediaThumbnail, 'mediaThumbnail');
  }
  if (timestamp <= 0) {
    throw ArgumentError.value(timestamp, 'timestamp', 'Debe ser positivo.');
  }
  final normalizedParentId = parentId?.trim();
  if (normalizedParentId != null && (normalizedParentId.isEmpty || normalizedParentId.length > 64)) {
    throw ArgumentError.value(parentId, 'parentId', 'Referencia de hilo no válida.');
  }
  return {
    'senderUid': normalizedUid,
    'text': normalizedText,
    'timestamp': timestamp,
    if (normalizedParentId != null) 'parentId': normalizedParentId,
    if (hasMedia) 'mediaType': normalizedMediaType,
    if (hasMedia) 'mediaUrl': normalizedMediaUrl,
    if (mediaThumbnail != null) 'mediaThumbnail': mediaThumbnail.trim(),
    if (fileName != null && fileName.trim().isNotEmpty) 'fileName': fileName.trim(),
    if (audioDurationMs > 0) 'audioDurationMs': audioDurationMs,
    if (audioWaveform.isNotEmpty) 'audioWaveform': audioWaveform,
  };
}

class PrivateChatMessage {
  const PrivateChatMessage({
    required this.id,
    required this.senderUid,
    required this.text,
    required this.timestamp,
    this.parentId,
    this.mediaType = '',
    this.mediaUrl,
    this.mediaThumbnail,
    this.fileName,
    this.audioDurationMs = 0,
    this.audioWaveform = const [],
    this.poll,
    this.reactions = '',
    this.reactionByUid = const {},
  });

  final String id;
  final String senderUid;
  final String text;
  final int timestamp;
  final String? parentId;
  final String mediaType;
  final String? mediaUrl;
  final String? mediaThumbnail;
  final String? fileName;
  final int audioDurationMs;
  final List<double> audioWaveform;
  final Poll? poll;
  final String reactions;
  final Map<String, String> reactionByUid;

  factory PrivateChatMessage.fromMap(String id, Map<Object?, Object?> map) {
    final senderUid = map['senderUid'];
    final text = map['text'];
    final timestamp = map['timestamp'];
    final parentId = map['parentId'];
    final mediaType = map['mediaType'] ?? '';
    final mediaUrl = map['mediaUrl'];
    final mediaThumbnail = map['mediaThumbnail'];
    final fileName = map['fileName'];
    final duration = map['audioDurationMs'] ?? 0;
    final waveformValue = map['audioWaveform'] ?? const [];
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
    if (id.trim().isEmpty || senderUid is! String || senderUid.trim().isEmpty ||
        text is! String || (text.trim().isEmpty && !hasMedia && poll == null) || text.length > 4000 ||
        timestamp is! num || timestamp <= 0 ||
        (mediaType != '' && !hasMedia) ||
        (mediaThumbnail != null && (mediaThumbnail is! String || Uri.tryParse(mediaThumbnail)?.scheme != 'https')) ||
        (fileName != null && fileName is! String) ||
        duration is! num || duration < 0 ||
        waveformValue is! List || waveformValue.any((v) => v is! num || !v.isFinite || v < 0 || v > 1) ||
        (parentId != null && (parentId is! String || parentId.trim().isEmpty || parentId.length > 64 || parentId == id))) {
      throw const FormatException('Mensaje privado no válido.');
    }
    return PrivateChatMessage(
      id: id, senderUid: senderUid, text: text, timestamp: timestamp.toInt(),
      parentId: parentId as String?, mediaType: mediaType as String,
      mediaUrl: mediaUrl as String?, mediaThumbnail: mediaThumbnail as String?,
      fileName: fileName as String?, audioDurationMs: duration.toInt(),
      audioWaveform: waveformValue.map((v) => (v as num).toDouble()).toList(growable: false),
      poll: poll,
      reactions: reactions,
      reactionByUid: reactionByUid,
    );
  }
}


/// Adapts the secure private-chat schema to the shared conversation renderer.
ChatMessage privateChatMessageToChatMessage(
  PrivateChatMessage message,
  String conversationId,
) => ChatMessage(
      id: message.id,
      channelId: conversationId,
      senderName: message.senderUid,
      senderEmail: '',
      senderId: message.senderUid,
      text: message.text,
      timestamp: message.timestamp,
      mediaType: message.mediaType,
      mediaUrl: message.mediaUrl,
      mediaThumbnail: message.mediaThumbnail,
      mediaFileName: message.fileName,
      audioDurationMs: message.audioDurationMs,
      audioWaveform: message.audioWaveform,
      reactions: message.reactions,
      reactionByUid: message.reactionByUid,
    );

