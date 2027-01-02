import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:firebase_core/firebase_core.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' as mapbox;

import 'package:stream_agents_ui/stream_agents_ui.dart';

import 'firebase_options.dart';
import 'package:mediapipe_face_tracker/mediapipe_face_tracker.dart';

import 'auth/auth_gateway.dart';
import 'auth/sign_in_screen.dart';
import 'chat/chat_call_screen.dart';
import 'chat/chat_call_service.dart';
import 'chat/chat_repository.dart';
import 'chat/chat_outbox.dart';
import 'chat/chat_outbox_sync.dart';
import 'chat/private_chat_request_repository.dart';
import 'chat/private_chat_repository.dart';
import 'chat/group_chat.dart';
import 'chat/chat_screen.dart';
import 'chat/omnistudio_chat_home_screen.dart';
import 'social/social_repository.dart';
import 'social/social_screen.dart';
import 'social/stream_activity_feed_bridge.dart';
import 'sara/sara_chat_screen.dart';
import 'sara/sara_radar_screen.dart';
import 'sara/sara_routines_screen.dart';
import 'maps/omnistudio_maps_screen.dart';
import 'notifications/omni_push_notifications.dart';
import 'notifications/notification_center_screen.dart';
import 'network/satellite_network_bridge.dart';
import 'network/satellite_data_mode.dart';
import 'network/satellite_connectivity.dart';
import 'modules/local_modules.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  StreamAgentsFlutter.ensureInitialized();
  const mapboxAccessToken = String.fromEnvironment('MAPBOX_ACCESS_TOKEN');
  if (mapboxAccessToken.isNotEmpty) {
    mapbox.MapboxOptions.setAccessToken(mapboxAccessToken);
  }
  runApp(FirebaseBootstrapApp(
    initializeFirebase: () async {
      // Use client options parsed from the registered Android Firebase config.
      // iOS continues to load GoogleService-Info.plist through the native SDK.
      await Firebase.initializeApp(
        options: Platform.isAndroid ? AndroidFirebaseOptions.current : null,
      );
    },
    authGatewayFactory: () => FirebaseAuthGateway(),
  ));
}

/// Initializes Firebase before constructing any Firebase-backed gateways.
/// The injectable callbacks keep widget tests isolated from Firebase and live services.
class FirebaseBootstrapApp extends StatefulWidget {
  const FirebaseBootstrapApp({
    super.key,
    required this.initializeFirebase,
    required this.authGatewayFactory,
    this.timeout = const Duration(seconds: 20),
    this.chatRepository,
    this.socialRepository,
  });

  final Future<void> Function() initializeFirebase;
  final AuthGateway Function() authGatewayFactory;
  final Duration timeout;
  final ChatRepository? chatRepository;
  final SocialRepository? socialRepository;

  @override
  State<FirebaseBootstrapApp> createState() => _FirebaseBootstrapAppState();
}

class _FirebaseBootstrapAppState extends State<FirebaseBootstrapApp> {
  AuthGateway? _authGateway;
  String? _diagnostic;
  bool _loading = true;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    final attempt = ++_attempt;
    setState(() {
      _loading = true;
      _diagnostic = null;
    });
    try {
      await widget.initializeFirebase().timeout(widget.timeout);
      // Notification setup is best-effort: missing APNs/FCM configuration must
      // never block sign-in or the rest of the app from starting.
      unawaited(OmniPushNotifications.initialize().catchError((Object _) {}));
      if (!mounted || attempt != _attempt) return;
      // This factory must only run after Firebase.initializeApp completes successfully.
      final gateway = widget.authGatewayFactory();
      setState(() {
        _authGateway = gateway;
        _loading = false;
      });
    } on TimeoutException {
      _fail(attempt, 'timeout');
    } catch (error) {
      _fail(attempt, _safeDiagnostic(error));
    }
  }

  void _fail(int attempt, String diagnostic) {
    if (!mounted || attempt != _attempt) return;
    setState(() {
      _diagnostic = diagnostic;
      _loading = false;
    });
  }

  String _safeDiagnostic(Object error) {
    if (error is FirebaseException) {
      return _safeToken(error.code, fallback: 'firebase_error');
    }
    if (error is PlatformException) {
      final code = _safeToken(error.code, fallback: 'platform_error');
      return 'platform_$code';
    }
    if (error is MissingPluginException) return 'missing_plugin';

    // Never render exception messages or details; a sanitized class name is
    // enough to distinguish bootstrap failures without exposing device data.
    final typeName = error.runtimeType.toString();
    if (RegExp(r'^[A-Za-z_][A-Za-z0-9_]{0,63}$').hasMatch(typeName)) {
      return 'initialization_error_$typeName';
    }
    return 'initialization_error';
  }

  String _safeToken(String value, {required String fallback}) =>
      RegExp(r'^[A-Za-z0-9_.-]{1,64}$').hasMatch(value) ? value : fallback;

  @override
  Widget build(BuildContext context) {
    final gateway = _authGateway;
    return MaterialApp(
      title: 'OmniStudio Prototype',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF5B4BDB),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF0D0C14),
        useMaterial3: true,
      ),
      home: gateway != null
          ? AuthGate(
              authGateway: gateway,
              chatRepository: widget.chatRepository,
              socialRepository: widget.socialRepository,
            )
          : _loading
              ? const _FirebaseLoadingScreen()
              : _FirebaseStartupErrorScreen(
                  diagnostic: _diagnostic ?? 'initialization_error',
                  onRetry: _initialize,
                ),
    );
  }
}

