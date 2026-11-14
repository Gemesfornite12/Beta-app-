import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

/// A notification-open event that the app can use to navigate to a destination.
class OmniNotificationOpenEvent {
  const OmniNotificationOpenEvent(this.data);

  final Map<String, dynamic> data;

  String? get route => data['route']?.toString();
}

/// FCM registration and notification presentation for Android and iOS Staging.
///
/// Push delivery is performed by the trusted backend, never by the client.
/// The Firebase service-account credential must remain on the server.
class OmniPushNotifications {
  OmniPushNotifications._();

  static const _stagingApi =
      'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';
  static const _channelId = 'omnistudio_general';
  static const _requestTimeout = Duration(seconds: 15);
  static const _apnsWaitAttempts = 20;

  static final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();
  static final StreamController<OmniNotificationOpenEvent> _openEvents =
      StreamController<OmniNotificationOpenEvent>.broadcast();

  static StreamSubscription<User?>? _authSubscription;
  static StreamSubscription<String>? _tokenSubscription;
  static StreamSubscription<RemoteMessage>? _foregroundSubscription;
  static StreamSubscription<RemoteMessage>? _openedSubscription;
  static bool _initialized = false;
  static String? _activeUid;

  /// Subscribe to this stream to route notification taps inside the app.
  static Stream<OmniNotificationOpenEvent> get onNotificationOpened =>
      _openEvents.stream;

  static Future<void> initialize() async {
    if (_initialized) return;

    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings();
    await _local.initialize(
      const InitializationSettings(android: android, iOS: ios),
      onDidReceiveNotificationResponse: _handleLocalNotificationTap,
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

    final messaging = FirebaseMessaging.instance;
    await messaging.setForegroundNotificationPresentationOptions(
      alert: false,
      badge: false,
      sound: false,
    );

    FirebaseMessaging.onBackgroundMessage(
      omniFirebaseMessagingBackgroundHandler,
    );
    _foregroundSubscription =
        FirebaseMessaging.onMessage.listen(_showForegroundMessage);
    _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
      _emitRemoteOpen,
    );

    final initialMessage = await messaging.getInitialMessage();
    if (initialMessage != null) _emitRemoteOpen(initialMessage);

    final launchDetails = await _local.getNotificationAppLaunchDetails();
    final launchPayload = launchDetails?.notificationResponse?.payload;
    if (launchDetails?.didNotificationLaunchApp == true &&
        launchPayload != null) {
      _emitPayload(launchPayload);
    }

    _authSubscription =
        FirebaseAuth.instance.authStateChanges().listen(_handleAuthChange);
    _initialized = true;

    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser != null) {
      await _enableForSignedInUser(currentUser);
    }
  }

  static void _handleAuthChange(User? user) {
    if (user == null) {
      _activeUid = null;
      unawaited(_tokenSubscription?.cancel());
      _tokenSubscription = null;
      return;
    }
    unawaited(_enableForSignedInUser(user).catchError((Object _) {}));
  }

  static Future<void> _enableForSignedInUser(User user) async {
    if (_activeUid == user.uid) return;
    _activeUid = user.uid;
    await _tokenSubscription?.cancel();
    _tokenSubscription = null;

    final messaging = FirebaseMessaging.instance;
    final settings = await messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      provisional: false,
    );
    if (settings.authorizationStatus == AuthorizationStatus.denied) return;

    // iOS needs an APNs token before FCM token registration can reliably work.
    if (Platform.isIOS) {
      final apnsToken = await _waitForApnsToken(messaging);
      if (apnsToken == null || apnsToken.isEmpty) return;
    }

    _tokenSubscription = messaging.onTokenRefresh.listen((newToken) {
      unawaited(_registerToken(user, newToken).catchError((Object _) {}));
    });

    final token = await messaging.getToken();
    if (token != null && token.isNotEmpty) {
      await _registerToken(user, token);
    }
  }

  static Future<String?> _waitForApnsToken(
    FirebaseMessaging messaging,
  ) async {
    for (var attempt = 0; attempt < _apnsWaitAttempts; attempt++) {
      final token = await messaging.getAPNSToken();
      if (token != null && token.isNotEmpty) return token;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    return null;
  }

  static Future<void> _registerToken(User user, String token) async {
    if (FirebaseAuth.instance.currentUser?.uid != user.uid) return;
    final idToken = await user.getIdToken();
    if (idToken == null || idToken.isEmpty) return;

    final response = await http
        .post(
          Uri.parse('$_stagingApi/v1/devices/register'),
          headers: {
            'authorization': 'Bearer $idToken',
            'content-type': 'application/json',
          },
          body: jsonEncode({
            'token': token,
            'platform': Platform.isIOS ? 'ios' : 'android',
          }),
        )
        .timeout(_requestTimeout);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
        'No se pudo registrar el dispositivo para notificaciones.',
      );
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
          icon: '@mipmap/ic_launcher',
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: jsonEncode(message.data),
    );
  }

  static void _emitRemoteOpen(RemoteMessage message) {
    _openEvents.add(OmniNotificationOpenEvent(
      Map<String, dynamic>.from(message.data),
    ));
  }

  static void _handleLocalNotificationTap(NotificationResponse response) {
    final payload = response.payload;
    if (payload != null && payload.isNotEmpty) _emitPayload(payload);
  }

  static void _emitPayload(String payload) {
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map) {
        _openEvents.add(OmniNotificationOpenEvent(
          Map<String, dynamic>.from(decoded),
        ));
      } else {
        _openEvents.add(OmniNotificationOpenEvent({'route': payload}));
      }
    } on FormatException {
      _openEvents.add(OmniNotificationOpenEvent({'route': payload}));
    }
  }

  static Future<void> dispose() async {
    await _authSubscription?.cancel();
    await _tokenSubscription?.cancel();
    await _foregroundSubscription?.cancel();
    await _openedSubscription?.cancel();
    _authSubscription = null;
    _tokenSubscription = null;
    _foregroundSubscription = null;
    _openedSubscription = null;
    _activeUid = null;
    _initialized = false;
  }
}

@pragma('vm:entry-point')
Future<void> omniFirebaseMessagingBackgroundHandler(
  RemoteMessage message,
) async {
  // Notification payloads are displayed by Android/iOS while backgrounded.
  // Keep this handler free of authenticated writes and navigation.
}
