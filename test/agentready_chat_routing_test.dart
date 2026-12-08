import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/sara/agentready_chat_routing.dart';

void main() {
  group('isAgentReadyMcpSearchRequest', () {
    test('recognizes Spanish AgentReady MCP catalog searches', () {
      expect(isAgentReadyMcpSearchRequest('Busca herramientas MCP en AgentReady'), isTrue);
      expect(isAgentReadyMcpSearchRequest('Consulta servidores de AgentReady'), isTrue);
    });

    test('recognizes English AgentReady MCP catalog searches', () {
      expect(isAgentReadyMcpSearchRequest('Find tools in AgentReady'), isTrue);
      expect(isAgentReadyMcpSearchRequest('Search MCP servers in Agent Ready'), isTrue);
    });

    test('does not route unrelated prompts to the MCP task screen', () {
      expect(isAgentReadyMcpSearchRequest('Hola Sara, ¿cómo estás?'), isFalse);
      expect(isAgentReadyMcpSearchRequest('Busca información sobre Costa Rica'), isFalse);
    });
  });
}
