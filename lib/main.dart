import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'firebase_options.dart';
import 'package:mediapipe_face_tracker/mediapipe_face_tracker.dart';

import 'auth/auth_gateway.dart';
import 'chat/chat_repository.dart';
import 'chat/chat_screen.dart';
import 'social/social_repository.dart';
import 'social/social_screen.dart';
import 'sara/sara_tasks_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.authGateway});
  final AuthGateway authGateway;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  String _safeSignInDiagnostic(Object error) {
    String safeToken(String value, String fallback) =>
        RegExp(r'^[A-Za-z0-9_.-]{1,64}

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
                  const Icon(Icons.auto_awesome, size: 52, color: Color(0xFFB6A9FF)),
                  const SizedBox(height: 16),
                  const Text('Iniciar sesión en OmniStudio', textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  const Text('Usa tu cuenta existente de OmniStudio.', textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70)),
                  const SizedBox(height: 24),
                  TextField(
                    key: const ValueKey('auth-email'),
                    controller: _emailController,
                    onChanged: (_) => setState(() {}),
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.username, AutofillHints.email],
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(labelText: 'Correo electrónico'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('auth-password'),
                    controller: _passwordController,
                    onChanged: (_) => setState(() {}),
                    obscureText: true,
                    autofillHints: const [AutofillHints.password],
                    onSubmitted: (_) => _emailController.text.trim().isEmpty || _passwordController.text.isEmpty
                        ? null
                        : _run(() => widget.authGateway.signInWithEmail(
                            _emailController.text, _passwordController.text)),
                    decoration: const InputDecoration(labelText: 'Contraseña'),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, key: const ValueKey('auth-error'),
                        textAlign: TextAlign.center, style: const TextStyle(color: Colors.redAccent)),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    key: const ValueKey('email-sign-in'),
                    onPressed: _busy || _emailController.text.trim().isEmpty || _passwordController.text.isEmpty
                        ? null
                        : () => _run(() => widget.authGateway.signInWithEmail(
                            _emailController.text, _passwordController.text)),
                    child: _busy ? const CircularProgressIndicator() : const Text('Iniciar sesión'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    key: const ValueKey('google-sign-in'),
                    onPressed: _busy ? null : () => _run(widget.authGateway.signInWithGoogle),
                    icon: const Icon(Icons.account_circle_outlined),
                    label: const Text('Continuar con Google'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

enum BetaSection {
  inicio('inicio', 'Inicio', Icons.home_outlined),
  socialCamera('social-camera', 'Social', Icons.dynamic_feed_outlined),
  chat('chat', 'Chat', Icons.chat_bubble_outline),
  mapas('mapas', 'Mapas', Icons.map_outlined),
  sara('sara', 'Sara IA', Icons.auto_awesome_outlined),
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
  });

  final AuthGateway authGateway;
  final AuthIdentity user;
  final ChatRepository? chatRepository;
  final SocialRepository? socialRepository;

  @override
  State<OmniStudioShell> createState() => _OmniStudioShellState();
}

class _OmniStudioShellState extends State<OmniStudioShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  BetaSection _section = BetaSection.inicio;

  void _selectSection(BetaSection section) {
    setState(() => _section = section);
    _scaffoldKey.currentState?.closeDrawer();
  }

  Widget _sectionBody() => switch (_section) {
        BetaSection.inicio => _HomePage(onOpenSection: _selectSection),
        BetaSection.socialCamera => SocialScreen(
            uid: widget.user.uid,
            repository: widget.socialRepository ?? FirebaseSocialRepository(),
            cameraBuilder: (_) => const CameraFilterScreen(),
          ),
        BetaSection.chat => ChatScreen(
            uid: widget.user.uid,
            email: widget.user.email,
            repository: widget.chatRepository ?? FirebaseChatRepository(),
          ),
        BetaSection.mapas => const _PendingPage(
            section: BetaSection.mapas,
            description: 'La navegación y las rutas se integrarán en una fase posterior.',
          ),
        BetaSection.sara => const SaraTasksScreen(),
        BetaSection.documentos => const _PendingPage(
            section: BetaSection.documentos,
            description: 'La creación y sincronización de documentos están pendientes.',
          ),
        BetaSection.musica => const _PendingPage(
            section: BetaSection.musica,
            description: 'El estudio y los proyectos musicales todavía no están disponibles.',
          ),
        BetaSection.descargasAjustes => const _PendingPage(
            section: BetaSection.descargasAjustes,
            description: 'Las descargas y los ajustes de la app se añadirán en próximas fases.',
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
            'Migración Flutter incremental. Chat ofrece conversaciones directas y grupos, mensajes en tiempo real, texto y adjuntos de fotos, videos y GIFs. Social ofrece feed, publicaciones de texto, Me gusta y cámara/filtros locales. Notas de voz, llamadas, reacciones adicionales, administración de grupos, historias, comentarios y seguimiento siguen pendientes.',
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
                  BetaSection.socialCamera => 'Feed, texto y Me gusta · cámara local',
                  BetaSection.chat => 'Chat · texto, fotos, videos y GIFs en tiempo real',
                  _ => 'Siguiente fase · aún no conectado',
                }),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => onOpenSection(section),
              ),
            ),
        ],
      );
}

