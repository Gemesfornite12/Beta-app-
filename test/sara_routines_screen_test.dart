import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_routines_screen.dart';

void main() {
  const staging = 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';
  const routineId = '22222222-2222-4222-8222-222222222222';

  testWidgets('shows an empty state and creates an authenticated daily routine', (tester) async {
    final requests = <http.Request>[];
    var created = false;
    final client = MockClient((request) async {
      requests.add(request);
      if (request.method == 'GET' && request.url.path == '/v1/routines') {
        return http.Response(jsonEncode({'routines': created ? [{
          'id': routineId, 'prompt': 'Revisar tareas pendientes', 'schedule_type': 'daily',
          'timezone': 'America/Costa_Rica', 'local_time': '09:00', 'weekdays': [],
          'approval_required': true, 'status': 'active', 'next_run_at': '2026-12-06T15:00:00Z',
        }] : []}), 200);
      }
      if (request.method == 'POST' && request.url.path == '/v1/routines') {
        expect(request.headers['authorization'], 'Bearer test-firebase-token');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['prompt'], 'Revisar tareas pendientes');
        expect(body['schedule_type'], 'daily');
        expect(body['timezone'], 'America/Costa_Rica');
        expect(body['local_time'], '09:00');
        expect(body['approval_required'], isTrue);
        created = true;
        return http.Response(jsonEncode({'routine': {'id': routineId}}), 201);
      }
      return http.Response(jsonEncode({'error': 'not_found'}), 404);
    });

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SaraRoutinesScreen(
      baseUri: Uri.parse(staging), client: client,
      tokenProvider: () async => 'test-firebase-token',
    ))));
    await tester.pumpAndSettle();
    expect(find.text('Todavía no tienes rutinas'), findsOneWidget);

    await tester.tap(find.text('Nueva rutina'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Revisar tareas pendientes');
    await tester.tap(find.text('Crear rutina'));
    await tester.pumpAndSettle();

    expect(requests.any((request) => request.method == 'POST'), isTrue);
    expect(find.text('Revisar tareas pendientes'), findsOneWidget);
    expect(find.text('Activa'), findsOneWidget);
  });

  testWidgets('pauses and resumes a routine using authenticated PATCH requests', (tester) async {
    final requests = <http.Request>[];
    var active = true;
    final client = MockClient((request) async {
      requests.add(request);
      if (request.method == 'GET' && request.url.path == '/v1/routines') {
        return http.Response(jsonEncode({'routines': [{
          'id': routineId, 'prompt': 'Preparar resumen semanal', 'schedule_type': 'weekly',
          'timezone': 'America/Costa_Rica', 'local_time': '09:00', 'weekdays': [1, 3, 5],
          'approval_required': true, 'status': active ? 'active' : 'paused',
        }]}), 200);
      }
      if (request.method == 'PATCH' && request.url.path == '/v1/routines/$routineId') {
        expect(request.headers['authorization'], 'Bearer test-firebase-token');
        final action = (jsonDecode(request.body) as Map<String, dynamic>)['action'];
        active = action == 'resume';
        return http.Response(jsonEncode({'routine': {'id': routineId, 'status': active ? 'active' : 'paused'}}), 200);
      }
      return http.Response(jsonEncode({'error': 'not_found'}), 404);
    });

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SaraRoutinesScreen(
      baseUri: Uri.parse(staging), client: client,
      tokenProvider: () async => 'test-firebase-token',
    ))));
    await tester.pumpAndSettle();
    expect(find.text('Pausar'), findsOneWidget);
    await tester.tap(find.text('Pausar'));
    await tester.pumpAndSettle();
    expect(find.text('Reanudar'), findsOneWidget);
    await tester.tap(find.text('Reanudar'));
    await tester.pumpAndSettle();

    final actions = requests.where((request) => request.method == 'PATCH')
      .map((request) => (jsonDecode(request.body) as Map<String, dynamic>)['action']).toList();
    expect(actions, ['pause', 'resume']);
  });

  testWidgets('does not send requests to an unapproved API host', (tester) async {
    var requestCount = 0;
    final client = MockClient((request) async {
      requestCount += 1;
      return http.Response(jsonEncode({'routines': []}), 200);
    });
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SaraRoutinesScreen(
      baseUri: Uri.parse('https://example.com'), client: client,
      tokenProvider: () async => 'test-firebase-token',
    ))));
    await tester.pumpAndSettle();
    expect(requestCount, 0);
    expect(find.text('La dirección de Sara no está permitida.'), findsOneWidget);
  });
}
