/// Serializes a user-confirmed Chat attachment using the established Beta RTDB
/// message field names. Binary metadata stays in the uploaded object; Flutter
/// never writes the read-only Firestore compatibility index.
Map<String, Object?> betaChatTextMessage({
  required String messageId,
  required String channelId,
  required String senderId,
  required String senderName,
  required String senderEmail,
  required String text,
  required int timestamp,
}) {
  if (senderId.trim().isEmpty) {
    throw ArgumentError.value(senderId, 'senderId', 'Se requiere el UID autenticado.');
  }
  return {
    'firestoreId': messageId,
    'channelId': channelId,
    'senderId': senderId,
    'senderName': senderName,
    'senderEmail': senderEmail,
    'text': text.trim(),
    'timestamp': timestamp,
    'mediaType': '',
    'reactions': '',
    'deliveryStatus': 'enviado',
    'sentTimestamp': timestamp,
    'deliveredTimestamp': 0,
    'seenTimestamp': 0,
    'seenBy': '',
  };
}

Map<String, Object?> betaChatAttachmentMessage({
  required String messageId,
  required String channelId,
  required String senderId,
  required String senderName,
  required String senderEmail,
  required String caption,
  required int timestamp,
  required String mediaType,
  required String mediaUrl,
  required String mediaThumbnail,
}) {
  if (senderId.trim().isEmpty) {
    throw ArgumentError.value(senderId, 'senderId', 'Se requiere el UID autenticado.');
  }
  if (mediaType != 'image' && mediaType != 'video' && mediaType != 'gif') {
    throw ArgumentError.value(mediaType, 'mediaType', 'Solo se admiten imágenes, videos y GIFs.');
  }
  if (mediaUrl.isEmpty || (mediaType != 'gif' && mediaThumbnail.isEmpty)) {
    throw ArgumentError('El archivo y su vista previa deben estar cargados antes del envío.');
  }
  return {
    'firestoreId': messageId,
    'channelId': channelId,
    'senderId': senderId,
    'senderName': senderName,
    'senderEmail': senderEmail,
    'text': caption.trim().isNotEmpty
        ? caption.trim()
        : switch (mediaType) {
            'image' => '📷 Foto adjunta',
            'video' => '🎥 Video adjunto',
            'gif' => '🎭 GIF adjunto',
            _ => 'Archivo adjunto',
          },
    'timestamp': timestamp,
    'mediaType': mediaType,
    'mediaUrl': mediaUrl,
    'mediaThumbnail': mediaThumbnail,
    'reactions': '',
    'deliveryStatus': 'enviado',
    'sentTimestamp': timestamp,
    'deliveredTimestamp': 0,
    'seenTimestamp': 0,
    'seenBy': '',
  };
}


/// Serializes a recorded voice note without changing Beta's RTDB message keys.
/// The additional duration/waveform fields are optional presentation metadata.
Map<String, Object?> betaChatVoiceNoteMessage({
  required String messageId,
  required String channelId,
  required String senderId,
  required String senderName,
  required String senderEmail,
  required int timestamp,
  required String mediaUrl,
  required int durationMs,
  required List<double> waveform,
}) {
  if (senderId.trim().isEmpty) {
    throw ArgumentError.value(senderId, 'senderId', 'Se requiere el UID autenticado.');
  }
  if (mediaUrl.trim().isEmpty || durationMs <= 0) {
    throw ArgumentError('La nota de voz debe tener un archivo y una duración válida.');
  }
  if (waveform.length > 48 || waveform.any((sample) => !sample.isFinite || sample < 0 || sample > 1)) {
    throw ArgumentError.value(waveform, 'waveform', 'La forma de onda no es válida.');
  }
  final seconds = (durationMs / 1000).round();
  final label = '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  return {
    'firestoreId': messageId,
    'channelId': channelId,
    'senderId': senderId,
    'senderName': senderName,
    'senderEmail': senderEmail,
    'text': '🎙 Nota de voz · $label',
    'timestamp': timestamp,
    'mediaType': 'audio',
    'mediaUrl': mediaUrl,
    'mediaThumbnail': '',
    'audioDurationMs': durationMs,
    'audioWaveform': waveform,
    'reactions': '',
    'deliveryStatus': 'enviado',
    'sentTimestamp': timestamp,
    'deliveredTimestamp': 0,
    'seenTimestamp': 0,
    'seenBy': '',
  };
}

/// Adds a recipient to Beta's comma-separated `seenBy` field without duplicates.
/// This only builds data; callers must still enforce authenticated membership.
String betaMergeSeenBy(String existing, String recipientEmail) {
  final recipient = recipientEmail.trim();
  if (recipient.isEmpty) {
    throw ArgumentError.value(recipientEmail, 'recipientEmail', 'Se requiere el correo del lector.');
  }
  final readers = <String>[];
  for (final value in existing.split(',')) {
    final email = value.trim();
    if (email.isEmpty || readers.any((item) => item.toLowerCase() == email.toLowerCase())) {
      continue;
    }
    readers.add(email);
  }
  if (!readers.any((email) => email.toLowerCase() == recipient.toLowerCase())) {
    readers.add(recipient);
  }
  return readers.join(', ');
}

/// Builds an RTDB patch for delivery without downgrading a read message.
/// It performs no network or Firebase operation.
Map<String, Object?> betaChatDeliveredReceiptPatch({
  required String currentStatus,
  required int currentDeliveredTimestamp,
  required int timestamp,
}) {
  if (timestamp <= 0) {
    throw ArgumentError.value(timestamp, 'timestamp', 'La fecha debe ser positiva.');
  }
  final status = currentStatus.trim().toLowerCase();
  if (status == 'visto' || status == 'enviando' || status == 'error') {
    return const <String, Object?>{};
  }
  if (status == 'entregado' && currentDeliveredTimestamp > 0) {
    return const <String, Object?>{};
  }
  return <String, Object?>{
    'deliveryStatus': 'entregado',
    'deliveredTimestamp': timestamp,
  };
}

/// Builds an RTDB patch for a read receipt using the established Beta fields.
/// This only builds data; it does not write to Firebase.
Map<String, Object?> betaChatSeenReceiptPatch({
  required String currentStatus,
  required String currentSeenBy,
  required int currentSeenTimestamp,
  required String recipientEmail,
  required int timestamp,
}) {
  if (timestamp <= 0) {
    throw ArgumentError.value(timestamp, 'timestamp', 'La fecha debe ser positiva.');
  }
  final recipient = recipientEmail.trim();
  if (recipient.isEmpty) {
    throw ArgumentError.value(recipientEmail, 'recipientEmail', 'Se requiere el correo del lector.');
  }
  final hasRecipient = currentSeenBy
      .split(',')
      .map((email) => email.trim().toLowerCase())
      .any((email) => email == recipient.toLowerCase());
  final status = currentStatus.trim().toLowerCase();
  if (status == 'enviando' || status == 'error') {
    return const <String, Object?>{};
  }
  if (status == 'visto' && hasRecipient && currentSeenTimestamp > 0) {
    return const <String, Object?>{};
  }
  return <String, Object?>{
    'deliveryStatus': 'visto',
    'seenTimestamp': timestamp,
    'seenBy': betaMergeSeenBy(currentSeenBy, recipient),
  };
}