class _PendingPage extends StatelessWidget {
  const _PendingPage({required this.section, required this.description});
  final BetaSection section;
  final String description;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(section.icon, size: 54, color: const Color(0xFFB6A9FF)),
              const SizedBox(height: 18),
              Text(section.label, textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
              const SizedBox(height: 14),
              const Chip(label: Text('Siguiente fase · aún no conectado')),
              const SizedBox(height: 12),
              Text(description, textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, height: 1.5)),
            ],
          ),
        ),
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
      setState(() => _capturedPhotoPath = path);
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
    final frame = _tracking;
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
                          CapturedPhotoPreview(path: photoPath)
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
                        if (_capturedPhotoPath == null && points != null && frame != null)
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
                _FilterChoice(label: 'Orejas', emoji: '🐰', selected: _filter == PrototypeFilter.ears,
                    onTap: () => setState(() => _filter = PrototypeFilter.ears)),
                _FilterChoice(label: 'Gafas', emoji: '🕶️', selected: _filter == PrototypeFilter.glasses,
                    onTap: () => setState(() => _filter = PrototypeFilter.glasses)),
                _FilterChoice(label: 'Corona', emoji: '👑', selected: _filter == PrototypeFilter.crown,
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
  const CapturedPhotoPreview({super.key, required this.path});

  final String path;

  @override
  Widget build(BuildContext context) => Image.file(
        File(path),
        key: const ValueKey('captured-photo-preview'),
        fit: BoxFit.contain,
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
    final fontSize = width * (filter == PrototypeFilter.ears ? .78 : .72);
    return Positioned(
      left: position.dx - width / 2,
      top: position.dy - fontSize / 2,
      width: width,
      height: fontSize,
      child: Transform.rotate(
        angle: angle,
        child: FittedBox(fit: BoxFit.contain,
          child: Text(filter == PrototypeFilter.glasses ? '🕶️' : filter == PrototypeFilter.ears ? '🐰' : '👑',
              style: TextStyle(fontSize: fontSize))),
      ),
    );
  }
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
  const _FilterChoice({required this.label, required this.emoji,
    required this.selected, required this.onTap});
  final String label;
  final String emoji;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ChoiceChip(
        label: Text('$emoji  $label'),
        selected: selected,
        onSelected: (_) => onTap(),
        selectedColor: const Color(0xFF5B4BDB),
        backgroundColor: const Color(0xFF242132),
      );
}
).hasMatch(value) ? value : fallback;

    if (error is FirebaseAuthException) {
      return 'firebase_auth/${safeToken(error.code, 'unknown')}';
    }
    if (error is PlatformException) {
      final code = safeToken(error.code, 'platform_error');
      final details = error.details;
      int? statusCode;
      if (details is int) {
        statusCode = details;
      } else if (details is Map) {
        final candidate = details['statusCode'] ?? details['status_code'];
        if (candidate is int) statusCode = candidate;
      }
      // Some Google Sign-In plugin versions put only "ApiException: N" in
      // the platform message. Extract the numeric status, never the message.
      final messageMatch = RegExp(r'ApiException:\\s*(\\d+)').firstMatch(error.message ?? '');
      statusCode ??= int.tryParse(messageMatch?.group(1) ?? '');
      return statusCode == null
          ? 'google_sign_in/$code'
          : 'google_sign_in/$code (ApiException: $statusCode)';
    }
    if (error is FirebaseException) {
      return 'firebase/${safeToken(error.code, 'unknown')}';
    }
    return 'unexpected/${safeToken(error.runtimeType.toString(), 'unknown')}';
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on SignInCancelled {
      // Canceling the provider's account picker leaves the login gate unchanged.
    } catch (error) {
      if (mounted) {
        final diagnostic = _safeSignInDiagnostic(error);
        setState(() => _error =
            'No se pudo iniciar sesión. Diagnóstico: $diagnostic');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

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
                  const Icon(Icons.auto_awesome, size: 52, color: Color(0xFFB6A9FF)),
                  const SizedBox(height: 16),
                  const Text('Iniciar sesión en OmniStudio', textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  const Text('Usa tu cuenta existente de OmniStudio.', textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70)),
                  const SizedBox(height: 24),
                  TextField(
                    key: const ValueKey('auth-email'),
                    controller: _emailController,
                    onChanged: (_) => setState(() {}),
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.username, AutofillHints.email],
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(labelText: 'Correo electrónico'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('auth-password'),
                    controller: _passwordController,
                    onChanged: (_) => setState(() {}),
                    obscureText: true,
                    autofillHints: const [AutofillHints.password],
                    onSubmitted: (_) => _emailController.text.trim().isEmpty || _passwordController.text.isEmpty
                        ? null
                        : _run(() => widget.authGateway.signInWithEmail(
                            _emailController.text, _passwordController.text)),
                    decoration: const InputDecoration(labelText: 'Contraseña'),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, key: const ValueKey('auth-error'),
                        textAlign: TextAlign.center, style: const TextStyle(color: Colors.redAccent)),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    key: const ValueKey('email-sign-in'),
                    onPressed: _busy || _emailController.text.trim().isEmpty || _passwordController.text.isEmpty
                        ? null
                        : () => _run(() => widget.authGateway.signInWithEmail(
                            _emailController.text, _passwordController.text)),
                    child: _busy ? const CircularProgressIndicator() : const Text('Iniciar sesión'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    key: const ValueKey('google-sign-in'),
                    onPressed: _busy ? null : () => _run(widget.authGateway.signInWithGoogle),
                    icon: const Icon(Icons.account_circle_outlined),
                    label: const Text('Continuar con Google'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

enum BetaSection {
  inicio('inicio', 'Inicio', Icons.home_outlined),
  socialCamera('social-camera', 'Social', Icons.dynamic_feed_outlined),
  chat('chat', 'Chat', Icons.chat_bubble_outline),
  mapas('mapas', 'Mapas', Icons.map_outlined),
  sara('sara', 'Sara IA', Icons.auto_awesome_outlined),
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
  });

  final AuthGateway authGateway;
  final AuthIdentity user;
  final ChatRepository? chatRepository;
  final SocialRepository? socialRepository;

  @override
  State<OmniStudioShell> createState() => _OmniStudioShellState();
}

class _OmniStudioShellState extends State<OmniStudioShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  BetaSection _section = BetaSection.inicio;

  void _selectSection(BetaSection section) {
    setState(() => _section = section);
    _scaffoldKey.currentState?.closeDrawer();
  }

  Widget _sectionBody() => switch (_section) {
        BetaSection.inicio => _HomePage(onOpenSection: _selectSection),
        BetaSection.socialCamera => SocialScreen(
            uid: widget.user.uid,
            repository: widget.socialRepository ?? FirebaseSocialRepository(),
            cameraBuilder: (_) => const CameraFilterScreen(),
          ),
        BetaSection.chat => ChatScreen(
            uid: widget.user.uid,
            email: widget.user.email,
            repository: widget.chatRepository ?? FirebaseChatRepository(),
          ),
        BetaSection.mapas => const _PendingPage(
            section: BetaSection.mapas,
            description: 'La navegación y las rutas se integrarán en una fase posterior.',
          ),
        BetaSection.sara => const SaraTasksScreen(),
        BetaSection.documentos => const _PendingPage(
            section: BetaSection.documentos,
            description: 'La creación y sincronización de documentos están pendientes.',
          ),
        BetaSection.musica => const _PendingPage(
            section: BetaSection.musica,
            description: 'El estudio y los proyectos musicales todavía no están disponibles.',
          ),
        BetaSection.descargasAjustes => const _PendingPage(
            section: BetaSection.descargasAjustes,
            description: 'Las descargas y los ajustes de la app se añadirán en próximas fases.',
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
            'Migración Flutter incremental. Chat ofrece conversaciones directas y grupos, mensajes en tiempo real, texto y adjuntos de fotos, videos y GIFs. Social ofrece feed, publicaciones de texto, Me gusta y cámara/filtros locales. Notas de voz, llamadas, reacciones adicionales, administración de grupos, historias, comentarios y seguimiento siguen pendientes.',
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
                  BetaSection.socialCamera => 'Feed, texto y Me gusta · cámara local',
                  BetaSection.chat => 'Chat · texto, fotos, videos y GIFs en tiempo real',
                  _ => 'Siguiente fase · aún no conectado',
                }),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => onOpenSection(section),
              ),
            ),
        ],
      );
}

