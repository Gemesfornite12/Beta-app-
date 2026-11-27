import 'package:flutter/material.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import 'omni_push_notifications.dart';

class NotificationCenterScreen extends StatefulWidget {
  const NotificationCenterScreen({super.key, required this.uid});

  final String uid;

  @override
  State<NotificationCenterScreen> createState() => _NotificationCenterScreenState();
}

class _NotificationCenterScreenState extends State<NotificationCenterScreen> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  bool _requestingPermission = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final items = await OmniPushNotifications.loadInbox(widget.uid);
      if (mounted) setState(() { _items = items; _loading = false; });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _requestPermission() async {
    setState(() => _requestingPermission = true);
    try {
      final status = await OmniPushNotifications.requestPermissionForCurrentUser();
      if (!mounted) return;
      final message = switch (status) {
        AuthorizationStatus.authorized => 'Notificaciones permitidas.',
        AuthorizationStatus.provisional => 'Notificaciones provisionales permitidas.',
        AuthorizationStatus.denied => 'Permiso denegado. Revisa los ajustes del sistema.',
        AuthorizationStatus.notDetermined => 'No se pudo determinar el permiso.',
      };
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo solicitar el permiso de notificaciones.')),
        );
      }
    } finally {
      if (mounted) setState(() => _requestingPermission = false);
    }
  }

  Future<void> _clear() async {
    await OmniPushNotifications.clearInbox(widget.uid);
    await _refresh();
  }

  Future<void> _openItem(Map<String, dynamic> item) async {
    final id = item['id']?.toString();
    if (id != null) await OmniPushNotifications.markInboxItemRead(widget.uid, id);
    await _refresh();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(item['title']?.toString() ?? 'OmniStudio'),
        content: Text(item['body']?.toString() ?? 'Notificación'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cerrar'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final unread = _items.where((item) => item['read'] != true).length;
    return Scaffold(
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.notifications_active_outlined),
                      title: const Text('Permisos de notificación'),
                      subtitle: const Text('Activa los avisos de OmniStudio en este dispositivo.'),
                      trailing: _requestingPermission
                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                          : IconButton(
                              key: const ValueKey('request-notification-permission'),
                              tooltip: 'Solicitar permiso',
                              onPressed: _requestPermission,
                              icon: const Icon(Icons.notifications_on_outlined),
                            ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: Text('Actividad · $unread sin leer', style: Theme.of(context).textTheme.titleMedium)),
                      TextButton.icon(
                        onPressed: _items.isEmpty ? null : _clear,
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('Borrar todo'),
                      ),
                    ],
                  ),
                  if (_items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 48),
                      child: Column(
                        children: [
                          Icon(Icons.notifications_none, size: 48),
                          SizedBox(height: 12),
                          Text('Todavía no tienes notificaciones.'),
                        ],
                      ),
                    )
                  else
                    for (final item in _items)
                      Card(
                        child: ListTile(
                          leading: Icon(
                            item['read'] == true ? Icons.notifications_none : Icons.notifications_active,
                            color: item['read'] == true ? null : Theme.of(context).colorScheme.primary,
                          ),
                          title: Text(item['title']?.toString() ?? 'OmniStudio'),
                          subtitle: Text(item['body']?.toString() ?? ''),
                          trailing: item['read'] == true ? null : const Icon(Icons.circle, size: 9),
                          onTap: () => _openItem(item),
                        ),
                      ),
                ],
              ),
            ),
    );
  }
}
