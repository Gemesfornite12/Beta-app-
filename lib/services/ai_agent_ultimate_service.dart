import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/auth_gateway.dart';

/// Sends chat prompts to the authenticated AI Agent Ultimate preview Worker.
class AiAgentUltimateService {
  AiAgentUltimateService({
    required AuthGateway authGateway,
    http.Client? client,
    this.endpoint = previewEndpoint,
  })  : _authGateway = authGateway,
        _client = client ?? http.Client(),
        _ownsClient = client == null;

  final AuthGateway _authGateway;
  final http.Client _client;
  final bool _ownsClient;
  static const String previewEndpoint =
      'https://ai-agent-ultimate-preview.gonzalez24029.workers.dev/v1/chat';

  final String endpoint;

  Future<String> sendMessage(String prompt) async {
    final normalizedPrompt = prompt.trim();
    if (normalizedPrompt.isEmpty) {
      throw Exception('Escribe un mensaje antes de enviarlo.');
    }

    final idToken = await _authGateway.getIdToken(forceRefresh: true);
    if (idToken == null || idToken.isEmpty) {
      throw Exception('Debes iniciar sesión en OmniStudio.');
    }

    final response = await _client
        .post(
          Uri.parse(endpoint),
          headers: {
            'Authorization': 'Bearer $idToken',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'prompt': normalizedPrompt}),
        )
        .timeout(const Duration(seconds: 60));

    if (response.statusCode == 401) {
      throw Exception('Firebase rechazó la autenticación.');
    }
    if (response.statusCode == 202) {
      return 'Se requiere autorización para esta acción. '
          'No se ejecutó ninguna acción.';
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Error del agente: ${response.statusCode}');
    }

    try {
      final data = jsonDecode(response.body);
      if (data is Map<String, dynamic> && data['answer'] is String) {
        final answer = (data['answer'] as String).trim();
        if (answer.isNotEmpty) return answer;
      }
    } on FormatException {
      throw Exception('El agente devolvió una respuesta no válida.');
    }
    return 'El agente no devolvió una respuesta.';
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}