class _PendingPage extends StatelessWidget {
  const _PendingPage({required this.section, required this.description});
  final BetaSection section;
  final String description;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(section.icon, size: 54, color: const Color(0xFFB6A9FF)),
              const SizedBox(height: 18),
              Text(section.label, textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
              const SizedBox(height: 14),
              const Chip(label: Text('Siguiente fase · aún no conectado')),
              const SizedBox(height: 12),
              Text(description, textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, height: 1.5)),
            ],
          ),
        ),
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
      setState(() => _capturedPhotoPath = path);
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
    final frame = _tracking;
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
                          CapturedPhotoPreview(path: photoPath)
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
                        if (_capturedPhotoPath == null && points != null && frame != null)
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
                _FilterChoice(label: 'Orejas', emoji: '🐰', selected: _filter == PrototypeFilter.ears,
                    onTap: () => setState(() => _filter = PrototypeFilter.ears)),
                _FilterChoice(label: 'Gafas', emoji: '🕶️', selected: _filter == PrototypeFilter.glasses,
                    onTap: () => setState(() => _filter = PrototypeFilter.glasses)),
                _FilterChoice(label: 'Corona', emoji: '👑', selected: _filter == PrototypeFilter.crown,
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
  const CapturedPhotoPreview({super.key, required this.path});

  final String path;

  @override
  Widget build(BuildContext context) => Image.file(
        File(path),
        key: const ValueKey('captured-photo-preview'),
        fit: BoxFit.contain,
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
    final fontSize = width * (filter == PrototypeFilter.ears ? .78 : .72);
    return Positioned(
      left: position.dx - width / 2,
      top: position.dy - fontSize / 2,
      width: width,
      height: fontSize,
      child: Transform.rotate(
        angle: angle,
        child: FittedBox(fit: BoxFit.contain,
          child: Text(filter == PrototypeFilter.glasses ? '🕶️' : filter == PrototypeFilter.ears ? '🐰' : '👑',
              style: TextStyle(fontSize: fontSize))),
      ),
    );
  }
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
  const _FilterChoice({required this.label, required this.emoji,
    required this.selected, required this.onTap});
  final String label;
  final String emoji;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ChoiceChip(
        label: Text('$emoji  $label'),
        selected: selected,
        onSelected: (_) => onTap(),
        selectedColor: const Color(0xFF5B4BDB),
        backgroundColor: const Color(0xFF242132),
      );
}
