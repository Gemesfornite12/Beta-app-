import 'package:flutter/material.dart';

import 'github_integration_card.dart';

/// Shows only account connections that Sara can use through implemented routes.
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
          'Elige un servicio para conectar tu cuenta. Sara solo mostrará '
          'opciones que estén listas para usarse de forma segura.',
        ),
        const SizedBox(height: 16),
        const GitHubIntegrationCard(),
        const SizedBox(height: 20),
        Text(
          'Otros servicios',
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
