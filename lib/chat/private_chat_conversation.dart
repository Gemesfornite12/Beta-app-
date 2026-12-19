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

Map<String, Object> privateChatMessagePayload({
  required String senderUid,
  required String text,
  required int timestamp,
}) {
  final normalizedUid = senderUid.trim();
  final normalizedText = text.trim();
  if (normalizedUid.isEmpty || normalizedText.isEmpty) {
    throw ArgumentError('El remitente y el mensaje son obligatorios.');
  }
  if (normalizedText.length > 4000) {
    throw ArgumentError.value(text, 'text', 'Máximo 4000 caracteres.');
  }
  if (timestamp <= 0) {
    throw ArgumentError.value(timestamp, 'timestamp', 'Debe ser positivo.');
  }
  return {
    'senderUid': normalizedUid,
    'text': normalizedText,
    'timestamp': timestamp,
  };
}

class PrivateChatMessage {
  const PrivateChatMessage({
    required this.id,
    required this.senderUid,
    required this.text,
    required this.timestamp,
  });

  final String id;
  final String senderUid;
  final String text;
  final int timestamp;

  factory PrivateChatMessage.fromMap(String id, Map<Object?, Object?> map) {
    final senderUid = map['senderUid'];
    final text = map['text'];
    final timestamp = map['timestamp'];
    if (id.trim().isEmpty ||
        senderUid is! String ||
        senderUid.trim().isEmpty ||
        text is! String ||
        text.trim().isEmpty ||
        text.length > 4000 ||
        timestamp is! num ||
        timestamp <= 0) {
      throw const FormatException('Mensaje privado no válido.');
    }
    return PrivateChatMessage(
      id: id,
      senderUid: senderUid,
      text: text,
      timestamp: timestamp.toInt(),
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
    );
