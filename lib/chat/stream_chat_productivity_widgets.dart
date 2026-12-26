import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'stream_chat_bridge.dart';

Future<void> showStreamChatMessageSearch({
  required BuildContext context,
  required String uid,
  required String channelId,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => StreamChatMessageSearchDialog(
      uid: uid,
      channelId: channelId,
    ),
  );
}

/// Stream-backed, paginated-first-page message search for one conversation.
class StreamChatMessageSearchDialog extends StatefulWidget {
  const StreamChatMessageSearchDialog({
    super.key,
    required this.uid,
    required this.channelId,
  });

  final String uid;
  final String channelId;

  @override
  State<StreamChatMessageSearchDialog> createState() =>
      _StreamChatMessageSearchDialogState();
}

class _StreamChatMessageSearchDialogState
    extends State<StreamChatMessageSearchDialog> {
  final TextEditingController _query = TextEditingController();
  Timer? _debounce;
  int _requestVersion = 0;
  bool _loading = false;
  String? _error;
  List<Map<String, Object?>> _results = const [];

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _search(String value) {
    _debounce?.cancel();
    final normalized = value.trim();
    final requestVersion = ++_requestVersion;
    if (normalized.length < 2) {
      setState(() {
        _loading = false;
        _error = null;
        _results = const [];
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _runSearch(normalized, requestVersion);
    });
  }

  Future<void> _runSearch(String query, int requestVersion) async {
    try {
      final results = await StreamChatBridge.instance.searchMessages(
        uid: widget.uid,
        channelId: widget.channelId,
        query: query,
      );
      if (!mounted || requestVersion != _requestVersion) return;
      setState(() {
        _results = results;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || requestVersion != _requestVersion) return;
      setState(() {
        _results = const [];
        _loading = false;
        _error = error.toString().replaceFirst('Bad state: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Buscar en Stream'),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('stream-message-search-field'),
              controller: _query,
              autofocus: true,
              onChanged: _search,
              decoration: const InputDecoration(
                hintText: 'Buscar mensajes anteriores',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 12),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (!_loading && _error == null && _query.text.trim().length < 2)
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('Escribe al menos dos caracteres.'),
              ),
            if (!_loading && _error == null && _query.text.trim().length >= 2 && _results.isEmpty)
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('No se encontraron mensajes.'),
              ),
            if (_results.isNotEmpty)
              SizedBox(
                height: 280,
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _results.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final item = _results[index];
                    final text = (item['text'] as String? ?? '').trim();
                    final media = (item['fileName'] as String? ?? '').trim();
                    final sender = (item['senderName'] as String? ?? 'Usuario').trim();
                    final timestamp = item['timestamp'] as int? ?? 0;
                    final date = timestamp > 0
                        ? DateTime.fromMillisecondsSinceEpoch(timestamp).toLocal()
                        : null;
                    return ListTile(
                      dense: true,
                      leading: const Icon(Icons.message_outlined),
                      title: Text(
                        text.isNotEmpty ? text : (media.isNotEmpty ? media : 'Adjunto'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        date == null
                            ? sender
                            : '$sender · ${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}',
                      ),
                      onTap: () => Navigator.of(context).pop(),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}

/// Message actions shared by private and group chats. Reminder delivery is
/// performed by Stream and remains subject to the channel's server settings.
class StreamChatMessageActions extends StatelessWidget {
  const StreamChatMessageActions({
    super.key,
    required this.uid,
    required this.channelId,
    required this.messageId,
    this.messageText = '',
    this.senderUserId = '',
    this.iconColor,
  });

  final String uid;
  final String channelId;
  final String messageId;
  final String messageText;
  final String senderUserId;
  final Color? iconColor;

  Future<void> _select(BuildContext context, String action) async {
    if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: messageText));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Mensaje copiado.')),
        );
      }
      return;
    }

    try {
      if (action == 'reportMessage') {
        await StreamChatBridge.instance.flagMessage(uid: uid, channelId: channelId, messageId: messageId);
      } else if (action == 'reportUser') {
        await StreamChatBridge.instance.flagUser(uid: uid, channelId: channelId, targetUserId: senderUserId);
      } else if (action == 'muteUser') {
        await StreamChatBridge.instance.muteUser(uid: uid, channelId: channelId, targetUserId: senderUserId);
      } else if (action == 'remove') {
        await StreamChatBridge.instance.deleteReminder(
          uid: uid,
          channelId: channelId,
          messageId: messageId,
        );
      } else {
        final remindAt = switch (action) {
          'hour' => DateTime.now().add(const Duration(hours: 1)),
          'tomorrow' => DateTime.now().add(const Duration(days: 1)),
          _ => null,
        };
        await StreamChatBridge.instance.createReminder(
          uid: uid,
          channelId: channelId,
          messageId: messageId,
          remindAt: remindAt,
        );
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(switch (action) {
              'remove' => 'Recordatorio eliminado en Stream.',
              'bookmark' => 'Mensaje guardado en Stream.',
              'reportMessage' => 'Mensaje reportado a moderación de Stream.',
              'reportUser' => 'Usuario reportado a moderación de Stream.',
              'muteUser' => 'Usuario silenciado para tu cuenta.',
              _ => 'Recordatorio programado en Stream.',
            }),
          ),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error.toString().replaceFirst('Bad state: ', ''),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      key: ValueKey('stream-message-actions-$messageId'),
      tooltip: 'Acciones del mensaje',
      padding: EdgeInsets.zero,
      iconSize: 18,
      icon: Icon(Icons.more_horiz, size: 18, color: iconColor),
      onSelected: (action) => _select(context, action),
      itemBuilder: (context) => [
        const PopupMenuItem(value: 'copy', child: Text('Copiar mensaje')),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'bookmark', child: Text('Guardar para después')),
        const PopupMenuItem(value: 'hour', child: Text('Recordarme en 1 hora')),
        const PopupMenuItem(value: 'tomorrow', child: Text('Recordarme mañana')),
        const PopupMenuItem(value: 'remove', child: Text('Quitar recordatorio')),
        if (senderUserId.isNotEmpty && senderUserId != uid) ...[
          const PopupMenuDivider(),
          const PopupMenuItem(value: 'reportMessage', child: Text('Reportar mensaje')),
          const PopupMenuItem(value: 'reportUser', child: Text('Reportar usuario')),
          const PopupMenuItem(value: 'muteUser', child: Text('Silenciar usuario')),
        ],
      ],
    );
  }
}
