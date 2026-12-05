import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_radar_screen.dart';

void main() {
  const staging = 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';
  const itemId = '11111111-1111-4111-8111-111111111111';

  testWidgets('loads owner-scoped Radar items and sends read action with Firebase token', (tester) async {
    final requests = <http.Request>[];
    var status = 'unread';
    final client = MockClient((request) async {
      requests.add(request);
      if (request.method == 'GET' && request.url.path == '/v1/radar') {
        return http.Response(jsonEncode({
          'items': [{
            'id': itemId,
            'source': 'task',
            'title': 'Tarea completada',
            'summary': 'Preparar informe semanal',
            'severity': 'info',
            'status': status,
            'created_at': '2026-12-05T12:00:00Z',
          }]
        }), 200);
      }
      if (request.method == 'PATCH' && request.url.path == '/v1/radar/$itemId') {
        expect(request.headers['authorization'], 'Bearer test-firebase-token');
        expect(jsonDecode(request.body), {'action': 'read'});
        status = 'read';
        return http.Response(jsonEncode({'item': {'id': itemId, 'status': status}}), 200);
      }
      return http.Response(jsonEncode({'error': 'not_found'}), 404);
    });

    await tester.pumpWidget(MaterialApp(home: SaraRadarScreen(
      baseUri: Uri.parse(staging),
      client: client,
      tokenProvider: () async => 'test-firebase-token',
    )));
    await tester.pumpAndSettle();

    expect(find.text('Tu actividad importante'), findsOneWidget);
    expect(find.text('Preparar informe semanal'), findsOneWidget);
    expect(find.text('Marcar leído'), findsOneWidget);
    expect(requests.first.headers['authorization'], 'Bearer test-firebase-token');

    await tester.tap(find.text('Marcar leído'));
    await tester.pumpAndSettle();

    expect(requests.any((request) => request.method == 'PATCH'), isTrue);
    expect(find.text('Marcar leído'), findsNothing);
    expect(find.text('Posponer 24 h'), findsOneWidget);
  });

  testWidgets('shows an empty state when the authenticated user has no Radar items', (tester) async {
    final client = MockClient((request) async => http.Response(jsonEncode({'items': []}), 200));
    await tester.pumpWidget(MaterialApp(home: SaraRadarScreen(
      baseUri: Uri.parse(staging),
      client: client,
      tokenProvider: () async => 'test-firebase-token',
    )));
    await tester.pumpAndSettle();

    expect(find.text('Todo al día'), findsOneWidget);
  });
}
