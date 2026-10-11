import 'package:flutter/material.dart';

import 'sara_repository.dart';

class SaraScreen extends StatefulWidget {
  const SaraScreen({
    super.key,
    required this.uid,
    this.repository,
  });

  final String uid;
  final SaraConversationRepository? repository;

  @override
  State<SaraScreen> createState() => _SaraScreenState();
}

class _SaraScreenState extends State<SaraScreen> {
  final _messageController = TextEditingController();
  late SaraConversationRepository _repository;
  late Stream<List<SaraMessage>> _history;
  bool _isSending = false;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? SaraRepository.firebase();
    _history = _repository.watchHistory(widget.uid);
  }

  @override
  void didUpdateWidget(covariant SaraScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid || oldWidget.repository != widget.repository) {
      _repository = widget.repository ?? SaraRepository.firebase();
      _history = _repository.watchHistory(widget.uid);
    }
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _messageController.text.trim();
    if (text.isEmpty || _isSending) return;
    _messageController.clear();
    setState(() => _isSending = true);
    try {
      await _repository.sendMessage(widget.uid, text);
    } on SaraAuthenticationException {
      _showError('Inicia sesión de nuevo para conversar con Sara.');
    } catch (_) {
      _showError('No se pudo enviar el mensaje. Inténtalo de nuevo.');
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Conversa con Sara',
                  style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Primera versión: chat de texto con el servicio de OmniStudio.',
                  style: TextStyle(color: Colors.white70, height: 1.4),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: StreamBuilder<List<SaraMessage>>(
                stream: _history,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'No se pudo cargar el historial de Sara. Comprueba tu sesión y conexión.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white70),
                        ),
                      ),
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final messages = snapshot.data!;
                  if (messages.isEmpty) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Aún no hay mensajes. Escribe para empezar.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white60),
                        ),
                      ),
                    );
                  }
                  final newestFirst = messages.reversed.toList(growable: false);
                  return ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    itemCount: newestFirst.length,
                    itemBuilder: (context, index) => _MessageBubble(
                      message: newestFirst[index],
                    ),
                  );
                },
              ),
            ),
            if (_isSending) const LinearProgressIndicator(minHeight: 2),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('sara-message-input'),
                      controller: _messageController,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: 'Escribe a Sara…',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(24)),
                        ),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    key: const ValueKey('sara-send-button'),
                    tooltip: 'Enviar a Sara',
                    onPressed: _isSending ? null : _send,
                    icon: _isSending
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});

  final SaraMessage message;

  @override
  Widget build(BuildContext context) {
    final isUser = message.isUser;
    final color = isUser ? const Color(0xFF5B4BDB) : const Color(0xFF242232);
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.82,
        ),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 5),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(18),
              topRight: const Radius.circular(18),
              bottomLeft: Radius.circular(isUser ? 18 : 4),
              bottomRight: Radius.circular(isUser ? 4 : 18),
            ),
          ),
          child: Column(
            crossAxisAlignment:
                isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              if (!isUser)
                const Padding(
                  padding: EdgeInsets.only(bottom: 4),
                  child: Text(
                    'Sara',
                    style: TextStyle(
                      color: Color(0xFFB6A9FF),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              SelectableText(message.text),
            ],
          ),
        ),
      ),
    );
  }
}
