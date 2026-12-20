import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/chat/stream_chat_session.dart';

void main() {
  group('StreamChatSessionService', () {
    test('requests a Stream token with the current Firebase bearer token', () async {
      http.Request? captured;
      final service = StreamChatSessionService(
        baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
        tokenProvider: () async => 'firebase-id-token',
        client: MockClient((request) async {
          captured = request;
          return http.Response(jsonEncode({
            'api_key': 'stream-public-key',
            'token': 'stream-user-token',
            'user': {'id': 'firebase-uid-123', 'email': 'user@example.com'},
            'expiresAt': 1890000000000,
          }), 200);
        }),
      );

      final session = await service.createSession(expectedUserId: 'firebase-uid-123');

      expect(captured?.method, 'POST');
      expect(captured?.url.path, '/v1/stream/token');
      expect(captured?.headers['authorization'], 'Bearer firebase-id-token');
      expect(session.apiKey, 'stream-public-key');
      expect(session.token, 'stream-user-token');
      expect(session.userId, 'firebase-uid-123');
      expect(session.expiresAt, DateTime.fromMillisecondsSinceEpoch(1890000000000));
    });

    test('rejects a Stream session for a different Firebase UID', () async {
      final service = StreamChatSessionService(
        baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
        tokenProvider: () async => 'firebase-id-token',
        client: MockClient((_) async => http.Response(jsonEncode({
          'api_key': 'stream-public-key',
          'token': 'stream-user-token',
          'user': {'id': 'some-other-user'},
          'expiresAt': 1890000000000,
        }), 200)),
      );

      await expectLater(
        service.createSession(expectedUserId: 'firebase-uid-123'),
        throwsA(isA<FormatException>()),
      );
    });

    test('does not send a request when Firebase has no ID token', () async {
      var requests = 0;
      final service = StreamChatSessionService(
        baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
        tokenProvider: () async => '',
        client: MockClient((_) async {
          requests++;
          return http.Response('{}', 200);
        }),
      );

      await expectLater(
        service.createSession(expectedUserId: 'firebase-uid-123'),
        throwsA(isA<StateError>()),
      );
      expect(requests, 0);
    });

    test('refuses non-Staging Worker hosts before sending Firebase credentials', () async {
      var requests = 0;
      final service = StreamChatSessionService(
        baseUri: Uri.parse('https://ai-agent-ultimate.gonzalez24029.workers.dev'),
        tokenProvider: () async => 'firebase-id-token',
        client: MockClient((_) async {
          requests++;
          return http.Response('{}', 200);
        }),
      );

      await expectLater(
        service.createSession(expectedUserId: 'firebase-uid-123'),
        throwsA(isA<StateError>()),
      );
      expect(requests, 0);
    });

    test('surfaces a sanitized server error code', () async {
      final service = StreamChatSessionService(
        baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
        tokenProvider: () async => 'firebase-id-token',
        client: MockClient((_) async => http.Response(
          jsonEncode({'error': 'stream_not_configured'}),
          503,
        )),
      );

      await expectLater(
        service.createSession(expectedUserId: 'firebase-uid-123'),
        throwsA(isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('stream_not_configured'),
        )),
      );
    });
  });
}
