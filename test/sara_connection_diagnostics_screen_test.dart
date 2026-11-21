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
    expect(find.text('Pendiente de prueba real desde Sara.'), findsOneWidget);
  });


  testWidgets('runs the E2B Chromium synthetic probe from Sara Staging', (tester) async {
    http.Request? captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response(jsonEncode({
        'ok': true,
        'task_id': 'e2b-synthetic-task',
        'environment': 'staging',
        'provider': 'e2b',
        'browser': 'chromium',
        'playwright': true,
        'syntheticFormDetected': true,
        'verified': true,
      }), 200);
    });
    await tester.pumpWidget(MaterialApp(home: SaraConnectionDiagnosticsScreen(
      uid: 'test-user', baseUri: Uri.parse(staging), client: client,
      tokenProvider: () async => 'synthetic-firebase-token',
    )));
    await tester.tap(find.byKey(const ValueKey('sara-run-e2b-chromium-probe')));
    await tester.pumpAndSettle();
    expect(captured?.method, 'POST');
    expect(captured?.url.host, Uri.parse(staging).host);
    expect(captured?.url.path, '/v1/executor/e2b-probe');
    expect(captured?.headers['authorization'], 'Bearer synthetic-firebase-token');
    expect(find.textContaining('E2B ejecutó Chromium con Playwright'), findsOneWidget);
    expect(find.text('e2b-synthetic-task'), findsOneWidget);
  });


  testWidgets('shows safe upstream error and status for failed E2B probe', (tester) async {
    final client = MockClient((request) async {
      return http.Response(jsonEncode({
        'ok': false,
        'error': 'executor_e2b_probe_upstream_failed',
        'upstream_status': 503,
        'upstream_error': 'replay_protection_unavailable',
        'task_id': 'e2b-failed-task',
      }), 503);
    });
    await tester.pumpWidget(MaterialApp(home: SaraConnectionDiagnosticsScreen(
      uid: 'test-user', baseUri: Uri.parse(staging), client: client,
      tokenProvider: () async => 'synthetic-firebase-token',
    )));
    await tester.tap(find.byKey(const ValueKey('sara-run-e2b-chromium-probe')));
    await tester.pumpAndSettle();
    expect(find.textContaining('executor_e2b_probe_upstream_failed'), findsOneWidget);
    expect(find.textContaining('upstream_error=replay_protection_unavailable'), findsOneWidget);
    expect(find.textContaining('upstream_status=503'), findsOneWidget);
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
