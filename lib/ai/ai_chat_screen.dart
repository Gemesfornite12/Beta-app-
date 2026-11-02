import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../auth/auth_gateway.dart';
import '../services/ai_agent_ultimate_service.dart';
import '../services/agent_credentials_service.dart';
import 'credential_api_intent.dart';

class AiChatScreen extends StatefulWidget {
  const AiChatScreen({super.key, required this.authGateway, this.agent, this.credentialService});

  final AuthGateway authGateway;
  final AiAgentUltimateService? agent;
  final AgentCredentialService? credentialService;

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen> {
  late final AiAgentUltimateService _agent;
  late final AgentCredentialService _credentialService;
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<_ChatMessage> _messages = [];
  bool _sending = false;
  bool _webSearchEnabled = false;

  @override
  void initState() {
    super.initState();
    _agent = widget.agent ??
        AiAgentUltimateService(authGateway: widget.authGateway);
    _credentialService = widget.credentialService ?? AgentCredentialService(authGateway: widget.authGateway);
    _messages.add(const _ChatMessage(
      text: 'Hola, soy Sara IA. ¿En qué puedo ayudarte?',
      fromUser: false,
    ));
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    unawaited(_credentialService.close());
    super.dispose();
  }

  Future<void> _send() async {
    final prompt = _controller.text.trim();
    if (prompt.isEmpty || _sending) return;

    setState(() {
      _messages.add(_ChatMessage(text: prompt, fromUser: true));
      _controller.clear();
      _sending = true;
    });
    _scrollToBottom();

    try {
      if (CredentialApiIntent.matchesPasswordAccess(prompt)) {
        if (!mounted) return;
        setState(() => _messages.add(const _ChatMessage(
          text: 'Entendí que quieres iniciar sesión usando una contraseña guardada. No enviaré esa contraseña a la IA ni la mostraré en el chat. La automatización segura de inicio de sesión web todavía no está disponible, así que no accedí a tu cuenta ni ejecuté ninguna acción.',
          fromUser: false,
        )));
      } else if (CredentialApiIntent.matches(prompt)) {
        final planMessage = await _prepareCredentialApiPlan(prompt);
        if (!mounted) return;
        setState(() => _messages.add(_ChatMessage(text: planMessage, fromUser: false)));
      } else {
        final reply = await _agent.sendMessage(prompt);
        if (!mounted) return;
        setState(() => _messages.add(_ChatMessage(
              text: reply.answer,
              fromUser: false,
              sources: reply.webSources,
            )));
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _messages.add(_ChatMessage(
            text: error.toString(),
            fromUser: false,
            isError: true,
          )));
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        _scrollToBottom();
      }
    }
  }

