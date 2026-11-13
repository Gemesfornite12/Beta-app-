import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_tasks_screen.dart';

void main() {
  const taskId = '11111111-1111-4111-8111-111111111111';
  const prompt = 'Envía el informe a mi correo después de revisar el contenido.';

  testWidgets('sensitive task requires a visible confirmation before POST decision',
      (tester) async {
    var taskStatus = 'waiting_approval';
    var decisionRequests = 0;
    final client = MockClient((request) async {
      if (request.url.path == '/v1/tasks' && request.method == 'GET') {
        return http.Response(jsonEncode({
          'tasks': [
            {'id': taskId, 'prompt': prompt, 'status': taskStatus},
          ],
        }), 200);
      }
      if (request.url.path == '/v1/tasks/$taskId/steps') {
        return http.Response(jsonEncode({'task_id': taskId, 'steps': []}), 200);
      }
      if (request.url.path == '/v1/tasks/$taskId/decision' && request.method == 'POST') {
        decisionRequests++;
        expect(jsonDecode(request.body), {'decision': 'approve'});
        taskStatus = 'queued';
        return http.Response(jsonEncode({'task_id': taskId, 'status': 'queued'}), 202);
      }
      return http.Response(jsonEncode({'error': 'not_found'}), 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraTasksScreen(
          baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
          client: client,
          tokenProvider: () async => 'fake-firebase-id-token',
          enablePushNotifications: false,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Necesita aprobación'), findsOneWidget);
    await tester.tap(find.text('Aprobar'));
    await tester.pumpAndSettle();

    expect(find.text('Autorizar ejecución de Sara'), findsOneWidget);
    // The prompt is shown in both the task card and the read-only confirmation field.
    expect(find.text(prompt), findsNWidgets(2));
    expect(find.textContaining('no proporciona todavía un desglose estructurado'), findsOneWidget);
    expect(decisionRequests, 0);

    await tester.tap(find.text('Confirmar autorización'));
    await tester.pumpAndSettle();
    expect(decisionRequests, 1);
    expect(find.text('En cola'), findsOneWidget);
  });

  testWidgets('completed task steps are fetched once across widget rebuilds',
      (tester) async {
    var taskRequests = 0;
    var stepRequests = 0;
    final client = MockClient((request) async {
      if (request.url.path == '/v1/tasks' && request.method == 'GET') {
        taskRequests++;
        return http.Response(jsonEncode({
          'tasks': [
            {'id': taskId, 'prompt': 'Informe terminado', 'status': 'completed'},
          ],
        }), 200);
      }
      if (request.url.path == '/v1/tasks/$taskId/steps') {
        stepRequests++;
        return http.Response(jsonEncode({
          'task_id': taskId,
          'steps': [
            {'agent_name': 'research', 'status': 'completed'},
          ],
        }), 200);
      }
      return http.Response(jsonEncode({'error': 'not_found'}), 404);
    });

    final screen = SaraTasksScreen(
      baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
      client: client,
      tokenProvider: () async => 'fake-firebase-id-token',
      enablePushNotifications: false,
    );
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: screen)));
    await tester.pumpAndSettle();
    expect(find.text('Completada'), findsOneWidget);
    expect(stepRequests, 1);

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: screen)));
    await tester.pumpAndSettle();
    expect(taskRequests, 1);
    expect(stepRequests, 1);
  });

  testWidgets('completed tasks do not trigger background polling', (tester) async {
    var taskRequests = 0;
    final client = MockClient((request) async {
      if (request.url.path == '/v1/tasks' && request.method == 'GET') {
        taskRequests++;
        return http.Response(jsonEncode({
          'tasks': [
            {'id': taskId, 'prompt': 'Finalizada', 'status': 'completed'},
          ],
        }), 200);
      }
      if (request.url.path == '/v1/tasks/$taskId/steps') {
        return http.Response(jsonEncode({'task_id': taskId, 'steps': []}), 200);
      }
      return http.Response(jsonEncode({'error': 'not_found'}), 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraTasksScreen(
          baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
          client: client,
          tokenProvider: () async => 'fake-firebase-id-token',
          enablePushNotifications: false,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 65));
    expect(taskRequests, 1);
  });
}
