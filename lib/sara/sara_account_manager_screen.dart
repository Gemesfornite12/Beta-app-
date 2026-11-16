import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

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

class _SaraAccountManagerScreenState extends State<SaraAccountManagerScreen> with WidgetsBindingObserver {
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
  List<Map<String, dynamic>> _vaultRecords = [];
  SecretKey? _vaultKey;
  bool _vaultConfigured = false;
  int _vaultLifecycleEpoch = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadProviders();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Fail closed whenever the app leaves the foreground. The owner must
    // unlock again after returning; do not leave the vault key resident.
    if (state != AppLifecycleState.resumed) {
      _lockVault();
    }
  }

  void _lockVault({bool showMessage = false}) {
    _vaultLifecycleEpoch++;
    _vaultKey = null;
    _vaultRecords = [];
    if (mounted) {
      setState(() {
        if (showMessage) _statusMessage = 'Bóveda bloqueada. Vuelve a desbloquearla para ver tus credenciales.';
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Do not call setState while disposing; drop UI references directly.
    _vaultKey = null;
    _vaultRecords = [];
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
        : method == 'DELETE'
            ? await _client.delete(uri, headers: headers).timeout(const Duration(seconds: 30))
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

  String _b64(List<int> bytes) => base64Encode(bytes);

  Future<SecretKey> _deriveVaultKey(String password, List<int> salt) {
    return Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: 310000, bits: 256)
        .deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);
  }

  Future<List<int>> _encryptWithVaultKey(List<int> cleartext, SecretKey key) async {
    final nonce = List<int>.generate(12, (_) => Random.secure().nextInt(256));
    final box = await AesGcm.with256bits().encrypt(cleartext, secretKey: key, nonce: nonce);
    return box.concatenation();
  }

  Future<List<int>> _decryptWithVaultKey(String encoded, SecretKey key) async {
    final bytes = base64Decode(encoded);
    final box = SecretBox.fromConcatenation(bytes, nonceLength: 12, macLength: 16);
    return AesGcm.with256bits().decrypt(box, secretKey: key);
  }

  Future<void> _unlockVault() async {
    final passwordController = TextEditingController();
    try {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Desbloquear bóveda'),
          content: TextField(
            controller: passwordController,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(labelText: 'Contraseña maestra (mínimo 12 caracteres)'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Desbloquear')),
          ],
        ),
      ) ?? false;
      if (!accepted || !mounted) return;
      final password = passwordController.text;
      if (password.length < 12) throw StateError('La contraseña maestra debe tener al menos 12 caracteres.');
      final unlockEpoch = _vaultLifecycleEpoch;
      await _run(() async {
        final config = await _request('/v1/credentials/e2e/vault');
        if (!mounted || unlockEpoch != _vaultLifecycleEpoch) {
          throw StateError('La bóveda se bloqueó durante el desbloqueo. Inténtalo de nuevo.');
        }
        final configured = config['configured'] == true;
        final salt = configured ? base64Decode(config['kdf_salt'] as String) :
            List<int>.generate(16, (_) => Random.secure().nextInt(256));
        if (salt.length != 16) throw StateError('La configuración de cifrado no es válida.');
        final key = await _deriveVaultKey(password, salt);
        if (!mounted || unlockEpoch != _vaultLifecycleEpoch) {
          throw StateError('La bóveda se bloqueó durante el desbloqueo. Inténtalo de nuevo.');
        }
        if (configured) {
          final marker = await _decryptWithVaultKey(config['verifier_ciphertext'] as String, key);
          if (utf8.decode(marker) != 'SARA_E2E_VAULT_KEY_CHECK_V1') {
            throw StateError('Contraseña maestra incorrecta.');
          }
        } else {
          final verifier = await _encryptWithVaultKey(utf8.encode('SARA_E2E_VAULT_KEY_CHECK_V1'), key);
          await _request('/v1/credentials/e2e/vault', method: 'POST', body: {
            'kdf_salt': _b64(salt),
            'verifier_ciphertext': _b64(verifier),
            'crypto_version': 1,
          });
        }
        if (!mounted || unlockEpoch != _vaultLifecycleEpoch) {
          throw StateError('La bóveda se bloqueó durante el desbloqueo. Inténtalo de nuevo.');
        }
        _vaultKey = key;
        _vaultConfigured = true;
        await _loadVault();
        if (mounted) setState(() => _statusMessage = 'Bóveda desbloqueada en este dispositivo. La contraseña maestra no se guarda.');
      });
    } finally {
      passwordController.dispose();
    }
  }

  Future<void> _loadVault() async {
    final result = await _request('/v1/credentials/e2e');
    final raw = result['credentials'];
    if (raw is! List) throw StateError('La bóveda devolvió una respuesta inválida.');
    final records = <Map<String, dynamic>>[];
    final key = _vaultKey;
    if (key != null) {
      for (final item in raw.whereType<Map<String, dynamic>>()) {
        try {
          final clear = await _decryptWithVaultKey(item['encrypted_payload'] as String, key);
          final value = jsonDecode(utf8.decode(clear));
          if (value is Map<String, dynamic>) {
            records.add({...value, 'id': item['id'], 'created_at': item['created_at']});
          }
        } catch (_) {
          throw StateError('No se pudo descifrar una credencial. Comprueba la contraseña maestra.');
        }
      }
    }
    if (!mounted || !identical(_vaultKey, key)) return;
    setState(() => _vaultRecords = records);
  }

  Future<void> _saveCredentials() async {
    final labelController = TextEditingController();
    final providerController = TextEditingController(text: _selectedId ?? 'other');
    final accountController = TextEditingController();
    final notesController = TextEditingController();
    final secretController = TextEditingController();
    final masterController = TextEditingController();
    var type = 'login_password';
    var accepted = false;
    try {
      accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, refreshDialog) => AlertDialog(
            title: const Text('Guardar en la bóveda sincronizada'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Los datos se cifran en este dispositivo antes de enviarse a Cloudflare D1. Tu contraseña maestra no se guarda ni se envía.'),
                  const SizedBox(height: 12),
                  TextField(controller: labelController, decoration: const InputDecoration(labelText: 'Nombre de la credencial')),
                  TextField(controller: providerController, decoration: const InputDecoration(labelText: 'Plataforma / proveedor')),
                  TextField(controller: accountController, decoration: const InputDecoration(labelText: 'Correo o usuario asociado')),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: type,
                    decoration: const InputDecoration(labelText: 'Tipo de credencial'),
                    items: const [
                      DropdownMenuItem(value: 'login_password', child: Text('Usuario y contraseña')),
                      DropdownMenuItem(value: 'email_password', child: Text('Correo y contraseña')),
                      DropdownMenuItem(value: 'api_key', child: Text('Clave API')),
                      DropdownMenuItem(value: 'access_token', child: Text('Token de acceso')),
                      DropdownMenuItem(value: 'oauth_token', child: Text('Token OAuth')),
                      DropdownMenuItem(value: 'other', child: Text('Otra credencial')),
                    ],
                    onChanged: (value) => refreshDialog(() => type = value ?? 'other'),
                  ),
                  TextField(
                    controller: secretController,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(labelText: 'Contraseña, clave o token secreto'),
                  ),
                  TextField(controller: notesController, maxLines: 2, decoration: const InputDecoration(labelText: 'Notas no secretas (opcional)')),
                  const SizedBox(height: 8),
                  TextField(
                    controller: masterController,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(labelText: 'Contraseña maestra de la bóveda'),
                  ),
                  const SizedBox(height: 8),
                  const Text('Usa la misma contraseña maestra en tus otros dispositivos. Si la pierdes, no podremos recuperar el contenido cifrado.', style: TextStyle(fontSize: 12)),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancelar')),
              FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Cifrar y guardar')),
            ],
          ),
        ),
      ) ?? false;
      if (!accepted || !mounted) return;
      final label = labelController.text.trim();
      final provider = providerController.text.trim();
      final account = accountController.text.trim();
      final secret = secretController.text;
      final master = masterController.text;
      if (label.isEmpty || provider.isEmpty || secret.isEmpty || master.length < 12) {
        setState(() => _error = 'Completa nombre, proveedor y secreto. La contraseña maestra debe tener al menos 12 caracteres.');
        return;
      }
      final saveEpoch = _vaultLifecycleEpoch;
      await _run(() async {
        final config = await _request('/v1/credentials/e2e/vault');
        if (!mounted || saveEpoch != _vaultLifecycleEpoch) {
          throw StateError('La bóveda se bloqueó durante el guardado. Inténtalo de nuevo.');
        }
        final configured = config['configured'] == true;
        final salt = configured ? base64Decode(config['kdf_salt'] as String) :
            List<int>.generate(16, (_) => Random.secure().nextInt(256));
        if (salt.length != 16) throw StateError('La configuración de cifrado no es válida.');
        final key = await _deriveVaultKey(master, salt);
        if (!mounted || saveEpoch != _vaultLifecycleEpoch) {
          throw StateError('La bóveda se bloqueó durante el guardado. Inténtalo de nuevo.');
        }
        if (configured) {
          final marker = await _decryptWithVaultKey(config['verifier_ciphertext'] as String, key);
          if (utf8.decode(marker) != 'SARA_E2E_VAULT_KEY_CHECK_V1') {
            throw StateError('Contraseña maestra incorrecta.');
          }
        } else {
          final verifier = await _encryptWithVaultKey(utf8.encode('SARA_E2E_VAULT_KEY_CHECK_V1'), key);
          await _request('/v1/credentials/e2e/vault', method: 'POST', body: {
            'kdf_salt': _b64(salt), 'verifier_ciphertext': _b64(verifier), 'crypto_version': 1,
          });
        }
        if (!mounted || saveEpoch != _vaultLifecycleEpoch) {
          throw StateError('La bóveda se bloqueó durante el guardado. Inténtalo de nuevo.');
        }
        _vaultKey = key;
        _vaultConfigured = true;
        final encrypted = await _encryptWithVaultKey(utf8.encode(jsonEncode({
          'label': label,
          'credential_type': type,
          'provider': provider,
          'account_identifier': account,
          'secret': secret,
          'notes': notesController.text.trim(),
        })), key);
        if (!mounted || !identical(_vaultKey, key)) {
          throw StateError('La bóveda se bloqueó; vuelve a desbloquearla antes de guardar.');
        }
        await _request('/v1/credentials/e2e', method: 'POST', body: {
          'encrypted_payload': _b64(encrypted),
          'crypto_version': 1,
        });
        await _loadVault();
        if (!mounted) return;
        setState(() => _statusMessage = 'Credencial cifrada y guardada en D1. El servidor no recibió el secreto ni la contraseña maestra.');
      });
    } finally {
      labelController.dispose();
      providerController.dispose();
      accountController.dispose();
      notesController.dispose();
      secretController.dispose();
      masterController.dispose();
    }
  }

  Future<void> _deleteVaultRecord(String id) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar credencial'),
        content: const Text('Esta acción elimina de forma permanente el registro cifrado de la bóveda.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Eliminar')),
        ],
      ),
    ) ?? false;
    if (!accepted) return;
    await _run(() async {
      await _request('/v1/credentials/e2e/$id', method: 'DELETE');
      await _loadVault();
    });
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
              'Sara puede guiarte y abrir la página oficial. No captura contraseñas automáticamente. Si lo autorizas, puedes guardarlas manualmente en la bóveda cifrada antes de sincronizarlas. '
              'Los códigos de verificación y las respuestas de recuperación no se capturan. CAPTCHA y envío final siempre quedan contigo.',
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
            const SizedBox(height: 20),
            Row(
              children: [
                const Expanded(child: Text('Bóveda cifrada en la nube', style: TextStyle(fontWeight: FontWeight.w700))),
                if (_vaultKey != null)
                  IconButton(onPressed: _busy ? null : () => _lockVault(showMessage: true),
                      icon: const Icon(Icons.lock), tooltip: 'Bloquear bóveda'),
                IconButton(onPressed: _busy || _vaultKey == null ? null : () => _run(_loadVault),
                    icon: const Icon(Icons.sync), tooltip: 'Sincronizar'),
              ],
            ),
            if (!_vaultConfigured || _vaultKey == null)
              OutlinedButton.icon(onPressed: _busy ? null : _unlockVault, icon: const Icon(Icons.lock_open), label: const Text('Desbloquear / configurar bóveda'))
            else if (_vaultRecords.isEmpty)
              const Text('Bóveda desbloqueada: no hay credenciales guardadas.', style: TextStyle(color: Colors.white70))
            else
              ..._vaultRecords.map((record) => Card(
                child: ListTile(
                  leading: const Icon(Icons.lock),
                  title: Text(record['label'] as String? ?? 'Credencial'),
                  subtitle: Text('${record['credential_type'] ?? 'other'} · ${record['provider'] ?? ''} · ${record['account_identifier'] ?? ''}'),
                  trailing: IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Eliminar credencial', onPressed: _busy ? null : () => _deleteVaultRecord(record['id'] as String)),
                ),
              )),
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
