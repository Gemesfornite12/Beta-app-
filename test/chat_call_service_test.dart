import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_call_service.dart';

void main() {
  const base = 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';

  test('chat call client is pinned to the Staging API', () {
    expect(
      () => ChatCallService(
        tokenProvider: () async => 'firebase-token',
        baseUri: Uri.parse('https://ai-agent-ultimate.gonzalez24029.workers.dev'),
      ),
      throwsArgumentError,
    );
  });

  test('creates a call with chat membership invitees and Firebase bearer auth', () async {
    http.Request? captured;
    final service = ChatCallService(
      tokenProvider: () async => 'firebase-id-token',
      baseUri: Uri.parse(base),
      client: MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode({'ok': true, 'room': {'id': 'call-id'}}), 201);
      }),
    );

    final result = await service.create(
      chatId: 'direct-chat-1',
      callId: '3b4f9c62-88d2-4a6c-9c54-7cce4d7a4e13',
      mode: 'video',
      inviteEmails: ['friend@example.com'],
    );

    expect(result['ok'], isTrue);
    expect(captured!.url.host, 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev');
    expect(captured!.url.path, '/v1/chat-calls/create');
    expect(captured!.headers['authorization'], 'Bearer firebase-id-token');
    final body = jsonDecode(captured!.body) as Map<String, dynamic>;
    expect(body['chatId'], 'direct-chat-1');
    expect(body['mode'], 'video');
    expect(body['inviteEmails'], ['friend@example.com']);
  });

  test('loads authenticated incoming call invitations and declines them', () async {
    final paths = <String>[];
    final service = ChatCallService(
      tokenProvider: () async => 'firebase-id-token',
      baseUri: Uri.parse(base),
      client: MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.path.endsWith('/invitations')) {
          return http.Response(jsonEncode({
            'ok': true,
            'calls': [
              {'id': 'call-id', 'chatId': 'private-chat', 'mode': 'video', 'joined': false},
            ],
          }), 200);
        }
        return http.Response(jsonEncode({'ok': true}), 200);
      }),
    );

    final invitations = await service.invitations();
    await service.decline('call-id');

    expect(invitations.single['id'], 'call-id');
    expect(invitations.single['chatId'], 'private-chat');
    expect(paths, [
      '/v1/chat-calls/invitations',
      '/v1/chat-calls/decline',
    ]);
  });

  test('invites include the chat ID required for membership authorization', () async {
    http.Request? captured;
    final service = ChatCallService(
      tokenProvider: () async => 'firebase-id-token',
      baseUri: Uri.parse(base),
      client: MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode({'ok': true}), 200);
      }),
    );

    await service.invite('call-id', 'group-chat-1', 'guest@example.com');
    final body = jsonDecode(captured!.body) as Map<String, dynamic>;
    expect(captured!.url.path, '/v1/chat-calls/invite');
    expect(body['chatId'], 'group-chat-1');
    expect(body['email'], 'guest@example.com');
  });

  test('active-call lookup and token refresh use separate authenticated routes', () async {
    final paths = <String>[];
    final service = ChatCallService(
      tokenProvider: () async => 'firebase-id-token',
      baseUri: Uri.parse(base),
      client: MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.path.endsWith('/active')) {
          return http.Response(jsonEncode({'ok': true, 'active': true, 'call': {'id': 'call-id', 'mode': 'audio'}}), 200);
        }
        return http.Response(jsonEncode({
          'ok': true,
          'token': List.filled(100, 'x').join(),
          'channel': 'staging/call-owner-uid/chatcall-3b4f9c62-88d2-4a6c-9c54-7cce4d7a4e13',
        }), 200);
      }),
    );

    final active = await service.active('group-chat-1');
    final token = await service.token('3b4f9c62-88d2-4a6c-9c54-7cce4d7a4e13');

    expect(active['active'], isTrue);
    expect(token['token']!.length, 100);
    expect(token['channel'], startsWith('staging/call-owner-uid/'));
    expect(paths, [
      '/v1/chat-calls/active',
      '/v1/chat-calls/token',
    ]);
  });
}
