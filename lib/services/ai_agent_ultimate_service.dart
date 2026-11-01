import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

class AiAgentUltimateService {
  static const String endpoint =
      'https://ai-agent-ultimate-preview.gonzalez24029.workers.dev/v1/chat';

  Future<String> sendMessage(String prompt) async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      throw Exception('Debes iniciar sesión en OmniStudio.');
    }

    final idToken = await user.getIdToken(true);

    if (idToken == null || idToken.isEmpty) {
      throw Exception('No se pudo obtener la autenticación Firebase.');
    }

    final response = await http.post(
      Uri.parse(endpoint),
      headers: {
        'Authorization': 'Bearer $idToken',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'prompt': prompt}),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 401) {
      throw Exception('Firebase rechazó la autenticación.');
    }

    if (response.statusCode == 202) {
      return 'Se requiere autorización para esta acción. '
          'No se ejecutó ninguna acción.';
    }

    if (response.statusCode != 200) {
      throw Exception('Error del agente: ${response.statusCode}');
    }

    return data['answer']?.toString() ??
        'El agente no devolvió una respuesta.';
  }
}
