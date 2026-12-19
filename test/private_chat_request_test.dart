import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/private_chat_request.dart';

void main() {
  group('PrivateChatRequest', () {
    test('builds a request path using recipient and requester UIDs', () {
      expect(privateChatRequestPath('target-1', 'requester-1'),
          'social_test/chatRequests/target-1/requester-1');
    });

    test('rejects empty UIDs and self requests', () {
      expect(() => privateChatRequestPath('', 'requester-1'), throwsArgumentError);
      expect(() => privateChatRequestPath('target-1', ''), throwsArgumentError);
      expect(() => privateChatRequestPath('same', 'same'), throwsArgumentError);
    });

    test('creates only a pending request with immutable participant IDs', () {
      final payload = privateChatRequestPendingPayload(
        requesterUid: 'requester-1',
        targetUid: 'target-1',
        message: ' Hola ',
        timestamp: 123456,
      );
      expect(payload, {
        'requesterUid': 'requester-1',
        'targetUid': 'target-1',
        'status': 'pending',
        'message': 'Hola',
        'createdAt': 123456,
        'updatedAt': 123456,
      });
    });

    test('rejects messages longer than 500 characters', () {
      expect(
        () => privateChatRequestPendingPayload(
          requesterUid: 'requester-1',
          targetUid: 'target-1',
          message: List.filled(501, 'x').join(),
          timestamp: 123456,
        ),
        throwsArgumentError,
      );
    });

    test('parses request status and timestamps without trusting map keys', () {
      final request = PrivateChatRequest.fromMap({
        'requesterUid': 'requester-1',
        'targetUid': 'target-1',
        'status': 'accepted',
        'message': 'Hola',
        'createdAt': 100,
        'updatedAt': 200,
      });
      expect(request.requesterUid, 'requester-1');
      expect(request.targetUid, 'target-1');
      expect(request.status, PrivateChatRequestStatus.accepted);
      expect(request.createdAt, 100);
      expect(request.updatedAt, 200);
    });

    test('rejects malformed request records and unknown statuses', () {
      expect(
        () => PrivateChatRequest.fromMap({
          'requesterUid': 'a',
          'targetUid': 'b',
          'status': 'deleted',
          'createdAt': 1,
          'updatedAt': 2,
        }),
        throwsFormatException,
      );
      expect(
        () => PrivateChatRequest.fromMap({
          'requesterUid': 'a',
          'targetUid': 'a',
          'status': 'pending',
          'createdAt': 1,
          'updatedAt': 2,
        }),
        throwsFormatException,
      );
    });

    test('only recipient may produce accepted or rejected response patches', () {
      expect(
        privateChatRequestResponsePatch(
          currentUid: 'target-1',
          targetUid: 'target-1',
          requesterUid: 'requester-1',
          nextStatus: PrivateChatRequestStatus.accepted,
          timestamp: 300,
        ),
        {'status': 'accepted', 'updatedAt': 300},
      );
      expect(
        () => privateChatRequestResponsePatch(
          currentUid: 'requester-1',
          targetUid: 'target-1',
          requesterUid: 'requester-1',
          nextStatus: PrivateChatRequestStatus.accepted,
          timestamp: 300,
        ),
        throwsStateError,
      );
    });
  });
}
