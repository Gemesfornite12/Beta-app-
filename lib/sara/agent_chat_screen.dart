import 'package:flutter/material.dart';
import 'package:stream_agents_ui/stream_agents_ui.dart';

import '../chat/omnistudio_stream_agents_client.dart';

/// Sara Agent conversation with streaming Markdown and tool activity.
class SaraAgentChatScreen extends StatefulWidget {
  const SaraAgentChatScreen({super.key, required this.client, this.sessionId});
  final OmniStudioStreamAgentsClient client;
  final String? sessionId;

  @override
  State<SaraAgentChatScreen> createState() => _SaraAgentChatScreenState();
}

class _SaraAgentChatScreenState extends State<SaraAgentChatScreen> {
  late final AgentSessionController _session = AgentSessionController(
    agents: widget.client.agents,
    agent: 'sara',
    sessionId: widget.sessionId,
    closeOnDispose: widget.sessionId == null,
  );

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Sara · Stream Agents')),
        body: AgentSessionView(
          controller: _session,
          suggestions: const [
            '¿Qué puedes hacer en OmniStudio?',
            'Ayúdame a revisar una función de la aplicación.',
          ],
        ),
      );
}
