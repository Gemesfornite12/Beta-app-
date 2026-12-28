import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/social/onvo_donations_client.dart';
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

  testWidgets('keeps ONVO host onboarding disabled by default', (tester) async {
    final client = MockClient((http.Request request) async {
      fail('No request should be sent while the onboarding feature gate is off.');
    });
    await tester.pumpWidget(MaterialApp(
      home: OnvoHostContactScreen(
        uid: 'host_1',
        apiBaseUrl: 'https://staging.example',
        client: client,
        idTokenProvider: () async => 'firebase-token',
      ),
    ));

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('onvo-host-onboarding-disabled')),
      300,
      scrollable: find.byType(Scrollable),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('onvo-host-onboarding-disabled')), findsOneWidget);
    final button = tester.widget<FilledButton>(find.byKey(const ValueKey('onvo-host-onboarding-start')));
    expect(button.onPressed, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    client.close();
  });
}
