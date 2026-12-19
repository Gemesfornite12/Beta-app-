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


  group('isConnectedProviderReadRequest', () {
    test('recognizes read-only searches across connected providers', () {
      const prompts = [
        'Busca en mi Notion una página que contenga información sobre Flutter.',
        'Lee mis documentos de Google Drive sobre OmniStudio.',
        'Busca mensajes en mi Slack sobre el despliegue.',
        'Busca issues en GitLab sobre Sara.',
        'Find a page in my Notion about Flutter',
      ];
      for (final prompt in prompts) {
        expect(isConnectedProviderReadRequest(prompt), isTrue, reason: prompt);
      }
    });

    test('does not classify general mentions or write operations as read-only', () {
      expect(isConnectedProviderReadRequest('Háblame de Notion'), isFalse);
      expect(isConnectedProviderReadRequest('Crea una página en Notion'), isFalse);
      const writePrompts = [
        'Busca una página en Notion y actualízala',
        'Busca una página en Notion y actualízalo',
        'Busca una página en Notion y modifícala',
        'Busca una página en Notion y elimínala',
        'Busca una página en Notion y bórrala',
        'Busca una página en Notion y créala',
        'Busca una página en Notion y envíala',
        'Busca una página en Notion y actualizala',
      ];
      for (final prompt in writePrompts) {
        expect(isConnectedProviderReadRequest(prompt), isFalse, reason: prompt);
      }
    });
  });

  group('isComposioNaturalActionRequest', () {
    test('routes natural Composio writes to the chat planner', () {
      expect(isComposioNaturalActionRequest(
        'Usa Composio para crear en mi Notion una página llamada Flutter - Prueba de Sara',
      ), isTrue);
      expect(isComposioNaturalActionRequest(
        'Usa Composio para actualizar una página en Notion',
      ), isTrue);
      expect(isComposioNaturalActionRequest(
        'Create a page in Notion using Composio',
      ), isTrue);
      expect(isComposioNaturalActionRequest(
        'Actualiza mi página de Flutter en Notion',
      ), isTrue);
      expect(isComposioNaturalActionRequest(
        'Realiza una modificación de mi página Flutter en Notion',
      ), isTrue);
    });

    test('does not reroute reads or unrelated requests', () {
      expect(isComposioNaturalActionRequest(
        'Busca una página en Notion con Composio',
      ), isFalse);
      expect(isComposioNaturalActionRequest(
        'Háblame de Flutter y Composio',
      ), isFalse);
      expect(isComposioNaturalActionRequest(
        'Usa Composio para crear una página',
      ), isFalse);
    });
  });


}

group('isComposioApprovalConfirmationRequest', () {
  test('recognizes short approval replies only as a prompt to open review', () {
    for (final prompt in ['Te autorizo', 'Sí', 'Dale', 'Apruebo', 'I approve']) {
      expect(isComposioApprovalConfirmationRequest(prompt), isTrue, reason: prompt);
    }
  });
  test('does not interpret content changes as approval replies', () {
    for (final prompt in ['Agrega un párrafo a Flutter', 'No', 'Explícame Notion']) {
      expect(isComposioApprovalConfirmationRequest(prompt), isFalse, reason: prompt);
    }
  });
});
