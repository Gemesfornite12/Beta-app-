import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/auth_gateway.dart';

class AiAgentException implements Exception {
  const AiAgentException(this.message);
  final String message;

  @override
  String toString() => message;
}

class AiAgentReply {
  const AiAgentReply({required this.answer, this.approvalRequired = false});
  final String answer;
  final bool approvalRequired;
}

/// Client for the authenticated Cloudflare AI Agent endpoint.
/// Firebase ID tokens are obtained just-in-time and are never persisted.
class AiAgentRepository {
  AiAgentRepository({
    required AuthGateway authGateway,
    http.Client? client,
    this.endpoint = 'https://ai-agent-ultimate-preview.gonzalez24029.workers.dev/v1/chat',
  })  : _authGateway = authGateway,
        _client = client ?? http.Client();

  final AuthGateway _authGateway;
  final http.Client _client;
  final String endpoint;

  Future<AiAgentReply> sendMessage(String prompt) async {
    final normalizedPrompt = prompt.trim();
    if (normalizedPrompt.isEmpty) {
      throw const AiAgentException('Escribe un mensaje antes de enviarlo.');
    }
    if (normalizedPrompt.length > 20000) {
      throw const AiAgentException('El mensaje supera el límite permitido.');
    }

    final idToken = await _authGateway.getIdToken();
    if (idToken == null || idToken.isEmpty) {
      throw const AiAgentException('Tu sesión expiró. Inicia sesión nuevamente.');
    }

    late final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse(endpoint),
            headers: {
              'content-type': 'application/json',
              'authorization': 'Bearer $idToken',
            },
            body: jsonEncode({'prompt': normalizedPrompt}),
          )
          .timeout(const Duration(seconds: 60));
    } on Exception {
      throw const AiAgentException('No se pudo conectar con Sara IA. Revisa tu conexión.');
    }

    Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(response.body);
      data = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } on FormatException {
      throw const AiAgentException('El servidor devolvió una respuesta no válida.');
    }

    if (response.statusCode == 202 && data['status'] == 'approval_required') {
      return const AiAgentReply(
        answer: 'Esta solicitud requiere autorización explícita antes de continuar.',
        approvalRequired: true,
      );
    }
    if (response.statusCode == 401) {
      throw const AiAgentException('La sesión no fue aceptada. Vuelve a iniciar sesión.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw const AiAgentException('Sara IA no pudo completar la solicitud. Inténtalo más tarde.');
    }

    final answer = data['answer'];
    if (answer is! String || answer.trim().isEmpty) {
      throw const AiAgentException('Sara IA devolvió una respuesta vacía.');
    }
    return AiAgentReply(answer: answer.trim());
  }

  void close() => _client.close();
}
