import 'package:flutter/material.dart';
import 'package:stream_chat_flutter/stream_chat_flutter.dart';

import 'omnistudio_chat_channels_screen.dart';
import 'stream_chat_bridge.dart';

/// Stream-first chat experience; Firebase chat remains available as fallback.
class OmniStudioChatHomeScreen extends StatefulWidget {
  const OmniStudioChatHomeScreen({
    super.key,
    required this.uid,
    required this.displayName,
    required this.legacyScreenBuilder,
  });

  final String uid;
  final String displayName;
  final WidgetBuilder legacyScreenBuilder;

  @override
  State<OmniStudioChatHomeScreen> createState() => _OmniStudioChatHomeScreenState();
}

class _OmniStudioChatHomeScreenState extends State<OmniStudioChatHomeScreen> {
  Object? _error;
  bool _loading = true;
  StreamChatClient? _client;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  Future<void> _connect() async {
    setState(() { _loading = true; _error = null; });
    try {
      final client = await StreamChatBridge.instance.connect(
        uid: widget.uid,
        displayName: widget.displayName,
      );
      if (!mounted) return;
      setState(() { _client = client; _loading = false; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _error = error; _loading = false; });
    }
  }

  void _openLegacy() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: widget.legacyScreenBuilder),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Chat')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final client = _client;
    if (_error != null || client == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Chat')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off_outlined, size: 40),
                const SizedBox(height: 12),
                const Text('No se pudo conectar con Stream Chat.', textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text(_error?.toString() ?? 'Conexión no disponible.', textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton.icon(onPressed: _connect, icon: const Icon(Icons.refresh), label: const Text('Reintentar Stream')),
                const SizedBox(height: 8),
                OutlinedButton(onPressed: _openLegacy, child: const Text('Abrir chat anterior (Firebase)')),
              ],
            ),
          ),
        ),
      );
    }
    return OmniStudioChatChannelsScreen(client: client, onOpenLegacy: _openLegacy);
  }
}
