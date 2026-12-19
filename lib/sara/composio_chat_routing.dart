
/// Identifies read-only requests for connected providers so they remain in the
/// normal chat/Composio flow instead of being mistaken for browser tasks.
bool isConnectedProviderReadRequest(String prompt) {
  final value = prompt.toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ü', 'u');
  final mentionsProvider = RegExp(
    r'\b(?:notion|google(?:\s+drive|\s+calendar)?|drive|gmail|outlook|microsoft|slack|github|gitlab|dropbox|onedrive|sharepoint|hubspot|shopify|supabase|spotify|paypal|trello|asana|linear|jira|airtable|salesforce|discord|telegram|youtube)\b',
  ).hasMatch(value);
  final asksToRead = RegExp(
    r'\b(?:busca(?:r)?|consulta(?:r)?|lee(?:r)?|revisa(?:r)?|muestra(?:r)?|encuentra|lista(?:r)?|search|find|read|list|show|look\s+up)\b',
  ).hasMatch(value);
  final asksToWrite = RegExp(
    r'\b(?:cre(?:a|ar)|actualiz(?:a|ar)|modific(?:a|ar)|elimin(?:a|ar)|borr(?:a|ar)|envia|public(?:a|ar)|sub(?:e|ir)|(?:crea|actualiza|modifica|elimina|borra|envia|publica|sube)(?:me|te|lo|la|los|las|le|les|se)|modificacion(?:es)?|actualizacion(?:es)?|edita(?:r|s|n|mos|ndo|do|e|en)?|escribe|escribir|agrega|agregar|anade|anadir|modify|edit|write|add|modificacion(?:es)?|actualizacion(?:es)?|edita(?:r|s|n|mos|ndo|do|e|en)?|escribe|escribir|agrega|agregar|anade|anadir|modify|edit|write|add|delete|remove|update|send|publish|upload|create)\b',
  ).hasMatch(value);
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


/// Natural-language writes through Composio must reach the Worker planner so
/// it can resolve the connected session and open the exact review UI.
bool isComposioNaturalActionRequest(String prompt) {
  final value = prompt.toLowerCase()
      .replaceAll(RegExp(r'[áàäâ]'), 'a')
      .replaceAll(RegExp(r'[éèëê]'), 'e')
      .replaceAll(RegExp(r'[íìïî]'), 'i')
      .replaceAll(RegExp(r'[óòöô]'), 'o')
      .replaceAll(RegExp(r'[úùüû]'), 'u')
      .replaceAll('ü', 'u');
  final mentionsProvider = RegExp(
    r'\b(?:notion|google(?:\s+drive|\s+calendar)?|gmail|outlook|microsoft|slack|github|gitlab|dropbox|onedrive|sharepoint|hubspot|shopify|supabase|spotify|paypal|trello|asana|linear|jira|airtable|salesforce|discord|telegram|youtube)\b',
  ).hasMatch(value);
  final asksToWrite = RegExp(
    r'\b(?:cre(?:a|ar|as|an|amos|ais|ando|ado|e|en|emos|o)(?:me|te|lo|la|los|las|le|les|nos|se)?|actualiz(?:a|ar|as|an|amos|ais|ando|ado|e|en|emos|o)(?:me|te|lo|la|los|las|le|les|nos|se)?|modific(?:a|ar|as|an|amos|ais|ando|ado|e|en|emos|o)(?:me|te|lo|la|los|las|le|les|nos|se)?|elimin(?:a|ar|as|an|amos|ais|ando|ado|e|en|emos|o)(?:me|te|lo|la|los|las|le|les|nos|se)?|borr(?:a|ar|as|an|amos|ais|ando|ado|e|en|emos|o)(?:me|te|lo|la|los|las|le|les|nos|se)?|env(?:ia|iar|ias|ian|iamos|iais|iando|iado|ie|ien|iemos|io)(?:me|te|lo|la|los|las|le|les|nos|se)?|public(?:a|ar|as|an|amos|ais|ando|ado|e|en|emos|o)(?:me|te|lo|la|los|las|le|les|nos|se)?|sub(?:e|ir|es|en|imos|iendo|ido)(?:me|te|lo|la|los|las|le|les|nos|se)?|modificacion(?:es)?|actualizacion(?:es)?|edita(?:r|s|n|mos|ndo|do|e|en)?|escribe|escribir|agrega|agregar|anade|anadir|modify|edit|write|add|delete|remove|update|send|publish|upload|create)\b',
  ).hasMatch(value);
  return mentionsProvider && asksToWrite;
}



/// A chat reply is only a signal to open the exact pending approval UI.
/// It never approves or executes the provider action by itself.
bool isComposioApprovalConfirmationRequest(String prompt) {
  final value = prompt.toLowerCase().trim();
  return RegExp(
    r"^(?:s[ií]|te autorizo|autorizo|lo autorizo|dale|adelante|de acuerdo|aprobado|apruebo|confirmo|ok|okay|yes|i approve|go ahead)[.! ]*$",
  ).hasMatch(value);
}
