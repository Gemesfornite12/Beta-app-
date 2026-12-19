import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:omnistudio_flutter_prototype/chat/private_chat_privacy.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('protect IP uses relay-only policy and preserves TURN transports', () {
    final config = privateCallRtcConfiguration({
      'iceServers': [
        {'urls': ['turn:global.relay.metered.ca:80', 'turns:global.relay.metered.ca:443'], 'username': 'u', 'credential': 'p'},
      ],
      'sdpSemantics': 'unified-plan',
    }, protectIp: true);

    expect(config['iceTransportPolicy'], 'relay');
    expect(config['sdpSemantics'], 'unified-plan');
    expect((config['iceServers'] as List).length, 1);
  });

  test('protect IP fails closed when TURN credentials are missing', () {
    expect(
      () => privateCallRtcConfiguration({
        'iceServers': [{'urls': 'stun:stun.example.test:3478'}],
      }, protectIp: true),
      throwsA(isA<StateError>().having(
        (error) => error.message,
        'message',
        contains('no entregó TURN'),
      )),
    );
  });

  test('unprotected setting preserves normal ICE defaults', () {
    final config = privateCallRtcConfiguration({
      'iceServers': [{'urls': 'stun:stun.example.test:3478'}],
    }, protectIp: false);
    expect(config.containsKey('iceTransportPolicy'), isFalse);
  });

  test('per-user per-chat setting persists and can be turned off', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = SharedPreferencesPrivateChatPrivacyPreferences();

    expect(await preferences.protectIpInCalls('uid-a', 'direct-a'), isFalse);
    await preferences.setProtectIpInCalls('uid-a', 'direct-a', true);
    expect(await preferences.protectIpInCalls('uid-a', 'direct-a'), isTrue);
    expect(await preferences.protectIpInCalls('uid-a', 'direct-b'), isFalse);
    expect(await preferences.protectIpInCalls('uid-b', 'direct-a'), isFalse);
    await preferences.setProtectIpInCalls('uid-a', 'direct-a', false);
    expect(await preferences.protectIpInCalls('uid-a', 'direct-a'), isFalse);
  });
}