class _FirebaseLoadingScreen extends StatelessWidget {
  const _FirebaseLoadingScreen();

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 20),
                Text('Iniciando OmniStudio…', textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      );
}

class _FirebaseStartupErrorScreen extends StatelessWidget {
  const _FirebaseStartupErrorScreen({
    required this.diagnostic,
    required this.onRetry,
  });

  final String diagnostic;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.cloud_off, size: 48, color: Colors.orangeAccent),
                  const SizedBox(height: 16),
                  const Text(
                    'No se pudo iniciar OmniStudio',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'No pudimos iniciar los servicios de la aplicación. Comprueba tu conexión e inténtalo de nuevo.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Diagnóstico: $diagnostic',
                    key: const ValueKey('startup-diagnostic'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    key: const ValueKey('startup-retry'),
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Reintentar'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class OmniStudioPrototypeApp extends StatelessWidget {
  const OmniStudioPrototypeApp({
    super.key,
    required this.authGateway,
    this.chatRepository,
    this.socialRepository,
  });

  final AuthGateway authGateway;
  final ChatRepository? chatRepository;
  final SocialRepository? socialRepository;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'OmniStudio Prototype',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF5B4BDB),
            brightness: Brightness.dark,
          ),
          scaffoldBackgroundColor: const Color(0xFF0D0C14),
          useMaterial3: true,
        ),
        home: AuthGate(
          authGateway: authGateway,
          chatRepository: chatRepository,
          socialRepository: socialRepository,
        ),
      );
}

class AuthGate extends StatelessWidget {
  const AuthGate({
    super.key,
    required this.authGateway,
    this.chatRepository,
    this.socialRepository,
  });

  final AuthGateway authGateway;
  final ChatRepository? chatRepository;
  final SocialRepository? socialRepository;

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthIdentity?>(
        stream: authGateway.userChanges,
        initialData: authGateway.currentUser,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Scaffold(
              body: Center(child: Text('No se pudo comprobar la sesión. Intenta de nuevo.')),
            );
          }
          if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }
          final user = snapshot.data;
          return user == null
              ? SignInScreen(authGateway: authGateway)
              : OmniStudioShell(
                  authGateway: authGateway,
                  user: user,
                  chatRepository: chatRepository,
                  socialRepository: socialRepository,
                );
        },
      );
}


enum BetaSection {
  inicio('inicio', 'Inicio', Icons.home_outlined),
  socialCamera('social-camera', 'Social', Icons.dynamic_feed_outlined),
  chat('chat', 'Chat', Icons.chat_bubble_outline),
  mapas('mapas', 'Mapas', Icons.map_outlined),
  sara('sara', 'Sara IA', Icons.auto_awesome_outlined),
  radar('sara-radar', 'Sara Radar', Icons.notifications_active_outlined),
  routines('sara-routines', 'Sara Rutinas', Icons.event_repeat_outlined),
  notificaciones('notificaciones', 'Notificaciones', Icons.notifications_outlined),
  documentos('documentos', 'Documentos', Icons.description_outlined),
  musica('musica', 'Música', Icons.music_note_outlined),
  descargasAjustes('descargas-ajustes', 'Descargas/ajustes', Icons.settings_outlined);

  const BetaSection(this.id, this.label, this.icon);
  final String id;
  final String label;
  final IconData icon;
}

class OmniStudioShell extends StatefulWidget {
  const OmniStudioShell({
    super.key,
    required this.authGateway,
    required this.user,
    this.chatRepository,
    this.socialRepository,
    this.callService,
  });

  final AuthGateway authGateway;
  final AuthIdentity user;
  final ChatRepository? chatRepository;
  final SocialRepository? socialRepository;
  final ChatCallService? callService;

  @override
  State<OmniStudioShell> createState() => _OmniStudioShellState();
}

