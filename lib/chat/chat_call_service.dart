import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

class ChatCallService {
  ChatCallService({
    required Future<String> Function() tokenProvider,
    http.Client? client,
    Uri? baseUri,
  })  : _tokenProvider = tokenProvider,
        _client = client ?? http.Client(),
        _baseUri = baseUri ?? Uri.parse(stagingApiBaseUrl) {
    if (_baseUri.scheme != 'https' ||
        _baseUri.host != 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev' ||
        _baseUri.port != 443 ||
        _baseUri.userInfo.isNotEmpty ||
        _baseUri.hasQuery ||
        _baseUri.hasFragment) {
      throw ArgumentError('Chat calls are restricted to the Staging API.');
    }
  }

  factory ChatCallService.forCurrentUser() => ChatCallService(
        tokenProvider: () async {
          final user = FirebaseAuth.instance.currentUser;
          if (user == null) throw StateError('Inicia sesión para usar llamadas.');
          final token = await user.getIdToken();
          if (token == null || token.isEmpty) throw StateError('No se pudo validar la sesión.');
          return token;
        },
      );

  static const stagingApiBaseUrl =
      'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';

  final Future<String> Function() _tokenProvider;
  final http.Client _client;
  final Uri _baseUri;

  Future<Map<String, dynamic>> _post(
    String action, [
    Map<String, dynamic> body = const {},
  ]) async {
    final token = await _tokenProvider();
    final response = await _client
        .post(
          _baseUri.replace(path: '/v1/chat-calls/$action'),
          headers: {
            'authorization': 'Bearer $token',
            'content-type': 'application/json',
            'accept': 'application/json',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 15));
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) throw StateError('Respuesta de llamadas no válida.');
    final data = Map<String, dynamic>.from(decoded);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ChatCallException(
        data['error'] is String ? data['error'] as String : 'call_request_failed',
        response.statusCode,
      );
    }
    return data;
  }

  Future<Map<String, dynamic>> create({
    required String chatId,
    required String callId,
    required String mode,
    List<String> inviteEmails = const [],
  }) =>
      _post('create', {
        'chatId': chatId,
        'callId': callId,
        'mode': mode,
        'inviteEmails': inviteEmails,
      });

  Future<Map<String, dynamic>> active(String chatId) =>
      _post('active', {'chatId': chatId});

  Future<List<Map<String, dynamic>>> invitations() async {
    final result = await _post('invitations');
    final calls = result['calls'];
    if (calls is! List) return const [];
    return calls.whereType<Map>().map((call) => Map<String, dynamic>.from(call)).toList(growable: false);
  }

  Future<Map<String, dynamic>> decline(String callId) =>
      _post('decline', {'callId': callId});

  Future<Map<String, dynamic>> join(String callId) =>
      _post('join', {'callId': callId});

  Future<Map<String, dynamic>> state(String callId) =>
      _post('state', {'callId': callId});

  Future<Map<String, String>> token(String callId) async {
    final result = await _post('token', {'callId': callId});
    final value = result['token'];
    final channel = result['channel'];
    if (value is! String || value.length < 80 || channel is! String || !channel.startsWith('staging/')) {
      throw StateError('Metered no devolvió credenciales válidas para la llamada.');
    }
    return {'token': value, 'channel': channel};
  }

  Future<Map<String, dynamic>> invite(String callId, String chatId, String email) =>
      _post('invite', {'callId': callId, 'chatId': chatId, 'email': email});

  Future<Map<String, dynamic>> remove(String callId, String email) =>
      _post('remove', {'callId': callId, 'email': email});

  Future<Map<String, dynamic>> setRole(
          String callId, String email, String role) =>
      _post('role', {'callId': callId, 'email': email, 'role': role});

  Future<Map<String, dynamic>> mute(
          String callId, String email, bool muted) =>
      _post('mute', {'callId': callId, 'email': email, 'muted': muted});

  Future<Map<String, dynamic>> transfer(String callId, String email) =>
      _post('transfer', {'callId': callId, 'email': email});

  Future<Map<String, dynamic>> end(String callId) =>
      _post('end', {'callId': callId});

  Future<Map<String, dynamic>> leave(String callId) =>
      _post('leave', {'callId': callId});
}

class ChatCallException implements Exception {
  const ChatCallException(this.code, this.statusCode);
  final String code;
  final int statusCode;

  @override
  String toString() => switch (code) {
        'owner_transfer_or_end_required' =>
          'Transfiere la propiedad o finaliza la llamada antes de salir.',
        'not_invited' => 'No tienes una invitación para esta llamada.',
        'call_not_active' => 'La llamada ya terminó.',
        'chat_membership_required' => 'No perteneces a esta conversación.',
        _ => 'No se pudo completar la operación ($code).',
      };
}
