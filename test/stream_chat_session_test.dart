import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/chat/stream_chat_session.dart';

void main() {
  test('requests a Firebase-authenticated Stream token from the staging Worker', () async {
    late http.Request captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response(
        jsonEncode({
          'api_key': 'stream-public-key',
          'token': 'short-lived-stream-token',
          'user': {'id': 'firebase-uid-1'},
          'expiresAt': 1893456000000,
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final service = StreamChatSessionService(
      tokenProvider: (uid) async => 'firebase-id-token-for-$uid',
      client: client,
    );

    final session = await service.createSession(expectedUserId: 'firebase-uid-1');

    expect(captured.method, 'POST');
    expect(captured.url.host, 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev');
    expect(captured.url.path, '/v1/stream/token');
    expect(captured.headers['authorization'], 'Bearer firebase-id-token-for-firebase-uid-1');
    expect(session.apiKey, 'stream-public-key');
    expect(session.token, 'short-lived-stream-token');
    expect(session.userId, 'firebase-uid-1');
  });

  test('rejects a Stream token for a different Firebase UID', () async {
    final service = StreamChatSessionService(
      tokenProvider: (_) async => 'firebase-id-token',
      client: MockClient((_) async => http.Response(
        jsonEncode({
          'api_key': 'stream-public-key',
          'token': 'wrong-user-token',
          'user': {'id': 'someone-else'},
          'expiresAt': 1893456000000,
        }),
        200,
      )),
    );

    await expectLater(
      service.createSession(expectedUserId: 'firebase-uid-1'),
      throwsFormatException,
    );
  });

  test('refuses a non-staging Worker URL', () async {
    final service = StreamChatSessionService(
      tokenProvider: (_) async => 'firebase-id-token',
      baseUri: Uri.parse('https://example.com'),
      client: MockClient((_) async => http.Response('{}', 200)),
    );

    await expectLater(
      service.createSession(expectedUserId: 'firebase-uid-1'),
      throwsStateError,
    );
  });
}
