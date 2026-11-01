import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../firebase_options.dart';
import 'fcm_device_registration.dart';

/// Supplies current Firebase identity without retaining the ID token.
typedef FirebaseIdentityProvider = ({String? uid, Future<String?> Function()? getIdToken});
typedef CurrentFirebaseIdentity = FirebaseIdentityProvider Function();

const _consentKeyPrefix = 'fcm_device_consent_';

String _consentKey(String uid) => '$_consentKeyPrefix$uid';

/// Persist only the user's consent flag, never a device token.
abstract interface class FcmConsentStore {
  Future<bool> hasConsent(String uid);
  Future<void> saveConsent(String uid, bool consented);
}

class SharedPreferencesFcmConsentStore implements FcmConsentStore {
  const SharedPreferencesFcmConsentStore();

  @override
  Future<bool> hasConsent(String uid) async =>
      (await SharedPreferences.getInstance()).getBool(_consentKey(uid)) ?? false;

  @override
  Future<void> saveConsent(String uid, bool consented) async {
    final preferences = await SharedPreferences.getInstance();
    if (consented) {
      await preferences.setBool(_consentKey(uid), true);
    } else {
      await preferences.remove(_consentKey(uid));
    }
  }
}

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
  FcmDeviceRegistrationClient _registrationClient = FcmDeviceRegistration(
    projectUrl: supabaseProjectUrl,
    publishableKey: supabasePublishableKey,
  );
  FcmConsentStore _consentStore = const SharedPreferencesFcmConsentStore();
  CurrentFirebaseIdentity _identityProvider = _currentFirebaseIdentity;

  static FirebaseIdentityProvider _currentFirebaseIdentity() {
    final user = FirebaseAuth.instance.currentUser;
    return (
      uid: user?.uid,
      getIdToken: user == null ? null : () => user.getIdToken(),
    );
  }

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
      (token) {
        _hasDeviceToken = true;
        _registerRefreshedTokenIfConsented(token).catchError((_) {
          // Never expose tokens or backend response details in logs/UI.
        });
      },
      onError: (_) {},
    );
    _initialized = true;
  }

  /// Requests OS permission and registers only after the user explicitly opts in.
  /// The consent flag is written only after the backend accepts registration.
  Future<NotificationPermissionResult> requestPermissionAndRegister() async {
    await initialize();
    final identity = _identityProvider();
    final uid = identity.uid;
    final getIdToken = identity.getIdToken;
    if (uid == null || uid.isEmpty || getIdToken == null) {
      throw const FcmRegistrationRequestException();
    }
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
    final idToken = await getIdToken();
    if (idToken == null || idToken.isEmpty || _identityProvider().uid != uid) {
      throw const FcmRegistrationRequestException();
    }
    await _registrationClient.setRegistration(
      action: 'register',
      firebaseIdToken: idToken,
      fcmToken: token,
    );
    await _consentStore.saveConsent(uid, true);
    _hasDeviceToken = true;
    return NotificationPermissionResult.ready;
  }

  /// Remove the current installation from the backend when the user opts out.
  /// Local consent is cleared only after backend unregistration succeeds.
  Future<void> disableNotifications() async {
    await initialize();
    final identity = _identityProvider();
    final uid = identity.uid;
    final getIdToken = identity.getIdToken;
    if (uid == null || getIdToken == null) return;
    if (!await _consentStore.hasConsent(uid)) return;
    final token = await FirebaseMessaging.instance.getToken();
    if (token == null) throw const FcmRegistrationRequestException();
    final idToken = await getIdToken();
    if (idToken == null || idToken.isEmpty || _identityProvider().uid != uid) {
      throw const FcmRegistrationRequestException();
    }
    await _registrationClient.setRegistration(
      action: 'unregister',
      firebaseIdToken: idToken,
      fcmToken: token,
    );
    await _consentStore.saveConsent(uid, false);
    _hasDeviceToken = false;
  }

  /// Best-effort deregistration before Firebase sign-out. The stored consent is
  /// removed even if the network request fails; the caller may then safely sign out.
  Future<void> unregisterBeforeSignOut() async {
    final identity = _identityProvider();
    final uid = identity.uid;
    final getIdToken = identity.getIdToken;
    if (uid == null || getIdToken == null) return;
    final consented = await _consentStore.hasConsent(uid);
    if (!consented) return;
    try {
      final token = await FirebaseMessaging.instance.getToken();
      final idToken = await getIdToken();
      if (token != null && idToken != null && idToken.isNotEmpty && _identityProvider().uid == uid) {
        await _registrationClient.setRegistration(
          action: 'unregister',
          firebaseIdToken: idToken,
          fcmToken: token,
        );
      }
    } finally {
      await _consentStore.saveConsent(uid, false);
    }
  }

  Future<void> _registerRefreshedTokenIfConsented(String token) async {
    final identity = _identityProvider();
    final uid = identity.uid;
    final getIdToken = identity.getIdToken;
    if (uid == null || getIdToken == null || !await _consentStore.hasConsent(uid)) return;
    if (_identityProvider().uid != uid) return;
    final idToken = await getIdToken();
    if (idToken == null || idToken.isEmpty || _identityProvider().uid != uid) return;
    await _registrationClient.setRegistration(
      action: 'register',
      firebaseIdToken: idToken,
      fcmToken: token,
    );
    _hasDeviceToken = true;
  }

  /// Dependency seam for unit tests; production uses the fixed deployed client.
  void configureForTests({
    required FcmDeviceRegistrationClient registrationClient,
    required FcmConsentStore consentStore,
    required CurrentFirebaseIdentity identityProvider,
  }) {
    _registrationClient = registrationClient;
    _consentStore = consentStore;
    _identityProvider = identityProvider;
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
  NotificationPermissionResult.ready => 'Permiso concedido y dispositivo registrado para recibir notificaciones.',
  NotificationPermissionResult.denied => 'Permiso no concedido. Puedes activarlo luego desde los ajustes del sistema.',
  NotificationPermissionResult.waitingForApns => 'iOS todavía no entregó el registro APNs. Espera un momento e inténtalo de nuevo.',
  NotificationPermissionResult.unavailable => 'El servicio de mensajería aún no entregó un token. Inténtalo de nuevo.',
};

