/// Serializes a user-confirmed Chat attachment using the established Beta RTDB
/// message field names. Binary metadata stays in the uploaded object; Flutter
/// never writes the read-only Firestore compatibility index.
Map<String, Object?> betaChatAttachmentMessage({
  required String messageId,
  required String channelId,
  required String senderName,
  required String senderEmail,
  required String caption,
  required int timestamp,
  required String mediaType,
  required String mediaUrl,
  required String mediaThumbnail,
}) {
  if (mediaType != 'image' && mediaType != 'video' && mediaType != 'gif') {
    throw ArgumentError.value(mediaType, 'mediaType', 'Solo se admiten imágenes, videos y GIFs.');
  }
  if (mediaUrl.isEmpty || (mediaType != 'gif' && mediaThumbnail.isEmpty)) {
    throw ArgumentError('El archivo y su vista previa deben estar cargados antes del envío.');
  }
  return {
    'firestoreId': messageId,
    'channelId': channelId,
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
  };
}


/// Serializes a recorded voice note without changing Beta's RTDB message keys.
/// The additional duration/waveform fields are optional presentation metadata.
Map<String, Object?> betaChatVoiceNoteMessage({
  required String messageId,
  required String channelId,
  required String senderName,
  required String senderEmail,
  required int timestamp,
  required String mediaUrl,
  required int durationMs,
  required List<double> waveform,
}) {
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
  };
}
