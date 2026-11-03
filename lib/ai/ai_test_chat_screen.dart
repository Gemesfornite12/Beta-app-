import 'package:flutter/material.dart';

import '../auth/auth_gateway.dart';
import '../services/ai_agent_ultimate_service.dart';
import '../services/sara_conversation_repository.dart';
import '../services/sara_task_service.dart';
import 'ai_chat_screen.dart';

/// Independent test chat. It shares Firebase authentication, but all Worker
/// requests, local conversation IDs, and history conversation IDs are isolated
/// from the production Sara IA module.
class AiTestChatScreen extends StatefulWidget {
  const AiTestChatScreen({super.key, required this.authGateway});

  final AuthGateway authGateway;

  @override
  State<AiTestChatScreen> createState() => _AiTestChatScreenState();
}

class _AiTestChatScreenState extends State<AiTestChatScreen> {
  late final AiAgentUltimateService _agent;
  late final SaraTaskService _tasks;
  SaraConversationStore? _history;

  static const String _stagingBaseUrl =
      'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';
  static const String _stagingChatEndpoint = '$_stagingBaseUrl/v1/chat';

  @override
  void initState() {
    super.initState();
    _agent = AiAgentUltimateService(
      authGateway: widget.authGateway,
      endpoint: _stagingChatEndpoint,
      conversationKeyPrefix: 'ai_agent_sara_staging_conversation_',
    );
    _tasks = SaraTaskService(
      authGateway: widget.authGateway,
      baseUrl: _stagingBaseUrl,
    );

    final uid = widget.authGateway.currentUser?.uid;
    if (uid != null && uid.isNotEmpty) {
      _history = SaraConversationRepository(
        uid: uid,
        conversationIdPrefix: 'ai_test_',
      );
    }
  }

  @override
  void dispose() {
    _agent.close();
    _tasks.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AiChatScreen(
        authGateway: widget.authGateway,
        agent: _agent,
        historyStore: _history,
        taskService: _tasks,
        assistantName: 'AI Pruebas · Sara Staging',
        useConversationScopedWorkerFallback: true,
        connectionDescription:
            'Entorno de pruebas independiente. Las solicitudes se envían al Worker Sara Staging y el historial usa conversaciones separadas.',
      );
}
