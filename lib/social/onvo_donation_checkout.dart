import 'dart:convert';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

const String kOnvoDonationCheckoutApiBaseUrl = String.fromEnvironment(
  'ONVO_DONATIONS_API_BASE_URL',
  defaultValue: 'https://onvo-donations-staging.gonzalez24029.workers.dev',
);

class OnvoDonationCheckoutException implements Exception {
  const OnvoDonationCheckoutException(this.message);
  final String message;
  @override
  String toString() => message;
}

class OnvoDonationCheckoutResult {
  const OnvoDonationCheckoutResult({
    required this.donationId,
    required this.checkoutUrl,
    required this.mode,
    required this.status,
  });

  final String donationId;
  final Uri checkoutUrl;
  final String mode;
  final String status;
}

class OnvoDonationCheckoutClient {
  OnvoDonationCheckoutClient({
    http.Client? client,
    this.apiBaseUrl = kOnvoDonationCheckoutApiBaseUrl,
    required this.idTokenProvider,
    String Function()? idempotencyKeyProvider,
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null,
        _idempotencyKeyProvider = idempotencyKeyProvider ?? _newIdempotencyKey;

  final http.Client _client;
  final bool _ownsClient;
  final String apiBaseUrl;
  final Future<String?> Function() idTokenProvider;
  final String Function() _idempotencyKeyProvider;

  static String _newIdempotencyKey() {
    final random = Random.secure();
    return base64UrlEncode(
      List<int>.generate(24, (_) => random.nextInt(256)),
    ).replaceAll('=', '');
  }

  Future<OnvoDonationCheckoutResult> createCheckout({
    required int amountMinor,
    required String currency,
    required String livestreamId,
  }) async {
    if (amountMinor < 100 || amountMinor > 1000000 ||
        currency != 'USD' ||
        !RegExp(r'^live-\d+-[a-z0-9]{6,12}$').hasMatch(livestreamId)) {
      throw const OnvoDonationCheckoutException('Revisa el monto o el directo seleccionado.');
    }
    final base = Uri.tryParse(apiBaseUrl.trim());
    if (base == null || base.scheme != 'https' || base.host.isEmpty ||
        base.userInfo.isNotEmpty) {
      throw const OnvoDonationCheckoutException('El servicio de donaciones TEST no está configurado.');
    }
    final token = await idTokenProvider();
    if (token == null || token.isEmpty) {
      throw const OnvoDonationCheckoutException('Inicia sesión para crear el checkout de prueba.');
    }

    final response = await _client.post(
      base.resolve('/v1/donations/checkout'),
      headers: {
        'accept': 'application/json',
        'content-type': 'application/json',
        'authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'amountMinor': amountMinor,
        'currency': currency,
        'livestreamId': livestreamId,
        'idempotencyKey': _idempotencyKeyProvider(),
      }),
    ).timeout(const Duration(seconds: 20));

    Map<String, dynamic> body;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) throw const FormatException();
      body = decoded;
    } catch (_) {
      throw const OnvoDonationCheckoutException('El servicio de donaciones devolvió una respuesta no válida.');
    }

    if (response.statusCode == 409 &&
        body['error'] == 'host_marketplace_account_not_configured') {
      throw const OnvoDonationCheckoutException(
        'Este anfitrión todavía no tiene una cuenta Marketplace TEST activa. No se creó ningún checkout.',
      );
    }
    if (response.statusCode != 201 || body['mode'] != 'test' ||
        body['status'] != 'pending' ||
        body['donationId'] is! String ||
        body['donationId'].toString().isEmpty) {
      throw const OnvoDonationCheckoutException(
        'No se pudo crear el checkout TEST. No se ha realizado ningún pago.',
      );
    }

    final checkout = Uri.tryParse(body['checkoutUrl']?.toString() ?? '');
    if (checkout == null || checkout.scheme != 'https' ||
        checkout.host != 'checkout.onvopay.com' ||
        !checkout.path.startsWith('/pay/') ||
        checkout.userInfo.isNotEmpty) {
      throw const OnvoDonationCheckoutException('ONVO devolvió un enlace de checkout no confiable.');
    }

    return OnvoDonationCheckoutResult(
      donationId: body['donationId'].toString(),
      checkoutUrl: checkout,
      mode: 'test',
      status: 'pending',
    );
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}

class OnvoDonationCheckoutButton extends StatefulWidget {
  const OnvoDonationCheckoutButton({
    super.key,
    required this.uid,
    required this.livestreamId,
    this.apiBaseUrl = kOnvoDonationCheckoutApiBaseUrl,
    this.idTokenProvider,
  });

  final String uid;
  final String livestreamId;
  final String apiBaseUrl;
  final Future<String?> Function()? idTokenProvider;

  @override
  State<OnvoDonationCheckoutButton> createState() => _OnvoDonationCheckoutButtonState();
}

