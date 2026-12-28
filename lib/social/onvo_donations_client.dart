import 'dart:convert';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

const String kOnvoDonationsApiBaseUrl = String.fromEnvironment(
  'ONVO_DONATIONS_API_BASE_URL',
  defaultValue: 'https://onvo-donations-staging.gonzalez24029.workers.dev',
);
const bool kOnvoDonationsUiEnabled = bool.fromEnvironment('ONVO_DONATIONS_UI_ENABLED', defaultValue: false);
const bool kOnvoHostOnboardingUiEnabled = bool.fromEnvironment('ONVO_HOST_ONBOARDING_UI_ENABLED', defaultValue: false);

int? parseOnvoDonationAmountMinor(String input, String currency) {
  if (!const {'CRC', 'USD'}.contains(currency)) return null;
  final value = input.trim().replaceAll(',', '.');
  if (!RegExp(r'^\d{1,7}(?:\.\d{1,2})?$').hasMatch(value)) return null;
  final amount = double.tryParse(value);
  if (amount == null || !amount.isFinite) return null;
  final minor = (amount * 100).round();
  if (minor < 100 || minor > 1000000 || (minor / 100 - amount).abs() > 0.000001) return null;
  return minor;
}

bool isAllowedOnvoCheckoutUrl(String value) {
  final uri = Uri.tryParse(value);
  return uri != null && uri.scheme == 'https' && uri.host == 'checkout.onvopay.com' &&
      uri.userInfo.isEmpty && uri.path.startsWith('/pay/') && uri.path.length > 5;
}

bool isAllowedOnvoHostOnboardingUrl(String value) {
  final uri = Uri.tryParse(value);
  const prefix = '/setup/account_onboarding_';
  return uri != null && uri.scheme == 'https' && uri.host == 'onvopay.com' &&
      uri.userInfo.isEmpty && uri.path.startsWith(prefix) && uri.path.length > prefix.length;
}

bool isValidOnvoDonationId(String value) => RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(value);

class OnvoApiException implements Exception {
  const OnvoApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class OnvoCheckout {
  const OnvoCheckout({required this.donationId, required this.checkoutUrl});
  final String donationId;
  final String checkoutUrl;
}

class OnvoHostOnboarding {
  const OnvoHostOnboarding({required this.mode, required this.status, this.onboardingUrl});
  final String mode;
  final String status;
  final String? onboardingUrl;
  bool get isActive => status == 'active';
  bool get isAwaitingApproval => const {'pending', 'pending_onboarding', 'awaiting_approval'}.contains(status);
}

class OnvoDonationStatus {
  const OnvoDonationStatus({required this.status, required this.currency, required this.requestedAmountMinor, required this.settledAmountMinor});
  final String status;
  final String currency;
  final int requestedAmountMinor;
  final int? settledAmountMinor;
  bool get isConfirmed => status == 'succeeded' && settledAmountMinor != null;
}

class OnvoDonationsClient {
  OnvoDonationsClient({String apiBaseUrl = kOnvoDonationsApiBaseUrl, http.Client? client, Future<String?> Function()? idTokenProvider})
      : _apiBaseUrl = apiBaseUrl, _client = client ?? http.Client(),
        _idTokenProvider = idTokenProvider, _ownsClient = client == null;

  final String _apiBaseUrl;
  final http.Client _client;
  final Future<String?> Function()? _idTokenProvider;
  final bool _ownsClient;

  Uri _endpoint(String path) {
    final base = Uri.tryParse(_apiBaseUrl.trim());
    if (base == null || base.scheme != 'https' || base.host.isEmpty || base.userInfo.isNotEmpty) {
      throw const OnvoApiException('El servicio de donaciones no está configurado.');
    }
    return base.resolve(path);
  }

  Future<Map<String, String>> _headers() async {
    final token = _idTokenProvider != null ? await _idTokenProvider() : await FirebaseAuth.instance.currentUser?.getIdToken();
    if (token == null || token.isEmpty) throw const OnvoApiException('Inicia sesión para continuar.');
    return {'accept': 'application/json', 'content-type': 'application/json', 'authorization': 'Bearer $token'};
  }

