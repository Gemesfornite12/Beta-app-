import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_code_execution_approval_sheet.dart';

const _code = 'print("hello");';
const _approvalId = '11111111-1111-4111-8111-111111111111';
const _hash = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

Map<String, dynamic> _prepared({String? preview}) => {
  'status': 'approval_required',
  'approval_id': _approvalId,
  'code_hash': _hash,
  'language': 'javascript',
  'code_preview': preview ?? _code,
  'expires_at': '2026-11-19T17:05:00.000Z',
  'policy': {
    'environment': 'staging',
    'network_access': false,
    'secrets_access': false,
    'filesystem': 'ephemeral',
    'max_runtime_ms': 5000,
    'memory_mb': 64,
    'max_output_bytes': 16000,
  },
};

void main() {
  const staging = 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';

  testWidgets('previews exact code and requires explicit review before approval',
      (tester) async {
    final paths = <String>[];
    final bodies = <String, dynamic>{};
    final client = MockClient((request) async {
      paths.add(request.url.path);
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (request.url.path == '/v1/executor/code/prepare') {
        expect(request.headers['authorization'], 'Bearer firebase-test-token');
        expect(body, {'language': 'javascript', 'code': _code});
        return http.Response(jsonEncode(_prepared()), 202);
      }
      if (request.url.path == '/v1/executor/code/approve') {
        bodies.addAll(body);
        return http.Response(jsonEncode({
          'status': 'completed',
          'sandbox_enforced': true,
          'stdout': 'hello',
          'stderr': '',
          'exit_code': 0,
        }), 200);
      }
      return http.Response(jsonEncode({'error': 'not_found'}), 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraCodeExecutionApprovalSheet(
          uid: 'user-1',
          language: 'javascript',
          code: _code,
          baseUri: Uri.parse(staging),
          client: client,
          tokenProvider: () async => 'firebase-test-token',
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Vista previa exacta'), findsOneWidget);
    expect(find.text(_code), findsOneWidget);
    expect(find.text('5000 ms'), findsOneWidget);
    final approve = tester.widget<FilledButton>(
      find.byKey(const ValueKey('sara-code-approve')),
    );
    expect(approve.onPressed, isNull);
    expect(paths, ['/v1/executor/code/prepare']);

    await tester.tap(find.byKey(const ValueKey('sara-code-reviewed')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sara-code-approve')));
    await tester.pumpAndSettle();

    expect(paths, ['/v1/executor/code/prepare', '/v1/executor/code/approve']);
    expect(bodies, {'approval_id': _approvalId, 'code_hash': _hash});
    expect(find.text('Ejecución confirmada por el entorno aislado.'), findsOneWidget);
    expect(find.textContaining('SALIDA'), findsOneWidget);
  });

  testWidgets('reject invalidates the pending approval through the backend',
      (tester) async {
    final paths = <String>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      if (request.url.path == '/v1/executor/code/prepare') {
        return http.Response(jsonEncode(_prepared()), 202);
      }
      if (request.url.path == '/v1/executor/code/reject') {
        expect(jsonDecode(request.body), {
          'approval_id': _approvalId,
          'code_hash': _hash,
        });
        return http.Response(jsonEncode({
          'approval_id': _approvalId,
          'status': 'rejected',
        }), 200);
      }
      return http.Response(jsonEncode({'error': 'not_found'}), 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraCodeExecutionApprovalSheet(
          uid: 'user-1',
          language: 'javascript',
          code: _code,
          baseUri: Uri.parse(staging),
          client: client,
          tokenProvider: () async => 'firebase-test-token',
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sara-code-reject')));
    await tester.pumpAndSettle();

    expect(paths, ['/v1/executor/code/prepare', '/v1/executor/code/reject']);
    expect(find.text('Solicitud rechazada. El código no fue ejecutado.'), findsOneWidget);
  });

  testWidgets('refuses approval if server preview differs from submitted source',
      (tester) async {
    var approveRequests = 0;
    final client = MockClient((request) async {
      if (request.url.path == '/v1/executor/code/prepare') {
        return http.Response(jsonEncode(_prepared(preview: 'different code')), 202);
      }
      if (request.url.path == '/v1/executor/code/approve') approveRequests++;
      return http.Response(jsonEncode({'error': 'not_found'}), 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraCodeExecutionApprovalSheet(
          uid: 'user-1',
          language: 'javascript',
          code: _code,
          baseUri: Uri.parse(staging),
          client: client,
          tokenProvider: () async => 'firebase-test-token',
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('no coincide exactamente'), findsOneWidget);
    expect(find.byKey(const ValueKey('sara-code-approve')), findsNothing);
    expect(approveRequests, 0);
  });

  testWidgets('rejects unsupported language without calling the API', (tester) async {
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      return http.Response('{}', 200);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraCodeExecutionApprovalSheet(
          uid: 'user-1',
          language: 'dart',
          code: 'void main() {}',
          baseUri: Uri.parse(staging),
          client: client,
          tokenProvider: () async => 'firebase-test-token',
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('El ejecutor staging solo admite JavaScript y Python.'), findsOneWidget);
    expect(requests, 0);
  });

  testWidgets('does not send Firebase credentials to an untrusted host',
      (tester) async {
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      return http.Response(jsonEncode(_prepared()), 202);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraCodeExecutionApprovalSheet(
          uid: 'user-1',
          language: 'javascript',
          code: _code,
          baseUri: Uri.parse('https://example.com'),
          client: client,
          tokenProvider: () async => 'firebase-test-token',
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('Worker HTTPS oficial no válido'), findsOneWidget);
    expect(requests, 0);
  });
}