class _OmniStudioShellState extends State<OmniStudioShell> with WidgetsBindingObserver {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  BetaSection _section = BetaSection.inicio;
  late final ChatCallService _callService;
  ChatOutboxSyncService? _chatOutboxSyncService;
  Timer? _callInviteTimer;
  final Set<String> _seenCallInviteIds = <String>{};
  bool _callInviteDialogOpen = false;
  bool _callScreenOpen = false;
  bool _satelliteModeActive = false;
  StreamSubscription<bool>? _satelliteModeSubscription;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  bool _nativeSatelliteActive = false;
  bool _pluginSatelliteActive = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen(
      _handleConnectivityResults,
      onError: (Object _) {
        // Connectivity plugin failures must not block app startup.
      },
    );
    unawaited(_refreshConnectivitySatelliteState());
    if (Platform.isAndroid) {
      _satelliteModeSubscription = SatelliteNetworkBridge.satelliteModeChanges.listen((active) {
        _nativeSatelliteActive = active;
        _syncSatelliteMode();
      });
      unawaited(_startSatelliteMonitoring());
    }
    _callService = widget.callService ?? ChatCallService.forCurrentUser();
    if (Firebase.apps.isNotEmpty) {
      final store = ChatOutboxStore();
      final delivery = FirebaseStreamChatOutboxDelivery(store: store);
      final runner = ChatOutboxSyncRunner(
        store: store,
        deliverToStream: delivery.deliverToStream,
        deliverToFirebase: delivery.deliverToFirebase,
      );
      _chatOutboxSyncService = ChatOutboxSyncService(runner: runner)
        ..start(widget.user.uid);
    }
    if (widget.user.email?.trim().isNotEmpty == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_pollCallInvitations());
      });
      _callInviteTimer = Timer.periodic(const Duration(seconds: 10), (_) {
        unawaited(_pollCallInvitations());
      });
    }
  }

  void _handleConnectivityResults(List<ConnectivityResult> results) {
    _pluginSatelliteActive = isSatelliteConnectivity(results);
    _syncSatelliteMode();
  }

  Future<void> _refreshConnectivitySatelliteState() async {
    try {
      final results = await Connectivity().checkConnectivity();
      if (!mounted) return;
      _handleConnectivityResults(results);
    } catch (_) {
      // Connectivity checks are best-effort and must never block app startup.
    }
  }

  void _syncSatelliteMode() {
    final active = _nativeSatelliteActive || _pluginSatelliteActive;
    SatelliteDataMode.update(active);
    if (mounted && _satelliteModeActive != active) {
      setState(() => _satelliteModeActive = active);
    }
  }

  Future<void> _startSatelliteMonitoring() async {
    try {
      await SatelliteNetworkBridge.startSatelliteMonitoring();
      _nativeSatelliteActive = await SatelliteNetworkBridge.isSatelliteConnected();
      _syncSatelliteMode();
    } catch (_) {
      // Satellite monitoring is optional and must never block app startup.
    }
  }

  @override
  void didUpdateWidget(covariant OmniStudioShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.uid != widget.user.uid) {
      _chatOutboxSyncService?.start(widget.user.uid);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshConnectivitySatelliteState());
      if (Platform.isAndroid) unawaited(_startSatelliteMonitoring());
      unawaited(_pollCallInvitations());
    }
  }

  Future<void> _pollCallInvitations() async {
    if (!mounted || _callScreenOpen || _callInviteDialogOpen ||
        ModalRoute.of(context)?.isCurrent != true ||
        widget.user.email?.trim().isNotEmpty != true) {
      return;
    }
    try {
      final invitations = await _callService.invitations();
      if (!mounted || _callScreenOpen || _callInviteDialogOpen) return;
      for (final invitation in invitations) {
        final callId = invitation['id'];
        if (callId is! String || callId.isEmpty ||
            !_seenCallInviteIds.add(callId)) {
          continue;
        }
        await _showCallInvitation(invitation);
        break;
      }
    } catch (_) {
      // Invitation polling is best-effort and must not interrupt navigation.
    }
  }

  Future<void> _showCallInvitation(Map<String, dynamic> invitation) async {
    final callId = invitation['id'];
    final chatId = invitation['chatId'];
    final mode = invitation['mode'];
    final joined = invitation['joined'] == true;
    final email = widget.user.email?.trim().toLowerCase() ?? '';
    if (callId is! String || chatId is! String ||
        (mode != 'audio' && mode != 'video') || email.isEmpty) {
      return;
    }
    _callInviteDialogOpen = true;
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text(joined ? 'Llamada activa' : 'Llamada entrante'),
        content: Text(joined
            ? 'La llamada sigue activa. ¿Quieres volver a unirte?'
            : mode == 'video'
                ? 'Te invitaron a una videollamada de OmniStudio.'
                : 'Te invitaron a una llamada de voz de OmniStudio.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Rechazar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(joined ? 'Volver a unirme' : 'Unirse'),
          ),
        ],
      ),
    );
    _callInviteDialogOpen = false;
    if (!mounted) return;
    if (accepted != true) {
      try {
        await _callService.decline(callId);
      } catch (_) {
        // Keep the invitation retryable if the decline request failed.
      }
      _seenCallInviteIds.remove(callId);
      return;
    }
    _callScreenOpen = true;
    try {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ChatCallScreen(
          service: _callService,
          callId: callId,
          chatId: chatId,
          mode: mode,
          email: email,
        ),
      ));
    } finally {
      _callScreenOpen = false;
      _seenCallInviteIds.remove(callId);
      if (mounted) unawaited(_pollCallInvitations());
    }
  }

  @override
  void dispose() {
    _callInviteTimer?.cancel();
    _connectivitySubscription?.cancel();
    _satelliteModeSubscription?.cancel();
    unawaited(StreamActivityFeedBridge.instance.disconnect());
    _chatOutboxSyncService?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _selectSection(BetaSection section) {
    setState(() => _section = section);
    _scaffoldKey.currentState?.closeDrawer();
  }

  PrivateChatRequestRepository? _privateChatRequestsIfFirebaseReady() =>
      Firebase.apps.isEmpty ? null : FirebasePrivateChatRequestRepository();

  PrivateChatRepository? _privateChatsIfFirebaseReady() =>
      Firebase.apps.isEmpty ? null : FirebasePrivateChatRepository();

  GroupChatRepository? _groupChatsIfFirebaseReady() =>
      Firebase.apps.isEmpty ? null : FirebaseGroupChatRepository();

  Widget _buildLegacyChatScreen() => ChatScreen(
        uid: widget.user.uid,
        email: widget.user.email,
        repository: widget.chatRepository ?? FirebaseChatRepository(),
        callService: _callService,
        privateChatRepository: _privateChatsIfFirebaseReady(),
        privateChatRequestRepository: _privateChatRequestsIfFirebaseReady(),
        socialRepository: widget.socialRepository ?? FirebaseSocialRepository(),
        groupChatRepository: _groupChatsIfFirebaseReady(),
        onCallScreenChanged: (open) => _callScreenOpen = open,
      );

  void _openStreamChatInbox() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => OmniStudioChatHomeScreen(
          uid: widget.user.uid,
          displayName: widget.user.displayName ??
              widget.user.email?.split('@').first ?? widget.user.uid,
          legacyScreenBuilder: (_) => _buildLegacyChatScreen(),
        ),
      ),
    );
  }

  Widget _sectionBody() => switch (_section) {
        BetaSection.inicio => _HomePage(onOpenSection: _selectSection),
        BetaSection.socialCamera => SocialScreen(
            uid: widget.user.uid,
            displayName: widget.user.displayName ?? widget.user.email?.split('@').first ?? widget.user.uid,
            repository: widget.socialRepository ?? FirebaseSocialRepository(),
            cameraBuilder: (_) => const CameraFilterScreen(),
            privateChatRequestRepository: _privateChatRequestsIfFirebaseReady(),
          ),
        BetaSection.chat => ChatScreen(
            uid: widget.user.uid,
            email: widget.user.email,
            repository: widget.chatRepository ?? FirebaseChatRepository(),
            callService: _callService,
            privateChatRepository: _privateChatsIfFirebaseReady(),
            privateChatRequestRepository: _privateChatRequestsIfFirebaseReady(),
            socialRepository: widget.socialRepository ?? FirebaseSocialRepository(),
            groupChatRepository: _groupChatsIfFirebaseReady(),
            onCallScreenChanged: (open) => _callScreenOpen = open,
            onOpenStreamChat: _openStreamChatInbox,
          ),
        BetaSection.mapas => const OmniStudioMapsScreen(),
        BetaSection.notificaciones => NotificationCenterScreen(uid: widget.user.uid),
        BetaSection.radar => const SaraRadarScreen(),
        BetaSection.routines => const SaraRoutinesScreen(),
        BetaSection.sara => SaraChatScreen(
            uid: widget.user.uid,
            onOpenModule: (module) {
              final target = switch (module) {
                'inicio' => BetaSection.inicio,
                'social' => BetaSection.socialCamera,
                'chat' => BetaSection.chat,
                'mapas' => BetaSection.mapas,
                'documentos' => BetaSection.documentos,
                'musica' => BetaSection.musica,
                'descargas_ajustes' => BetaSection.descargasAjustes,
                'sara' => BetaSection.sara,
                _ => null,
              };
              if (target != null) _selectSection(target);
            },
          ),
        BetaSection.documentos => const LocalDocumentsScreen(),
        BetaSection.musica => const LocalMusicScreen(),
        BetaSection.descargasAjustes => _DownloadsSettingsHome(
            email: widget.user.email ?? '',
            displayName: widget.user.displayName ?? '',
            onSignOut: widget.authGateway.signOut,
            uid: widget.user.uid,
            socialRepository: widget.socialRepository ?? FirebaseSocialRepository(),
          ),
      };

  @override
  Widget build(BuildContext context) => Scaffold(
        key: _scaffoldKey,
        appBar: AppBar(
          leading: Builder(
            builder: (context) => IconButton(
              key: const ValueKey('open-navigation-menu'),
              tooltip: 'Abrir menú',
              icon: const Icon(Icons.menu),
              onPressed: () => Scaffold.of(context).openDrawer(),
            ),
          ),
          title: Text(_section.label, key: ValueKey('section-title-${_section.id}')),
          actions: [
            if (_satelliteModeActive)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10),
                child: Tooltip(
                  message: 'Modo satelital/restringido activo',
                  child: Icon(Icons.satellite_alt, color: Colors.lightGreenAccent),
                ),
              ),
            IconButton(
              key: const ValueKey('sign-out'),
              tooltip: 'Cerrar sesión',
              icon: const Icon(Icons.logout),
              onPressed: () => widget.authGateway.signOut(),
            ),
          ],
        ),
        drawer: Drawer(
          child: SafeArea(
            child: Column(
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 24, 20, 16),
                  child: Row(
                    children: [
                      Icon(Icons.auto_awesome, color: Color(0xFFB6A9FF), size: 28),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text('OmniStudio Beta', maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    children: [
                      for (final section in BetaSection.values)
                        ListTile(
                          key: ValueKey('drawer-item-${section.id}'),
                          leading: Icon(section.icon),
                          title: Text(section.label),
                          selected: _section == section,
                          onTap: () => _selectSection(section),
                        ),
                      ListTile(
                        leading: const Icon(Icons.account_circle_outlined),
                        title: Text(widget.user.email ?? 'Cuenta autenticada', maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Prototipo Flutter · migración incremental',
                      style: TextStyle(fontSize: 12, color: Colors.white60)),
                ),
              ],
            ),
          ),
        ),
        body: _sectionBody(),
      );
}


