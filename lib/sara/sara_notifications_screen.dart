import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Registers the authenticated device with Sara's Cloudflare -> Supabase bridge.
/// FCM tokens are never displayed or written to local logs.
class SaraNotificationsScreen extends StatefulWidget {
  const SaraNotificationsScreen({super.key});

  @override
  State<SaraNotificationsScreen> createState() => _SaraNotificationsScreenState();
}

class _SaraNotificationsScreenState extends State<SaraNotificationsScreen> {
  static final Uri _workerBase = Uri.parse(
    'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  );

  StreamSubscription<RemoteMessage>? _messageSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  StreamSubscription<String>? _tokenRefreshSubscription;
  final List<RemoteMessage> _messages = [];
  final http.Client _client = http.Client();
  NotificationSettings? _settings;
  bool _loading = true;
  bool _requesting = false;
  bool _registered = false;
  String? _error;
  String? _success;

  @override
  void initState() {
    super.initState();
    _loadSettings();
    _messageSubscription = FirebaseMessaging.onMessage.listen(_addMessage);
    _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(_addMessage);
    _tokenRefreshSubscription = FirebaseMessaging.instance.onTokenRefresh.listen((token) {
      _sendToken(token).catchError((Object error) {
        if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
      });
    });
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
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _loading = false;
        _error = null;
      });
      if (_isAllowed(settings.authorizationStatus)) {
        await _registerCurrentDevice();
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.toString().replaceFirst('Bad state: ', '');
        });
      }
    }
  }

  bool _isAllowed(AuthorizationStatus status) =>
      status == AuthorizationStatus.authorized ||
      status == AuthorizationStatus.provisional;

  Future<void> _requestPermissionAndRegister() async {
    if (_requesting || _registered) return;
    setState(() {
      _requesting = true;
      _error = null;
      _success = null;
    });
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

      if (!_isAllowed(settings.authorizationStatus)) {
        throw StateError(
          'El permiso está denegado. Actívalo en Ajustes del teléfono y vuelve a intentarlo.',
        );
      }

      await _registerCurrentDevice();
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
      }
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  Future<void> _registerCurrentDevice() async {
    final messaging = FirebaseMessaging.instance;

    // Apple requires the APNs token to exist before requesting the FCM token.
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      String? apnsToken;
      for (var attempt = 0; attempt < 20 && apnsToken == null; attempt++) {
        apnsToken = await messaging.getAPNSToken();
        if (apnsToken == null) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      }
      if (apnsToken == null) {
        throw StateError(
          'Apple todavía no entrega el token APNs. Comprueba Push Notifications, Background Modes y la clave APNs de Firebase.',
        );
      }
    }

    final token = await messaging.getToken();
    if (token == null || token.isEmpty) {
      throw StateError('Firebase no generó el token FCM para este dispositivo.');
    }
    await _sendToken(token);
  }

  Future<void> _sendToken(String fcmToken) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError('Inicia sesión con Firebase antes de registrar este dispositivo.');
    }
    final idToken = await user.getIdToken();
    if (idToken == null || idToken.isEmpty) {
      throw StateError('No se pudo validar la sesión de Firebase.');
    }

    final platform = switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      _ => throw StateError('Las notificaciones de Sara solo admiten Android e iOS.'),
    };

    final response = await _client.post(
      _workerBase.resolve('/v1/devices/push'),
      headers: {
        'accept': 'application/json',
        'content-type': 'application/json',
        'authorization': 'Bearer $idToken',
      },
      body: jsonEncode({'token': fcmToken, 'platform': platform}),
    ).timeout(const Duration(seconds: 20));

    Map<String, dynamic> result = {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) result = decoded;
    } catch (_) {
      // Report the HTTP status without exposing response contents or credentials.
    }
    if (response.statusCode != 201 || result['registered'] != true) {
      final code = result['error'] is String ? result['error'] as String : 'registration_failed';
      throw StateError('No se pudo registrar el dispositivo ($code, HTTP ${response.statusCode}).');
    }

    if (mounted) {
      setState(() {
        _registered = true;
        _error = null;
        _success = 'Dispositivo $platform registrado correctamente en Sara.';
      });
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

  IconData get _permissionIcon => _isAllowed(
        _settings?.authorizationStatus ?? AuthorizationStatus.notDetermined,
      )
      ? Icons.notifications_active
      : Icons.notifications_off_outlined;

  @override
  void dispose() {
    _messageSubscription?.cancel();
    _openedSubscription?.cancel();
    _tokenRefreshSubscription?.cancel();
    _client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
                            onPressed: _requesting ? null : _loadSettings,
                            icon: const Icon(Icons.refresh),
                          ),
                        ]),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            key: const ValueKey('sara-enable-notifications'),
                            onPressed: _requesting || _registered ? null : _requestPermissionAndRegister,
                            icon: _requesting
                                ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                                : Icon(_registered ? Icons.check_circle : Icons.notifications_active_outlined),
                            label: Text(
                              _requesting
                                  ? 'Registrando dispositivo…'
                                  : _registered
                                      ? 'Dispositivo registrado'
                                      : _isAllowed(_settings?.authorizationStatus ?? AuthorizationStatus.notDetermined)
                                          ? 'Registrar dispositivo'
                                          : 'Activar y registrar notificaciones',
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Al activar esta opción, Sara solicita el permiso, obtiene el token FCM y registra el dispositivo autenticado en el servidor.',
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
                if (_success != null) Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(_success!, style: const TextStyle(color: Colors.greenAccent)),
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
