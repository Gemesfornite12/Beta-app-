import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_mcp_connections_screen.dart';

void main() {
  const worker = 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';
  const uid = 'firebase-user-123';

  testWidgets('loads MCP server drafts from Sara Staging', (tester) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response(jsonEncode({
        'servers': [
          {'id': 'server-1', 'name': 'GitLab MCP', 'kind': 'remote', 'lifecycle': 'draft'},
        ],
      }), 200);
    });
    await tester.pumpWidget(MaterialApp(home: SaraMcpConnectionsScreen(
      uid: uid, baseUri: Uri.parse(worker), client: client,
      tokenProvider: () async => 'firebase-test-token',
    )));
    await tester.pumpAndSettle();

    expect(requests.single.url.path, '/v1/mcp/servers');
    expect(requests.single.headers['authorization'], 'Bearer firebase-test-token');
    expect(find.text('GitLab MCP'), findsOneWidget);
    expect(find.text('Borrador · puente remoto pendiente'), findsOneWidget);
    expect(find.textContaining('herramientas descubiertas'), findsNothing);
  });

  testWidgets('registers a remote endpoint as a draft through Sara Worker', (tester) async {
    final requests = <http.Request>[];
    var registered = false;
    final client = MockClient((request) async {
      requests.add(request);
      if (request.method == 'POST') {
        registered = true;
        return http.Response(jsonEncode({
          'ok': true,
          'server': {'id': 'mcp-1', 'name': 'Example MCP', 'kind': 'remote', 'lifecycle': 'draft'},
          'status': 'metadata_only_pending_egress_bridge',
        }), 201);
      }
      return http.Response(jsonEncode({
        'servers': registered
            ? [{'id': 'mcp-1', 'name': 'Example MCP', 'kind': 'remote', 'lifecycle': 'draft'}]
            : [],
      }), 200);
    });
    await tester.pumpWidget(MaterialApp(home: SaraMcpConnectionsScreen(
      uid: uid, baseUri: Uri.parse(worker), client: client,
      tokenProvider: () async => 'firebase-test-token',
    )));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey('mcp-server-name')), 'Example MCP');
    await tester.enterText(find.byKey(const ValueKey('mcp-server-url')), 'https://example.com/mcp');
    final addButton = find.byKey(const ValueKey('mcp-add-server'));
    await tester.ensureVisible(addButton);
    await tester.pumpAndSettle();
    tester.testTextInput.hide();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.tap(addButton);
    await tester.pumpAndSettle();

    final post = requests.firstWhere((request) => request.method == 'POST');
    expect(post.url.path, '/v1/mcp/servers');
    expect(post.headers['authorization'], 'Bearer firebase-test-token');
    expect(jsonDecode(post.body), {
      'name': 'Example MCP', 'kind': 'remote', 'endpoint_url': 'https://example.com/mcp',
    });
    expect(requests.where((request) => request.method == 'GET').length, 2);
    expect(find.text('Example MCP'), findsOneWidget);
    expect(find.textContaining('Borrador registrado'), findsOneWidget);
  });

  testWidgets('refuses a non-Staging Worker host', (tester) async {
    final client = MockClient((request) async => http.Response('{}', 200));
    await tester.pumpWidget(MaterialApp(home: SaraMcpConnectionsScreen(
      uid: uid,
      baseUri: Uri.parse('https://ai-agent-ultimate.gonzalez24029.workers.dev'),
      client: client,
      tokenProvider: () async => 'firebase-test-token',
    )));
    await tester.pumpAndSettle();
    expect(find.textContaining('solo permite el Worker HTTPS de Sara Staging'), findsOneWidget);
  });
}
