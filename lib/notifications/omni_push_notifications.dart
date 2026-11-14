import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

/// FCM registration and foreground display for the Staging app only.
/// Push delivery is performed by the trusted backend, never by the client.
class OmniPushNotifications {
  OmniPushNotifications._();

  static const _stagingApi =
      'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';
  static const _channelId = 'omnistudio_general';
  static final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();
  static StreamSubscription<User?>? _authSubscription;
  static StreamSubscription<String>? _tokenSubscription;
  static StreamSubscription<RemoteMessage>? _foregroundSubscription;
  static bool _initialized = false;

  static Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings();
    await _local.initialize(
      const InitializationSettings(android: android, iOS: ios),
    );
    await _local
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(
          const AndroidNotificationChannel(
            _channelId,
            'Notificaciones de OmniStudio',
            description: 'Mensajes, actividad y avisos de OmniStudio.',
            importance: Importance.high,
          ),
        );

    FirebaseMessaging.onBackgroundMessage(omniFirebaseMessagingBackgroundHandler);
    _foregroundSubscription =
        FirebaseMessaging.onMessage.listen(_showForegroundMessage);
    _authSubscription = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user == null) {
        _tokenSubscription?.cancel();
        _tokenSubscription = null;
      } else {
        unawaited(_enableForSignedInUser(user).catchError((Object _) {}));
      }
    });
  }

  static Future<void> _enableForSignedInUser(User user) async {
    final messaging = FirebaseMessaging.instance;
    final settings = await messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      provisional: false,
    );
    if (settings.authorizationStatus == AuthorizationStatus.denied) return;

    final token = await messaging.getToken();
    if (token != null && token.isNotEmpty) {
      await _registerToken(user, token);
    }
    await _tokenSubscription?.cancel();
    _tokenSubscription = messaging.onTokenRefresh.listen((newToken) {
      unawaited(_registerToken(user, newToken).catchError((Object _) {}));
    });
  }

  static Future<void> _registerToken(User user, String token) async {
    if (FirebaseAuth.instance.currentUser?.uid != user.uid) return;
    final idToken = await user.getIdToken();
    if (idToken == null || idToken.isEmpty) return;
    final response = await http.post(
      Uri.parse('$_stagingApi/v1/devices/register'),
      headers: {
        'authorization': 'Bearer $idToken',
        'content-type': 'application/json',
      },
      body: '{"token":"$token","platform":"${Platform.isIOS ? 'ios' : 'android'}"}',
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('No se pudo registrar el dispositivo para notificaciones.');
    }
  }

  static Future<void> _showForegroundMessage(RemoteMessage message) async {
    final notification = message.notification;
    if (notification == null) return;
    await _local.show(
      message.hashCode,
      notification.title ?? 'OmniStudio',
      notification.body ?? 'Tienes una nueva notificación.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'Notificaciones de OmniStudio',
          channelDescription: 'Mensajes, actividad y avisos de OmniStudio.',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: message.data['route']?.toString(),
    );
  }

  static Future<void> dispose() async {
    await _authSubscription?.cancel();
    await _tokenSubscription?.cancel();
    await _foregroundSubscription?.cancel();
    _authSubscription = null;
    _tokenSubscription = null;
    _foregroundSubscription = null;
    _initialized = false;
  }
}

@pragma('vm:entry-point')
Future<void> omniFirebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // The operating system displays notification payloads while the app is
  // backgrounded or terminated. Keep this handler free of authenticated writes.
}
