import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_instabox_desktop_screen.dart';

void main() {
  test('InstaBox Live View is Staging-only', () {
    expect(
      SaraInstaBoxDesktopScreen.stagingApiBaseUrl,
      'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
    );
  });
}
