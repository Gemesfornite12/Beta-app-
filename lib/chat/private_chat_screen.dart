import 'package:flutter/material.dart';

import 'private_chat_conversation.dart';
import 'private_chat_repository.dart';

class PrivateChatScreen extends StatefulWidget {
  const PrivateChatScreen({
    super.key,
    required this.uid,
    required this.conversationId,
    required this.repository,
    required this.peerLabel,
  });

  final String uid;
  final String conversationId;
  final PrivateChatRepository repository;
  final String peerLabel;

  @override
  State<PrivateChatScreen> createState() => _PrivateChatScreenState();
}

class _PrivateChatScreenState extends State<PrivateChatScreen> {
  final TextEditingController _controller = TextEditingController();
  late final Stream<List<PrivateChatMessage>> _messages;
  bool _sending = false;
  String? _sendError;

  @override
  void initState() {
    super.initState();
    _messages = widget.repository.watchMessages(
      currentUid: widget.uid,
      conversationId: widget.conversationId,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending || _controller.text.trim().isEmpty) return;
    final text = _controller.text;
    setState(() {
      _sending = true;
      _sendError = null;
    });
    try {
      await widget.repository.sendText(
        currentUid: widget.uid,
        conversationId: widget.conversationId,
        text: text,
      );
      if (!mounted) return;
      setState(() {
        _controller.clear();
        _sending = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _sendError = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.peerLabel)),
        body: Column(
          children: [
            Expanded(
              child: StreamBuilder<List<PrivateChatMessage>>(
                stream: _messages,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Center(
                      child: Text('No se pudo abrir esta conversación privada.'),
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final messages = snapshot.data!;
                  if (messages.isEmpty) {
                    return const Center(
                      child: Text('Esta conversación está lista. Envía el primer mensaje.'),
                    );
                  }
                  return ListView.builder(
                    key: const ValueKey('private-chat-messages'),
                    padding: const EdgeInsets.all(12),
                    itemCount: messages.length,
                    itemBuilder: (context, index) {
                      final message = messages[index];
                      final mine = message.senderUid == widget.uid;
                      return Align(
                        alignment: mine
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 300),
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: mine
                                ? Theme.of(context).colorScheme.primaryContainer
                                : Theme.of(context).colorScheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(message.text),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
            if (_sendError != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(_sendError!, style: const TextStyle(color: Colors.redAccent)),
              ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('private-chat-composer'),
                        controller: _controller,
                        minLines: 1,
                        maxLines: 5,
                        maxLength: 4000,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          hintText: 'Mensaje privado…',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      key: const ValueKey('private-chat-send'),
                      tooltip: 'Enviar mensaje',
                      onPressed: _sending || _controller.text.trim().isEmpty
                          ? null
                          : _send,
                      icon: _sending
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.send),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
}
