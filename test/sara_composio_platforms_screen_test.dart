import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_composio_platforms_screen.dart';

void main() {
  testWidgets('shows searchable Composio platforms and connected account catalog', (tester) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/v1/vault/devices') {
        return http.Response(jsonEncode({'registered': true}), 201);
      }
      if (request.url.path == '/v1/integrations/composio/approvals/pending') {
        expect(request.headers['x-sara-device-id'], '123e4567-e89b-42d3-a456-426614174000');
        return http.Response(jsonEncode({'approvals': []}), 200);
      }
      if (request.url.path == '/v1/integrations/composio/status') {
        return http.Response(jsonEncode({
          'connected_accounts': [{'toolkit': 'youtube', 'status': 'ACTIVE'}],
          'sessions': [{'toolkit': 'youtube'}],
          'discovered_tools': [
            {'toolkit': 'youtube', 'tool_slug': 'YOUTUBE_LIST_CHANNELS', 'name': 'List Channels'},
          ],
        }), 200);
      }
      if (request.url.path == '/v1/integrations/composio/toolkits') {
        return http.Response(jsonEncode({
          'items': [
            {'slug': 'youtube', 'name': 'YouTube', 'description': 'Videos and channels', 'tools_count': 50},
            {'slug': 'slack', 'name': 'Slack', 'description': 'Channels and messages', 'tools_count': 20},
          ],
        }), 200);
      }
      return http.Response('{}', 404);
    });

    await tester.pumpWidget(MaterialApp(home: SaraComposioPlatformsScreen(
      uid: 'test-user',
      baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
      client: client,
      tokenProvider: () async => 'firebase-test-token',
      deviceIdProvider: () async => '123e4567-e89b-42d3-a456-426614174000',
    )));
    await tester.pumpAndSettle();

    expect(find.text('Plataformas · Composio'), findsOneWidget);
    expect(find.text('YouTube'), findsOneWidget);
    expect(find.text('Slack'), findsOneWidget);
    expect(find.text('youtube'), findsOneWidget);
    expect(find.textContaining('Conectada · 1 herramientas descubiertas'), findsOneWidget);
    expect(requests.any((request) => request.headers['authorization'] == 'Bearer firebase-test-token'), isTrue);
    expect(requests.any((request) => request.url.path == '/v1/integrations/composio/toolkits'), isTrue);
    expect(requests.any((request) => request.url.path == '/v1/integrations/composio/approvals/pending'), isTrue);
  });

  testWidgets('opens the exact pending approval from chat and reports execution only after confirmation', (tester) async {
    final requests = <http.Request>[];
    const approvalId = '123e4567-e89b-42d3-a456-426614174000';
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/v1/vault/devices') {
        return http.Response(jsonEncode({'registered': true}), 201);
      }
      if (request.url.path == '/v1/integrations/composio/status') {
        return http.Response(jsonEncode({
          'connected_accounts': [{'toolkit':'notion','status':'ACTIVE'}],
          'sessions': [{'toolkit':'notion'}], 'discovered_tools': [],
        }), 200);
      }
      if (request.url.path == '/v1/integrations/composio/toolkits') {
        return http.Response(jsonEncode({'items': []}), 200);
      }
      if (request.url.path == '/v1/integrations/composio/approvals/pending') {
        return http.Response(jsonEncode({'approvals': [{
        'approval_id': approvalId, 'toolkit':'notion', 'tool_slug':'NOTION_UPDATE_PAGE',
        'risk':'write', 'arguments':{'page_id':'page-1','properties':{'title':'Flutter'}},
        }]}), 200);
      }
      if (request.url.path == '/v1/integrations/composio/approvals/$approvalId/approve') {
        return http.Response(jsonEncode({'ok':true,'status':'executed','approval_id':approvalId}), 200);
      }
      return http.Response('{}', 404);
    });
    await tester.pumpWidget(MaterialApp(home: SaraComposioPlatformsScreen(
      uid:'user',
      baseUri:Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
      client:client,
      tokenProvider:() async=>'firebase-test-token',
      deviceIdProvider:() async=>'123e4567-e89b-42d3-a456-426614174000',
      initialApprovalId:approvalId,
    )));
    await tester.pumpAndSettle();
    expect(find.text('Revisar acción de notion'), findsOneWidget);
    expect(find.textContaining('page-1'), findsOneWidget);
    expect(requests.where((r) => r.url.path.endsWith('/approve')).isEmpty, isTrue);
    await tester.tap(find.text('Aprobar y ejecutar'));
    await tester.pumpAndSettle();
    expect(find.text('¿Ejecutar esta acción?'), findsOneWidget);
    expect(requests.where((r) => r.url.path.endsWith('/approve')).isEmpty, isTrue);
    await tester.tap(find.text('Sí, aprobar una vez'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 100));
    final approveRequest = requests.singleWhere((r) => r.url.path.endsWith('/approve'));
    expect(approveRequest.headers['x-sara-device-id'], '123e4567-e89b-42d3-a456-426614174000');
    expect(find.textContaining('Composio confirmó que la acción se ejecutó'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('does not call Composio from a non-Staging Worker', (tester) async {
    var called = false;
    final client = MockClient((request) async {
      called = true;
      return http.Response('{}', 200);
    });

    await tester.pumpWidget(MaterialApp(home: SaraComposioPlatformsScreen(
      uid: 'test-user',
      baseUri: Uri.parse('https://ai-agent-ultimate-api.gonzalez24029.workers.dev'),
      client: client,
      tokenProvider: () async => 'firebase-test-token',
    )));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(called, isFalse);
  });


  testWidgets('pending destructive approval shows exact arguments and requires the second app confirmation', (tester) async {
    final requests = <http.Request>[];
    final channelIds = List.generate(99, (index) => 'channel-$index');
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/v1/vault/devices') {
        return http.Response(jsonEncode({'registered': true}), 201);
      }
      if (request.url.path == '/v1/integrations/composio/status') {
        return http.Response(jsonEncode({
          'connected_accounts': [{'toolkit':'youtube','status':'ACTIVE'}],
          'sessions':[{'toolkit':'youtube'}], 'discovered_tools':[],
        }), 200);
      }
      if (request.url.path == '/v1/integrations/composio/toolkits') {
        return http.Response(jsonEncode({'items':[]}), 200);
      }
      if (request.url.path == '/v1/integrations/composio/approvals/pending') {
        return http.Response(jsonEncode({'approvals':[{
          'approval_id':'123e4567-e89b-42d3-a456-426614174000', 'toolkit':'youtube',
          'tool_slug':'YOUTUBE_DELETE_CHANNELS', 'risk':'destructive',
          'arguments':{'channel_ids':channelIds}, 'expires_at':'2030-12-13T18:30:00Z',
        }]}), 200);
      }
      if (request.url.path.endsWith('/approve')) return http.Response(jsonEncode({'status':'executed'}), 200);
      return http.Response('{}', 404);
    });
    await tester.pumpWidget(MaterialApp(home: SaraComposioPlatformsScreen(
      uid:'user',
      baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
      client: client,
      tokenProvider: () async => 'firebase-test-token',
      deviceIdProvider: () async => '123e4567-e89b-42d3-a456-426614174000',
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revisar'));
    await tester.pumpAndSettle();
    expect(find.text('Confirmar acción destructiva'), findsOneWidget);
    expect(find.text('Canales incluidos en esta acción: 99'), findsOneWidget);
    expect(find.textContaining('channel-0'), findsOneWidget);
    await tester.tap(find.text('Aprobar borrado'));
    await tester.pumpAndSettle();
    expect(find.text('¿Aprobar esta acción de YouTube?'), findsOneWidget);
    expect(requests.where((r) => r.url.path.endsWith('/approve')).isEmpty, isTrue);
    final confirmationField = find.byKey(const ValueKey('composio-destructive-confirmation'));
    expect(confirmationField, findsOneWidget);
    await tester.enterText(confirmationField, 'CONFIRMAR');
    await tester.pumpAndSettle();
    final confirmButton = tester.widget<FilledButton>(find.byKey(const ValueKey('composio-destructive-confirm-button')));
    expect(confirmButton.onPressed, isNull);
    expect(requests.where((r) => r.url.path.endsWith('/approve')).isEmpty, isTrue);
    await tester.enterText(confirmationField, 'CONFIRMO');
    await tester.pumpAndSettle();
    final enabledButton = tester.widget<FilledButton>(find.byKey(const ValueKey('composio-destructive-confirm-button')));
    expect(enabledButton.onPressed, isNotNull);
    await tester.tap(find.byKey(const ValueKey('composio-destructive-confirm-button')));
    await tester.pumpAndSettle();
    final approved = requests.where((r) => r.url.path.endsWith('/approve')).single;
    expect(approved.headers['x-sara-device-id'], '123e4567-e89b-42d3-a456-426614174000');
    expect(jsonDecode(approved.body), {
      'confirmation': 'CONFIRMO',
      'tool_slug': 'YOUTUBE_DELETE_CHANNELS',
      'target': {'channel_ids': channelIds},
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('chat-proposed Composio write opens prefilled review and does not execute automatically', (tester) async {
  final requests = <http.Request>[];
  final client = MockClient((request) async {
    requests.add(request);
    if (request.url.path == '/v1/vault/devices') {
        return http.Response(jsonEncode({'registered': true}), 201);
      }
    if (request.url.path == '/v1/integrations/composio/status') { return http.Response(jsonEncode({
      'connected_accounts':[{'toolkit':'youtube','status':'ACTIVE'}], 'sessions':[{'toolkit':'youtube'}], 'discovered_tools':[],
    }), 200); }
    if (request.url.path == '/v1/integrations/composio/toolkits') {
        return http.Response(jsonEncode({'items': []}), 200);
      }
    if (request.url.path == '/v1/integrations/composio/approvals/pending') { return http.Response(jsonEncode({'approvals':[]}), 200); }
    if (request.url.path == '/v1/integrations/composio/youtube/tools') { return http.Response(jsonEncode({'items': [
      {'toolkit':'youtube','slug':'YOUTUBE_POST_COMMENT','name':'Post Comment',
       'input_parameters':{'video_id':{'type':'string','required':true},'text':{'type':'string','required':true}}},
    ]}), 200); }
    return http.Response('{}',404);
  });
  await tester.pumpWidget(MaterialApp(home:SaraComposioPlatformsScreen(
    uid:'user', baseUri:Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
    client:client, tokenProvider:() async=>'firebase-test-token',
    deviceIdProvider:() async=>'123e4567-e89b-42d3-a456-426614174000',
    initialToolkit:'youtube', initialToolSlug:'YOUTUBE_POST_COMMENT', initialToolName:'Post Comment',
    initialArguments:const {'video_id':'video-123','text':'Draft comment'},
  )));
  await tester.pumpAndSettle();
  expect(find.text('Preparar acción'), findsOneWidget);
  final fields = tester.widgetList<TextField>(find.byType(TextField)).toList();
  expect(fields.any((field) => field.controller?.text == 'video-123'), isTrue);
  expect(fields.any((field) => field.controller?.text == 'Draft comment'), isTrue);
  expect(requests.where((request) => request.url.path.endsWith('/execute')).isEmpty, isTrue);
  await tester.tap(find.text('Cancelar'));
  await tester.pumpAndSettle();
  expect(requests.where((request) => request.url.path.endsWith('/execute')).isEmpty, isTrue);
  expect(tester.takeException(), isNull);
});

}