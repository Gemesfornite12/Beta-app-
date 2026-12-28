import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

const String kOnvoDonationsApiBaseUrl = String.fromEnvironment(
  'ONVO_DONATIONS_API_BASE_URL',
  defaultValue: 'https://onvo-donations-staging.gonzalez24029.workers.dev',
);

bool isValidOnvoHostBusinessName(String value) {\n  final name = value.trim();\n  return name.isNotEmpty && name.length <= 50;\n}\n\nbool isValidOnvoHostContactEmail(String value) {
  final email = value.trim();
  return email.length <= 254 &&
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email);
}

class OnvoHostContactScreen extends StatefulWidget {
  const OnvoHostContactScreen({
    super.key,
    required this.uid,
    this.initialEmail,
    this.apiBaseUrl = kOnvoDonationsApiBaseUrl,
    this.client,
    this.idTokenProvider,
  });

  final String uid;
  final String? initialEmail;
  final String apiBaseUrl;
  final http.Client? client;
  final Future<String?> Function()? idTokenProvider;

  @override
  State<OnvoHostContactScreen> createState() => _OnvoHostContactScreenState();
}

class _OnvoHostContactScreenState extends State<OnvoHostContactScreen> {
  late final TextEditingController _email;
  late final TextEditingController _businessName;
  late final http.Client _client;
  late final bool _ownsClient;
  bool _confirmed = false;
  bool _busy = false;
  String? _error;
  String? _success;

  bool get _apiConfigured {
    final uri = Uri.tryParse(widget.apiBaseUrl.trim());
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty && uri.userInfo.isEmpty;
  }

  bool get _canSave => !_busy && _apiConfigured &&
      isValidOnvoHostContactEmail(_email.text) &&
      _businessName.text.trim().isNotEmpty &&
      _businessName.text.trim().length <= 120 && _confirmed;

  @override
  void initState() {
    super.initState();
    _email = TextEditingController(text: widget.initialEmail?.trim() ?? '');
    _businessName = TextEditingController();
    _client = widget.client ?? http.Client();
    _ownsClient = widget.client == null;
    _email.addListener(_refresh);
    _businessName.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() => _error = null);
  }

  Future<String?> _token() async {
    final provider = widget.idTokenProvider;
    if (provider != null) return provider();
    return FirebaseAuth.instance.currentUser?.getIdToken();
  }

  Future<void> _save() async {
    if (!_canSave) return;
    final user = FirebaseAuth.instance.currentUser;
    if (widget.idTokenProvider == null && user?.uid != widget.uid) {
      setState(() => _error = 'La sesión cambió. Vuelve a iniciar sesión.');
      return;
    }
    setState(() { _busy = true; _error = null; _success = null; });
    try {
      final token = await _token();
      if (token == null || token.isEmpty) throw StateError('No se pudo verificar tu sesión.');
      final endpoint = Uri.parse(widget.apiBaseUrl.trim()).resolve('/v1/host/contact');
      final response = await _client.post(
        endpoint,
        headers: {
          'accept': 'application/json',
          'content-type': 'application/json',
          'authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'contactEmail': _email.text.trim().toLowerCase(),
          'businessName': _businessName.text.trim(),
        }),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200 && response.statusCode != 201) {
        final message = switch (response.statusCode) {
          400 => 'Revisa el correo y el nombre comercial (máximo 50 caracteres).',
          401 => 'Tu sesión expiró. Inicia sesión de nuevo.',
          503 => 'El registro de anfitriones no está disponible todavía.',
          _ => 'No se pudo guardar el contacto. Inténtalo más tarde.',
        };
        throw StateError(message);
      }
      if (!mounted) return;
      setState(() => _success = 'Contacto guardado. El onboarding de ONVO seguirá pendiente hasta que la cuenta sea aprobada.');
    } catch (error) {
      if (mounted) {
        setState(() => _error = error is StateError ? error.message : 'No se pudo conectar con el servicio de anfitriones.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _email.removeListener(_refresh);
    _businessName.removeListener(_refresh);
    _email.dispose();
    _businessName.dispose();
    if (_ownsClient) _client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Datos del anfitrión')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Icon(Icons.account_balance_wallet_outlined, size: 48),
        const SizedBox(height: 12),
        Text('Contacto para donaciones', style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
        const SizedBox(height: 8),
        const Text(
          'Este correo se usará como contacto del anfitrión para el registro de Marketplace. No cambia tu correo de inicio de sesión y no es el correo del donante.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        TextField(
          key: const ValueKey('onvo-host-business-name'),
          controller: _businessName,
          maxLength: 50,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Nombre comercial o nombre del anfitrión', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('onvo-host-contact-email'),
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          decoration: const InputDecoration(labelText: 'Correo de contacto del anfitrión', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        CheckboxListTile(
          key: const ValueKey('onvo-host-email-confirmation'),
          value: _confirmed,
          onChanged: _busy ? null : (value) => setState(() => _confirmed = value == true),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('Confirmo que este correo es correcto y puedo recibir mensajes allí.'),
        ),
        if (!_apiConfigured) ...[
          const SizedBox(height: 8),
          const Text(
            'El servicio seguro de registro todavía no está configurado. Puedes revisar los datos, pero no se guardarán hasta conectar el Worker de Staging.',
            key: ValueKey('onvo-host-service-unavailable'),
            style: TextStyle(color: Colors.orangeAccent),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, key: const ValueKey('onvo-host-contact-error'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        if (_success != null) ...[
          const SizedBox(height: 8),
          Text(_success!, key: const ValueKey('onvo-host-contact-success'), style: const TextStyle(color: Colors.green)),
        ],
        const SizedBox(height: 16),
        FilledButton(
          key: const ValueKey('onvo-host-contact-save'),
          onPressed: _canSave ? _save : null,
          child: _busy
              ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Guardar contacto'),
        ),
        const SizedBox(height: 12),
        const Text(
          'Guardar el contacto no crea una cuenta conectada, no inicia un checkout y no activa pagos. Eso requiere aprobación de ONVO y un onboarding posterior.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12),
        ),
      ],
    ),
  );
}
