import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:metered_realtime/metered_realtime.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract interface class PrivateChatPrivacyPreferences {
  Future<bool> protectIpInCalls(String uid, String chatId);
  Future<void> setProtectIpInCalls(String uid, String chatId, bool enabled);
}

class SharedPreferencesPrivateChatPrivacyPreferences
    implements PrivateChatPrivacyPreferences {
  static String _key(String uid, String chatId) =>
      'private_chat_privacy.ip_relay.v1.$uid.$chatId';

  @override
  Future<bool> protectIpInCalls(String uid, String chatId) async =>
      (await SharedPreferences.getInstance()).getBool(_key(uid, chatId)) ?? false;

  @override
  Future<void> setProtectIpInCalls(
    String uid,
    String chatId,
    bool enabled,
  ) async {
    final saved = await (await SharedPreferences.getInstance())
        .setBool(_key(uid, chatId), enabled);
    if (!saved) throw StateError('No se pudo guardar la preferencia de privacidad.');
  }
}

Map<String, dynamic> privateCallRtcConfiguration(
  Map<String, dynamic> configuration, {
  required bool protectIp,
  void Function()? onMissingTurn,
}) {
  final config = Map<String, dynamic>.from(configuration);
  if (!protectIp) return config;

  final servers = config['iceServers'];
  final hasTurn = servers is List && servers.any(_containsTurnUrl);
  if (!hasTurn) {
    onMissingTurn?.call();
    throw StateError(
      'Metered no entregó TURN. La llamada se canceló para no exponer tu IP.',
    );
  }
  // This excludes host and server-reflexive candidates. If relay is missing or
  // unavailable, media cannot connect directly and reveal either participant's IP.
  config['iceTransportPolicy'] = 'relay';
  return config;
}

Future<RtcPeerConnectionLike> createPrivateCallPeerConnection(
  Map<String, dynamic> configuration, {
  required bool protectIp,
  void Function()? onMissingTurn,
}) => flutterWebrtcFactory(
      privateCallRtcConfiguration(
        configuration,
        protectIp: protectIp,
        onMissingTurn: onMissingTurn,
      ));

bool _containsTurnUrl(Object? server) {
  if (server is! Map) return false;
  final urls = server['urls'];
  if (urls is String) return _isTurnUrl(urls);
  if (urls is List) return urls.any((url) => url is String && _isTurnUrl(url));
  return false;
}

bool _isTurnUrl(String url) =>
    url.toLowerCase().startsWith('turn:') ||
    url.toLowerCase().startsWith('turns:');
