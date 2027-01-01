import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:stream_agents_voice/stream_agents_voice.dart';

import '../chat/omnistudio_stream_agents_client.dart';

/// Sara voice experience. Microphone permission is requested only on Android.
class SaraAgentChatVoiceScreen extends StatefulWidget {
  const SaraAgentChatVoiceScreen({super.key, required this.client, this.sessionId});
  final OmniStudioStreamAgentsClient client;
  final String? sessionId;

  @override
  State<SaraAgentChatVoiceScreen> createState() =>
      _SaraAgentChatVoiceScreenState();
}

class _SaraAgentChatVoiceScreenState extends State<SaraAgentChatVoiceScreen> {
  late final AgentSessionController _session = AgentSessionController(
    agents: widget.client.agents,
    agent: 'sara',
    sessionId: widget.sessionId,
    closeOnDispose: widget.sessionId == null,
  );

  Future<bool> _requestMicrophone() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    return (await Permission.microphone.request()).isGranted;
  }

  void _openVoice() {
    unawaited(
      Navigator.of(context)
          .push<void>(MaterialPageRoute(
            builder: (context) => Scaffold(
              body: VoiceView(
                voice: _session.voice,
                visual: VoiceVisual.glow,
                autoStart: true,
                onRequestPermission: _requestMicrophone,
                onClose: () => Navigator.pop(context),
              ),
            ),
          ))
          .whenComplete(_session.voice.leave),
    );
  }

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Sara · Voz')),
        body: AgentSessionView(
          controller: _session,
          onVoicePressed: _openVoice,
        ),
      );
}
