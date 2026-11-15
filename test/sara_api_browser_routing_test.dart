import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_chat_screen.dart';

void main() {
  testWidgets('GitLab repository creation uses API and asks for explicit approval', (tester) async {
    final paths = <String>[];
    final methods = <String>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      methods.add(request.method);
      if (request.url.path == '/v1/integrations/gitlab/projects/approvals') {
        return http.Response(jsonEncode({'approval_id': '11111111-1111-4111-8111-111111111111'}), 201);
      }
      if (request.url.path.endsWith('/confirm')) {
        return http.Response(jsonEncode({'approved': true}), 200);
      }
      if (request.url.path == '/v1/integrations/gitlab/projects') {
        return http.Response(jsonEncode({
          'created': true,
          'project': {'name': 'proyecto-prueba', 'web_url': 'https://gitlab.com/example/proyecto-prueba'},
        }), 201);
      }
      return http.Response(jsonEncode({'error': 'unexpected_request'}), 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraChatScreen(
          uid: 'test-user',
          baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
          client: client,
          tokenProvider: () async => 'fake-firebase-id-token',
        ),
      ),
    ));

    await tester.enterText(find.byKey(const ValueKey('sara-chat-composer')), 'Crear repositorio en GitLab');
    await tester.tap(find.byKey(const ValueKey('sara-chat-send')));
    // The sending indicator is intentionally active while the name dialog is open,
    // so pumpAndSettle would wait forever for its repeating animation.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.byKey(const ValueKey('sara-gitlab-project-name')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('sara-gitlab-project-name')), 'proyecto-prueba');
    await tester.tap(find.text('Continuar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Confirmar creación en GitLab'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sara-confirm-gitlab-project')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(paths, [
      '/v1/integrations/gitlab/projects/approvals',
      '/v1/integrations/gitlab/projects/approvals/11111111-1111-4111-8111-111111111111/confirm',
      '/v1/integrations/gitlab/projects',
    ]);
    expect(methods, everyElement('POST'));
    expect(paths, isNot(contains('/v1/tasks')));
    expect(find.textContaining('Repositorio privado creado correctamente en GitLab'), findsOneWidget);
  });
}
