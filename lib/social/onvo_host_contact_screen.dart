import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'onvo_donations_client.dart';

bool isValidOnvoHostBusinessName(String value) {
  final name = value.trim();
  return name.isNotEmpty && name.length <= 50;
}

bool isValidOnvoHostContactEmail(String value) {
  final email = value.trim();
  return email.length <= 254 && RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email);
}

class OnvoHostContactScreen extends StatefulWidget {
  const OnvoHostContactScreen({super.key, required this.uid, this.initialEmail, this.apiBaseUrl = kOnvoDonationsApiBaseUrl, this.client, this.idTokenProvider});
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
  late final OnvoDonationsClient _onvo;
  late final bool _ownsClient;
  bool _confirmed = false, _onboardingConfirmed = false, _contactSaved = false, _busy = false;
  String? _error, _success, _onboardingMessage;

  bool get _apiConfigured {
    final uri = Uri.tryParse(widget.apiBaseUrl.trim());
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty && uri.userInfo.isEmpty;
  }
  bool get _canSave => !_busy && _apiConfigured && isValidOnvoHostContactEmail(_email.text) &&
      isValidOnvoHostBusinessName(_businessName.text) && _confirmed;
  bool get _canStartOnboarding => !_busy && _apiConfigured && _contactSaved &&
      _onboardingConfirmed && kOnvoHostOnboardingUiEnabled;

