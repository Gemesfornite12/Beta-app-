
/// Identifies read-only requests for connected providers so they remain in the
/// normal chat/Composio flow instead of being mistaken for browser tasks.
bool isConnectedProviderReadRequest(String prompt) {
  final value = prompt.toLowerCase();
  final mentionsProvider = RegExp(
    r'\b(?:notion|google(?:\s+drive|\s+calendar)?|drive|gmail|outlook|microsoft|slack|github|gitlab|dropbox|onedrive|sharepoint|hubspot|shopify|supabase|spotify|paypal|trello|asana|linear|jira|airtable|salesforce|discord|telegram|youtube)\b',
  ).hasMatch(value);
  final asksToRead = RegExp(
    r'\b(?:busca(?:r)?|consulta(?:r)?|lee(?:r)?|revisa(?:r)?|muestra(?:r)?|encuentra|lista(?:r)?|search|find|read|list|show|look\s+up)\b',
  ).hasMatch(value);
  // Match Spanish clitic forms too (e.g. actualízala, créalo, elimínalo).
  // Normalize accents so both imperative and conjugated forms fail closed.
  final normalized = value
      .replaceAll(RegExp(r'[áàäâ]'), 'a')
      .replaceAll(RegExp(r'[éèëê]'), 'e')
      .replaceAll(RegExp(r'[íìïî]'), 'i')
      .replaceAll(RegExp(r'[óòöô]'), 'o')
      .replaceAll(RegExp(r'[úùüû]'), 'u');
  const clitic = r'(?:me|te|lo|la|los|las|le|les|nos|se)?';
  final asksToWrite = RegExp(
    r'\b(?:cre(?:a|ar|as|an|amos|ais|ando|ado|e|en|emos|o)' + clitic +
        r'|actualiz(?:a|ar|as|an|amos|ais|ando|ado|e|en|emos|o)' + clitic +
        r'|modific(?:a|ar|as|an|amos|ais|ando|ado|e|en|emos|o)' + clitic +
        r'|elimin(?:a|ar|as|an|amos|ais|ando|ado|e|en|emos|o)' + clitic +
        r'|borr(?:a|ar|as|an|amos|ais|ando|ado|e|en|emos|o)' + clitic +
        r'|env(?:ia|iar|ias|ian|iamos|iais|iando|iado|ie|ien|iemos|io)' + clitic +
        r'|public(?:a|ar|as|an|amos|ais|ando|ado|e|en|emos|o)' + clitic +
        r'|sub(?:e|ir|es|en|imos|iendo|ido)' + clitic +
        r'|delet(?:e|es|ed|ing)|remov(?:e|es|ed|ing)|updat(?:e|es|ed|ing)|send|publish|upload|creat(?:e|es|ed|ing))\b',
  ).hasMatch(normalized);
  return mentionsProvider && asksToRead && !asksToWrite;
}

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
  final mentionsComposio = RegExp(r'\bcomposio\b').hasMatch(value);
  final asksToPrepare = RegExp(
    r'\b(?:ejecuta(?:r)?|realiza(?:r)?|prepara(?:r)?|usar|usa|run|execute|perform)\b',
  ).hasMatch(value);
  final deniesExecution = RegExp(
    r'\b(?:no\s+(?:ejecutes|ejecutar|realices|realizar)|sin\s+ejecutar|no\s+ejecuci[oó]n)\b',
  ).hasMatch(value);
  return mentionsComposio && asksToPrepare && !deniesExecution;
}
