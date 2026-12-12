import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:omnistudio_flutter_prototype/sara/sara_mcp_connections_screen.dart';

class _RecordingClient extends http.BaseClient {
  _RecordingClient({this.serverVisibleAfterRegistration = true});

  final bool serverVisibleAfterRegistration;
  final requests = <http.Request>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final streamed = request as http.Request;
    requests.add(streamed);
    final serverMap = serverVisibleAfterRegistration
        ? {
            'agentready-server-1': {
              'name': 'AgentReady Tools',
              'state': 'connected',
            },
          }
        : <String, dynamic>{};
    final body = streamed.method == 'POST'
        ? {
            'servers': {
              'servers': {
                'agentready-server-1': {
                  'name': 'AgentReady Tools',
                  'state': 'connected',
                },
              },
            },
            'status': 'registered',
          }
        : {
            'servers': {
              'servers': serverMap,
              'tools': [],
              'resources': [],
              'prompts': [],
            },
          };
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(body)));
    return http.StreamedResponse(Stream.value(bytes), 200,
        headers: {'content-type': 'application/json'});
  }
}

void main() {
  testWidgets('connects AgentReady via the authenticated per-user MCP Worker routes',
      (tester) async {
    final client = _RecordingClient();
    await tester.pumpWidget(MaterialApp(
      home: SaraMcpConnectionsScreen(
        uid: 'firebase-user-1',
        client: client,
        tokenProvider: () async => 'firebase-id-token',
      ),
    ));
    await tester.pumpAndSettle();

    final connect = find.byKey(const ValueKey('sara-mcp-connect-agentready'));
    expect(connect, findsOneWidget);
    await tester.tap(connect);
    await tester.pumpAndSettle();

    final registration = client.requests.singleWhere((request) => request.method == 'POST');
    expect(registration.url.host, 'mcp-client-cloudflare-integracion-staging.gonzalez24029.workers.dev');
    expect(registration.url.path,
        '/agents/my-agent/firebase-user-1/add-mcp');
    expect(registration.headers['authorization'], 'Bearer firebase-id-token');

    final payload = jsonDecode(registration.body) as Map<String, dynamic>;
    expect(payload['name'], 'AgentReady Tools');
    expect(payload['provider'], 'agentready-tools');
    expect(payload['url'], 'https://agentready-tools.com/mcp');
    expect(payload['allowed_read_only_tools'], [
      'search_tools', 'get_tool', 'list_categories', 'related_tools',
    ]);

    final listRequests = client.requests.where((request) => request.method == 'GET');
    expect(listRequests, isNotEmpty);
    expect(listRequests.every((request) =>
        request.url.host == 'mcp-client-cloudflare-integracion-staging.gonzalez24029.workers.dev' &&
        request.url.path == '/agents/my-agent/firebase-user-1/servers'), isTrue);
    expect(find.textContaining('AgentReady Tools'), findsWidgets);
    expect(
      find.text('Servidor guardado y visible en la lista.'),
      findsOneWidget,
      reason: 'Visible text: ${tester.widgetList<Text>(find.byType(Text)).map((widget) => widget.data).whereType<String>().join(' | ')}',
    );
  });

  testWidgets('does not claim saved or clear the form when accepted server is absent from persisted list',
      (tester) async {
    final client = _RecordingClient(serverVisibleAfterRegistration: false);
    await tester.pumpWidget(MaterialApp(
      home: SaraMcpConnectionsScreen(
        uid: 'firebase-user-1',
        client: client,
        tokenProvider: () async => 'firebase-id-token',
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('sara-mcp-connect-agentready')));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('no aparece en la lista guardada'),
      findsWidgets,
      reason: 'Visible text: ${tester.widgetList<Text>(find.byType(Text)).map((widget) => widget.data).whereType<String>().join(' | ')}',
    );
    expect(find.text('Servidor guardado y visible en la lista.'), findsNothing);
    final fields = tester.widgetList<TextField>(find.byType(TextField));
    expect(fields.any((field) => field.controller?.text == 'AgentReady Tools'), isTrue);
    expect(fields.any((field) => field.controller?.text == 'https://agentready-tools.com/mcp'), isTrue);
  });
}
