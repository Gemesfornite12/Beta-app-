import 'package:flutter/material.dart';

import 'github_integration_card.dart';

/// Sara connector hub. Only integrations backed by implemented Worker routes
/// are shown here; generic REST/GraphQL management remains unavailable until
/// its API and storage endpoints are implemented.
class SaraIntegrationsScreen extends StatelessWidget {
  const SaraIntegrationsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Conectores de Sara AI',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        const Text(
          'Administra aquí las conexiones disponibles para Sara. '
          'Cada conector se muestra únicamente cuando sus rutas de servidor '
          'están implementadas.',
        ),
        const SizedBox(height: 16),
        const GitHubIntegrationCard(),
        const SizedBox(height: 20),
        Text(
          'Conectores asociados a Sara',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        const Text(
          'Todavía no hay APIs REST o GraphQL conectadas. '
          'La administración de conectores personalizados estará disponible '
          'cuando se implementen sus rutas de servidor. No se ha iniciado '
          'ninguna conexión ni prueba.',
        ),
      ],
    ),
  );
}
