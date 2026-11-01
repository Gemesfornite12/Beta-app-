import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import '../firebase_options.dart';

/// Handles FCM callbacks without persisting tokens or logging notification data.
class FcmNotifications {
  FcmNotifications._();

  static final FcmNotifications instance = FcmNotifications._();

  final StreamController<void> _openedController = StreamController<void>.broadcast();
  final StreamController<void> _foregroundController = StreamController<void>.broadcast();
  bool _hasDeviceToken = false;
  bool _openedFromLaunchNotification = false;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<String>? _tokenSubscription;
  bool _initialized = false;

  Stream<void> get openedNotifications => _openedController.stream;
  Stream<void> get foregroundNotifications => _foregroundController.stream;

  /// Readiness metadata only; the actual token is never retained by this service.
  bool get hasDeviceToken => _hasDeviceToken;
  bool get openedFromLaunchNotification => _openedFromLaunchNotification;

  Future<void> initialize() async {
    if (_initialized) return;
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    _foregroundSubscription = FirebaseMessaging.onMessage.listen((_) {
      // Signal receipt without retaining, inspecting, or logging the payload.
      _foregroundController.add(null);
    });
    _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen((_) {
      _openedController.add(null);
    });
    final initialMessage = await FirebaseMessaging.instance.getInitialMessage();
    if (initialMessage != null) {
      _openedFromLaunchNotification = true;
      _openedController.add(null);
    }
    _tokenSubscription = FirebaseMessaging.instance.onTokenRefresh.listen(
      (_) => _hasDeviceToken = true,
      onError: (_) {},
    );
    _initialized = true;
  }

  /// Requests OS permission only after an explicit user action in notification settings.
  /// Returns null while iOS APNs registration is not yet available; callers should retry.
  Future<NotificationPermissionResult> requestPermissionAndGetToken() async {
    await initialize();
    final settings = await FirebaseMessaging.instance.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      provisional: false,
    );
    if (settings.authorizationStatus != AuthorizationStatus.authorized) {
      return NotificationPermissionResult.denied;
    }

    if (Platform.isIOS) {
      // FCM token requests can fail before APNs has issued a device token.
      final apnsToken = await FirebaseMessaging.instance.getAPNSToken();
      if (apnsToken == null) return NotificationPermissionResult.waitingForApns;
    }
    final token = await FirebaseMessaging.instance.getToken();
    if (token == null) return NotificationPermissionResult.unavailable;
    // Discard token immediately. This phase deliberately has no backend registration.
    _hasDeviceToken = true;
    return NotificationPermissionResult.ready;
  }

  Future<void> disposeForTests() async {
    await _openedSubscription?.cancel();
    await _foregroundSubscription?.cancel();
    await _tokenSubscription?.cancel();
    _openedSubscription = null;
    _foregroundSubscription = null;
    _tokenSubscription = null;
    _hasDeviceToken = false;
    _openedFromLaunchNotification = false;
    _initialized = false;
  }
}

enum NotificationPermissionResult { ready, denied, waitingForApns, unavailable }

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage _message) async {
  // Background isolates need a Firebase app instance. No message payload is logged.
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(
      options: Platform.isAndroid ? AndroidFirebaseOptions.current : null,
    );
  }
}

String notificationPermissionMessage(NotificationPermissionResult result) => switch (result) {
  NotificationPermissionResult.ready => 'Permiso concedido y recepción lista en este dispositivo. El token no se envía ni se guarda en el servidor.',
  NotificationPermissionResult.denied => 'Permiso no concedido. Puedes activarlo luego desde los ajustes del sistema.',
  NotificationPermissionResult.waitingForApns => 'iOS todavía no entregó el registro APNs. Espera un momento e inténtalo de nuevo.',
  NotificationPermissionResult.unavailable => 'El servicio de mensajería aún no entregó un token. Inténtalo de nuevo.',
};