class _DownloadsSettingsHome extends StatelessWidget {
  const _DownloadsSettingsHome({required this.email, required this.displayName, required this.onSignOut, required this.uid, required this.socialRepository});
  final String email;
  final String displayName;
  final VoidCallback onSignOut;
  final String uid;
  final SocialRepository socialRepository;
  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Column(children: [
      const TabBar(tabs: [
        Tab(icon: Icon(Icons.download_outlined), text: 'Descargas'),
        Tab(icon: Icon(Icons.settings_outlined), text: 'Ajustes'),
      ]),
      Expanded(child: TabBarView(children: [
        const LocalDownloadsScreen(),
        LocalSettingsScreen(email: email, displayName: displayName, onSignOut: onSignOut, uid: uid, socialRepository: socialRepository),
      ])),
    ]),
  );
}

class _HomePage extends StatelessWidget {
  const _HomePage({required this.onOpenSection});
  final ValueChanged<BetaSection> onOpenSection;

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('Tu espacio OmniStudio',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          const Text(
            'Chat ya ofrece mensajes en tiempo real en conversaciones existentes, texto, fotos, GIFs, reproducción de videos, búsqueda dentro de cada chat, llamadas de voz/video y un selector de reacciones. Pendiente en Chat: buscar usuarios, enviar solicitudes para iniciar chats privados o grupales, ampliar las reacciones y administrar grupos; también faltan estados de entrega/lectura y presencia. Social ofrece feed, publicaciones de texto, Me gusta y cámara/filtros locales; historias, comentarios y seguimiento siguen pendientes.',
            style: TextStyle(color: Colors.white70, height: 1.45),
          ),
          const SizedBox(height: 20),
          for (final section in BetaSection.values.where((item) => item != BetaSection.inicio))
            Card(
              color: const Color(0xFF191724),
              child: ListTile(
                leading: Icon(section.icon, color: const Color(0xFFB6A9FF)),
                title: Text(section.label),
                subtitle: Text(switch (section) {
                  BetaSection.socialCamera => 'Feed · publicaciones, Me gusta y búsqueda',
                  BetaSection.chat => 'Chat · texto, medios, notas de voz, reacciones y búsqueda',
                  BetaSection.mapas => 'Mapas · GPS, búsqueda y rutas',
                  BetaSection.sara => 'Sara IA · chat, navegador y análisis',
                  BetaSection.radar => 'Sara Radar · alertas, aprobaciones y actividad',
                  BetaSection.routines => 'Sara Rutinas · rutinas programadas y recordatorios',
                  BetaSection.notificaciones => 'Notificaciones · avisos y actividad reciente',
                  BetaSection.documentos => 'Documentos · notas, importar y buscar',
                  BetaSection.musica => 'Música · biblioteca y reproducción local',
                  BetaSection.descargasAjustes => 'Descargas y Ajustes · archivos y preferencias',
                  BetaSection.inicio => 'Inicio',
                }),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => onOpenSection(section),
              ),
            ),
        ],
      );
}