  @override
  void initState() {
    super.initState();
    _email = TextEditingController(text: widget.initialEmail?.trim() ?? '');
    _businessName = TextEditingController();
    _client = widget.client ?? http.Client();
    _ownsClient = widget.client == null;
    _onvo = OnvoDonationsClient(apiBaseUrl: widget.apiBaseUrl, client: _client, idTokenProvider: _token);
    _email.addListener(_refresh);
    _businessName.addListener(_refresh);
  }
  void _refresh() {
    if (mounted) setState(() { _error = null; _contactSaved = false; _success = null; _onboardingMessage = null; });
  }
  Future<String?> _token() async => widget.idTokenProvider != null
      ? widget.idTokenProvider!()
      : FirebaseAuth.instance.currentUser?.getIdToken();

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
      final response = await _client.post(endpoint, headers: {
        'accept': 'application/json', 'content-type': 'application/json', 'authorization': 'Bearer $token',
      }, body: jsonEncode({
        'contactEmail': _email.text.trim().toLowerCase(),
        'businessName': _businessName.text.trim(),
      })).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200 && response.statusCode != 201) {
        throw StateError(switch (response.statusCode) {
          400 => 'Revisa el correo y el nombre comercial (máximo 50 caracteres).',
          401 => 'Tu sesión expiró. Inicia sesión de nuevo.',
          503 => 'El registro de anfitriones no está disponible todavía.',
          _ => 'No se pudo guardar el contacto. Inténtalo más tarde.',
        });
      }
      if (mounted) setState(() { _contactSaved = true; _success = 'Contacto guardado. El onboarding de ONVO sigue sujeto a aprobación.'; });
    } catch (error) {
      if (mounted) setState(() => _error = error is StateError ? error.message : 'No se pudo conectar con el servicio de anfitriones.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startOnboarding() async {
    if (!_canStartOnboarding) return;
    setState(() { _busy = true; _error = null; _onboardingMessage = null; });
    try {
      final result = await _onvo.startHostOnboarding();
      if (!mounted) return;
      if (result.isActive) {
        setState(() => _onboardingMessage = 'ONVO indica que tu cuenta de anfitrión está activa.');
        return;
      }
      final url = result.onboardingUrl;
      if (url == null || !isAllowedOnvoHostOnboardingUrl(url)) throw const OnvoApiException('ONVO no devolvió un enlace seguro de onboarding.');
      final opened = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      if (mounted) setState(() => _onboardingMessage = opened
          ? 'Se abrió el portal oficial de ONVO. Completa allí la verificación y registra tu IBAN directamente con ONVO; OmniStudio no lo recibe ni lo almacena.'
          : 'No se pudo abrir ONVO. Inténtalo de nuevo desde tu dispositivo.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _email.removeListener(_refresh); _businessName.removeListener(_refresh);
    _email.dispose(); _businessName.dispose(); _onvo.close();
    if (_ownsClient) _client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Datos del anfitrión')),
    body: ListView(padding: const EdgeInsets.all(20), children: [
      const Icon(Icons.account_balance_wallet_outlined, size: 48),
      const SizedBox(height: 12),
      Text('Contacto para donaciones', style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
      const SizedBox(height: 8),
      const Text('Este correo se usará como contacto del anfitrión para el registro de Marketplace. No cambia tu correo de inicio de sesión y no es el correo del donante.', textAlign: TextAlign.center),
      const SizedBox(height: 20),
      TextField(key: const ValueKey('onvo-host-business-name'), controller: _businessName, maxLength: 50,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(labelText: 'Nombre comercial o nombre del anfitrión', border: OutlineInputBorder())),
      const SizedBox(height: 12),
      TextField(key: const ValueKey('onvo-host-contact-email'), controller: _email,
        keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.email],
        decoration: const InputDecoration(labelText: 'Correo de contacto del anfitrión', border: OutlineInputBorder())),
      const SizedBox(height: 12),
      CheckboxListTile(key: const ValueKey('onvo-host-email-confirmation'), value: _confirmed,
        onChanged: _busy ? null : (value) => setState(() => _confirmed = value == true),
        contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading,
        title: const Text('Confirmo que este correo es correcto y puedo recibir mensajes allí.')),
      if (!_apiConfigured) const Text('El servicio seguro de registro todavía no está configurado.', key: ValueKey('onvo-host-service-unavailable')),
      if (_error != null) Text(_error!, key: const ValueKey('onvo-host-contact-error'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
      if (_success != null) Text(_success!, key: const ValueKey('onvo-host-contact-success'), style: const TextStyle(color: Colors.green)),
      const SizedBox(height: 16),
      FilledButton(key: const ValueKey('onvo-host-contact-save'), onPressed: _canSave ? _save : null,
        child: _busy ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Guardar contacto')),
      const Divider(height: 32),
      Text('Registro de anfitrión en ONVO', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      const Text('Este paso es independiente de guardar tus datos. ONVO realiza la verificación de identidad y el onboarding de la cuenta conectada.'),
      CheckboxListTile(key: const ValueKey('onvo-host-onboarding-consent'), value: _onboardingConfirmed,
        onChanged: _busy ? null : (value) => setState(() => _onboardingConfirmed = value == true),
        contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading,
        title: const Text('Acepto continuar al portal de ONVO y completar allí su verificación. Entiendo que introduciré mi IBAN directamente en ONVO; OmniStudio no lo solicitará ni almacenará.')),
      if (!kOnvoHostOnboardingUiEnabled) const Text(
        'El inicio de onboarding permanece desactivado en esta versión de Staging hasta la aprobación comercial y la habilitación controlada del Worker.',
        key: ValueKey('onvo-host-onboarding-disabled'), style: TextStyle(color: Colors.orangeAccent)),
      if (_onboardingMessage != null) Text(_onboardingMessage!, key: const ValueKey('onvo-host-onboarding-message')),
      FilledButton.icon(key: const ValueKey('onvo-host-onboarding-start'),
        onPressed: _canStartOnboarding ? _startOnboarding : null,
        icon: const Icon(Icons.open_in_new), label: Text(_busy ? 'Conectando…' : 'Continuar con ONVO')),
      const SizedBox(height: 12),
      const Text('Guardar el contacto no crea una cuenta ni inicia un pago. El portal de ONVO es el único lugar donde el anfitrión registra su IBAN.',
        textAlign: TextAlign.center, style: TextStyle(fontSize: 12)),
    ]),
  );
}
