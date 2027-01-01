import 'package:flutter_test/flutter_test.dart';

import '../lib/chat/omnistudio_stream_agents_client.dart';

void main() {
  group('OmniStudioStreamAgentsClient contract', () {
    test('rejects an empty Firebase identity before network access', () async {
      final client = OmniStudioStreamAgentsClient();
      await expectLater(
        client.connect(firebaseUid: '  '),
        throwsA(isA<StateError>()),
      );
      client.dispose();
    });
  });
}
