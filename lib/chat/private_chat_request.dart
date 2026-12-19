enum PrivateChatRequestStatus { pending, accepted, rejected }

class PrivateChatRequest {
  const PrivateChatRequest({
    required this.requesterUid,
    required this.targetUid,
    required this.status,
    required this.message,
    required this.createdAt,
    required this.updatedAt,
  });

  final String requesterUid;
  final String targetUid;
  final PrivateChatRequestStatus status;
  final String message;
  final int createdAt;
  final int updatedAt;

  factory PrivateChatRequest.fromMap(Map<Object?, Object?> map) {
    final requesterUid = map['requesterUid'];
    final targetUid = map['targetUid'];
    final statusValue = map['status'];
    final messageValue = map['message'] ?? '';
    final createdAt = map['createdAt'];
    final updatedAt = map['updatedAt'];

    if (requesterUid is! String ||
        requesterUid.trim().isEmpty ||
        targetUid is! String ||
        targetUid.trim().isEmpty ||
        requesterUid == targetUid ||
        statusValue is! String ||
        messageValue is! String ||
        messageValue.length > 500 ||
        createdAt is! num ||
        updatedAt is! num ||
        createdAt <= 0 ||
        updatedAt <= 0) {
      throw const FormatException('Registro de solicitud de chat no válido.');
    }

    final status = switch (statusValue) {
      'pending' => PrivateChatRequestStatus.pending,
      'accepted' => PrivateChatRequestStatus.accepted,
      'rejected' => PrivateChatRequestStatus.rejected,
      _ => throw const FormatException('Estado de solicitud de chat desconocido.'),
    };

    return PrivateChatRequest(
      requesterUid: requesterUid,
      targetUid: targetUid,
      status: status,
      message: messageValue,
      createdAt: createdAt.toInt(),
      updatedAt: updatedAt.toInt(),
    );
  }
}

/// RTDB path remains outside the legacy broadly-readable chats node.
String privateChatRequestPath(String targetUid, String requesterUid) {
  if (targetUid.trim().isEmpty ||
      requesterUid.trim().isEmpty ||
      targetUid == requesterUid) {
    throw ArgumentError('Los UID deben ser válidos y no pueden ser iguales.');
  }
  return 'social_test/chatRequests/$targetUid/$requesterUid';
}

Map<String, Object> privateChatRequestPendingPayload({
  required String requesterUid,
  required String targetUid,
  required String message,
  required int timestamp,
}) {
  privateChatRequestPath(targetUid, requesterUid);
  final normalizedMessage = message.trim();
  if (normalizedMessage.length > 500) {
    throw ArgumentError.value(message, 'message', 'Máximo 500 caracteres.');
  }
  if (timestamp <= 0) {
    throw ArgumentError.value(timestamp, 'timestamp', 'Debe ser positivo.');
  }
  return {
    'requesterUid': requesterUid,
    'targetUid': targetUid,
    'status': 'pending',
    if (normalizedMessage.isNotEmpty) 'message': normalizedMessage,
    'createdAt': timestamp,
    'updatedAt': timestamp,
  };
}

/// Returns only the fields the recipient may change.
/// Firebase rules must enforce the same restriction server-side.
Map<String, Object> privateChatRequestResponsePatch({
  required String currentUid,
  required String targetUid,
  required String requesterUid,
  required PrivateChatRequestStatus nextStatus,
  required int timestamp,
}) {
  if (currentUid != targetUid) {
    throw StateError('Solo el destinatario puede responder esta solicitud.');
  }
  if (requesterUid == targetUid || requesterUid.trim().isEmpty) {
    throw ArgumentError('Participantes no válidos.');
  }
  if (nextStatus != PrivateChatRequestStatus.accepted &&
      nextStatus != PrivateChatRequestStatus.rejected) {
    throw ArgumentError('La respuesta debe ser accepted o rejected.');
  }
  if (timestamp <= 0) {
    throw ArgumentError.value(timestamp, 'timestamp', 'Debe ser positivo.');
  }
  return {
    'status': nextStatus.name,
    'updatedAt': timestamp,
  };
}
