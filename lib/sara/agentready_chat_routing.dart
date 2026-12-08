/// Detects explicit requests to search the AgentReady Tools catalog through MCP.
bool isAgentReadyMcpSearchRequest(String prompt) {
  final value = prompt.toLowerCase();
  final mentionsCatalog =
      RegExp(r'\\b(?:agentready|agent\\s+ready)\\b').hasMatch(value);
  final mentionsMcp =
      RegExp(r'\\b(?:mcp|herramientas?|tools|servidores?|apis?)\\b').hasMatch(value);
  final asksToSearch = RegExp(
    r'\\b(?:busca(?:r)?|consulta(?:r)?|lista(?:r)?|encuentra|encontrar|explora(?:r)?|revisa(?:r)?|search|find|list|explore|look\\s+up)\\b',
  ).hasMatch(value);
  return mentionsCatalog && mentionsMcp && asksToSearch;
}
