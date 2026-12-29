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

  testWidgets('keeps ONVO host onboarding gated by the build configuration', (tester) async {
    final client = MockClient((http.Request request) async {
      fail('No request should be sent while onboarding prerequisites are incomplete.');
    });
    await tester.pumpWidget(MaterialApp(
      home: OnvoHostContactScreen(
        uid: 'host_1',
        apiBaseUrl: 'https://staging.example',
        client: client,
        idTokenProvider: () async => 'firebase-token',
      ),
    ));

    // The feature flag is a compile-time build setting. CI may exercise either
    // setting, so assert the matching UI rather than assuming the runner's flag.
    final disabledMessage = find.byKey(const ValueKey('onvo-host-onboarding-disabled'));
    if (kOnvoHostOnboardingUiEnabled) {
      expect(disabledMessage, findsNothing);
    } else {
      // ListView lazily builds children; scroll the gate into the test viewport.
      await tester.scrollUntilVisible(
        disabledMessage,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(disabledMessage, findsOneWidget);
    }

    final startButton = find.byKey(const ValueKey('onvo-host-onboarding-start'));
    await tester.scrollUntilVisible(
      startButton,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    final button = tester.widget<FilledButton>(startButton);
    // No contact is saved and no consent is given in this test; never launch
    // onboarding as a side effect of rendering the screen.
    expect(button.onPressed, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    client.close();
  });
}