  Future<String> _prepareCredentialApiPlan(String prompt) async {
    List<AgentCredential> credentials;
    try {
      credentials = await _credentialService.list();
    } catch (_) {
      return 'No pude consultar tu bóveda de credenciales. Verifica que hayas iniciado sesión e inténtalo de nuevo. No se envió ninguna solicitud a una API externa.';
    }

    if (credentials.isEmpty) {
      return 'No encontré credenciales guardadas en tu bóveda. Primero agrega una credencial desde AI Agent Ultimate Credentials. No se realizó ninguna conexión externa.';
    }

    if (!mounted) return 'La pantalla de Sara ya no está disponible.';

    final normalizedPrompt = prompt.toLowerCase();
    final matches = credentials.where((credential) =>
      normalizedPrompt.contains(credential.label.toLowerCase()) ||
      normalizedPrompt.contains(credential.origin.toLowerCase())
    ).toList();
    final initialCredential = matches.length == 1
        ? matches.single
        : credentials.length == 1
            ? credentials.single
            : null;
    final urlController = TextEditingController(
      text: '${initialCredential?.origin ?? credentials.first.origin}/',
    );
    final bodyController = TextEditingController();
    String? selectedId = initialCredential?.id;
    String method = 'GET';
    String authScheme = 'bearer';

    final plan = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final selectedItems = credentials.where((item) => item.id == selectedId).toList();
          final selected = selectedItems.isEmpty ? null : selectedItems.first;
          return AlertDialog(
            title: const Text('Preparar plan de API para Sara'),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('Sara solo puede usar metadatos de tus credenciales. Selecciona la cuenta y define el endpoint exacto; la contraseña nunca se muestra.'),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const ValueKey('sara-api-credential'),
                  value: selectedId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Credencial guardada'),
                  items: credentials.map((item) => DropdownMenuItem(
                    value: item.id,
                    child: Text('${item.label} · ${item.origin}', overflow: TextOverflow.ellipsis),
                  )).toList(),
                  onChanged: (value) {
                    setDialogState(() {
                      selectedId = value;
                      final nextItems = credentials.where((item) => item.id == value).toList();
                      if (nextItems.isNotEmpty) urlController.text = '${nextItems.first.origin}/';
                    });
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: urlController,
                  keyboardType: TextInputType.url,
                  key: const ValueKey('sara-api-url'),
                  decoration: const InputDecoration(labelText: 'URL HTTPS exacta del endpoint'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: method,
                  decoration: const InputDecoration(labelText: 'Operación HTTP'),
                  items: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE']
                      .map((value) => DropdownMenuItem(value: value, child: Text(value))).toList(),
                  onChanged: (value) => setDialogState(() => method = value ?? 'GET'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: authScheme,
                  decoration: const InputDecoration(labelText: 'Tipo de autenticación'),
                  items: const [
                    DropdownMenuItem(value: 'bearer', child: Text('Bearer token')),
                    DropdownMenuItem(value: 'basic', child: Text('HTTP Basic')),
                  ],
                  onChanged: (value) => setDialogState(() => authScheme = value ?? 'bearer'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: bodyController,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(labelText: 'Cuerpo JSON (solo POST/PUT/PATCH)'),
                ),
                if (selected != null) ...[
                  const SizedBox(height: 8),
                  Text('Dominio permitido: ${selected.origin}', style: const TextStyle(fontSize: 12)),
                ],
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancelar')),
              FilledButton(
                key: const ValueKey('sara-api-create-plan'),
                onPressed: () {
                  final selectedItems = credentials.where((item) => item.id == selectedId).toList();
                  final credential = selectedItems.isEmpty ? null : selectedItems.first;
                  final uri = Uri.tryParse(urlController.text.trim());
                  if (credential == null || uri == null || uri.scheme != 'https' ||
                      uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.hasPort ||
                      uri.origin != credential.origin || uri.path == '/') {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('Selecciona una credencial y escribe un endpoint HTTPS exacto del mismo dominio.'),
                    ));
                    return;
                  }
                  final body = bodyController.text.trim();
                  if (body.isNotEmpty && !['POST', 'PUT', 'PATCH'].contains(method)) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('El cuerpo JSON solo se permite con POST, PUT o PATCH.'),
                    ));
                    return;
                  }
                  if (body.isNotEmpty) {
                    try {
                      jsonDecode(body);
                    } on FormatException {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('El cuerpo debe ser JSON válido.'),
                      ));
                      return;
                    }
                  }
                  Navigator.pop(dialogContext, {
                    'credential_id': credential.id,
                    'credential_label': credential.label,
                    'origin': credential.origin,
                    'url': uri.toString(),
                    'method': method,
                    'auth_scheme': authScheme,
                    'body': body,
                  });
                },
                child: const Text('Crear plan para revisar'),
              ),
            ],
          );
        },
      ),
    );
    // showDialog completes when pop starts; wait for the reverse transition so
    // TextField widgets no longer reference these controllers before disposal.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    urlController.dispose();
    bodyController.dispose();
    if (plan == null) return 'Cancelé la preparación del plan. No se ejecutó ninguna operación.';

    final body = plan['body']!;
    return 'Plan de API preparado para revisión:\n'
        '• Credencial: ${plan['credential_label']}\n'
        '• Dominio: ${plan['origin']}\n'
        '• Operación: ${plan['method']}\n'
        '• Endpoint: ${plan['url']}\n'
        '• Autenticación: ${plan['auth_scheme']}\n'
        '${body.isEmpty ? '• Cuerpo: ninguno' : '• Cuerpo JSON: incluido'}\n\n'
        'No ejecuté la solicitud ni envié tu credencial. La ejecución desde el chat sigue bloqueada hasta completar la protección de salida del Worker contra DNS rebinding y direcciones IP privadas, y verificarla en pruebas de seguridad.';
  }

  Future<void> _setWebSearch(bool enabled) async {
    await _agent.setWebSearchEnabled(enabled);
    if (mounted) setState(() => _webSearchEnabled = enabled);
  }

  Future<void> _startNewConversation() async {
    await _agent.startNewConversation();
    if (!mounted) return;
    setState(() {
      _messages
        ..clear()
        ..add(const _ChatMessage(
          text: 'Hola, soy Sara IA. ¿En qué puedo ayudarte?',
          fromUser: false,
        ));
    });
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: Color(0xFF5B4BDB),
                  child: Icon(Icons.auto_awesome, color: Colors.white),
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Sara · AI Agent Ultimate', style: TextStyle(fontWeight: FontWeight.w700)),
                      Text('Cloudflare Workers AI · sesión protegida',
                          style: TextStyle(fontSize: 12, color: Colors.white60)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const AiModeSelector(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton.icon(
                  key: const ValueKey('sara-new-conversation'),
                  onPressed: _sending ? null : _startNewConversation,
                  icon: const Icon(Icons.add_comment_outlined, size: 18),
                  label: const Text('Nueva conversación'),
                ),
                const SizedBox(width: 8),
                Row(
                  children: [
                    const Text('Búsqueda web'),
                    Switch(
                      key: const ValueKey('sara-web-search'),
                      value: _webSearchEnabled,
                      onChanged: _sending ? null : _setWebSearch,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Cada mensaje se envía a AI Agent Ultimate con tu sesión Firebase.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: Colors.white60),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.all(16),
              itemCount: _messages.length + (_sending ? 1 : 0),
              itemBuilder: (context, index) {
                if (_sending && index == _messages.length) {
                  return const Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  );
                }
                final message = _messages[index];
                return Align(
                  alignment: message.fromUser ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 320),
                    margin: const EdgeInsets.symmetric(vertical: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    decoration: BoxDecoration(
                      color: message.fromUser
                          ? const Color(0xFF5142B8)
                          : const Color(0xFF211F2C),
                      borderRadius: BorderRadius.circular(16),
                      border: message.isError
                          ? Border.all(color: Colors.orangeAccent.withOpacity(.7))
                          : null,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(message.text),
                        if (message.sources.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          const Text('Fuentes', style: TextStyle(fontWeight: FontWeight.w700)),
                          for (final source in message.sources)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: SelectableText(
                                '${source.title ?? source.url}\n${source.url}',
                                style: const TextStyle(
                                  color: Colors.lightBlueAccent,
                                  decoration: TextDecoration.underline,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('sara-prompt'),
                      controller: _controller,
                      minLines: 1,
                      maxLines: 5,
                      enabled: !_sending,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: 'Escribe a Sara IA…',
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    key: const ValueKey('sara-send'),
                    onPressed: _sending ? null : _send,
                    icon: const Icon(Icons.send),
                    tooltip: 'Enviar mensaje',
                  ),
                ],
              ),
            ),
          ),
        ],
      );
}

/// El chat Sara usa el Worker AI Agent Ultimate ya conectado.
class AiModeSelector extends StatelessWidget {
  const AiModeSelector({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Center(
          child: ChoiceChip(
            key: ValueKey('ai-mode-ultimate'),
            label: Text('AI Agent Ultimate'),
            selected: true,
            onSelected: null,
          ),
        ),
      );
}

class _ChatMessage {
  const _ChatMessage({
    required this.text,
    required this.fromUser,
    this.isError = false,
    this.sources = const [],
  });

  final String text;
  final bool fromUser;
  final bool isError;
  final List<AiAgentWebSource> sources;
}
