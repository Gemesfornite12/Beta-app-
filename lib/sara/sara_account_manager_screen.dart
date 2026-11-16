import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Guided account registration through official provider pages.
/// Passwords, OTPs, CAPTCHA and final submission remain under the user's control.
class SaraAccountManagerScreen extends StatefulWidget {
  const SaraAccountManagerScreen({
    super.key,
    required this.uid,
    this.baseUri,
    this.client,
    this.tokenProvider,
  });

  final String uid;
  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;

  static const String stagingApiBaseUrl =
      'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';

  @override
  State<SaraAccountManagerScreen> createState() => _SaraAccountManagerScreenState();
}

class _SignupProvider {
  const _SignupProvider({
    required this.id,
    required this.label,
    required this.category,
    required this.verificationAvailable,
    required this.verificationStatus,
  });

  final String id;
  final String label;
  final String category;
  final bool verificationAvailable;
  final String verificationStatus;

  factory _SignupProvider.fromJson(Map<String, dynamic> json) => _SignupProvider(
        id: json['id'] as String,
        label: json['label'] as String,
        category: json['category'] as String? ?? 'other',
        verificationAvailable: json['verification_available'] == true,
        verificationStatus: json['verification_status'] as String? ?? 'guided_only',
      );
}

class _SaraAccountManagerScreenState extends State<SaraAccountManagerScreen> {
  static const FlutterSecureStorage _credentialStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );
  late final Uri _baseUri = widget.baseUri ?? Uri.parse(SaraAccountManagerScreen.stagingApiBaseUrl);
  late final http.Client _client = widget.client ?? http.Client();
  static const Map<String, String> _signupUrls = {
    'google': 'https://accounts.google.com/signup',
    'microsoft': 'https://signup.live.com/',
    'yahoo': 'https://login.yahoo.com/account/create',
    'apple': 'https://account.apple.com/',
    'proton': 'https://account.proton.me/mail/signup',
    'zoho': 'https://accounts.zoho.com/register',
  };

  List<_SignupProvider> _providers = [];
  String? _selectedId;
  String? _sessionId;
  String? _liveViewUrl;
  String? _statusMessage;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadProviders();
  }

  @override
  void dispose() {
    if (widget.client == null) _client.close();
    super.dispose();
  }

  Future<String> _token() async {
    if (widget.tokenProvider != null) {
      final value = await widget.tokenProvider!();
      if (value.isEmpty) throw StateError('No se pudo validar tu sesión.');
      return value;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != widget.uid) {
      throw StateError('Inicia sesión para gestionar cuentas.');
    }
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) throw StateError('No se pudo validar tu sesión.');
    return value;
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    const allowedHosts = {
      'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
      'ai-agent-ultimate.gonzalez24029.workers.dev',
    };
    if (_baseUri.scheme != 'https' || !allowedHosts.contains(_baseUri.host) ||
        _baseUri.userInfo.isNotEmpty || _baseUri.hasQuery || _baseUri.hasFragment) {
      throw StateError('El servidor de Sara no está permitido.');
    }
    final token = await _token();
    final uri = _baseUri.resolve(path);
    final headers = <String, String>{
      'accept': 'application/json',
      'authorization': 'Bearer $token',
      if (body != null) 'content-type': 'application/json',
    };
    final response = method == 'POST'
        ? await _client.post(uri, headers: headers, body: jsonEncode(body))
            .timeout(const Duration(seconds: 120))
        : await _client.get(uri, headers: headers).timeout(const Duration(seconds: 30));
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) throw StateError('Respuesta inválida de Sara.');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String ? decoded['error'] as String : 'request_failed';
      throw StateError('Sara respondió: $code (${response.statusCode}).');
    }
    return decoded;
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadProviders() async {
    await _run(() async {
      final result = await _request('/v1/browser/providers');
      final raw = result['providers'];
      if (raw is! List) throw StateError('El catálogo de plataformas no está disponible.');
      final providers = raw.whereType<Map<String, dynamic>>()
          .map(_SignupProvider.fromJson).toList(growable: false);
      if (!mounted) return;
      setState(() {
        _providers = providers;
        if (_selectedId == null && providers.isNotEmpty) _selectedId = providers.first.id;
      });
    });
  }

  _SignupProvider? _providerFor(String? id) {
    if (id == null) return null;
    for (final provider in _providers) {
      if (provider.id == id) return provider;
    }
    return null;
  }

  Future<void> _startRegistration() async {
    final id = _selectedId;
    final provider = _providerFor(id);
    final target = id == null ? null : _signupUrls[id];
    if (provider == null || target == null) {
      setState(() => _error = 'Esta plataforma aún no tiene un enlace oficial configurado.');
      return;
    }
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Iniciar registro oficial'),
        content: Text(
          'Sara abrirá el sitio oficial de ${provider.label}. Tú controlarás la contraseña, '
          'los códigos, CAPTCHA y el envío final del formulario. ¿Continuar?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Continuar')),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    await _run(() async {
      final result = await _request('/v1/browser/sessions', method: 'POST', body: {
        'url': target,
        'mode': 'guide',
        'task_scope': 'Ayudar al usuario a registrarse en ${provider.label}. No introducir contraseñas, OTP, datos de pago ni enviar el formulario final.',
      });
      final sessionId = result['session_id'];
      final liveView = result['live_view_url'];
      if (sessionId is! String || sessionId.isEmpty || liveView is! String) {
        throw StateError('Sara no devolvió una sesión válida.');
      }
      if (!mounted) return;
      setState(() {
        _sessionId = sessionId;
        _liveViewUrl = liveView;
        _statusMessage = 'Registro iniciado en el sitio oficial. Completa los pasos sensibles directamente en el navegador.';
      });
    });
  }

  Future<void> _openLiveView() async {
    final uri = Uri.tryParse(_liveViewUrl ?? '');
    if (uri == null || uri.scheme != 'https' || uri.host != 'live.browser.run') {
      setState(() => _error = 'El enlace seguro del navegador no es válido.');
      return;
    }
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) setState(() => _error = 'No se pudo abrir el navegador seguro.');
  }

  Future<void> _checkCompletion() async {
    final id = _sessionId;
    final provider = _selectedId;
    if (id == null || provider == null) return;
    await _run(() async {
      final result = await _request('/v1/browser/sessions/$id/verify-signup',
          method: 'POST', body: {'provider': provider});
      final status = result['status'];
      if (!mounted) return;
      setState(() {
        _statusMessage = status == 'verified'
            ? 'La plataforma mostró una señal de finalización. Aun así, confirma el acceso iniciando sesión por tu cuenta.'
            : 'Sara no pudo confirmar la creación. Revisa la página y el estado directamente con la plataforma.';
        _liveViewUrl = result['live_view_url'] as String? ?? _liveViewUrl;
      });
    });
  }

  Future<void> _saveCredentials() async {
    final provider = _providerFor(_selectedId);
    if (provider == null) return;
    final usernameController = TextEditingController();
    final passwordController = TextEditingController();
    var accepted = false;
    try {
      accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Guardar credenciales'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Cuenta de ${provider.label}. Escribe los datos tú mismo; Sara no los extrae del navegador.'),
              const SizedBox(height: 12),
              TextField(
                controller: usernameController,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Correo o nombre de usuario'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: passwordController,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: 'Contraseña'),
              ),
              const SizedBox(height: 8),
              const Text(
                'Se guardará cifrada en este dispositivo. No se sincroniza con la nube ni se envía a Sara IA. No guardes códigos temporales.',
                style: TextStyle(fontSize: 12, color: Colors.white70),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Guardar de forma segura'),
            ),
          ],
        ),
      ) ?? false;
      if (!accepted || !mounted) return;
      final username = usernameController.text.trim();
      final password = passwordController.text;
      if (username.isEmpty || password.isEmpty) {
        setState(() => _error = 'Escribe el usuario y la contraseña para guardarlos.');
        return;
      }
      await _run(() async {
        final key = 'sara_account_${widget.uid}_${provider.id}';
        await _credentialStorage.write(
          key: key,
          value: jsonEncode({
            'provider': provider.id,
            'username': username,
            'password': password,
            'saved_at': DateTime.now().toUtc().toIso8601String(),
          }),
        );
        if (!mounted) return;
        setState(() => _statusMessage =
            'Credenciales guardadas en el almacenamiento seguro de este dispositivo. Sara no puede leerlas desde el servidor.');
      });
    } finally {
      usernameController.dispose();
      passwordController.dispose();
    }
  }

  Future<void> _closeSession() async {
    final id = _sessionId;
    if (id == null) return;
    await _run(() async {
      await _request('/v1/browser/sessions/$id/close', method: 'POST');
      if (!mounted) return;
      setState(() {
        _sessionId = null;
        _liveViewUrl = null;
        _statusMessage = 'Sesión de registro cerrada.';
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final selected = _providerFor(_selectedId);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sara · Gestor de cuentas'),
        actions: [
          IconButton(onPressed: _busy ? null : _loadProviders,
              tooltip: 'Actualizar plataformas', icon: const Icon(Icons.refresh)),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Registros oficiales, con tu control de seguridad.',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            const Text(
              'Sara puede guiarte y abrir la página oficial. No captura contraseñas automáticamente. Si lo autorizas, puedes guardarlas manualmente en el almacenamiento cifrado del dispositivo. '
              'códigos de verificación o respuestas de recuperación. CAPTCHA y envío final siempre quedan contigo.',
              style: TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 18),
            if (_providers.isEmpty && _busy)
              const Center(child: CircularProgressIndicator())
            else if (_providers.isEmpty)
              const Text('No se pudo cargar el catálogo de plataformas.')
            else
              DropdownButtonFormField<String>(
                value: _selectedId,
                decoration: const InputDecoration(
                  labelText: 'Plataforma',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.account_circle_outlined),
                ),
                items: _providers.map((provider) => DropdownMenuItem(
                  value: provider.id, child: Text(provider.label),
                )).toList(),
                onChanged: _sessionId != null || _busy
                    ? null : (value) => setState(() => _selectedId = value),
              ),
            if (selected != null) ...[
              const SizedBox(height: 10),
              Text(
                selected.verificationAvailable
                    ? 'Comprobación de finalización disponible (no garantiza que la cuenta sea válida).'
                    : 'Modo guiado: la finalización debe comprobarse directamente en la plataforma.',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
            const SizedBox(height: 18),
            if (selected != null) ...[
              OutlinedButton.icon(
                onPressed: _busy ? null : _saveCredentials,
                icon: const Icon(Icons.lock_outline),
                label: const Text('Guardar credenciales de esta cuenta'),
              ),
              const SizedBox(height: 6),
            ],
            if (_sessionId == null)
              FilledButton.icon(
                onPressed: _busy || selected == null ? null : _startRegistration,
                icon: const Icon(Icons.open_in_browser),
                label: const Text('Iniciar registro'),
              )
            else ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Row(children: [
                        Icon(Icons.verified_user_outlined),
                        SizedBox(width: 8),
                        Expanded(child: Text('Sesión de registro activa',
                            style: TextStyle(fontWeight: FontWeight.w700))),
                      ]),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: _busy ? null : _openLiveView,
                        icon: const Icon(Icons.open_in_browser),
                        label: const Text('Abrir navegador seguro'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _checkCompletion,
                        icon: const Icon(Icons.fact_check_outlined),
                        label: const Text('Comprobar finalización'),
                      ),
                      TextButton.icon(
                        onPressed: _busy ? null : _closeSession,
                        icon: const Icon(Icons.stop_circle_outlined),
                        label: const Text('Cerrar sesión'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (_statusMessage != null) ...[
              const SizedBox(height: 12),
              Card(child: Padding(padding: const EdgeInsets.all(12),
                  child: Text(_statusMessage!))),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            if (_busy) const LinearProgressIndicator(),
            const SizedBox(height: 16),
            const Text(
              'Google Workspace: la creación de usuarios de una organización es un flujo distinto. '
              'Requiere dominio Workspace, permisos de administrador y autorización OAuth; no se activa con un Gmail personal.',
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
