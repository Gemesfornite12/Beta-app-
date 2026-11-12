import 'package:flutter/material.dart';

import 'sara_conversations_screen.dart';
import 'sara_tasks_screen.dart';
import 'sara_integrations_screen.dart';

/// Keeps Sara AI chat, conversation history and autonomous tasks easy to reach.
class SaraWorkspaceScreen extends StatefulWidget {
  const SaraWorkspaceScreen({super.key});

  @override
  State<SaraWorkspaceScreen> createState() => _SaraWorkspaceScreenState();
}

class _SaraWorkspaceScreenState extends State<SaraWorkspaceScreen> {
  int _tab = 0;
  final _conversationsKey = GlobalKey<SaraConversationsScreenState>();

  void _openProviderSetup(String provider) {
    // The integrations hub currently exposes only implemented connectors.
    // Provider-specific setup can be added when its backend routes exist.
    setState(() => _tab = 2);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_tab == 0 ? 'Sara AI · Chat' : _tab == 1 ? 'Sara AI · Tareas' : 'Sara AI · APIs'),
      actions: [
        IconButton(
          key: const ValueKey('sara-open-history'),
          tooltip: 'Historial de conversaciones',
          onPressed: () => _conversationsKey.currentState?.openHistory(),
          icon: const Icon(Icons.history),
        ),
        IconButton(
          tooltip: _tab == 0 ? 'Ir a tareas' : 'Ir al chat',
          onPressed: () => setState(() => _tab = (_tab + 1) % 3),
          icon: Icon(_tab == 0 ? Icons.checklist : _tab == 1 ? Icons.api : Icons.chat_bubble_outline),
        ),
      ],
    ),
    body: IndexedStack(
      index: _tab,
      children: [
        SaraConversationsScreen(key: _conversationsKey, onConnectProvider: _openProviderSetup),
        const SaraTasksScreen(),
        const SaraIntegrationsScreen(),
      ],
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: _tab,
      onDestinationSelected: (index) => setState(() => _tab = index),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.chat_bubble_outline),
          selectedIcon: Icon(Icons.chat_bubble),
          label: 'Chat IA',
        ),
        NavigationDestination(
          icon: Icon(Icons.checklist_outlined),
          selectedIcon: Icon(Icons.checklist),
          label: 'Tareas',
        ),
        NavigationDestination(
          icon: Icon(Icons.api_outlined),
          selectedIcon: Icon(Icons.api),
          label: 'APIs',
        ),
      ],
    ),
  );
}
