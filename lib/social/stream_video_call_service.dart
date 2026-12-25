import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../chat/stream_chat_session.dart';

const streamVideoStagingBase = 'https://video.stream-io-api.com';

class StreamLivestreamSession {
  const StreamLivestreamSession({
    required this.apiKey,
    required this.token,
    required this.userId,
    required this.callId,
    required this.rtmpAddress,
    this.hlsPlaylistUrl,
    required this.isLive,
  });

  final String apiKey;
  final String token;
  final String userId;
  final String callId;
  final String rtmpAddress;
  final String? hlsPlaylistUrl;
  final bool isLive;

  StreamLivestreamSession copyWith({
    String? hlsPlaylistUrl,
    bool? isLive,
  }) => StreamLivestreamSession(
    apiKey: apiKey,
    token: token,
    userId: userId,
    callId: callId,
    rtmpAddress: rtmpAddress,
    hlsPlaylistUrl: hlsPlaylistUrl ?? this.hlsPlaylistUrl,
    isLive: isLive ?? this.isLive,
  );
}

String newStreamCallId(DateTime now, int seed) {
  const alphabet = 'abcdefghijklmnopqrstuvwxyz0123456789';
  var state = seed & 0x7fffffff;
  final suffix = List.generate(12, (_) {
    state = (state * 1103515245 + 12345) & 0x7fffffff;
    return alphabet[state % alphabet.length];
  }).join();
  return 'live-${now.toUtc().millisecondsSinceEpoch}-$suffix';
}

Map<String, Object?> validateStreamRtmpBroadcast({
  required String apiKey,
  required String userToken,
  required String userId,
  required String callId,
  required String rtmpAddress,
}) {
  if (apiKey.trim().isEmpty || userToken.trim().isEmpty || userId.trim().isEmpty || callId.trim().isEmpty) {
    throw const FormatException('La sesión de livestream está incompleta.');
  }
  final uri = Uri.tryParse(rtmpAddress);
  if (uri == null || !{'rtmp', 'rtmps'}.contains(uri.scheme) || uri.host.isEmpty) {
    throw const FormatException('Stream no devolvió una dirección RTMP válida.');
  }
  return {
    'callId': callId,
    'server': rtmpAddress,
    'streamKey': '$apiKey/$userToken',
    'userId': userId,
  };
}

/// REST bridge for Stream Video. Uses only the short-lived user token returned
/// by Sara's Firebase-authenticated Staging token endpoint; never stores secret.
class StreamVideoCallService {
  StreamVideoCallService({
    required this.userId,
    StreamChatSessionService? sessions,
    http.Client? client,
  }) : _sessions = sessions ?? StreamChatSessionService(),
       _client = client ?? http.Client(),
       _ownsClient = client == null;

  final String userId;
  final StreamChatSessionService _sessions;
  final http.Client _client;
  final bool _ownsClient;
  StreamLivestreamSession? _current;

  Future<StreamLivestreamSession> create() async {
    final session = await _sessions.createSession(expectedUserId: userId);
    final id = newStreamCallId(DateTime.now().toUtc(), Random.secure().nextInt(0x7fffffff));
    final url = Uri.parse('$streamVideoStagingBase/api/v2/video/call/livestream/$id')
        .replace(queryParameters: {'api_key': session.apiKey});
    final response = await _client.post(
      url,
      headers: {
        'authorization': session.token,
        'content-type': 'application/json',
        'stream-auth-type': 'jwt',
      },
      body: jsonEncode({
        'data': {
          'created_by_id': userId,
          'members': [{'user_id': userId, 'role': 'host'}],
          'settings_override': {
            'backstage': {'enabled': true},
            'broadcasting': {'enabled': true, 'hls': {'enabled': true, 'auto_on': false}},
          },
        },
      }),
    ).timeout(const Duration(seconds: 30));
    final body = _decode(response);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(_apiError(body, 'No se pudo crear el livestream en Stream Video.'));
    }
    final data = body['call'];
    if (data is! Map) throw const FormatException('Stream no devolvió los datos del call.');
    final ingress = data['ingress'] is Map ? data['ingress'] as Map : const <Object?, Object?>{};
    final rtmp = ingress['rtmp'] is Map ? ingress['rtmp'] as Map : const <Object?, Object?>{};
    final sessionState = StreamLivestreamSession(
      apiKey: session.apiKey,
      token: session.token,
      userId: userId,
      callId: id,
      rtmpAddress: rtmp['address']?.toString() ?? '',
      isLive: false,
    );
    _current = sessionState;
    return sessionState;
  }

  Future<StreamLivestreamSession> goLive() async {
    final current = _current;
    if (current == null) throw StateError('Primero prepara el directo.');
    final url = Uri.parse(
      '$streamVideoStagingBase/api/v2/video/call/livestream/${current.callId}/go_live',
    )
        .replace(queryParameters: {'api_key': current.apiKey});
    final response = await _client.post(
      url,
      headers: {
        'authorization': current.token,
        'content-type': 'application/json',
        'stream-auth-type': 'jwt',
      },
      body: jsonEncode({'start_hls': true}),
    ).timeout(const Duration(seconds: 30));
    final body = _decode(response);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(_apiError(body, 'Stream Video no inició HLS. Revisa el rol host y start-broadcast-call.'));
    }
    final call = body['call'];
    final egress = call is Map && call['egress'] is Map ? call['egress'] as Map : const <Object?, Object?>{};
    final hls = egress['hls'] is Map ? egress['hls'] as Map : const <Object?, Object?>{};
    _current = current.copyWith(
      isLive: true,
      hlsPlaylistUrl: hls['playlist_url']?.toString(),
    );
    return _current!;
  }

  Future<void> stop() async {
    final current = _current;
    if (current == null) return;
    final url = Uri.parse(
      '$streamVideoStagingBase/api/v2/video/call/livestream/${current.callId}/stop_live',
    )
        .replace(queryParameters: {'api_key': current.apiKey});
    final response = await _client.post(
      url,
      headers: {
        'authorization': current.token,
        'content-type': 'application/json',
        'stream-auth-type': 'jwt',
      },
    ).timeout(const Duration(seconds: 30));
    final body = _decode(response);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(_apiError(body, 'Stream Video no pudo terminar el directo.'));
    }
    _current = null;
  }

  Map<String, Object?> _decode(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) return Map<String, Object?>.from(decoded);
    } on FormatException {
      // Return a safe generic error; response body may include sensitive details.
    }
    return const {};
  }

  String _apiError(Map<String, Object?> data, String fallback) {
    final error = data['message'] ?? data['error'];
    if (error is String && error.trim().isNotEmpty) {
      final clean = error.trim();
      final concise = clean.length > 180 ? clean.substring(0, 180) : clean;
      return '$fallback ($concise)';
    }
    return fallback;
  }

  Future<void> close() async {
    if (_ownsClient) _client.close();
    _sessions.close();
  }
}
