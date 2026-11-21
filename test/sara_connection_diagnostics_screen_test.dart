import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_connection_diagnostics_screen.dart';

void main() {
  const staging = 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';

  testWidgets('sends authenticated synthetic bridge ping to Staging', (tester) async {
    http.Request? captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response(jsonEncode({
        'ok': true, 'task_id': 'synthetic-task-123',
        'challenge': 'synthetic-challenge', 'capability': 'signed_bridge_ping',
      }), 200);
    });
    await tester.pumpWidget(MaterialApp(home: SaraConnectionDiagnosticsScreen(
      uid: 'test-user', baseUri: Uri.parse(staging), client: client,
      tokenProvider: () async => 'synthetic-firebase-token',
    )));
    await tester.tap(find.byKey(const ValueKey('sara-run-bridge-diagnostic')));
    await tester.pumpAndSettle();
    expect(captured?.method, 'POST');
    expect(captured?.url.host, Uri.parse(staging).host);
    expect(captured?.url.path, '/v1/executor/bridge-ping');
    expect(captured?.headers['authorization'], 'Bearer synthetic-firebase-token');
    expect(find.text('Puente firmado verificado'), findsOneWidget);
    expect(find.textContaining('bridge-ping no inicia E2B'), findsOneWidget);
  });

  testWidgets('refuses non-Staging hosts before sending a token', (tester) async {
    var requests = 0;
    final client = MockClient((request) async { requests++; return http.Response('{}', 200); });
    await tester.pumpWidget(MaterialApp(home: SaraConnectionDiagnosticsScreen(
      uid: 'test-user', baseUri: Uri.parse('https://example.com'), client: client,
      tokenProvider: () async => 'synthetic-firebase-token',
    )));
    await tester.tap(find.byKey(const ValueKey('sara-run-bridge-diagnostic')));
    await tester.pumpAndSettle();
    expect(requests, 0);
    expect(find.textContaining('solo permite el Worker HTTPS de Staging'), findsOneWidget);
  });
}