class _OnvoDonationCheckoutButtonState extends State<OnvoDonationCheckoutButton> {
  late final OnvoDonationCheckoutClient _api;
  bool _busy = false;
  String? _error;
  Uri? _checkoutUrl;

  @override
  void initState() {
    super.initState();
    _api = OnvoDonationCheckoutClient(
      apiBaseUrl: widget.apiBaseUrl,
      idTokenProvider: widget.idTokenProvider ?? () async {
        final currentUser = FirebaseAuth.instance.currentUser;
        return currentUser == null ? null : await currentUser.getIdToken();
      },
    );
  }

  Future<void> _create() async {
    final user = FirebaseAuth.instance.currentUser;
    if (widget.idTokenProvider == null && user?.uid != widget.uid) {
      setState(() => _error = 'La sesión cambió. Inicia sesión de nuevo.');
      return;
    }
    final amountController = TextEditingController(text: '5.00');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Donación de prueba'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Modo TEST · USD. Crear el enlace no realiza un pago.'),
            const SizedBox(height: 12),
            TextField(
              controller: amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Monto en USD',
                prefixText: r'$ ',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            const Text('Después podrás abrir el checkout. No pulses el botón de pagar.'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Crear checkout TEST'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      amountController.dispose();
      return;
    }
    final parsed = double.tryParse(amountController.text.trim().replaceAll(',', '.'));
    amountController.dispose();
    if (parsed == null || !parsed.isFinite || parsed < 1 || parsed > 10000) {
      setState(() => _error = 'El monto debe estar entre 1.00 y 10,000.00 USD.');
      return;
    }

    setState(() { _busy = true; _error = null; _checkoutUrl = null; });
    try {
      final result = await _api.createCheckout(
        amountMinor: (parsed * 100).round(),
        currency: 'USD',
        livestreamId: widget.livestreamId,
      );
      if (mounted) setState(() => _checkoutUrl = result.checkoutUrl);
    } on OnvoDonationCheckoutException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo conectar con ONVO TEST. No se ha realizado ningún pago.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openCheckout() async {
    final url = _checkoutUrl;
    if (url == null) return;
    if (!await launchUrl(url, mode: LaunchMode.externalApplication) && mounted) {
      setState(() => _error = 'No se pudo abrir el checkout de ONVO.');
    }
  }

  @override
  void dispose() {
    _api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.volunteer_activism_outlined),
            title: Text('Apoyar al anfitrión'),
            subtitle: Text('Checkout ONVO en modo TEST. Crear el enlace no cobra.'),
          ),
          if (_checkoutUrl == null)
            FilledButton.icon(
              key: const ValueKey('onvo-create-test-checkout'),
              onPressed: _busy ? null : _create,
              icon: _busy
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.science_outlined),
              label: Text(_busy ? 'Creando checkout TEST…' : 'Crear checkout TEST'),
            )
          else ...[
            const Text('Checkout TEST creado · pendiente · sin pago realizado.'),
            OutlinedButton.icon(
              key: const ValueKey('onvo-open-test-checkout'),
              onPressed: _openCheckout,
              icon: const Icon(Icons.open_in_new),
              label: const Text('Abrir checkout TEST'),
            ),
            TextButton(
              onPressed: () => setState(() => _checkoutUrl = null),
              child: const Text('Cerrar enlace'),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ],
      ),
    ),
  );
}
).hasMatch(livestreamId)) {
      throw const OnvoDonationCheckoutException('Revisa el monto o el directo seleccionado.');
    }
    final base = Uri.tryParse(apiBaseUrl.trim());
    if (base == null || base.scheme != 'https' || base.host.isEmpty ||
        base.userInfo.isNotEmpty) {
      throw const OnvoDonationCheckoutException('El servicio de donaciones TEST no está configurado.');
    }
    final token = await idTokenProvider();
    if (token == null || token.isEmpty) {
      throw const OnvoDonationCheckoutException('Inicia sesión para crear el checkout de prueba.');
    }

    final response = await _client.post(
      base.resolve('/v1/donations/checkout'),
      headers: {
        'accept': 'application/json',
        'content-type': 'application/json',
        'authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'amountMinor': amountMinor,
        'currency': currency,
        'livestreamId': livestreamId,
        'idempotencyKey': _idempotencyKeyProvider(),
      }),
    ).timeout(const Duration(seconds: 20));

    Map<String, dynamic> body;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) throw const FormatException();
      body = decoded;
    } catch (_) {
      throw const OnvoDonationCheckoutException('El servicio de donaciones devolvió una respuesta no válida.');
    }

    if (response.statusCode == 409 &&
        body['error'] == 'host_marketplace_account_not_configured') {
      throw const OnvoDonationCheckoutException(
        'Este anfitrión todavía no tiene una cuenta Marketplace TEST activa. No se creó ningún checkout.',
      );
    }
    if (response.statusCode != 201 || body['mode'] != 'test' ||
        body['status'] != 'pending' ||
        body['donationId'] is! String ||
        body['donationId'].toString().isEmpty) {
      throw const OnvoDonationCheckoutException(
        'No se pudo crear el checkout TEST. No se ha realizado ningún pago.',
      );
    }

    final checkout = Uri.tryParse(body['checkoutUrl']?.toString() ?? '');
    if (checkout == null || checkout.scheme != 'https' ||
        checkout.host != 'checkout.onvopay.com' ||
        !checkout.path.startsWith('/pay/') ||
        checkout.userInfo.isNotEmpty) {
      throw const OnvoDonationCheckoutException('ONVO devolvió un enlace de checkout no confiable.');
    }

    return OnvoDonationCheckoutResult(
      donationId: body['donationId'].toString(),
      checkoutUrl: checkout,
      mode: 'test',
      status: 'pending',
    );
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}

