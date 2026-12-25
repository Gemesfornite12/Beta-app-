import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_stream_sync_inventory_screen.dart';

void main() {
  const staging =
      'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';

  testWidgets('reads both Firebase inventories using authenticated GET only',
      (tester) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/v1/stream-sync/auth-inventory') {
        return http.Response(jsonEncode({
          'ok': true,
          'source': 'firebase_auth',
          'user_count': 42,
          'pages_read': 1,
          'mode': 'read_only',
        }), 200);
      }
      if (request.url.path == '/v1/stream-sync/rtdb-inventory') {
        return http.Response(jsonEncode({
          'ok': true,
          'source': 'firebase_realtime_database',
          'mode': 'read_only_shallow_inventory',
          'counts': {
            'rtdb_users': 40,
            'chat_channels': 12,
            'group_chat_channels': 3,
            'total_channels': 15,
            'messages': 120,
            'channels_with_messages': 10,
          },
          'limitations': {'writes_performed': false},
        }), 200);
      }
      return http.Response('{}', 404);
    });

    await tester.pumpWidget(MaterialApp(home: SaraStreamSyncInventoryScreen(
      uid: 'operator-uid',
      baseUri: Uri.parse(staging),
      client: client,
      tokenProvider: () async => 'firebase-id-token',
    )));
    await tester.tap(find.byKey(
      const ValueKey('sara-load-stream-sync-inventory'),
    ));
    await tester.pumpAndSettle();

    expect(requests, hasLength(2));
    expect(requests.map((request) => request.method), everyElement('GET'));
    expect(requests.map((request) => request.url.host),
        everyElement(Uri.parse(staging).host));
    expect(requests.map((request) => request.headers['authorization']),
        everyElement('Bearer firebase-id-token'));
    expect(requests.map((request) => request.url.path), containsAll([
      '/v1/stream-sync/auth-inventory',
      '/v1/stream-sync/rtdb-inventory',
    ]));
    expect(find.text('Usuarios: 42'), findsOneWidget);
    expect(find.text('Mensajes: 120'), findsOneWidget);
    expect(find.text('Escrituras realizadas: false'), findsOneWidget);
  });

  testWidgets('does not send Firebase token to a non-Staging host',
      (tester) async {
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      return http.Response('{}', 200);
    });

    await tester.pumpWidget(MaterialApp(home: SaraStreamSyncInventoryScreen(
      uid: 'operator-uid',
      baseUri: Uri.parse('https://example.com'),
      client: client,
      tokenProvider: () async => 'firebase-id-token',
    )));
    await tester.tap(find.byKey(
      const ValueKey('sara-load-stream-sync-inventory'),
    ));
    await tester.pumpAndSettle();

    expect(requests, 0);
    // The same validation error is displayed in both inventory cards.
    expect(find.textContaining('solo permite el Worker HTTPS de Staging'),
        findsNWidgets(2));
  });

  testWidgets('shows the operator-only authorization denial', (tester) async {
    final client = MockClient((request) async =>
        http.Response(jsonEncode({'error': 'forbidden'}), 403));

    await tester.pumpWidget(MaterialApp(home: SaraStreamSyncInventoryScreen(
      uid: 'ordinary-user',
      baseUri: Uri.parse(staging),
      client: client,
      tokenProvider: () async => 'firebase-id-token',
    )));
    await tester.tap(find.byKey(
      const ValueKey('sara-load-stream-sync-inventory'),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('Acceso reservado al operador autorizado'),
        findsWidgets);
  });
}
