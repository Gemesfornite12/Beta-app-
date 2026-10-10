import 'package:flutter/material.dart';

import 'chat_repository.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.uid,
    required this.email,
    required this.repository,
  });

  final String uid;
  final String? email;
  final ChatRepository repository;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  late Future<List<ChatChannel>> _channels;
  ChatChannel? _selectedChannel;
  Stream<List<ChatMessage>>? _messages;
  final _messageController = TextEditingController();
  bool _sending = false;
  String? _sendError;

  @override
  void initState() {
    super.initState();
    _channels = widget.repository.loadChannels(widget.uid);
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  void _reload() {
    setState(() {
      if (_selectedChannel case final channel?) {
        _messages = widget.repository.watchMessages(widget.uid, channel.id);
      } else {
        _channels = widget.repository.loadChannels(widget.uid);
      }
    });
  }

  Future<void> _refreshMessages() async {
    _reload();
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }

  void _openChannel(ChatChannel channel) {
    setState(() {
      _selectedChannel = channel;
      _messages = widget.repository.watchMessages(widget.uid, channel.id);
      _sendError = null;
    });
  }

  Future<void> _sendMessage() async {
    final channel = _selectedChannel;
    final text = _messageController.text.trim();
    if (channel == null || text.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _sendError = null;
    });
    try {
      await widget.repository.sendText(widget.uid, channel.id, text);
      if (!mounted) return;
      _messageController.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Mensaje enviado y confirmado por Firebase')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _sendError = error.toString());
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final channel = _selectedChannel;
    if (channel != null) return _buildMessages(channel);
    return Column(
      children: [
        const _ReadOnlyNotice(
          text: 'Chat · canales y mensajes en tiempo real. Envío de texto '
              'disponible; adjuntos, llamadas, reacciones y cambios de grupos '
              'siguen pendientes.',
        ),
        Expanded(
          child: FutureBuilder<List<ChatChannel>>(
            future: _channels,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return _LoadError(onRetry: _reload);
              }
              final channels = snapshot.data ?? const <ChatChannel>[];
              if (channels.isEmpty) {
                return const _EmptyState(
                  icon: Icons.chat_bubble_outline,
                  title: 'No hay conversaciones disponibles',
                  detail: 'Se muestran solo canales donde tu correo autenticado '
                      'figura como integrante o creador.',
                );
              }
              return RefreshIndicator(
                onRefresh: () async => _reload(),
                child: ListView.separated(
                  key: const ValueKey('chat-channel-list'),
                  padding: const EdgeInsets.all(16),
                  itemCount: channels.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = channels[index];
                    return Card(
                      child: ListTile(
                        key: ValueKey('chat-channel-${item.id}'),
                        leading: CircleAvatar(child: Text(item.iconEmoji)),
                        title: Text(item.name),
                        subtitle: Text(item.description.isNotEmpty
                            ? item.description
                            : item.isGroup
                                ? 'Grupo'
                                : item.isDirect
                                    ? 'Chat directo'
                                    : 'Canal'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _openChannel(item),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildMessages(ChatChannel channel) => Column(
        children: [
          Material(
            color: const Color(0xFF191724),
            child: Row(
              children: [
                IconButton(
                  key: const ValueKey('chat-back-to-channels'),
                  tooltip: 'Volver a conversaciones',
                  onPressed: () => setState(() {
                    _selectedChannel = null;
                    _messages = null;
                    _sendError = null;
                  }),
                  icon: const Icon(Icons.arrow_back),
                ),
                Expanded(
                  child: Text(channel.name,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                IconButton(
                  key: const ValueKey('chat-refresh-messages'),
                  tooltip: 'Actualizar mensajes',
                  onPressed: _refreshMessages,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
          ),
          const _ReadOnlyNotice(
            text: 'Mensajes en tiempo real · puedes enviar texto. Adjuntos, '
                'llamadas, reacciones y gestión de grupos siguen pendientes.',
          ),
          Expanded(
            child: StreamBuilder<List<ChatMessage>>(
              key: ValueKey('chat-message-stream-${channel.id}'),
              stream: _messages,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) return _LoadError(onRetry: _reload);
                final messages = snapshot.data ?? const <ChatMessage>[];
                return RefreshIndicator(
                  onRefresh: _refreshMessages,
                  child: messages.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: const [
                            SizedBox(height: 110),
                            _EmptyState(
                              icon: Icons.forum_outlined,
                              title: 'Todavía no hay mensajes',
                              detail: 'Los mensajes aparecerán aquí cuando se '
                                  'envíen o lleguen al canal.',
                            ),
                          ],
                        )
                      : ListView.builder(
                          key: const ValueKey('chat-message-list'),
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(16),
                          itemCount: messages.length,
                          itemBuilder: (context, index) => _MessageTile(
                            message: messages[index],
                            ownEmail: widget.email,
                          ),
                        ),
                );
              },
            ),
          ),
          if (_sendError != null)
            Container(
              key: const ValueKey('chat-send-error'),
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                'No se pudo enviar: $_sendError',
                style: const TextStyle(color: Colors.redAccent),
              ),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('chat-message-input'),
                      controller: _messageController,
                      minLines: 1,
                      maxLines: 5,
                      textInputAction: TextInputAction.newline,
                      onChanged: (_) {
                        if (_sendError != null) setState(() => _sendError = null);
                      },
                      decoration: const InputDecoration(
                        hintText: 'Escribe un mensaje',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    key: const ValueKey('chat-send-button'),
                    tooltip: 'Enviar mensaje',
                    onPressed: _sending ? null : _sendMessage,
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
      );
}

class _MessageTile extends StatelessWidget {
  const _MessageTile({required this.message, required this.ownEmail});
  final ChatMessage message;
  final String? ownEmail;

  @override
  Widget build(BuildContext context) {
    final isOwn = ownEmail != null &&
        ownEmail!.trim().toLowerCase() == message.senderEmail.toLowerCase();
    final mediaLabel = switch (message.mediaType) {
      'image' => 'Imagen adjunta · vista previa pendiente',
      'video' => 'Video adjunto · vista previa pendiente',
      'gif' => 'GIF adjunto · vista previa pendiente',
      'call_voice' => 'Llamada de voz · reproducción pendiente',
      'call_video' => 'Videollamada · reproducción pendiente',
      _ => '',
    };
    return Align(
      alignment: isOwn ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 340),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isOwn ? const Color(0xFF40358F) : const Color(0xFF242132),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(isOwn ? 'Tú' : message.senderName,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
            if (message.text.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(message.text),
            ],
            if (mediaLabel.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(mediaLabel,
                  style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ],
            if (message.reactions.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(message.reactions, style: const TextStyle(fontSize: 12)),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReadOnlyNotice extends StatelessWidget {
  const _ReadOnlyNotice({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF201D30),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(text,
            style: const TextStyle(color: Colors.white70, fontSize: 12)),
      );
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('No se pudieron cargar los datos de esta sección.'),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Reintentar'),
          ),
        ]),
      );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.icon, required this.title, required this.detail});
  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 48, color: const Color(0xFFB6A9FF)),
            const SizedBox(height: 14),
            Text(title, textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
            const SizedBox(height: 8),
            Text(detail, textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70)),
          ]),
        ),
      );
}
