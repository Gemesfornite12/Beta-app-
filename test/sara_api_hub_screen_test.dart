import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_api_hub_screen.dart';

void main() {
  testWidgets('API Hub loads user APIs with Firebase auth',(tester) async {
    final paths=<String>[];
    final client=MockClient((request) async {
      paths.add(request.url.path);
      expect(request.headers['authorization'],'Bearer test-token');
      return http.Response(jsonEncode({'integrations':<dynamic>[]}),200);
    });
    await tester.pumpWidget(MaterialApp(home:SaraApiHubScreen(uid:'user-1',
      baseUri:Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
      client:client,tokenProvider:() async=>'test-token')));
    await tester.pumpAndSettle();
    expect(paths,contains('/v1/integrations/api'));
    expect(find.text('API Hub'),findsOneWidget);
  });
  testWidgets('API Hub blocks an unapproved backend host',(tester) async {
    var calls=0;
    final client=MockClient((request) async {calls++;return http.Response('{}',200);});
    await tester.pumpWidget(MaterialApp(home:SaraApiHubScreen(uid:'user-1',
      baseUri:Uri.parse('https://example.com'),client:client,tokenProvider:() async=>'test-token')));
    await tester.pumpAndSettle();
    expect(calls,0);
  });
}
