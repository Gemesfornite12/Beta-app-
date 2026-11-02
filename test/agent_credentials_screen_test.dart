import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/auth/auth_gateway.dart';
import 'package:omnistudio_flutter_prototype/screens/agent_credentials_screen.dart';
import 'package:omnistudio_flutter_prototype/services/agent_credentials_service.dart';

import 'support/fake_auth_gateway.dart';

void main() {
  for (final createStatus in [201, 500]) {
    testWidgets(
      'credential dialog remains lifecycle-safe through reverse transition (create $createStatus)',
      (tester) async {
        final auth = FakeAuthGateway(initialUser: const AuthIdentity(uid: 'uid-1'));
        var createCalls = 0;
        final service = AgentCredentialService(
          authGateway: auth,
          baseUrl: 'https://credentials.test',
          client: MockClient((request) async {
            if (request.method == 'POST') {
              createCalls++;
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              expect(body['label'], 'Test login');
              expect(body['website_url'], 'https://example.test');
              expect(body['username'], 'user@example.test');
              expect(body['password'], 'fake-only-password');
              return http.Response('{}', createStatus);
            }
            expect(request.method, 'GET');
            return http.Response(jsonEncode({'credentials': []}), 200);
          }),
        );

        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: AgentCredentialsScreen(
              authGateway: auth,
              service: service,
              connectRealtime: false,
            ),
          ),
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Agregar credencial'));
        await tester.pumpAndSettle();
        await tester.enterText(find.widgetWithText(TextFormField, 'Nombre'), 'Test login');
        await tester.enterText(find.widgetWithText(TextFormField, 'Sitio web HTTPS'), 'https://example.test');
        await tester.enterText(find.widgetWithText(TextFormField, 'Usuario o correo'), 'user@example.test');
        await tester.enterText(find.widgetWithText(TextFormField, 'Contraseña'), 'fake-only-password');
        expect(tester.widget<TextField>(find.descendant(of: find.widgetWithText(TextFormField, 'Contraseña'), matching: find.byType(TextField))).obscureText, isTrue);

        await tester.tap(find.text('Guardar'));
        // The route result completes before the reverse transition finishes.
        await tester.pump();
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(createCalls, 1);
        expect(find.text(createStatus == 201
            ? 'Credencial guardada y cifrada.'
            : 'No se pudo guardar la credencial. Verifica los datos.'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await service.close();
        await auth.dispose();
      },
    );
  }
}
