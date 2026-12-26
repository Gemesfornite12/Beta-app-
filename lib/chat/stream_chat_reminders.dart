import 'package:flutter/material.dart';
import 'package:stream_chat_flutter/stream_chat_flutter.dart';

import 'stream_chat_bridge.dart';

String streamReminderPreview(MessageReminder reminder) {
  final text = reminder.message?.text?.trim() ?? '';
  if (text.isNotEmpty) return text;
  final attachments = reminder.message?.attachments ?? const <Attachment>[];
  if (attachments.isNotEmpty) {
    final title = attachments.first.title?.trim() ?? '';
    return title.isNotEmpty ? title : 'Archivo guardado';
  }
  return 'Mensaje guardado';
}

String streamReminderKind(MessageReminder reminder) =>
    reminder.remindAt == null ? 'Guardado para después' : 'Recordatorio programado';

Future<void> showStreamChatReminders({
  required BuildContext context,
  required String uid,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => StreamChatRemindersDialog(uid: uid),
  );
}

class StreamChatRemindersDialog extends StatefulWidget {
  const StreamChatRemindersDialog({super.key, required this.uid});
  final String uid;

  @override
  State<StreamChatRemindersDialog> createState() => _StreamChatRemindersDialogState();
}

class _StreamChatRemindersDialogState extends State<StreamChatRemindersDialog> {
  late Future<List<MessageReminder>> _reminders;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _reminders = StreamChatBridge.instance.loadReminders(uid: widget.uid);
  }

  Future<void> _delete(MessageReminder reminder) async {
    try {
      await StreamChatBridge.instance.deleteReminderById(
        uid: widget.uid,
        messageId: reminder.messageId,
      );
      if (!mounted) return;
      setState(_reload);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Bad state: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Guardados y recordatorios'),
      content: SizedBox(
        width: 520,
        child: FutureBuilder<List<MessageReminder>>(
          future: _reminders,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const SizedBox(height: 100, child: Center(child: CircularProgressIndicator()));
            }
            if (snapshot.hasError) {
              return Text('No se pudieron cargar los recordatorios: ${snapshot.error}');
            }
            final reminders = snapshot.data ?? const <MessageReminder>[];
            if (reminders.isEmpty) {
              return const SizedBox(height: 80, child: Center(child: Text('Todavía no tienes mensajes guardados ni recordatorios.')));
            }
            return SizedBox(
              height: 360,
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: reminders.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final reminder = reminders[index];
                  final due = reminder.remindAt?.toLocal();
                  final dueLabel = due == null
                      ? streamReminderKind(reminder)
                      : '${streamReminderKind(reminder)} · ${due.day.toString().padLeft(2, '0')}/${due.month.toString().padLeft(2, '0')}/${due.year} ${due.hour.toString().padLeft(2, '0')}:${due.minute.toString().padLeft(2, '0')}';
                  return ListTile(
                    key: ValueKey('stream-reminder-${reminder.messageId}'),
                    leading: Icon(reminder.remindAt == null ? Icons.bookmark_outline : Icons.notifications_active_outlined),
                    title: Text(streamReminderPreview(reminder), maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${reminder.channelCid} · $dueLabel', maxLines: 2, overflow: TextOverflow.ellipsis),
                    trailing: IconButton(
                      tooltip: 'Eliminar guardado',
                      onPressed: () => _delete(reminder),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cerrar'))],
    );
  }
}
