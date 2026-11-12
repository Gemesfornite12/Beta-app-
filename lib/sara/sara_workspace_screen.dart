import 'package:flutter/material.dart';

import 'sara_conversations_screen.dart';
import 'sara_tasks_screen.dart';
import 'sara_integrations_screen.dart';
import 'sara_browser_session_screen.dart';

/// Keeps Sara AI chat, browser, tasks and integrations easy to reach.
class SaraWorkspaceScreen extends StatefulWidget {
  const SaraWorkspaceScreen({super.key});

  @override
  State<SaraWorkspaceScreen> createState() => _SaraWorkspaceScreenState();
}

class _SaraWorkspaceScreenState extends State<SaraWorkspaceScreen> {
  int _tab = 0;
  final _conversationsKey = GlobalKey<SaraConversationsScreenState>();

  void _openProviderSetup(String provider) {
    setState(() => _tab = 3);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(switch (_tab) {
        0 => 'Sara AI · Chat',
        1 => 'Sara AI · Navegador',
        2 => 'Sara AI · Tareas',
        _ => 'Sara AI · APIs',
      }),
      actions: [
        if (_tab == 0)
          IconButton(
            key: const ValueKey('sara-open-history'),
            tooltip: 'Historial de conversaciones',
            onPressed: () => _conversationsKey.currentState?.openHistory(),
            icon: const Icon(Icons.history),
          ),
      ],
    ),
    body: IndexedStack(
      index: _tab,
      children: [
        SaraConversationsScreen(key: _conversationsKey, onConnectProvider: _openProviderSetup),
        const SaraBrowserSessionScreen(),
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
          icon: Icon(Icons.public_outlined),
          selectedIcon: Icon(Icons.public),
          label: 'Navegador',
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
