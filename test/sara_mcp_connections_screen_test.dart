import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:omnistudio_flutter_prototype/sara/sara_mcp_connections_screen.dart';

class _RecordingClient extends http.BaseClient {
  final requests = <http.Request>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final streamed = request as http.Request;
    requests.add(streamed);
    final body = streamed.method == 'POST'
        ? {'servers': [{'name': 'AgentReady Tools', 'provider': 'agentready-tools', 'status': 'connected'}], 'status': 'registered'}
        : {'servers': []};
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(body)));
    return http.StreamedResponse(Stream.value(bytes), 200,
        headers: {'content-type': 'application/json'});
  }
}

void main() {
  testWidgets('connects the AgentReady read-only catalog with one tap', (tester) async {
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
    final payload = jsonDecode(registration.body) as Map<String, dynamic>;
    expect(payload['name'], 'AgentReady Tools');
    expect(payload['provider'], 'agentready-tools');
    expect(payload['url'], 'https://agentready-tools.com/mcp');
    expect(payload['allowed_read_only_tools'], [
      'search_tools', 'get_tool', 'list_categories', 'related_tools',
    ]);
    expect(find.textContaining('AgentReady Tools'), findsWidgets);
  });
}
