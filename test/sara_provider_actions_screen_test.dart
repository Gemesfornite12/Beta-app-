import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_provider_actions_screen.dart';

void main() {
  testWidgets('Google Calendar write shows a preview and requires separate confirmation',
      (tester) async {
    final paths = <String>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      if (request.url.host != 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev') {
        return http.Response('{}', 400);
      }
      if (request.url.path.endsWith('/approvals')) {
        return http.Response(jsonEncode({
          'approval_id': '11111111-2222-3333-4444-555555555555',
          'event_preview': {'summary': 'Demo', 'start': {'dateTime': '2026-11-16T10:00:00-06:00'}},
        }), 201);
      }
      if (request.url.path.endsWith('/confirm')) {
        return http.Response(jsonEncode({'confirmed': true}), 200);
      }
      return http.Response(jsonEncode({'created': true, 'id': 'event-1'}), 200);
    });

    await tester.pumpWidget(MaterialApp(
      home: SaraProviderActionsScreen(
        uid: 'test-user',
        baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
        client: client,
        tokenProvider: () async => 'fake-firebase-id-token',
      ),
    ));

    await tester.enterText(find.byType(TextField).at(0), 'Demo');
    await tester.enterText(find.byType(TextField).at(1), '2026-11-16T10:00:00-06:00');
    await tester.enterText(find.byType(TextField).at(2), '2026-11-16T11:00:00-06:00');
    await tester.tap(find.byKey(const ValueKey('sara-provider-action-run')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Confirmar: Crear evento en Google Calendar'), findsOneWidget);
    expect(paths, contains('/v1/integrations/google/calendar/events/approvals'));
    expect(paths, isNot(contains('/v1/integrations/google/calendar/events')));

    await tester.tap(find.byKey(const ValueKey('sara-provider-action-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(paths, contains('/v1/integrations/google/calendar/events/approvals/11111111-2222-3333-4444-555555555555/confirm'));
    expect(paths, contains('/v1/integrations/google/calendar/events'));
    expect(find.text('Acción completada y confirmada por el proveedor.'), findsOneWidget);
  });



  testWidgets('Slack channel history uses OAuth read access without write approval',
      (tester) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response(jsonEncode({
        'messages': [{'ts': '1731672000.000100', 'user': 'U123', 'text': 'Mensaje de Slack'}],
        'next_cursor': null,
      }), 200);
    });

    await tester.pumpWidget(MaterialApp(
      home: SaraProviderActionsScreen(
        uid: 'test-user',
        baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
        client: client,
        tokenProvider: () async => 'fake-firebase-id-token',
      ),
    ));
    await tester.tap(find.byKey(const ValueKey('sara-provider-action-provider')));
    await tester.pump();
    await tester.tap(find.text('Slack · Leer mensajes').last);
    await tester.pump();
    await tester.enterText(find.byType(TextField).at(0), 'C1234567890');
    await tester.tap(find.byKey(const ValueKey('sara-provider-action-run')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(requests, hasLength(1));
    expect(requests.single.method, 'GET');
    expect(requests.single.url.path, '/v1/integrations/slack/channels/C1234567890/messages');
    expect(requests.single.url.queryParameters['limit'], '50');
    expect(find.textContaining('Mensaje de Slack'), findsOneWidget);
  });


  testWidgets('Slack thread replies show a preview and execute only after confirmation',
      (tester) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/approvals')) {
        return http.Response(jsonEncode({
          'approval_id': '11111111-2222-3333-4444-555555555555',
          'details': {
            'action': 'thread_reply',
            'channel': 'C1234567890',
            'thread_ts': '1731672000.000100',
            'text': 'Respuesta aprobada',
          },
        }), 201);
      }
      return http.Response(jsonEncode({'ok': true, 'action': 'thread_reply'}), 200);
    });

    await tester.pumpWidget(MaterialApp(
      home: SaraProviderActionsScreen(
        uid: 'test-user',
        baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
        client: client,
        tokenProvider: () async => 'fake-firebase-id-token',
      ),
    ));
    await tester.tap(find.byKey(const ValueKey('sara-provider-action-provider')));
    await tester.pump();
    await tester.tap(find.text('Slack · Leer mensajes').last);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('sara-slack-action')));
    await tester.pump();
    await tester.tap(find.text('Responder en un hilo').last);
    await tester.pump();
    await tester.enterText(find.byType(TextField).at(0), 'C1234567890');
    await tester.enterText(find.byType(TextField).at(1), '1731672000.000100');
    await tester.enterText(find.byType(TextField).at(2), 'Respuesta aprobada');
    await tester.ensureVisible(find.byKey(const ValueKey('sara-provider-action-run')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('sara-provider-action-run')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(requests, hasLength(1));
    expect(requests.first.url.path, '/v1/integrations/slack/actions/approvals');
    expect(find.text('Confirmar: Responder en hilo de Slack'), findsOneWidget);
    expect(find.textContaining('Respuesta aprobada'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sara-provider-action-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(requests, hasLength(3));
    expect(requests[1].url.path, '/v1/integrations/slack/actions/approvals/11111111-2222-3333-4444-555555555555/confirm');
    expect(requests.last.url.path, '/v1/integrations/slack/actions/execute');
    expect(requests.last.headers['Idempotency-Key'], startsWith('sara-slack-'));
    expect(jsonDecode(requests.last.body)['approval_id'], '11111111-2222-3333-4444-555555555555');
    expect(find.text('Acción completada y confirmada por el proveedor.'), findsOneWidget);
  });


  testWidgets('GitLab issue searches call the read-only OAuth endpoint', (tester) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response(jsonEncode({
        'resource': 'issues',
        'items': [
          {'iid': 42, 'title': 'Login bug', 'state': 'opened'},
        ],
      }), 200);
    });

    await tester.pumpWidget(MaterialApp(
      home: SaraProviderActionsScreen(
        uid: 'test-user',
        baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
        client: client,
        tokenProvider: () async => 'fake-firebase-id-token',
      ),
    ));
    await tester.tap(find.byKey(const ValueKey('sara-provider-action-provider')));
    await tester.pump();
    await tester.tap(find.text('GitLab · Incidencias y MRs').last);
    await tester.pump();
    await tester.enterText(find.byType(TextField).at(0), 'login');
    await tester.tap(find.byKey(const ValueKey('sara-provider-action-run')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(requests, hasLength(1));
    expect(requests.single.method, 'GET');
    expect(requests.single.url.path, '/v1/integrations/gitlab/issues');
    expect(requests.single.url.queryParameters['scope'], 'assigned_to_me');
    expect(requests.single.url.queryParameters['state'], 'opened');
    expect(requests.single.url.queryParameters['per_page'], '30');
    expect(requests.single.url.queryParameters['search'], 'login');
    expect(find.textContaining('Login bug'), findsOneWidget);
  });

  testWidgets('Discord channel reads use the read route without asking for write approval',
      (tester) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response(jsonEncode({
        'provider_id': 'discord',
        'messages': [{'id': 'message-1', 'content': 'Hola'}],
      }), 200);
    });

    await tester.pumpWidget(MaterialApp(
      home: SaraProviderActionsScreen(
        uid: 'test-user',
        baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
        client: client,
        tokenProvider: () async => 'fake-firebase-id-token',
      ),
    ));
    await tester.tap(find.byKey(const ValueKey('sara-provider-action-provider')));
    await tester.pump();
    await tester.tap(find.text('Discord · Servidor').last);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('sara-discord-action')));
    await tester.pump();
    await tester.tap(find.text('Leer mensajes del canal').last);
    await tester.pump();
    await tester.enterText(find.byType(TextField).at(0), '123456789012345');
    await tester.enterText(find.byType(TextField).at(1), '123456789012346');
    await tester.tap(find.byKey(const ValueKey('sara-provider-action-run')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(requests, hasLength(1));
    expect(requests.single.method, 'GET');
    expect(requests.single.url.path, '/v1/integrations/discord/channels/123456789012346/messages');
    expect(requests.single.url.queryParameters['guild_id'], '123456789012345');
    expect(find.textContaining('message-1'), findsOneWidget);
    expect(find.textContaining('Hola'), findsOneWidget);
  });


  testWidgets('provider actions refuse the production Worker host', (tester) async {
    final client = MockClient((request) async => http.Response('{}', 200));
    await tester.pumpWidget(MaterialApp(
      home: SaraProviderActionsScreen(
        uid: 'test-user',
        baseUri: Uri.parse('https://ai-agent-ultimate.gonzalez24029.workers.dev'),
        client: client,
        tokenProvider: () async => 'fake-firebase-id-token',
      ),
    ));
    await tester.enterText(find.byType(TextField).at(0), 'Demo');
    await tester.enterText(find.byType(TextField).at(1), '2026-11-16T10:00:00-06:00');
    await tester.enterText(find.byType(TextField).at(2), '2026-11-16T11:00:00-06:00');
    await tester.tap(find.byKey(const ValueKey('sara-provider-action-run')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.textContaining('Solo se permiten los Workers oficiales de Sara.'), findsOneWidget);
  });

  testWidgets('Canceling the preview never confirms or executes a write', (tester) async {
    final paths = <String>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      return http.Response(jsonEncode({
        'approval_id': '11111111-2222-3333-4444-555555555555',
        'event_preview': {'summary': 'Demo'},
      }), 201);
    });

    await tester.pumpWidget(MaterialApp(
      home: SaraProviderActionsScreen(
        uid: 'test-user',
        baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
        client: client,
        tokenProvider: () async => 'fake-firebase-id-token',
      ),
    ));
    await tester.enterText(find.widgetWithText(TextField, 'Título del evento'), 'Demo');
    await tester.enterText(find.widgetWithText(TextField, 'Inicio (ISO 8601)'), '2026-11-16T10:00:00-06:00');
    await tester.enterText(find.widgetWithText(TextField, 'Fin (ISO 8601)'), '2026-11-16T11:00:00-06:00');
    await tester.tap(find.byKey(const ValueKey('sara-provider-action-run')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const ValueKey('sara-provider-action-cancel')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(paths, hasLength(1));
    expect(paths.single, '/v1/integrations/google/calendar/events/approvals');
    expect(find.text('Cancelado. No se ejecutó ninguna escritura.'), findsOneWidget);
  });
}
