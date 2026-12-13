/// Routes explicit, read-only requests to inspect a connected Composio toolkit catalog.
String? composioToolCatalogToolkitFromPrompt(String prompt) {
  final value = prompt.toLowerCase();
  final mentionsComposio = RegExp(r'\bcomposio\b').hasMatch(value);
  final mentionsYouTube = RegExp(r'\b(?:youtube|you\s*tube)\b').hasMatch(value);
  final mentionsTools = RegExp(
    r'\b(?:herramientas?|tools?|search_tools|get_tool_schemas|cat[aá]logo|schemas?)\b',
  ).hasMatch(value);
  final asksToInspect = RegExp(
    r'\b(?:busca(?:r)?|consulta(?:r)?|lista(?:r)?|muestra(?:r)?|ver|revisa(?:r)?|search|list|show|find|inspect)\b',
  ).hasMatch(value);
  final asksToMutate = RegExp(
    r'\b(?:ejecuta(?:r)?|publica(?:r)?|sube|actualiza(?:r)?|modifica(?:r)?|borra(?:r)?|elimina(?:r)?|delete|remove|publish|upload|update|execute)\b',
  ).hasMatch(value);

  if (!mentionsComposio || !mentionsYouTube || !mentionsTools ||
      !asksToInspect || asksToMutate) {
    return null;
  }
  return 'youtube';
}
