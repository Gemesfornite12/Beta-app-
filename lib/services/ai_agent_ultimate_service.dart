import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/auth_gateway.dart';

/// Envía mensajes autenticados al Worker de producción AI Agent Ultimate.
/// El ID token se solicita bajo demanda y no se registra ni persiste.
class AiAgentUltimateService {
  AiAgentUltimateService({
    required AuthGateway authGateway,
    http.Client? client,
  })  : _authGateway = authGateway,
        _client = client ?? http.Client(),
        _ownsClient = client == null;

  static const String endpoint =
      'https://ai-agent-ultimate.gonzalez24029.workers.dev/v1/chat';

  final AuthGateway _authGateway;
  final http.Client _client;
  final bool _ownsClient;

  Future<String> sendMessage(String prompt) async {
    final normalizedPrompt = prompt.trim();
    if (normalizedPrompt.isEmpty) {
      throw ArgumentError.value(prompt, 'prompt', 'El mensaje está vacío.');
    }

    final idToken = await _authGateway.getIdToken();
    if (idToken == null || idToken.isEmpty) {
      throw StateError('Inicia sesión en OmniStudio para conversar.');
    }

    final response = await _client
        .post(
          Uri.parse(endpoint),
          headers: {
            'Authorization': 'Bearer $idToken',
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode({'prompt': normalizedPrompt}),
        )
        .timeout(const Duration(seconds: 45));

    Map<String, dynamic> data = {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) data = decoded;
    } on FormatException {
      // Keep provider response details and credentials out of UI errors.
    }

    if (response.statusCode == 202) {
      return 'Esta solicitud requiere autorización. No se ejecutó ninguna acción.';
    }
    if (response.statusCode == 401) {
      throw StateError('Firebase rechazó la sesión. Vuelve a iniciar sesión.');
    }
    if (response.statusCode != 200) {
      throw StateError(
        'AI Agent Ultimate no pudo responder (${response.statusCode}).',
      );
    }

    final answer = data['answer'];
    if (answer is String && answer.trim().isNotEmpty) return answer.trim();
    throw StateError('AI Agent Ultimate no devolvió una respuesta válida.');
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}
