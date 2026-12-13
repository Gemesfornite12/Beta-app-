/// Routes explicit, read-only requests to inspect a connected Composio toolkit catalog.
String? composioToolCatalogToolkitFromPrompt(String prompt) {
  final value = prompt.toLowerCase();
  final mentionsComposio = RegExp(r'\bcomposio\b').hasMatch(value);
  final mentionsTools = RegExp(
    r'\b(?:herramientas?|tools?|search_tools|get_tool_schemas|cat[aá]logo|schemas?)\b',
  ).hasMatch(value);
  final asksToInspect = RegExp(
    r'\b(?:busca(?:r)?|consulta(?:r)?|lista(?:r)?|muestra(?:r)?|ver|revisa(?:r)?|search|list|show|find|inspect)\b',
  ).hasMatch(value);
  final asksToMutate = RegExp(
    r'\b(?:ejecuta(?:r)?|publica(?:r)?|sube|actualiza(?:r)?|modifica(?:r)?|borra(?:r)?|elimina(?:r)?|env[ií]a|crea(?:r)?|programa(?:r)?|invita(?:r)?|delete|remove|publish|upload|update|execute|send|create|schedule|invite|post)\b',
  ).hasMatch(value);

  if (!mentionsComposio || !mentionsTools || !asksToInspect || asksToMutate) {
    return null;
  }

  const toolkitPatterns = <String, String>{
    'youtube': r'\b(?:youtube|you\s*tube)\b',
    'github': r'\bgithub\b',
    'notion': r'\bnotion\b',
    'googlecalendar': r'\b(?:google\s*calendar|googlecalendar|calendar\s+de\s+google)\b',
    'slack': r'\bslack\b',
    'gmail': r'\b(?:gmail|google\s+mail)\b',
  };

  for (final entry in toolkitPatterns.entries) {
    if (RegExp(entry.value).hasMatch(value)) return entry.key;
  }
  return null;
}

/// Detects explicit requests to prepare a Composio action.
/// It never executes anything: the chat only opens the existing review UI.
bool isComposioActionPreparationRequest(String prompt) {
  final value = prompt.toLowerCase();
  final mentionsComposio = RegExp(r'\\bcomposio\\b').hasMatch(value);
  final asksToPrepare = RegExp(
    r'\\b(?:ejecuta(?:r)?|realiza(?:r)?|prepara(?:r)?|usar|usa|run|execute|perform)\\b',
  ).hasMatch(value);
  final deniesExecution = RegExp(
    r'\\b(?:no\\s+(?:ejecutes|ejecutar|realices|realizar)|sin\\s+ejecutar|no\\s+ejecuci[oó]n)\\b',
  ).hasMatch(value);
  return mentionsComposio && asksToPrepare && !deniesExecution;
}
