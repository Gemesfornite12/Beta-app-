import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/social/onvo_donations_client.dart';

void main() {
  group('parseOnvoDonationAmountMinor', () {
    test('parses whole CRC and USD amounts into minor units', () {
      expect(parseOnvoDonationAmountMinor('1500', 'CRC'), 150000);
      expect(parseOnvoDonationAmountMinor('12.50', 'USD'), 1250);
    });

    test('accepts comma decimal separator and trims whitespace', () {
      expect(parseOnvoDonationAmountMinor(' 12,50 ', 'USD'), 1250);
    });

    test('rejects invalid, zero, too precise and out-of-range amounts', () {
      expect(parseOnvoDonationAmountMinor('0', 'USD'), isNull);
      expect(parseOnvoDonationAmountMinor('-5', 'USD'), isNull);
      expect(parseOnvoDonationAmountMinor('1.999', 'USD'), isNull);
      expect(parseOnvoDonationAmountMinor('abc', 'CRC'), isNull);
      expect(parseOnvoDonationAmountMinor('10001', 'CRC'), isNull);
    });
  });

  group('isAllowedOnvoCheckoutUrl', () {
    test('allows only ONVO hosted HTTPS checkout links', () {
      expect(isAllowedOnvoCheckoutUrl('https://checkout.onvopay.com/pay/abc'), isTrue);
      expect(isAllowedOnvoCheckoutUrl('http://checkout.onvopay.com/pay/abc'), isFalse);
      expect(isAllowedOnvoCheckoutUrl('https://evil.example/pay/abc'), isFalse);
      expect(isAllowedOnvoCheckoutUrl('https://checkout.onvopay.com.evil.example/pay/abc'), isFalse);
      expect(isAllowedOnvoCheckoutUrl('javascript:alert(1)'), isFalse);
    });
  });

  group('ONVO host onboarding', () {
    test('allows only the hosted ONVO account onboarding URL', () {
      expect(
        isAllowedOnvoHostOnboardingUrl('https://onvopay.com/setup/account_onboarding_abc'),
        isTrue,
      );
      expect(isAllowedOnvoHostOnboardingUrl('http://onvopay.com/setup/account_onboarding_abc'), isFalse);
      expect(isAllowedOnvoHostOnboardingUrl('https://evil.example/setup/account_onboarding_abc'), isFalse);
      expect(isAllowedOnvoHostOnboardingUrl('https://onvopay.com.evil.example/setup/account_onboarding_abc'), isFalse);
      expect(isAllowedOnvoHostOnboardingUrl('https://onvopay.com/account/abc'), isFalse);
    });

    test('sends only Firebase auth to the host onboarding endpoint and validates TEST response', () async {
      final client = OnvoDonationsClient(
        apiBaseUrl: 'https://staging.example',
        client: MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/v1/marketplace/onboarding');
          expect(request.headers['authorization'], 'Bearer firebase-id-token');
          expect(request.body, isEmpty);
          return http.Response(jsonEncode({
            'mode': 'test',
            'status': 'pending_onboarding',
            'onboardingUrl': 'https://onvopay.com/setup/account_onboarding_abc',
          }), 200);
        }),
        idTokenProvider: () async => 'firebase-id-token',
      );

      final result = await client.startHostOnboarding();
      expect(result.mode, 'test');
      expect(result.status, 'pending_onboarding');
      expect(result.onboardingUrl, 'https://onvopay.com/setup/account_onboarding_abc');
      client.close();
    });

    test('rejects a provider response with an untrusted onboarding URL', () async {
      final client = OnvoDonationsClient(
        apiBaseUrl: 'https://staging.example',
        client: MockClient((request) async => http.Response(jsonEncode({
          'mode': 'test',
          'status': 'pending_onboarding',
          'onboardingUrl': 'https://evil.example/setup/account_onboarding_abc',
        }), 200)),
        idTokenProvider: () async => 'firebase-id-token',
      );

      await expectLater(client.startHostOnboarding(), throwsA(isA<OnvoApiException>()));
      client.close();
    });

    test('accepts active state without an onboarding URL', () async {
      final client = OnvoDonationsClient(
        apiBaseUrl: 'https://staging.example',
        client: MockClient((request) async => http.Response(jsonEncode({
          'mode': 'test',
          'status': 'active',
        }), 200)),
        idTokenProvider: () async => 'firebase-id-token',
      );

      final result = await client.startHostOnboarding();
      expect(result.status, 'active');
      expect(result.onboardingUrl, isNull);
      client.close();
    });
  });
}