enum PrototypeFilter { ears, glasses, crown }

class CameraFilterScreen extends StatefulWidget {
  const CameraFilterScreen({super.key});
  @override
  State<CameraFilterScreen> createState() => _CameraFilterScreenState();
}

class _CameraFilterScreenState extends State<CameraFilterScreen> with WidgetsBindingObserver {
  final FaceTrackerController _tracker = FaceTrackerController();
  StreamSubscription<FaceTrackingResult>? _subscription;
  FaceTrackingResult? _tracking;
  PrototypeFilter _filter = PrototypeFilter.glasses;
  bool _starting = true;
  String? _cameraError;
  String? _capturedPhotoPath;
  FaceTrackingResult? _capturedTracking;
  bool _takingPhoto = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startTracking();
  }

  Future<void> _startTracking() async {
    try {
      _subscription ??= _tracker.results.listen(
        (result) { if (mounted) setState(() => _tracking = result); },
        onError: (Object _) {},
      );
      await _tracker.start();
      if (mounted) setState(() { _starting = false; _cameraError = null; });
    } catch (_) {
      if (mounted) {
        setState(() {
          _starting = false;
          _cameraError = 'No se pudo iniciar el seguimiento/cámara. Verifica el permiso.';
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      unawaited(_tracker.stop());
    } else if (state == AppLifecycleState.resumed) {
      setState(() => _starting = true);
      unawaited(_startTracking());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _subscription?.cancel();
    final capturedPhotoPath = _capturedPhotoPath;
    if (capturedPhotoPath != null) unawaited(_deleteCapturedPhoto(capturedPhotoPath));
    unawaited(_tracker.dispose());
    super.dispose();
  }

  Future<void> _deleteCapturedPhoto(String path) async {
    try {
      await File(path).delete();
    } on FileSystemException {
      // The platform cache may already have been cleared by the operating system.
    }
  }

  Future<void> _takePhoto() async {
    if (_takingPhoto) return;
    setState(() => _takingPhoto = true);
    try {
      final path = await _tracker.capture();
      if (path == null || path.isEmpty || !await File(path).exists()) {
        throw StateError('Camera returned no readable photo path');
      }
      if (!mounted) {
        unawaited(_deleteCapturedPhoto(path));
        return;
      }
      final previousPath = _capturedPhotoPath;
      setState(() {
        _capturedPhotoPath = path;
        _capturedTracking = _tracking;
      });
      if (previousPath != null && previousPath != path) {
        unawaited(_deleteCapturedPhoto(previousPath));
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Foto lista para revisar en este dispositivo')),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo capturar la foto')),
        );
      }
    } finally {
      if (mounted) setState(() => _takingPhoto = false);
    }
  }

  String get _filterLabel => switch (_filter) {
        PrototypeFilter.ears => 'Orejas',
        PrototypeFilter.glasses => 'Gafas',
        PrototypeFilter.crown => 'Corona',
      };
  @override
  Widget build(BuildContext context) {
    final frame = _capturedPhotoPath != null ? _capturedTracking : _tracking;
    final points = frame?.faces.isNotEmpty == true ? frame!.faces.first : null;
    return SafeArea(
      child: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final viewport = Size(constraints.maxWidth, constraints.maxHeight);
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        if (_capturedPhotoPath case final photoPath?)
                          Transform(
                            alignment: Alignment.center,
                            transform: Matrix4.identity()..scale(-1.0, 1.0),
                            child: CapturedPhotoPreview(path: photoPath, fit: BoxFit.cover),
                          )
                        else if (_tracker.textureId != null)
                          ColoredBox(
                            color: const Color(0xFF191724),
                            child: Texture(textureId: _tracker.textureId!),
                          )
                        else
                          ColoredBox(
                            color: const Color(0xFF191724),
                            child: Center(
                              child: _starting
                                  ? const CircularProgressIndicator()
                                  : Column(mainAxisSize: MainAxisSize.min, children: [
                                      const Icon(Icons.camera_alt_outlined, size: 46),
                                      const SizedBox(height: 12),
                                      Text(_cameraError ?? 'Vista previa no disponible'),
                                    ]),
                            ),
                          ),
                        if (points != null && frame != null)
                          _FaceAccessory(
                            filter: _filter,
                            points: points,
                            frameSize: Size(frame.width.toDouble(), frame.height.toDouble()),
                            viewport: viewport,
                            mirrored: frame.mirrored,
                          ),
                        Positioned(
                          top: 16,
                          left: 0,
                          right: 0,
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                              decoration: BoxDecoration(color: Colors.black54,
                                  borderRadius: BorderRadius.circular(20)),
                              child: Text(_capturedPhotoPath != null
                                  ? 'Vista previa de la foto · local'
                                  : points == null
                                      ? 'Seguimiento local · busca un rostro'
                                      : 'Filtro anclado: $_filterLabel'),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 16,
                          right: 16,
                          bottom: 16,
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(color: Colors.black.withOpacity(0.65),
                                borderRadius: BorderRadius.circular(18)),
                            child: Text(
                              _capturedPhotoPath == null
                                  ? 'Seguimiento facial local. No identifica ni guarda rostros.'
                                  : 'Foto temporal local para revisar. No se sube ni se guarda en la galería.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _FilterChoice(label: 'Orejas', icon: Icons.hearing, selected: _filter == PrototypeFilter.ears,
                    onTap: () => setState(() => _filter = PrototypeFilter.ears)),
                _FilterChoice(label: 'Gafas', icon: Icons.visibility_outlined, selected: _filter == PrototypeFilter.glasses,
                    onTap: () => setState(() => _filter = PrototypeFilter.glasses)),
                _FilterChoice(label: 'Corona', icon: Icons.workspace_premium_outlined, selected: _filter == PrototypeFilter.crown,
                    onTap: () => setState(() => _filter = PrototypeFilter.crown)),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: IconButton.filled(
              key: const ValueKey('capture-photo'),
              onPressed: _tracker.textureId != null && !_takingPhoto ? _takePhoto : null,
              iconSize: 32,
              padding: const EdgeInsets.all(18),
              icon: _takingPhoto
                  ? const SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 3))
                  : const Icon(Icons.camera_alt),
              tooltip: 'Capturar foto local',
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows a camera capture returned as a local temporary file; it never uploads or saves it.
class CapturedPhotoPreview extends StatelessWidget {
  const CapturedPhotoPreview({super.key, required this.path, this.fit = BoxFit.contain});

  final String path;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) => Image.file(
        File(path),
        key: const ValueKey('captured-photo-preview'),
        fit: fit,
        errorBuilder: (context, error, stackTrace) => const Center(
          child: Text('La vista previa local no está disponible'),
        ),
      );
}

class _FaceAccessory extends StatelessWidget {
  const _FaceAccessory({required this.filter, required this.points,
    required this.frameSize, required this.viewport, required this.mirrored});
  final PrototypeFilter filter;
  final List<FacePoint> points;
  final Size frameSize;
  final Size viewport;
  final bool mirrored;

  @override
  Widget build(BuildContext context) {
    if (points.length <= 454) return const SizedBox.shrink();
    final leftEye = mapFacePoint(points[33], frameSize, viewport, mirrored: mirrored);
    final rightEye = mapFacePoint(points[263], frameSize, viewport, mirrored: mirrored);
    final forehead = mapFacePoint(points[10], frameSize, viewport, mirrored: mirrored);
    final leftTemple = mapFacePoint(points[234], frameSize, viewport, mirrored: mirrored);
    final rightTemple = mapFacePoint(points[454], frameSize, viewport, mirrored: mirrored);
    final eyeDelta = mirrored ? leftEye - rightEye : rightEye - leftEye;
    final angle = math.atan2(eyeDelta.dy, eyeDelta.dx);
    final eyeSpan = eyeDelta.distance;
    final center = Offset((leftEye.dx + rightEye.dx) / 2, (leftEye.dy + rightEye.dy) / 2);
    final headWidth = (rightTemple - leftTemple).distance;
    final position = switch (filter) {
      PrototypeFilter.glasses => center,
      PrototypeFilter.crown => forehead.translate(0, -headWidth * .16),
      PrototypeFilter.ears => forehead.translate(0, -headWidth * .32),
    };
    final width = switch (filter) {
      PrototypeFilter.glasses => eyeSpan * 1.5,
      PrototypeFilter.crown => headWidth * .72,
      PrototypeFilter.ears => headWidth * .88,
    }.clamp(36.0, viewport.width * .8).toDouble();
    final height = width * (filter == PrototypeFilter.ears ? .72 : .58);
    return Positioned(
      left: position.dx - width / 2,
      top: position.dy - height / 2,
      width: width,
      height: height,
      child: Transform.rotate(
        angle: angle,
        child: CustomPaint(
          key: ValueKey('face-filter-${filter.name}'),
          painter: _AccessoryPainter(filter),
        ),
      ),
    );
  }
}

class _AccessoryPainter extends CustomPainter {
  const _AccessoryPainter(this.filter);
  final PrototypeFilter filter;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.5, size.width * .045)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xFFFFD54F);
    final fill = Paint()..style = PaintingStyle.fill;
    switch (filter) {
      case PrototypeFilter.glasses:
        final lensW = size.width * .40;
        final lensH = size.height * .65;
        final y = (size.height - lensH) / 2;
        final left = RRect.fromRectAndRadius(
          Rect.fromLTWH(size.width * .035, y, lensW, lensH), Radius.circular(lensH * .24));
        final right = RRect.fromRectAndRadius(
          Rect.fromLTWH(size.width * .565, y, lensW, lensH), Radius.circular(lensH * .24));
        canvas.drawRRect(left, ink);
        canvas.drawRRect(right, ink);
        canvas.drawLine(Offset(size.width * .435, size.height * .48),
            Offset(size.width * .565, size.height * .48), ink);
        canvas.drawLine(Offset(0, size.height * .37), Offset(size.width * .08, size.height * .34), ink);
        canvas.drawLine(Offset(size.width * .92, size.height * .34), Offset(size.width, size.height * .37), ink);
        break;
      case PrototypeFilter.crown:
        final crown = Path()
          ..moveTo(size.width * .10, size.height * .82)
          ..lineTo(size.width * .02, size.height * .20)
          ..lineTo(size.width * .31, size.height * .48)
          ..lineTo(size.width * .50, size.height * .04)
          ..lineTo(size.width * .69, size.height * .48)
          ..lineTo(size.width * .98, size.height * .20)
          ..lineTo(size.width * .90, size.height * .82)
          ..close();
        fill.color = const Color(0xFFFFC928).withOpacity(.92);
        canvas.drawPath(crown, fill);
        canvas.drawPath(crown, ink);
        canvas.drawLine(Offset(size.width * .10, size.height * .91),
            Offset(size.width * .90, size.height * .91), ink);
        for (final x in [.02, .50, .98]) {
          canvas.drawCircle(Offset(size.width * x, size.height * (x == .50 ? .04 : .20)),
              size.width * .045, fill);
        }
        break;
      case PrototypeFilter.ears:
        final left = Path()
          ..moveTo(size.width * .06, size.height * .78)
          ..cubicTo(size.width * .00, size.height * .40, size.width * .08, size.height * .08, size.width * .34, size.height * .12)
          ..cubicTo(size.width * .45, size.height * .42, size.width * .36, size.height * .72, size.width * .22, size.height * .90)
          ..close();
        final right = Path()
          ..moveTo(size.width * .94, size.height * .78)
          ..cubicTo(size.width, size.height * .40, size.width * .92, size.height * .08, size.width * .66, size.height * .12)
          ..cubicTo(size.width * .55, size.height * .42, size.width * .64, size.height * .72, size.width * .78, size.height * .90)
          ..close();
        fill.color = const Color(0xFFFFB0C8).withOpacity(.88);
        canvas.drawPath(left, fill);
        canvas.drawPath(right, fill);
        canvas.drawPath(left, ink);
        canvas.drawPath(right, ink);
        final inner = Paint()..style = PaintingStyle.stroke..strokeWidth = math.max(2, size.width * .025).toDouble()..color = const Color(0xFFFF5D9E);
        canvas.drawLine(Offset(size.width * .18, size.height * .72), Offset(size.width * .27, size.height * .29), inner);
        canvas.drawLine(Offset(size.width * .82, size.height * .72), Offset(size.width * .73, size.height * .29), inner);
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _AccessoryPainter oldDelegate) => oldDelegate.filter != filter;
}

