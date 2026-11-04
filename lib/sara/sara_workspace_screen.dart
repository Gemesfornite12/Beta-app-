import 'package:flutter/material.dart';

import 'sara_conversations_screen.dart';
import 'sara_tasks_screen.dart';

/// Keeps Sara's persistent chat and autonomous task center in one section.
class SaraWorkspaceScreen extends StatefulWidget {
  const SaraWorkspaceScreen({super.key});

  @override
  State<SaraWorkspaceScreen> createState() => _SaraWorkspaceScreenState();
}

class _SaraWorkspaceScreenState extends State<SaraWorkspaceScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_tab == 0 ? 'Sara AI · Conversaciones' : 'Sara AI · Tareas'),
      actions: [
        IconButton(
          tooltip: 'Ir a ${_tab == 0 ? "tareas" : "conversaciones"}',
          onPressed: () => setState(() => _tab = _tab == 0 ? 1 : 0),
          icon: Icon(_tab == 0 ? Icons.checklist : Icons.chat_bubble_outline),
        ),
      ],
    ),
    body: IndexedStack(
      index: _tab,
      children: const [
        SaraConversationsScreen(),
        SaraTasksScreen(),
      ],
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: _tab,
      onDestinationSelected: (index) => setState(() => _tab = index),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.chat_bubble_outline),
          selectedIcon: Icon(Icons.chat_bubble),
          label: 'Conversaciones',
        ),
        NavigationDestination(
          icon: Icon(Icons.checklist_outlined),
          selectedIcon: Icon(Icons.checklist),
          label: 'Tareas',
        ),
      ],
    ),
  );
}
