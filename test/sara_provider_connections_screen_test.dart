import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_provider_connections_screen.dart';

void main() {
  testWidgets('provider connections use Firebase bearer auth and load owner data',(tester) async {
    final paths=<String>[];
    final client=MockClient((request) async {
      paths.add(request.url.path);
      expect(request.headers['authorization'],'Bearer firebase-test-token');
      final data=request.url.path.endsWith('/connections')?{'connections':<dynamic>[]}:{'projects':<dynamic>[]};
      return http.Response(jsonEncode(data),200);
    });
    await tester.pumpWidget(MaterialApp(home:SaraProviderConnectionsScreen(
      uid:'test-user',baseUri:Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
      client:client,tokenProvider:() async=>'firebase-test-token')));
    await tester.pumpAndSettle();
    expect(paths,containsAll(['/v1/control-plane/connections','/v1/control-plane/projects']));
    expect(find.text('Agregar proveedor'),findsOneWidget);
    expect(find.text('Todavía no has conectado proveedores.'),findsOneWidget);
  });

  testWidgets('provider connections reject an unapproved API host',(tester) async {
    var calls=0;
    final client=MockClient((request) async {calls++;return http.Response('{}',200);});
    await tester.pumpWidget(MaterialApp(home:SaraProviderConnectionsScreen(
      uid:'test-user',baseUri:Uri.parse('https://example.com'),client:client,
      tokenProvider:() async=>'firebase-test-token')));
    await tester.pumpAndSettle();
    expect(calls,0);
    expect(find.textContaining('dirección del servidor'),findsOneWidget);
  });
}
