import 'dart:async';

import 'package:flutter/material.dart';
import 'package:stream_agents_ui/stream_agents_ui.dart';

import '../chat/omnistudio_stream_agents_client.dart';

/// Searchable Sara Agent session history with pin/unpin and pagination.
class SaraSessionListScreen extends StatefulWidget {
  const SaraSessionListScreen({
    super.key,
    required this.client,
    required this.onOpenSession,
    required this.onNewSession,
  });
  final OmniStudioStreamAgentsClient client;
  final ValueChanged<String> onOpenSession;
  final VoidCallback onNewSession;

  @override
  State<SaraSessionListScreen> createState() => _SaraSessionListScreenState();
}

class _SaraSessionListScreenState extends State<SaraSessionListScreen> {
  late final AIConversationListController _sessions =
      AIConversationListController(
    sessions: widget.client.agents.agent('sara').sessions,
    sort: const [SessionSort.pinned, SessionSort.lastMessageAt()],
    pageSize: 50,
  )..reload();

  @override
  void dispose() {
    _sessions.dispose();
    super.dispose();
  }

  Future<void> _togglePin(Session session) async {
    try {
      if (session.pinnedAt == null) {
        await _sessions.pin(session);
      } else {
        await _sessions.unpin(session);
      }
      await _sessions.reload();
    } catch (_) {
      // Controller exposes its error state to the view.
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Conversaciones de Sara')),
        body: ListenableBuilder(
          listenable: _sessions,
          builder: (context, _) {
            if (_sessions.items.isEmpty && _sessions.error != null) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('No se pudo cargar el historial.'),
                    TextButton(
                      onPressed: _sessions.reload,
                      child: const Text('Reintentar'),
                    ),
                  ],
                ),
              );
            }
            return ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Buscar conversaciones',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: _sessions.setQuery,
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.add_comment_outlined),
                  title: const Text('Nueva conversación'),
                  onTap: widget.onNewSession,
                ),
                for (final session in _sessions.items)
                  ListTile(
                    title: Text(
                      session.title.isEmpty
                          ? 'Conversación sin título'
                          : session.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: session.pinnedAt != null
                        ? const Text('Fijada')
                        : null,
                    trailing: IconButton(
                      tooltip: session.pinnedAt != null ? 'Desfijar' : 'Fijar',
                      icon: Icon(session.pinnedAt != null
                          ? Icons.push_pin
                          : Icons.push_pin_outlined),
                      onPressed: () => unawaited(_togglePin(session)),
                    ),
                    onTap: () => widget.onOpenSession(session.id),
                  ),
                if (_sessions.hasMore)
                  TextButton(
                    onPressed: _sessions.loadMore,
                    child: const Text('Cargar más'),
                  ),
              ],
            );
          },
        ),
      );
}
