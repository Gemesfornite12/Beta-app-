import 'package:flutter/material.dart';

import '../auth/auth_gateway.dart';
import 'ai_agent_repository.dart';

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
                      Text('Sara IA', style: TextStyle(fontWeight: FontWeight.w700)),
                      Text('Cloudflare Workers AI · sesión protegida',
                          style: TextStyle(fontSize: 12, color: Colors.white60)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const AiModeSelector(),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Ultimate usa Cloudflare Workers AI; las herramientas siguen en desarrollo y no están disponibles hasta validar la integración de backend.',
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
                    child: Text(message.text),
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

/// Muestra los modos disponibles sin afirmar que Ultimate ya ejecuta herramientas.
class AiModeSelector extends StatelessWidget {
  const AiModeSelector({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            ChoiceChip(
              key: const ValueKey('ai-mode-sara'),
              label: const Text('Sara'),
              selected: true,
              onSelected: null,
            ),
            const ChoiceChip(
              key: ValueKey('ai-mode-ultimate'),
              label: Text('Ultimate · experimental'),
              selected: false,
              onSelected: null,
            ),
          ],
        ),
      );
}

class _ChatMessage {
  const _ChatMessage({
    required this.text,
    required this.fromUser,
    this.isError = false,
    this.approvalRequired = false,
  });

  final String text;
  final bool fromUser;
  final bool isError;
  final bool approvalRequired;
}
