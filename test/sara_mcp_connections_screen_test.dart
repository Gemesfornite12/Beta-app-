import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_mcp_connections_screen.dart';

void main() {
  const worker = 'https://mcp-client-cloudflare-integracion.gonzalez24029.workers.dev';
  const uid = 'firebase-user-123';

  testWidgets('loads the current Firebase user MCP server list', (tester) async {
    http.Request? captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response(jsonEncode({
        'servers': {
          'servers': {
            'server-1': {'name': 'GitLab MCP', 'state': 'connected'},
          },
          'tools': [{'name': 'list_projects'}],
        },
      }), 200);
    });
    await tester.pumpWidget(MaterialApp(home: SaraMcpConnectionsScreen(
      uid: uid,
      baseUri: Uri.parse(worker),
      client: client,
      tokenProvider: () async => 'firebase-test-token',
    )));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 100));

    expect(captured?.url.path, '/agents/my-agent/$uid/servers');
    expect(captured?.headers['authorization'], 'Bearer firebase-test-token');
    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('GitLab MCP'), 200, scrollable: list);
    expect(find.text('GitLab MCP'), findsOneWidget);
    expect(find.textContaining('1 herramientas descubiertas'), findsOneWidget);
  });

  testWidgets('adds a user-owned MCP server through the authenticated Worker', (tester) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/servers')) {
        return http.Response(jsonEncode({'servers': {'servers': {}, 'tools': []}}), 200);
      }
      return http.Response(jsonEncode({
        'result': {'state': 'connected'},
        'servers': {
          'servers': {'mcp-1': {'name': 'Example MCP', 'state': 'connected'}},
          'tools': [],
        },
      }), 200);
    });
    await tester.pumpWidget(MaterialApp(home: SaraMcpConnectionsScreen(
      uid: uid,
      baseUri: Uri.parse(worker),
      client: client,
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
    expect(tester.widget<FilledButton>(addButton).onPressed, isNotNull);
    await tester.tap(addButton);
    await tester.pumpAndSettle();

    final addRequest = requests.lastWhere((request) => request.method == 'POST');
    expect(addRequest.method, 'POST');
    expect(addRequest.url.path, '/agents/my-agent/$uid/add-mcp');
    expect(addRequest.headers['authorization'], 'Bearer firebase-test-token');
    expect(jsonDecode(addRequest.body), {
      'name': 'Example MCP',
      'url': 'https://example.com/mcp',
    });
    expect(find.text('Example MCP'), findsOneWidget);
  });

  testWidgets('explains when the secure gateway is not configured', (tester) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/servers')) {
        return http.Response(jsonEncode({'servers': {'servers': {}, 'tools': []}}), 200);
      }
      return http.Response(jsonEncode({'error': 'secure_mcp_egress_not_configured'}), 503);
    });
    await tester.pumpWidget(MaterialApp(home: SaraMcpConnectionsScreen(
      uid: uid,
      baseUri: Uri.parse(worker),
      client: client,
      tokenProvider: () async => 'firebase-test-token',
    )));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey('mcp-server-name')), 'Example MCP');
    await tester.enterText(find.byKey(const ValueKey('mcp-server-url')), 'https://example.com/mcp');
    final addButton = find.byKey(const ValueKey('mcp-add-server'));
    await tester.ensureVisible(addButton);
    await tester.pumpAndSettle();
    await tester.tap(addButton);
    await tester.pumpAndSettle();
    tester.testTextInput.hide();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();

    expect(requests.last.method, 'POST');
    expect(find.textContaining('gateway seguro de Sara todavía no está configurado'), findsOneWidget);
  });
}