/// Rotates normalized frame coordinates before the preview's center-crop and
/// optional front-camera mirror are applied. MediaPipe frame output is upright.
Offset mapFacePoint(FacePoint point, Size frame, Size viewport,
    {required bool mirrored, int rotationDegrees = 0}) {
  final rotated = rotateNormalizedPoint(Offset(point.x, point.y), rotationDegrees);
  final rotatedFrame = (rotationDegrees % 180 == 0) ? frame : Size(frame.height, frame.width);
  final scale = math.max(viewport.width / rotatedFrame.width,
      viewport.height / rotatedFrame.height);
  final cropX = (viewport.width - rotatedFrame.width * scale) / 2;
  final cropY = (viewport.height - rotatedFrame.height * scale) / 2;
  final x = mirrored ? 1 - rotated.dx : rotated.dx;
  return Offset(cropX + x * rotatedFrame.width * scale,
      cropY + rotated.dy * rotatedFrame.height * scale);
}

Offset rotateNormalizedPoint(Offset point, int degrees) => switch ((degrees % 360 + 360) % 360) {
      0 => point,
      90 => Offset(1 - point.dy, point.dx),
      180 => Offset(1 - point.dx, 1 - point.dy),
      270 => Offset(point.dy, 1 - point.dx),
      _ => throw ArgumentError.value(degrees, 'degrees', 'Must be a multiple of 90'),
    };

class _FilterChoice extends StatelessWidget {
  const _FilterChoice({required this.label, required this.icon,
    required this.selected, required this.onTap});
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ChoiceChip(
        label: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 18), const SizedBox(width: 6), Text(label)]),
        selected: selected,
        onSelected: (_) => onTap(),
        selectedColor: const Color(0xFF5B4BDB),
        backgroundColor: const Color(0xFF242132),
      );
}



