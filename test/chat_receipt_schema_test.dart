import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_message_schema.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_repository.dart';

void main() {
  group('Beta chat receipt contract', () {
    test('new text, attachment, and voice messages include the same initial fields', () {
      final messages = <Map<String, Object?>>[
        betaChatTextMessage(
          messageId: 'text-1',
          channelId: 'channel-1',
          senderId: 'sender-1',
          senderName: 'Ana',
          senderEmail: 'ana@example.com',
          text: 'Hola',
          timestamp: 100,
        ),
        betaChatAttachmentMessage(
          messageId: 'image-1',
          channelId: 'channel-1',
          senderId: 'sender-1',
          senderName: 'Ana',
          senderEmail: 'ana@example.com',
          caption: '',
          timestamp: 101,
          mediaType: 'image',
          mediaUrl: 'https://example.test/image.jpg',
          mediaThumbnail: 'https://example.test/image.jpg',
        ),
        betaChatVoiceNoteMessage(
          messageId: 'voice-1',
          channelId: 'channel-1',
          senderId: 'sender-1',
          senderName: 'Ana',
          senderEmail: 'ana@example.com',
          timestamp: 102,
          mediaUrl: 'https://example.test/note.ogg',
          durationMs: 1000,
          waveform: const [0.25, 0.75],
        ),
      ];

      for (final message in messages) {
        expect(message['deliveryStatus'], 'enviado');
        expect(message['sentTimestamp'], message['timestamp']);
        expect(message['deliveredTimestamp'], 0);
        expect(message['seenTimestamp'], 0);
        expect(message['seenBy'], '');
      }
    });

    test('decodes all receipt fields and falls back for legacy messages', () {
      final withReceipts = ChatMessage.fromMap(
        'message-1',
        'channel-1',
        <Object?, Object?>{
          'senderName': 'Ana',
          'senderEmail': 'ana@example.com',
          'text': 'Hola',
          'timestamp': 100,
          'deliveryStatus': 'visto',
          'sentTimestamp': 90,
          'deliveredTimestamp': 95,
          'seenTimestamp': 99,
          'seenBy': 'cris@example.com',
        },
      );
      expect(withReceipts.deliveryStatus, 'visto');
      expect(withReceipts.sentTimestamp, 90);
      expect(withReceipts.deliveredTimestamp, 95);
      expect(withReceipts.seenTimestamp, 99);
      expect(withReceipts.seenBy, 'cris@example.com');

      final legacy = ChatMessage.fromMap(
        'legacy-1',
        'channel-1',
        <Object?, Object?>{
          'senderName': 'Ana',
          'senderEmail': 'ana@example.com',
          'text': 'Mensaje antiguo',
          'timestamp': 80,
        },
      );
      expect(legacy.deliveryStatus, 'enviado');
      expect(legacy.sentTimestamp, 80);
      expect(legacy.deliveredTimestamp, 0);
      expect(legacy.seenTimestamp, 0);
      expect(legacy.seenBy, '');
    });

    test('delivery patch is monotonic and idempotent', () {
      expect(
        betaChatDeliveredReceiptPatch(
          currentStatus: 'enviado',
          currentDeliveredTimestamp: 0,
          timestamp: 200,
        ),
        <String, Object?>{
          'deliveryStatus': 'entregado',
          'deliveredTimestamp': 200,
        },
      );
      expect(
        betaChatDeliveredReceiptPatch(
          currentStatus: 'visto',
          currentDeliveredTimestamp: 150,
          timestamp: 200,
        ),
        isEmpty,
      );
      expect(
        betaChatDeliveredReceiptPatch(
          currentStatus: 'entregado',
          currentDeliveredTimestamp: 150,
          timestamp: 200,
        ),
        isEmpty,
      );
      expect(
        betaChatDeliveredReceiptPatch(
          currentStatus: 'enviando',
          currentDeliveredTimestamp: 0,
          timestamp: 200,
        ),
        isEmpty,
      );
    });

    test('seen patch preserves and deduplicates existing readers', () {
      expect(
        betaChatSeenReceiptPatch(
          currentStatus: 'entregado',
          currentSeenBy: 'ana@example.com',
          currentSeenTimestamp: 0,
          recipientEmail: 'Cris@example.com',
          timestamp: 300,
        ),
        <String, Object?>{
          'deliveryStatus': 'visto',
          'seenTimestamp': 300,
          'seenBy': 'ana@example.com, Cris@example.com',
        },
      );
      expect(
        betaChatSeenReceiptPatch(
          currentStatus: 'visto',
          currentSeenBy: 'cris@example.com',
          currentSeenTimestamp: 250,
          recipientEmail: 'Cris@Example.com',
          timestamp: 300,
        ),
        isEmpty,
      );
      expect(
        betaMergeSeenBy('ana@example.com, Cris@example.com', 'ANA@EXAMPLE.COM'),
        'ana@example.com, Cris@example.com',
      );
    });

    test('receipt patches reject missing identity or non-positive timestamps', () {
      expect(
        () => betaChatDeliveredReceiptPatch(
          currentStatus: 'enviado',
          currentDeliveredTimestamp: 0,
          timestamp: 0,
        ),
        throwsArgumentError,
      );
      expect(
        () => betaChatSeenReceiptPatch(
          currentStatus: 'enviado',
          currentSeenBy: '',
          currentSeenTimestamp: 0,
          recipientEmail: '',
          timestamp: 100,
        ),
        throwsArgumentError,
      );
    });
  });
}