  Future<Map<String, dynamic>> _decode(http.Response response) async {
    Map<String, dynamic>? body;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) body = decoded;
    } catch (_) { body = null; }
    if (response.statusCode < 200 || response.statusCode >= 300 || body == null) {
      final message = switch (body?['error']) {
        'host_marketplace_account_not_configured' || 'host_marketplace_account_not_active' => 'El anfitrión todavía no ha completado la activación de ONVO.',
        'livestream_open_amount_price_not_ready' => 'Las donaciones de este directo todavía no están preparadas.',
        'onvo_test_checkout_not_configured' || 'open_amount_pricing_not_enabled' || 'marketplace_onboarding_not_enabled' => 'Las donaciones aún no están habilitadas en Staging.',
        'livestream_host_unverified' => 'No se pudo verificar que este directo pertenezca al anfitrión.',
        'host_business_name_required' => 'Guarda primero el nombre comercial del anfitrión.',
        'host_marketplace_account_not_eligible' => 'ONVO todavía no ha aprobado la cuenta del anfitrión.',
        'host_onboarding_already_in_progress' => 'El registro de ONVO ya está en proceso. Consulta su estado más tarde.',
        'unauthorized' => 'Tu sesión expiró. Inicia sesión de nuevo.',
        'invalid_donation_request' => 'Revisa el monto y la moneda seleccionados.',
        _ => 'No se pudo completar la solicitud de donación. Inténtalo más tarde.',
      };
      throw OnvoApiException(message, statusCode: response.statusCode);
    }
    return body;
  }

  Future<OnvoHostOnboarding> startHostOnboarding() async {
    final response = await _client.post(_endpoint('/v1/marketplace/onboarding'), headers: await _headers())
        .timeout(const Duration(seconds: 20));
    final body = await _decode(response);
    final mode = body['mode'], status = body['status'], url = body['onboardingUrl'];
    if (mode != 'test' || status is! String ||
        !const {'active', 'pending', 'pending_onboarding', 'awaiting_approval'}.contains(status) ||
        (url != null && (url is! String || !isAllowedOnvoHostOnboardingUrl(url))) ||
        (status != 'active' && url is! String)) {
      throw const OnvoApiException('La respuesta de onboarding de ONVO no superó la validación de seguridad.');
    }
    return OnvoHostOnboarding(mode: mode as String, status: status, onboardingUrl: url as String?);
  }

  Future<void> createLivestreamPrice({required String livestreamId, required String currency}) async {
    if (!RegExp(r'^live-\d+-[a-z0-9]{6,12}$').hasMatch(livestreamId) || !const {'CRC', 'USD'}.contains(currency)) {
      throw const OnvoApiException('El directo o la moneda no son válidos.');
    }
    final response = await _client.post(_endpoint('/v1/marketplace/livestream-price'),
      headers: await _headers(), body: jsonEncode({'livestreamId': livestreamId, 'currency': currency}))
      .timeout(const Duration(seconds: 15));
    final body = await _decode(response);
    if (body['mode'] != 'test' || body['status'] != 'created') throw const OnvoApiException('ONVO todavía no confirmó la preparación de donaciones.');
  }

  Future<OnvoCheckout> createCheckout({required String livestreamId, required int amountMinor, required String currency, required String idempotencyKey}) async {
    if (!RegExp(r'^live-\d+-[a-z0-9]{6,12}$').hasMatch(livestreamId) || !const {'CRC', 'USD'}.contains(currency) ||
        amountMinor < 100 || amountMinor > 1000000 || !RegExp(r'^[A-Za-z0-9_-]{16,128}$').hasMatch(idempotencyKey)) {
      throw const OnvoApiException('El monto o los datos de la donación no son válidos.');
    }
    final response = await _client.post(_endpoint('/v1/donations/checkout'), headers: await _headers(),
      body: jsonEncode({'livestreamId': livestreamId, 'amountMinor': amountMinor, 'currency': currency, 'idempotencyKey': idempotencyKey}))
      .timeout(const Duration(seconds: 20));
    final body = await _decode(response);
    final donationId = body['donationId'], checkoutUrl = body['checkoutUrl'];
    if (body['mode'] != 'test' || body['status'] != 'pending' || donationId is! String ||
        !isValidOnvoDonationId(donationId) || checkoutUrl is! String || !isAllowedOnvoCheckoutUrl(checkoutUrl)) {
      throw const OnvoApiException('El enlace de Checkout no superó la validación de seguridad.');
    }
    return OnvoCheckout(donationId: donationId, checkoutUrl: checkoutUrl);
  }

  Future<OnvoDonationStatus> getDonationStatus(String donationId) async {
    if (!isValidOnvoDonationId(donationId)) throw const OnvoApiException('El identificador de donación no es válido.');
    final response = await _client.get(_endpoint('/v1/donations/$donationId'), headers: await _headers())
        .timeout(const Duration(seconds: 15));
    final body = await _decode(response);
    final currency = body['currency'], requested = body['requestedAmountMinor'], settled = body['settledAmountMinor'], status = body['status'];
    if (status is! String || !const {'pending', 'succeeded', 'failed', 'cancelled', 'unknown'}.contains(status) ||
        !const {'CRC', 'USD'}.contains(currency) || requested is! int || (settled != null && settled is! int)) {
      throw const OnvoApiException('El estado recibido no es válido.');
    }
    return OnvoDonationStatus(status: status, currency: currency as String, requestedAmountMinor: requested, settledAmountMinor: settled as int?);
  }

  String newIdempotencyKey() {
    final random = Random.secure();
    final suffix = List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
    return 'omni$suffix';
  }

  void close() { if (_ownsClient) _client.close(); }
}
