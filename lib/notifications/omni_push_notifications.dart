import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stream_chat_flutter/stream_chat_flutter.dart' hide User;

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
  static StreamChatClient? _streamClient;
  static String? _streamUid;
  static String? _lastStreamDeviceKey;

  static String _inboxKey(String uid) => 'omni_notification_inbox_$uid';

  static Future<List<Map<String, dynamic>>> loadInbox(String uid) async {
    final preferences = await SharedPreferences.getInstance();
    final encoded = preferences.getString(_inboxKey(uid));
    if (encoded == null || encoded.isEmpty) return [];
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! List) return [];
      return decoded.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
    } on FormatException {
      return [];
    }
  }

  static Future<void> clearInbox(String uid) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_inboxKey(uid));
  }

  static Future<void> markInboxItemRead(String uid, String id) async {
    final items = await loadInbox(uid);
    for (final item in items) {
      if (item['id'] == id) item['read'] = true;
    }
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_inboxKey(uid), jsonEncode(items));
  }

  static Future<void> _storeInboxMessage(RemoteMessage message, {bool read = false}) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final notification = message.notification;
    final title = notification?.title ?? message.data['title']?.toString() ?? 'OmniStudio';
    final body = notification?.body ?? message.data['body']?.toString() ?? 'Tienes una nueva notificación.';
    final id = message.messageId ?? '${message.sentTime?.millisecondsSinceEpoch ?? DateTime.now().millisecondsSinceEpoch}:$title';
    final items = await loadInbox(uid);
    final existingIndex = items.indexWhere((item) => item['id'] == id);
    if (existingIndex >= 0) {
      if (read && items[existingIndex]['read'] != true) {
        items[existingIndex]['read'] = true;
        final preferences = await SharedPreferences.getInstance();
        await preferences.setString(_inboxKey(uid), jsonEncode(items));
      }
      return;
    }
    items.insert(0, {
      'id': id,
      'title': title,
      'body': body,
      'receivedAt': (message.sentTime ?? DateTime.now()).toIso8601String(),
      'read': read,
      'data': message.data,
    });
    if (items.length > 100) items.removeRange(100, items.length);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_inboxKey(uid), jsonEncode(items));
  }

  static Future<AuthorizationStatus> requestPermissionForCurrentUser() async {
    // Android 13+ displays the OS permission dialog here. Do not gate this
    // system permission request on Firebase Authentication being signed in.
    final settings = await FirebaseMessaging.instance.requestPermission(
      alert: true, badge: true, sound: true, provisional: false,
    );
    final user = FirebaseAuth.instance.currentUser;
    if (user != null &&
        (settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus == AuthorizationStatus.provisional)) {
      _activeUid = null;
      await _enableForSignedInUser(user);
    }
    return settings.authorizationStatus;
  }

  /// Connects the active FCM device token to the authenticated Stream user.
  /// Permission is requested in context after the user opens chat for the first time.
  static Future<void> attachStreamClient(
    StreamChatClient client, {
    required String uid,
  }) async {
    if (client.state.currentUser?.id != uid) return;
    _streamClient = client;
    if (_streamUid != uid) _lastStreamDeviceKey = null;
    _streamUid = uid;

    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != uid) return;

    final messaging = FirebaseMessaging.instance;
    final settings = await messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      provisional: false,
    );
    if (settings.authorizationStatus != AuthorizationStatus.authorized &&
        settings.authorizationStatus != AuthorizationStatus.provisional) {
      return;
    }

    // Keep Sara's existing device-registration path, but do not let its
    // transient failure block Stream's independent device registration.
    unawaited(_enableForSignedInUser(user).catchError((Object _) {}));

    if (Platform.isIOS) {
      final apnsToken = await _waitForApnsToken(messaging);
      if (apnsToken == null || apnsToken.isEmpty) return;
    }
    final token = await messaging.getToken();
    if (token != null && token.isNotEmpty) {
      await _registerStreamToken(uid, token);
    }
  }

  static Future<void> _registerStreamToken(String uid, String token) async {
    final client = _streamClient;
    if (token.isEmpty ||
        client == null ||
        _streamUid != uid ||
        client.state.currentUser?.id != uid) {
      return;
    }
    final registrationKey = '$uid:$token';
    if (_lastStreamDeviceKey == registrationKey) return;
    await client.addDevice(token, PushProvider.firebase);
    _lastStreamDeviceKey = registrationKey;
  }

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
      _streamClient = null;
      _streamUid = null;
      _lastStreamDeviceKey = null;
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
    final settings = await messaging.getNotificationSettings();
    if (settings.authorizationStatus != AuthorizationStatus.authorized &&
        settings.authorizationStatus != AuthorizationStatus.provisional) return;

    // iOS needs an APNs token before FCM token registration can reliably work.
    if (Platform.isIOS) {
      final apnsToken = await _waitForApnsToken(messaging);
      if (apnsToken == null || apnsToken.isEmpty) return;
    }

    _tokenSubscription = messaging.onTokenRefresh.listen((newToken) {
      unawaited(_registerToken(user, newToken).catchError((Object _) {}));
      unawaited(_registerStreamToken(user.uid, newToken).catchError((Object _) {}));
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
    await _storeInboxMessage(message);
    final preferences = await SharedPreferences.getInstance();
    if (!(preferences.getBool('omni_notifications_enabled') ?? true)) return;
    final playSound = preferences.getBool('omni_sound_enabled') ?? true;
    final notification = message.notification;
    if (notification == null) return;

    await _local.show(
      message.hashCode,
      notification.title ?? 'OmniStudio',
      notification.body ?? 'Tienes una nueva notificación.',
      NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'Notificaciones de OmniStudio',
          channelDescription: 'Mensajes, actividad y avisos de OmniStudio.',
          importance: Importance.high,
          priority: Priority.high,
          playSound: playSound,
          icon: '@mipmap/ic_launcher',
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: playSound,
        ),
      ),
      payload: jsonEncode(message.data),
    );
  }

  static void _emitRemoteOpen(RemoteMessage message) {
    unawaited(_storeInboxMessage(message, read: true).catchError((Object _) {}));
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
    _streamClient = null;
    _streamUid = null;
    _lastStreamDeviceKey = null;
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