class OnvoDonationCheckoutButton extends StatefulWidget {
  const OnvoDonationCheckoutButton({
    super.key,
    required this.uid,
    required this.livestreamId,
    this.apiBaseUrl = kOnvoDonationCheckoutApiBaseUrl,
    this.idTokenProvider,
  });

  final String uid;
  final String livestreamId;
  final String apiBaseUrl;
  final Future<String?> Function()? idTokenProvider;

  @override
  State<OnvoDonationCheckoutButton> createState() => _OnvoDonationCheckoutButtonState();
}

class _OnvoDonationCheckoutButtonState extends State<OnvoDonationCheckoutButton> {
  late final OnvoDonationCheckoutClient _api;
  bool _busy = false;
  String? _error;
  Uri? _checkoutUrl;

  @override
  void initState() {
    super.initState();
    _api = OnvoDonationCheckoutClient(
      apiBaseUrl: widget.apiBaseUrl,
      idTokenProvider: widget.idTokenProvider ?? () async {
        final currentUser = FirebaseAuth.instance.currentUser;
        return currentUser == null ? null : await currentUser.getIdToken();
      },
    );
  }

  Future<void> _create() async {
    final user = FirebaseAuth.instance.currentUser;
    if (widget.idTokenProvider == null && user?.uid != widget.uid) {
      setState(() => _error = 'La sesión cambió. Inicia sesión de nuevo.');
      return;
    }
    final amountController = TextEditingController(text: '5.00');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Donación de prueba'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Modo TEST · USD. Crear el enlace no realiza un pago.'),
            const SizedBox(height: 12),
            TextField(
              controller: amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Monto en USD',
                prefixText: r'$ ',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            const Text('Después podrás abrir el checkout. No pulses el botón de pagar.'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Crear checkout TEST'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      amountController.dispose();
      return;
    }
    final parsed = double.tryParse(amountController.text.trim().replaceAll(',', '.'));
    amountController.dispose();
    if (parsed == null || !parsed.isFinite || parsed < 1 || parsed > 10000) {
      setState(() => _error = 'El monto debe estar entre 1.00 y 10,000.00 USD.');
      return;
    }

    setState(() { _busy = true; _error = null; _checkoutUrl = null; });
    try {
      final result = await _api.createCheckout(
        amountMinor: (parsed * 100).round(),
        currency: 'USD',
        livestreamId: widget.livestreamId,
      );
      if (mounted) setState(() => _checkoutUrl = result.checkoutUrl);
    } on OnvoDonationCheckoutException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo conectar con ONVO TEST. No se ha realizado ningún pago.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openCheckout() async {
    final url = _checkoutUrl;
    if (url == null) return;
    if (!await launchUrl(url, mode: LaunchMode.externalApplication) && mounted) {
      setState(() => _error = 'No se pudo abrir el checkout de ONVO.');
    }
  }

  @override
  void dispose() {
    _api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.volunteer_activism_outlined),
            title: Text('Apoyar al anfitrión'),
            subtitle: Text('Checkout ONVO en modo TEST. Crear el enlace no cobra.'),
          ),
          if (_checkoutUrl == null)
            FilledButton.icon(
              key: const ValueKey('onvo-create-test-checkout'),
              onPressed: _busy ? null : _create,
              icon: _busy
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.science_outlined),
              label: Text(_busy ? 'Creando checkout TEST…' : 'Crear checkout TEST'),
            )
          else ...[
            const Text('Checkout TEST creado · pendiente · sin pago realizado.'),
            OutlinedButton.icon(
              key: const ValueKey('onvo-open-test-checkout'),
              onPressed: _openCheckout,
              icon: const Icon(Icons.open_in_new),
              label: const Text('Abrir checkout TEST'),
            ),
            TextButton(
              onPressed: () => setState(() => _checkoutUrl = null),
              child: const Text('Cerrar enlace'),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ],
      ),
    ),
  );
}
