import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../chat/omnistudio_stream_agents_client.dart';
import '../chat/stream_chat_bridge.dart';
import '../chat/omnistudio_chat_channels_screen.dart';
import 'agent_chat_screen.dart';
import 'agent_chat_voice_screen.dart';
import 'sara_session_list_screen.dart';

/// Entry point for the Stream Agents features migrated into Sara.
class SaraStreamAgentsHubScreen extends StatefulWidget {
  const SaraStreamAgentsHubScreen({super.key});
  @override
  State<SaraStreamAgentsHubScreen> createState() =>
      _SaraStreamAgentsHubScreenState();
}

class _SaraStreamAgentsHubScreenState extends State<SaraStreamAgentsHubScreen> {
  late final OmniStudioStreamAgentsClient _agents =
      OmniStudioStreamAgentsClient();
  Object? _error;
  bool _loading = true;
  bool _chatReady = false;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  Future<void> _connect() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw StateError('Inicia sesión con Firebase.');
      await _agents.connect(firebaseUid: user.uid, displayName: user.displayName);
      // Keep OmniStudio's Stream Chat inbox connected independently.
      // stream_agents_ui 0.9.0 does not expose the useChat(client) injection
      // API, so Agent Sessions manage their own Stream Chat persistence.
      await StreamChatBridge.instance.connect(
        uid: user.uid,
        displayName: user.displayName ?? user.uid,
      );
      if (!mounted) return;
      setState(() {
        _chatReady = true;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  @override
  void dispose() {
    _agents.dispose();
    super.dispose();
  }

  void _open(Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Sara · Stream Agents')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Sara · Stream Agents')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off_outlined, size: 40),
                const SizedBox(height: 12),
                Text('No se pudo conectar: $_error', textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton(onPressed: _connect, child: const Text('Reintentar')),
              ],
            ),
          ),
        ),
      );
    }
    final client = _agents;
    return Scaffold(
      appBar: AppBar(title: const Text('Sara · Stream Agents')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.auto_awesome),
            title: const Text('Chat con Sara'),
            subtitle: const Text('Respuestas en streaming y actividad de herramientas'),
            onTap: () => _open(SaraAgentChatScreen(client: client)),
          ),
          ListTile(
            leading: const Icon(Icons.mic_none),
            title: const Text('Conversación por voz'),
            subtitle: const Text('Sesión de voz con permiso de micrófono'),
            onTap: () => _open(SaraAgentChatVoiceScreen(client: client)),
          ),
          ListTile(
            leading: const Icon(Icons.history),
            title: const Text('Historial de Sara'),
            subtitle: const Text('Buscar, fijar y abrir conversaciones'),
            onTap: () => _open(SaraSessionListScreen(
              client: client,
              onOpenSession: (id) => _open(SaraAgentChatScreen(
                client: client,
                sessionId: id,
              )),
              onNewSession: () => _open(SaraAgentChatScreen(client: client)),
            )),
          ),
          ListTile(
            leading: const Icon(Icons.forum_outlined),
            title: const Text('Bandeja de Stream Chat'),
            subtitle: const Text('Canales y mensajes de tu cuenta'),
            onTap: _chatReady
                ? () => _open(OmniStudioChatChannelsScreen(
                      client: StreamChatBridge.instance.client!,
                    ))
                : null,
          ),
        ],
      ),
    );
  }
}
