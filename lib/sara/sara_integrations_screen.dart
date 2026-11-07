import 'package:flutter/material.dart';

import 'github_integration_card.dart';
import 'sara_universal_connectors_screen.dart';

/// GitHub account integration and universal API protocol connectors.
class SaraIntegrationsScreen extends StatelessWidget {
  const SaraIntegrationsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Cuentas conectadas a Sara',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        const Text(
          'Conecta GitHub y administra APIs compatibles desde un único lugar.',
        ),
        const SizedBox(height: 16),
        const GitHubIntegrationCard(),
        const SizedBox(height: 24),
        const SaraUniversalConnectorsScreen(),
      ],
    ),
  );
}
