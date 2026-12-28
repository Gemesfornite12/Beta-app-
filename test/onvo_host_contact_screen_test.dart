import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/social/onvo_host_contact_screen.dart';

void main() {
  test('defaults to the deployed isolated ONVO Staging Worker', () {
    expect(kOnvoDonationsApiBaseUrl, 'https://onvo-donations-staging.gonzalez24029.workers.dev');
  });

  group('isValidOnvoHostContactEmail', () {
    test('accepts a normal contact email', () {
      expect(isValidOnvoHostContactEmail('host@example.com'), isTrue);
    });
    test('trims surrounding whitespace', () {
      expect(isValidOnvoHostContactEmail('  host@example.com  '), isTrue);
    });
    test('rejects missing domain and whitespace', () {
      expect(isValidOnvoHostContactEmail('host@'), isFalse);
      expect(isValidOnvoHostContactEmail('host @example.com'), isFalse);
    });
    test('rejects an email longer than the maximum', () {
      final email = '${List.filled(245, 'a').join()}@example.com';
      expect(isValidOnvoHostContactEmail(email), isFalse);
    });
  });
  group('isValidOnvoHostBusinessName', () {
    test('accepts a trimmed business name within ONVO 50-character limit', () {
      expect(isValidOnvoHostBusinessName('  Omni Host  '), isTrue);
      expect(isValidOnvoHostBusinessName(List.filled(50, 'A').join()), isTrue);
    });
    test('rejects empty and over-50-character business names', () {
      expect(isValidOnvoHostBusinessName('   '), isFalse);
      expect(isValidOnvoHostBusinessName(List.filled(51, 'A').join()), isFalse);
    });
  });
}
