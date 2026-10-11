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
