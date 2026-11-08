import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

/// Foreground notification center and permission controls.
/// System-tray delivery while the app is backgrounded is handled by FCM/OS.
class SaraNotificationsScreen extends StatefulWidget {
  const SaraNotificationsScreen({super.key});

  @override
  State<SaraNotificationsScreen> createState() => _SaraNotificationsScreenState();
}

class _SaraNotificationsScreenState extends State<SaraNotificationsScreen> {
  StreamSubscription<RemoteMessage>? _messageSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  final List<RemoteMessage> _messages = [];
  NotificationSettings? _settings;
  bool _loading = true;
  bool _requesting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadSettings();
    _messageSubscription = FirebaseMessaging.onMessage.listen(_addMessage);
    _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(_addMessage);
    _loadInitialMessage();
  }

  Future<void> _loadInitialMessage() async {
    try {
      final message = await FirebaseMessaging.instance.getInitialMessage();
      if (message != null) _addMessage(message);
    } catch (_) {
      // The notification center remains available if FCM is not configured.
    }
  }

  void _addMessage(RemoteMessage message) {
    if (!mounted) return;
    setState(() {
      if (!_messages.any((item) => item.messageId == message.messageId && message.messageId != null)) {
        _messages.insert(0, message);
      }
    });
  }

  Future<void> _loadSettings() async {
    try {
      final settings = await FirebaseMessaging.instance.getNotificationSettings();
      if (mounted) setState(() { _settings = settings; _loading = false; _error = null; });
    } catch (_) {
      if (mounted) setState(() { _loading = false; _error = 'No se pudo consultar el permiso de notificaciones.'; });
    }
  }

  Future<void> _requestPermission() async {
    if (_requesting) return;
    setState(() { _requesting = true; _error = null; });
    try {
      final settings = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );
      await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );
      if (mounted) setState(() => _settings = settings);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo solicitar el permiso. Revisa la configuración del dispositivo.');
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  String get _permissionLabel {
    final status = _settings?.authorizationStatus;
    return switch (status) {
      AuthorizationStatus.authorized => 'Activadas',
      AuthorizationStatus.provisional => 'Entrega silenciosa',
      AuthorizationStatus.denied => 'Desactivadas',
      AuthorizationStatus.notDetermined => 'Sin configurar',
      _ => 'No disponible',
    };
  }

  IconData get _permissionIcon => _settings?.authorizationStatus == AuthorizationStatus.authorized ||
          _settings?.authorizationStatus == AuthorizationStatus.provisional
      ? Icons.notifications_active
      : Icons.notifications_off_outlined;

  @override
  void dispose() {
    _messageSubscription?.cancel();
    _openedSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _settings?.authorizationStatus == AuthorizationStatus.authorized ||
        _settings?.authorizationStatus == AuthorizationStatus.provisional;
    return Scaffold(
      appBar: AppBar(title: const Text('Notificaciones de Sara')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Icon(_permissionIcon, size: 28),
                          const SizedBox(width: 12),
                          Expanded(child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Permiso del dispositivo', style: TextStyle(fontWeight: FontWeight.w700)),
                              const SizedBox(height: 4),
                              Text(_permissionLabel, key: const ValueKey('sara-notification-permission')),
                            ],
                          )),
                          IconButton(
                            tooltip: 'Actualizar estado',
                            onPressed: _loadSettings,
                            icon: const Icon(Icons.refresh),
                          ),
                        ]),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            key: const ValueKey('sara-enable-notifications'),
                            onPressed: _requesting || enabled ? null : _requestPermission,
                            icon: _requesting
                                ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                                : const Icon(Icons.notifications_active_outlined),
                            label: Text(_requesting ? 'Solicitando permiso…' : enabled ? 'Notificaciones activadas' : 'Activar notificaciones'),
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Si están bloqueadas, puedes activarlas desde Ajustes del teléfono. Android y iOS controlan el permiso final.',
                          style: TextStyle(fontSize: 12, color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_error != null) Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
                  child: Row(children: [
                    const Expanded(child: Text('Actividad recibida', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
                    Text('${_messages.length}', style: const TextStyle(color: Colors.white70)),
                  ]),
                ),
                if (_messages.isEmpty)
                  const Card(child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('Todavía no hay notificaciones recibidas mientras la aplicación está abierta o al tocar un aviso.'),
                  ))
                else
                  ..._messages.map((message) {
                    final title = message.notification?.title ??
                        (message.data['title'] is String ? message.data['title'] as String : 'Actualización de Sara');
                    final body = message.notification?.body ??
                        (message.data['body'] is String ? message.data['body'] as String : 'Tienes una actualización.');
                    return Card(
                      child: ListTile(
                        leading: const CircleAvatar(child: Icon(Icons.notifications)),
                        title: Text(title),
                        subtitle: Text(body),
                        trailing: const Icon(Icons.chevron_right),
                      ),
                    );
                  }),
              ],
            ),
    );
  }
}
