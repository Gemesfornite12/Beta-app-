import 'package:flutter/material.dart';

import '../auth/auth_gateway.dart';
import '../services/ai_agent_ultimate_service.dart';

class AiChatScreen extends StatefulWidget {
  const AiChatScreen({super.key, required this.authGateway, this.agent});

  final AuthGateway authGateway;
  final AiAgentUltimateService? agent;

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen> {
  late final AiAgentUltimateService _agent;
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
    _messages.add(const _ChatMessage(
      text: 'Hola, soy Sara IA. ¿En qué puedo ayudarte?',
      fromUser: false,
    ));
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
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
      final reply = await _agent.sendMessage(prompt);
      if (!mounted) return;
      setState(() => _messages.add(_ChatMessage(
            text: reply.answer,
            fromUser: false,
            sources: reply.webSources,
          )));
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
              'Sara activa la búsqueda web cuando pides buscar en Internet o consultar información actual. También puedes activar Búsqueda web manualmente.',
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
