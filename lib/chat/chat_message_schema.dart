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
  String? fileName,
}) {
  if (mediaType != 'image' && mediaType != 'video' && mediaType != 'gif' && mediaType != 'document') {
    throw ArgumentError.value(mediaType, 'mediaType', 'Solo se admiten imágenes, videos y GIFs.');
  }
  if (mediaUrl.isEmpty ||
      (mediaType == 'video' && mediaThumbnail.isEmpty) ||
      (mediaType == 'document' && (fileName == null || fileName.trim().isEmpty))) {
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
            'document' => '📎 Documento adjunto',
            _ => 'Archivo adjunto',
          },
    'timestamp': timestamp,
    'mediaType': mediaType,
    'mediaUrl': mediaUrl,
    'mediaThumbnail': mediaThumbnail,
    if (fileName != null && fileName.trim().isNotEmpty) 'fileName': fileName.trim(),
    'reactions': '',
    'deliveryStatus': 'enviado',
    'sentTimestamp': timestamp,
  };
}


Map<String, Object?> betaChatVoiceNoteMessage({
  required String messageId, required String channelId, required String senderId,
  required String senderName, required String senderEmail, required int timestamp,
  required String mediaUrl, required int durationMs, required List<double> waveform,
}) {
  if (senderId.trim().isEmpty) throw ArgumentError('UID de Firebase requerido.');
  if (mediaUrl.trim().isEmpty || durationMs <= 0) throw ArgumentError('Audio y duración válidos requeridos.');
  if (waveform.length > 48 || waveform.any((x) => !x.isFinite || x < 0 || x > 1)) throw ArgumentError.value(waveform, 'waveform');
  final seconds = (durationMs / 1000).round();
  final label = '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  return {'firestoreId': messageId, 'channelId': channelId, 'senderId': senderId, 'senderName': senderName, 'senderEmail': senderEmail, 'text': '🎙 Nota de voz · $label', 'timestamp': timestamp, 'mediaType': 'audio', 'mediaUrl': mediaUrl, 'mediaThumbnail': '', 'audioDurationMs': durationMs, 'audioWaveform': waveform, 'reactions': '', 'deliveryStatus': 'enviado', 'sentTimestamp': timestamp};
}
