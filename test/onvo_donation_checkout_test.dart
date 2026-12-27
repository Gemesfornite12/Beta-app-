import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:omnistudio_flutter_prototype/social/onvo_donation_checkout.dart';

void main() {
  const callId = 'live-1760000000000-abc123';
  const checkoutUrl = 'https://checkout.onvopay.com/pay/test_session_123';

  test('creates a TEST checkout with Firebase auth and no client host identity', () async {
    Map<String, dynamic>? sent;
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/v1/donations/checkout');
      expect(request.headers['authorization'], 'Bearer firebase-id-token');
      sent = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response(jsonEncode({
        'mode': 'test',
        'status': 'pending',
        'donationId': 'donation_123',
        'checkoutUrl': checkoutUrl,
      }), 201, headers: {'content-type': 'application/json'});
    });
    final api = OnvoDonationCheckoutClient(
      client: client,
      apiBaseUrl: 'https://donations.example.workers.dev',
      idTokenProvider: () async => 'firebase-id-token',
      idempotencyKeyProvider: () => 'abcdefghijklmnop12345678',
    );

    final result = await api.createCheckout(
      amountMinor: 500,
      currency: 'USD',
      livestreamId: callId,
    );

    expect(result.mode, 'test');
    expect(result.status, 'pending');
    expect(result.checkoutUrl.toString(), checkoutUrl);
    expect(sent, containsPair('amountMinor', 500));
    expect(sent, containsPair('currency', 'USD'));
    expect(sent, containsPair('livestreamId', callId));
    expect(sent!.containsKey('idempotencyKey'), isTrue);
    expect(sent!.containsKey('hostUid'), isFalse);
    await client.close();
  });

  test('rejects an untrusted checkout URL even if the API returns TEST mode', () async {
    final client = MockClient((_) async => http.Response(jsonEncode({
      'mode': 'test',
      'status': 'pending',
      'donationId': 'donation_123',
      'checkoutUrl': 'https://attacker.example/pay',
    }), 201));
    final api = OnvoDonationCheckoutClient(
      client: client,
      apiBaseUrl: 'https://donations.example.workers.dev',
      idTokenProvider: () async => 'firebase-id-token',
      idempotencyKeyProvider: () => 'abcdefghijklmnop12345678',
    );

    await expectLater(
      api.createCheckout(amountMinor: 500, currency: 'USD', livestreamId: callId),
      throwsA(isA<OnvoDonationCheckoutException>()),
    );
    await client.close();
  });

  test('does not send a request without a Firebase ID token', () async {
    var requests = 0;
    final client = MockClient((_) async {
      requests++;
      return http.Response('{}', 500);
    });
    final api = OnvoDonationCheckoutClient(
      client: client,
      apiBaseUrl: 'https://donations.example.workers.dev',
      idTokenProvider: () async => null,
      idempotencyKeyProvider: () => 'abcdefghijklmnop12345678',
    );

    await expectLater(
      api.createCheckout(amountMinor: 500, currency: 'USD', livestreamId: callId),
      throwsA(isA<OnvoDonationCheckoutException>()),
    );
    expect(requests, 0);
    await client.close();
  });
}
