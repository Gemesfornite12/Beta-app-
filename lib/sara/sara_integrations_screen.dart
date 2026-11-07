import 'package:flutter/material.dart';
import 'github_integration_card.dart';
import 'sara_universal_connectors_screen.dart';

/// Sara's friendly service connection hub.
class SaraIntegrationsScreen extends StatelessWidget {
  const SaraIntegrationsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Conectar un servicio')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Conectar un servicio', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 6),
        const Text('Conecta una página web, aplicación o servicio a Sara.'),
        const SizedBox(height: 22),
        Text('¿Qué deseas conectar?', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        const SaraUniversalConnectorsScreen(),
        const SizedBox(height: 12),
        const GitHubIntegrationCard(),
      ],
    ),
  );
}
