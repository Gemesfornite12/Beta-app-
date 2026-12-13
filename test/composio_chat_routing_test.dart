import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/sara/composio_chat_routing.dart';

void main() {
  group('composioToolCatalogToolkitFromPrompt', () {
    test('routes explicit YouTube Composio tool catalog requests', () {
      expect(
        composioToolCatalogToolkitFromPrompt(
          'Sara, usa Composio search_tools para listar herramientas de YouTube',
        ),
        'youtube',
      );
      expect(
        composioToolCatalogToolkitFromPrompt(
          'Consulta las herramientas disponibles de mi canal en Composio YouTube',
        ),
        'youtube',
      );
    });

    test('does not route ordinary YouTube questions or requests without Composio', () {
      expect(composioToolCatalogToolkitFromPrompt('Busca videos de YouTube'), isNull);
      expect(composioToolCatalogToolkitFromPrompt('Lista herramientas MCP de AgentReady'), isNull);
      expect(composioToolCatalogToolkitFromPrompt('Conecta mi cuenta de YouTube'), isNull);
    });

    test('does not route requests to execute, publish, modify or delete tools', () {
      expect(
        composioToolCatalogToolkitFromPrompt(
          'Ejecuta en Composio YouTube la herramienta para borrar mi canal',
        ),
        isNull,
      );
    });
  });
}
