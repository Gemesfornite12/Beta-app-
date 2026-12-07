import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:omnistudio_flutter_prototype/sara/agentready_mcp_client.dart';

void main() {
  const uid = 'firebase-user-123';
  final uri = Uri.parse('https://mcp-client-cloudflare-integracion-staging.gonzalez24029.workers.dev');
  const token = 'firebase-id-token';

  test('connects AgentReady catalog with Firebase bearer token and read-only policy', () async {
    http.Request? captured;
    final client = AgentReadyMcpClient(
      uid: uid,
      baseUri: uri,
      tokenProvider: () async => token,
      client: MockClient((request) async {
        captured = request;
        if (request.method == 'POST') return http.Response(jsonEncode({'ok': true}), 200);
        return http.Response(jsonEncode({'servers': {'servers': {}}}), 200);
      }),
    );
    await client.connectCatalog();
    expect(captured!.method, 'GET');
    expect(captured!.headers['authorization'], 'Bearer $token');
    expect(captured!.url.path, '/agents/my-agent/$uid/servers');
    client.close();
  });

  test('sends only the fixed AgentReady catalog endpoint and four read-only tool names', () async {
    final requests = <http.Request>[];
    final client = AgentReadyMcpClient(
      uid: uid,
      baseUri: uri,
      tokenProvider: () async => token,
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(jsonEncode({'servers': {'servers': {}}}), 200);
      }),
    );
    await client.connectCatalog();
    final body = jsonDecode(requests.first.body) as Map<String, dynamic>;
    expect(requests.first.url.path, '/agents/my-agent/$uid/add-mcp');
    expect(body['name'], 'AgentReady Tools');
    expect(body['url'], AgentReadyMcpClient.endpointUrl);
    expect(body['provider'], 'agentready-tools');
    expect(body['allowed_read_only_tools'], AgentReadyMcpClient.allowedTools);
    client.close();
  });

  test('rejects non-allowlisted worker hosts before sending credentials', () async {
    final client = AgentReadyMcpClient(
      uid: uid,
      baseUri: Uri.parse('https://example.com'),
      tokenProvider: () async => token,
      client: MockClient((request) async => http.Response('{}', 200)),
    );
    await expectLater(client.listServers(), throwsStateError);
    client.close();
  });
}