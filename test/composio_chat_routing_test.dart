import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/sara/composio_chat_routing.dart';

void main() {
  group('composioToolCatalogToolkitFromPrompt', () {
    test('routes explicit read-only catalog requests for every connected platform', () {
      const prompts = <String, String>{
        'youtube': 'Sara, usa Composio search_tools para listar herramientas de YouTube',
        'github': 'Consulta en Composio el catálogo de herramientas de GitHub',
        'notion': 'Busca herramientas disponibles de Notion en Composio',
        'googlecalendar': 'Muestra las herramientas de Google Calendar en Composio',
        'slack': 'Lista herramientas de solo lectura de Slack con Composio',
        'gmail': 'Consulta el catálogo de herramientas de Gmail en Composio',
      };

      for (final entry in prompts.entries) {
        expect(
          composioToolCatalogToolkitFromPrompt(entry.value),
          entry.key,
          reason: 'Debe identificar ${entry.key}',
        );
      }
    });

    test('does not route ordinary platform questions or requests without Composio', () {
      expect(composioToolCatalogToolkitFromPrompt('Busca repositorios en GitHub'), isNull);
      expect(composioToolCatalogToolkitFromPrompt('Lista herramientas MCP de AgentReady'), isNull);
      expect(composioToolCatalogToolkitFromPrompt('Conecta mi cuenta de YouTube'), isNull);
      expect(composioToolCatalogToolkitFromPrompt('Consulta mi calendario de Google'), isNull);
    });

    test('does not route requests to execute, publish, modify, send or delete tools', () {
      const unsafePrompts = [
        'Ejecuta en Composio YouTube la herramienta para borrar mi canal',
        'Publica un mensaje en Slack usando herramientas de Composio',
        'Envía un correo con Gmail mediante Composio y lista herramientas',
        'Modifica una página de Notion con Composio y consulta herramientas',
        'Actualiza un repositorio GitHub con Composio y lista herramientas',
        'Crea un evento en Google Calendar con Composio y muestra herramientas',
      ];

      for (final prompt in unsafePrompts) {
        expect(composioToolCatalogToolkitFromPrompt(prompt), isNull, reason: prompt);
      }
    });
  });

  group('isComposioActionPreparationRequest', () {
    test('routes explicit Composio action requests to the review screen', () {
      expect(isComposioActionPreparationRequest('Quiero preparar una acción de Composio en Gmail'), isTrue);
      expect(isComposioActionPreparationRequest('Ejecuta esta herramienta usando Composio'), isTrue);
    });

    test('does not route requests without Composio or explicit action intent', () {
      expect(isComposioActionPreparationRequest('Ejecuta una tarea en GitHub'), isFalse);
      expect(isComposioActionPreparationRequest('Consulta el catálogo de herramientas de Composio'), isFalse);
    });

    test('does not route explicit read-only or no-execution instructions', () {
      expect(isComposioActionPreparationRequest('No ejecutes nada en Composio'), isFalse);
      expect(isComposioActionPreparationRequest('Consulta herramientas de Composio sin ejecutar'), isFalse);
    });
  });

}
