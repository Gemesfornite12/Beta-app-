import 'package:flutter_test/flutter_test.dart';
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
}
