import 'package:flutter/material.dart';

import '../auth/auth_gateway.dart';
import 'ai_agent_repository.dart';
import '../services/ai_agent_ultimate_service.dart';

class AiChatScreen extends StatefulWidget {
  const AiChatScreen({super.key, required this.authGateway});

  final AuthGateway authGateway;

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen> {
  late final AiAgentRepository _repository;
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<_ChatMessage> _messages = [];
  bool _sending = false;
  bool _testingConnection = false;

  @override
  void initState() {
    super.initState();
    _repository = AiAgentRepository(authGateway: widget.authGateway);
    _messages.add(const _ChatMessage(
      text: 'Hola, soy Sara IA. ¿En qué puedo ayudarte?',
      fromUser: false,
    ));
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    _repository.close();
    super.dispose();
  }

  String? _toolSummary(AiAgentReply reply) {
    if (reply.execution != 'tool_executed' || reply.toolsExecuted.isEmpty) {
      return null;
    }

    const labels = {
      'firebase_get_my_profile': 'tu perfil de Firebase',
      'firebase_list_my_posts': 'tus publicaciones de Firebase',
      'firebase_get_my_preferences': 'tus preferencias de Firebase',
      'get_current_time': 'la hora actual',
      'calculate': 'un cálculo',
    };
    final descriptions = reply.toolsExecuted
        .map((name) => labels[name] ?? 'una herramienta permitida')
        .toSet()
        .join(', ');
    return 'Consulta de solo lectura completada: $descriptions';
  }

  Future<void> _testUltimateConnection() async {
    if (_testingConnection) return;
    setState(() => _testingConnection = true);
    try {
      final agent = AiAgentUltimateService();
      final answer = await agent.sendMessage(
        'Responde exactamente: AI Agent Ultimate conectado correctamente.',
      );
      debugPrint(answer);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(answer)));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Falló la prueba de conexión: $error')),
      );
    } finally {
      if (mounted) setState(() => _testingConnection = false);
    }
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
      final reply = await _repository.sendMessage(prompt);
      if (!mounted) return;
      setState(() => _messages.add(_ChatMessage(
            text: reply.answer,
            fromUser: false,
            approvalRequired: reply.approvalRequired,
            toolSummary: _toolSummary(reply),
          )));
    } on AiAgentException catch (error) {
      if (!mounted) return;
      setState(() => _messages.add(_ChatMessage(
            text: error.message,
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
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton.icon(
              key: const ValueKey('ai-agent-ultimate-smoke-test'),
              onPressed: _testingConnection ? null : _testUltimateConnection,
              icon: _testingConnection
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.wifi_tethering),
              label: Text(_testingConnection
                  ? 'Probando conexión…'
                  : 'Probar conexión Ultimate'),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Sara IA utiliza tu sesión Firebase. El backend controla las consultas permitidas; no hay herramientas de escritura habilitadas en este chat. Las solicitudes sensibles se detienen para autorización.',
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
                      border: message.isError || message.approvalRequired
                          ? Border.all(color: Colors.orangeAccent.withOpacity(.7))
                          : null,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(message.text),
                        if (message.toolSummary != null) ...[
                          const SizedBox(height: 7),
                          Text(
                            message.toolSummary!,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.lightGreenAccent,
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
    this.approvalRequired = false,
    this.toolSummary,
  });

  final String text;
  final bool fromUser;
  final bool isError;
  final bool approvalRequired;
  final String? toolSummary;
}
