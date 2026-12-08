import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/sara/agentready_chat_routing.dart';

void main() {
  test('recognizes Spanish requests to search AgentReady MCP tools', () {
    expect(isAgentReadyMcpSearchRequest('Busca herramientas MCP en AgentReady'), isTrue);
    expect(isAgentReadyMcpSearchRequest('Consulta servidores de AgentReady'), isTrue);
    expect(isAgentReadyMcpSearchRequest('Find tools in AgentReady'), isTrue);
  });

  test('does not route unrelated messages to the AgentReady catalog', () {
    expect(isAgentReadyMcpSearchRequest('Hola Sara, ¿cómo estás?'), isFalse);
    expect(isAgentReadyMcpSearchRequest('Busca información sobre Costa Rica'), isFalse);
  });
}
