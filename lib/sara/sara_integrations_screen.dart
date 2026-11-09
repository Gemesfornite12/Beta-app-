import 'package:flutter/material.dart';
import 'github_integration_card.dart';
import 'slack_integration_card.dart';
import 'google_integration_card.dart';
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
        const SizedBox(height: 12),
        const SlackIntegrationCard(),
        const SizedBox(height: 12),
        const GoogleIntegrationCard(),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const Icon(Icons.receipt_long, size: 28),
                  const SizedBox(width: 10),
                  Expanded(child: Text('Splitwise', style: Theme.of(context).textTheme.titleMedium)),
                  const Icon(Icons.pending_outlined),
                ]),
                const SizedBox(height: 8),
                const Text('Integración en revisión. Los términos actuales de la API de Splitwise restringen el uso comercial y requieren autorización para una integración comercial. No está habilitada ni se presenta como funcional.'),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
