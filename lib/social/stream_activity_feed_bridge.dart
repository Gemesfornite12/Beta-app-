import 'dart:async';


import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:stream_feeds/stream_feeds.dart';

import '../chat/stream_chat_session.dart';

/// Stream Activity Feeds client using the same short-lived, Firebase-authenticated
/// token route as Chat. Stream API secrets remain only in the Sara Worker.
class StreamActivityFeedBridge {
  StreamActivityFeedBridge._({StreamChatSessionService? sessionService})
      : _sessionService = sessionService ?? StreamChatSessionService();

  static final StreamActivityFeedBridge instance = StreamActivityFeedBridge._();

  final StreamChatSessionService _sessionService;
  StreamFeedsClient? _client;
  String? _userId;
  StreamSubscription<String>? _fcmRefreshSubscription;

  StreamFeedsClient? get client => _client;

  Future<StreamFeedsClient> connect({
    required String uid,
    required String displayName,
  }) async {
    if (uid.trim().isEmpty) throw StateError('UID Firebase vacío.');
    final current = _client;
    if (current != null && _userId == uid) return current;
    if (current != null) await current.disconnect();
    _client = null;
    _userId = null;

    final session = await _sessionService.createSession(expectedUserId: uid);
    final providerName = normalizeStreamFcmProviderName(
      const String.fromEnvironment('STREAM_FEEDS_FCM_PROVIDER_NAME'),
    );
    final feeds = StreamFeedsClient(
      apiKey: session.apiKey,
      config: providerName == null
          ? const FeedsConfig()
          : FeedsConfig(
              pushNotificationsConfig: PushNotificationsConfig(
                pushProviderInfo: PushProviderInfo(
                  name: providerName,
                  pushProvider: PushNotificationsProvider.firebase,
                ),
              ),
            ),
      user: User(
        id: uid,
        name: displayName.trim().isEmpty ? uid : displayName.trim(),
      ),
      tokenProvider: TokenProvider.dynamic((requestedUid) async {
        if (requestedUid != uid) {
          throw StateError('Stream solicitó un UID distinto al usuario Firebase.');
        }
        final refreshed = await _sessionService.createSession(expectedUserId: uid);
        if (refreshed.apiKey != session.apiKey || refreshed.userId != uid) {
          throw const FormatException('La renovación de Stream no coincide con la sesión.');
        }
        return UserToken(refreshed.token);
      }),
    );
    await feeds.connect();
    _client = feeds;
    _userId = uid;
    final providerName = normalizeStreamFcmProviderName(
      const String.fromEnvironment('STREAM_FEEDS_FCM_PROVIDER_NAME'),
    );
    if (providerName != null) {
      try {
        await registerFcmDevice(providerName: providerName);
        await _fcmRefreshSubscription?.cancel();
        _fcmRefreshSubscription = FirebaseMessaging.instance.onTokenRefresh.listen((_) {
          registerFcmDevice(providerName: providerName).catchError((_) {});
        });
      } catch (_) { /* Feed remains usable if Stream push setup is incomplete. */ }
    }
    return feeds;
  }

  Future<void> disconnect() async {
    final current = _client;
    _client = null;
    _userId = null;
    await _fcmRefreshSubscription?.cancel();
    _fcmRefreshSubscription = null;
    if (current != null) {
      try {
        final settings = await FirebaseMessaging.instance.getNotificationSettings();
        if (settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus == AuthorizationStatus.provisional) {
          final token = await FirebaseMessaging.instance.getToken();
          if (token != null && token.isNotEmpty) await current.deleteDevice(id: token);
        }
      } catch (_) {}
      await current.disconnect();
    }
  }

  /// Registers FCM only after Stream push provider is configured and named.
  Future<void> registerFcmDevice({required String providerName}) async {
    final normalized = providerName.trim();
    if (!RegExp(r'^[A-Za-z0-9_.-]{1,64}$').hasMatch(normalized)) {
      throw ArgumentError('Nombre de proveedor FCM de Stream no válido.');
    }
    final settings = await FirebaseMessaging.instance.getNotificationSettings();
    if (settings.authorizationStatus != AuthorizationStatus.authorized &&
        settings.authorizationStatus != AuthorizationStatus.provisional) {
      return;
    }
    final feeds = _client;
    if (feeds == null) throw StateError('Conecta Activity Feeds antes de registrar el dispositivo.');
    final token = await FirebaseMessaging.instance.getToken();
    if (token == null || token.isEmpty) throw StateError('Firebase no entregó un token FCM.');
    final result = await feeds.createDevice(
      id: token,
      pushProvider: PushNotificationsProvider.firebase,
      pushProviderName: normalized,
    );
    switch (result) {
      case Success():
        break;
      case Failure(error: final error):
        throw StateError('No se pudo registrar FCM en Stream: $error');
    }
  }
}

String? normalizeStreamFcmProviderName(String value) {
  final normalized = value.trim();
  if (normalized.isEmpty || !RegExp(r'^[A-Za-z0-9_.-]{1,64}$').hasMatch(normalized)) {
    return null;
  }
  return normalized;
}
