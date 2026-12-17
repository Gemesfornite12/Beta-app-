import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_chat_screen.dart';

void main() {

  testWidgets('ordinary YouTube video search goes to Sara chat for the Composio read-only route, not browser or catalog',
      (tester) async {
    final paths = <String>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      if (request.url.path == '/v1/chat') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['prompt'], 'Busca videos de YouTube sobre Costa Rica');
        expect(body['web_search'], false);
        return http.Response(jsonEncode({
          'answer': 'Resultados de YouTube obtenidos mediante Composio: volcanes de Costa Rica.',
          'conversation_id': 'youtube-composio-search-test',
          'execution': 'model_with_persistent_memory',
        }), 200);
      }
      return http.Response(jsonEncode({'error': 'unexpected_route'}), 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraChatScreen(
          uid: 'test-user',
          baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
          client: client,
          tokenProvider: () async => 'fake-firebase-id-token',
        ),
      ),
    ));

    await tester.enterText(
      find.byKey(const ValueKey('sara-chat-composer')),
      'Busca videos de YouTube sobre Costa Rica',
    );
    await tester.tap(find.byKey(const ValueKey('sara-chat-send')));
    await tester.pumpAndSettle();

    expect(paths, ['/v1/chat']);
    expect(find.textContaining('Resultados de YouTube obtenidos mediante Composio'), findsOneWidget);
    expect(paths, isNot(contains('/v1/integrations/composio/youtube/tools')));
    expect(paths, isNot(contains('/v1/browser/e2b/session/start')));
    expect(paths, isNot(contains('/v1/browser/steel/session')));
  });


  testWidgets('asking Sara to connect a tool returns a researched step-by-step guide in chat',
      (tester) async {
    final paths = <String>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      if (request.url.path == '/v1/chat') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['web_search'], true);
        expect(body['prompt'], contains('Spotify'));
        expect(body['prompt'], contains('sin conocimientos técnicos'));
        expect(body['prompt'], contains('Nunca pidas contraseñas'));
        return http.Response(jsonEncode({
          'answer': '1. Abre Spotify.\n2. Revisa y autoriza los permisos.',
          'conversation_id': 'connect-guide-conversation',
        }), 200);
      }
      return http.Response(jsonEncode({'error': 'unexpected_route'}), 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraChatScreen(
          uid: 'test-user',
          baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
          client: client,
          tokenProvider: () async => 'fake-firebase-id-token',
        ),
      ),
    ));

    await tester.enterText(
      find.byKey(const ValueKey('sara-chat-composer')),
      'Quiero conectar Spotify para organizar mis listas',
    );
    await tester.tap(find.byKey(const ValueKey('sara-chat-send')));
    await tester.pumpAndSettle();

    expect(paths, ['/v1/chat']);
    expect(find.textContaining('Abre Spotify'), findsOneWidget);
    expect(paths, isNot(contains('/v1/app/actions/resolve')));
  });


  testWidgets('Gmail typo starts OAuth and Northflank MCP request invokes the configured read flow',
      (tester) async {
    final paths = <String>[];
    final chatRequests = <Map<String, dynamic>>[];
    final launchedUrls = <Uri>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      if (request.url.path == '/v1/integrations/composio/gmail/connect') {
        return http.Response(jsonEncode({
          'toolkit': 'gmail',
          'status': 'authorization_required',
          'redirect_url': 'https://connect.composio.dev/oauth/test-state',
        }), 201);
      }
      if (request.url.path == '/v1/chat') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        chatRequests.add(body);
        expect(body['request_mode'], 'connection_guide');
        expect(body['prompt'], contains('quiero conectar MCP Northflank'));
        expect(body['prompt'], contains('«MCP Northflank» consulta en vivo'));
        return http.Response(jsonEncode({
          'answer': 'Northflank MCP respondió en Staging; consulté los proyectos en modo de solo lectura.',
          'conversation_id': 'connection-intents-test',
          'northflank_mcp': 'queried',
          'tools_executed': ['northflank_list_projects'],
        }), 200);
      }
      return http.Response(jsonEncode({'error': 'unexpected_route'}), 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraChatScreen(
          uid: 'test-user',
          baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
          client: client,
          tokenProvider: () async => 'fake-firebase-id-token',
          externalUrlLauncher: (uri) async { launchedUrls.add(uri); return true; },
        ),
      ),
    ));

    await tester.enterText(find.byKey(const ValueKey('sara-chat-composer')), 'quirio conectar Gmail');
    await tester.tap(find.byKey(const ValueKey('sara-chat-send')));
    await tester.pumpAndSettle();
    expect(paths, ['/v1/integrations/composio/gmail/connect']);
    expect(launchedUrls, [Uri.parse('https://connect.composio.dev/oauth/test-state')]);
    expect(find.textContaining('todavía no puedo marcar Gmail como conectado'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('sara-chat-composer')), 'quiero conectar MCP Northflank');
    await tester.tap(find.byKey(const ValueKey('sara-chat-send')));
    await tester.pumpAndSettle();
    expect(paths.last, '/v1/chat');
    expect(chatRequests, hasLength(1));
    expect(find.textContaining('Northflank MCP respondió en Staging'), findsOneWidget);
  });





  testWidgets('AgentReady MCP catalog search returns the live Sara chat result, not a guide task',
      (tester) async {
    final paths = <String>[];
    final requests = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      if (request.url.path == '/v1/chat') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        requests.add(body);
        expect(body['prompt'], 'Busca herramientas MCP en AgentReady para validar correos');
        expect(body['web_search'], false);
        expect(request.headers['authorization'], 'Bearer fake-firebase-id-token');
        return http.Response(jsonEncode({
          'answer': 'Encontré 2 opciones en AgentReady Tools:\n- MailCheck — MCP',
          'conversation_id': 'agentready-search-conversation',
          'agentready_mcp': 'queried',
          'tools_executed': ['agentready_tools.search_tools'],
        }), 200);
      }
      return http.Response(jsonEncode({'error': 'unexpected_route'}), 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SaraChatScreen(
        uid: 'test-user',
        baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
        client: client,
        tokenProvider: () async => 'fake-firebase-id-token',
      )),
    ));
    await tester.enterText(
      find.byKey(const ValueKey('sara-chat-composer')),
      'Busca herramientas MCP en AgentReady para validar correos',
    );
    await tester.tap(find.byKey(const ValueKey('sara-chat-send')));
    await tester.pumpAndSettle();

    expect(paths, ['/v1/chat']);
    expect(requests, hasLength(1));
    expect(find.textContaining('Encontré 2 opciones en AgentReady Tools'), findsOneWidget);
    expect(find.textContaining('Voy a consultar AgentReady Tools mediante MCP'), findsNothing);
    expect(paths, isNot(contains('/v1/tasks')));
  });

  testWidgets('generic MCP custom request opens private Composio server registration', (tester) async {
    final paths = <String>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      switch (request.url.path) {
        case '/v1/credentials': return http.Response(jsonEncode({'credentials': []}), 200);
        case '/v1/integrations/api': return http.Response(jsonEncode({'integrations': []}), 200);
        case '/v1/integrations/api-providers': return http.Response(jsonEncode({'providers': []}), 200);
        case '/v1/integrations/discovery-requests': return http.Response(jsonEncode({'requests': []}), 200);
        default: return http.Response(jsonEncode({'error': 'unexpected_route'}), 404);
      }
    });
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SaraChatScreen(
      uid: 'test-user',
      baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
      client: client,
      tokenProvider: () async => 'fake-firebase-id-token',
    ))));
    await tester.enterText(find.byKey(const ValueKey('sara-chat-composer')), 'quiero conectar un MCP personalizado con Composio');
    await tester.tap(find.byKey(const ValueKey('sara-chat-send')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('custom-mcp-panel')), findsOneWidget);
    expect(find.byKey(const ValueKey('custom-mcp-url')), findsOneWidget);
    expect(paths, contains('/v1/integrations/discovery-requests'));
    expect(paths, isNot(contains('/v1/chat')));
  });

  testWidgets('login requests with an explicit HTTPS URL start the supervised Freestyle session from chat',
      (tester) async {
    final paths = <String>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      if (request.url.path == '/v1/chat') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['prompt'], contains('Inicia sesión en https://example.com'));
        expect(body['prompt'], contains('Abre esta dirección en el navegador supervisado y muestra Live View: https://example.com'));
        return http.Response(jsonEncode({
          'answer': 'El navegador supervisado está listo.',
          'conversation_id': 'conversation-test',
          'provider': 'instabox',
          'browser': 'firefox',
          'session_id': '00000000-0000-4000-8000-000000000001',
          'instabox_verified': true,
        }), 200);
      }
      if (request.url.path == '/v1/browser/e2b/session/human-ticket') {
        return http.Response(jsonEncode({
          'human_control_url':
              'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev/v1/browser/e2b/human-control#ticket=test-ticket',
        }), 201);
      }
      return http.Response(jsonEncode({'error': 'unexpected_route'}), 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraChatScreen(
          uid: 'test-user',
          baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
          client: client,
          tokenProvider: () async => 'fake-firebase-id-token',
        ),
      ),
    ));

    await tester.enterText(
      find.byKey(const ValueKey('sara-chat-composer')),
      'Inicia sesión en https://example.com',
    );
    await tester.tap(find.byKey(const ValueKey('sara-chat-send')));
    await tester.pumpAndSettle();

    expect(paths, [
      '/v1/chat',
    ]);
    expect(paths, isNot(contains('/v1/app/actions/resolve')));
    expect(find.textContaining('Proveedor: InstaBox'), findsOneWidget);
    expect(find.textContaining('Navegador: Firefox'), findsOneWidget);
    expect(find.textContaining('Sesión persistente verificada: sí'), findsOneWidget);
    expect(find.byKey(const ValueKey('sara-open-desktop-live-view')), findsOneWidget);
  });
  testWidgets('supervisar an explicit HTTPS URL routes to Freestyle and displays Live View button',
      (tester) async {
    final paths = <String>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      if (request.url.path == '/v1/chat') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['prompt'], contains('Supervise https://example.com'));
        expect(body['prompt'], contains('Abre esta dirección en el navegador supervisado y muestra Live View: https://example.com'));
        return http.Response(jsonEncode({
          'answer': 'La navegación supervisada está lista.',
          'conversation_id': 'conversation-supervise-test',
          'provider': 'instabox',
          'browser': 'firefox',
          'session_id': '00000000-0000-4000-8000-000000000002',
          'instabox_verified': true,
        }), 200);
      }
      if (request.url.path == '/v1/browser/e2b/session/human-ticket') {
        return http.Response(jsonEncode({
          'human_control_url':
              'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev/v1/browser/e2b/human-control#ticket=test-ticket',
        }), 201);
      }
      return http.Response(jsonEncode({'error': 'unexpected_route'}), 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraChatScreen(
          uid: 'test-user',
          baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
          client: client,
          tokenProvider: () async => 'fake-firebase-id-token',
        ),
      ),
    ));

    await tester.enterText(
      find.byKey(const ValueKey('sara-chat-composer')),
      'Supervise https://example.com',
    );
    await tester.tap(find.byKey(const ValueKey('sara-chat-send')));
    await tester.pumpAndSettle();

    expect(paths, [
      '/v1/chat',
    ]);
    expect(paths, isNot(contains('/v1/app/actions/resolve')));
    expect(find.byKey(const ValueKey('sara-open-desktop-live-view')), findsOneWidget);
    expect(find.text('Abrir Live View'), findsOneWidget);
  });


  testWidgets('Gmail login without URL starts Freestyle and exposes Live View', (tester) async {
    final paths = <String>[];
    String? sentPrompt;
    final client = MockClient((request) async {
      paths.add(request.url.path);
      if (request.url.path == '/v1/chat') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        sentPrompt = body['prompt'] as String?;
        return http.Response(jsonEncode({
          'answer': 'Navegador preparado para iniciar sesión manualmente.',
          'conversation_id': 'gmail-login-test',
          'provider': 'freestyle',
          'browser': 'chromium',
          'session_id': '00000000-0000-4000-8000-000000000099',
          'freestyle_verified': true,
        }), 200);
      }
      if (request.url.path == '/v1/browser/e2b/session/human-ticket') {
        return http.Response(jsonEncode({
          'human_control_url':
              'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev/v1/browser/e2b/human-control#ticket=test-ticket',
        }), 201);
      }
      return http.Response(jsonEncode({'error': 'unexpected_route'}), 404);
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SaraChatScreen(
        uid: 'test-user',
        baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
        client: client,
        tokenProvider: () async => 'fake-firebase-id-token',
      )),
    ));
    await tester.enterText(find.byKey(const ValueKey('sara-chat-composer')), 'Sara, inicia sesión Gmail');
    await tester.tap(find.byKey(const ValueKey('sara-chat-send')));
    await tester.pumpAndSettle();
    expect(paths, ['/v1/chat']);
    expect(sentPrompt, contains('https://accounts.google.com/'));
    expect(sentPrompt, contains('Live View'));
    expect(find.byKey(const ValueKey('sara-open-desktop-live-view')), findsOneWidget);
  });

  testWidgets('explicit Steel YouTube analysis creates, navigates, then calls video analyzer with provider steel',
      (tester) async {
    final paths = <String>[];
    final bodies = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      final body = request.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(request.body) as Map<String, dynamic>;
      bodies.add(body);
      if (request.url.path == '/v1/browser/steel/session') {
        if (body['action'] == 'create') {
          return http.Response(jsonEncode({'ok': true, 'provider': 'steel', 'session_id': 'steel-test'}), 201);
        }
        if (body['action'] == 'navigate') {
          expect(body['url'], 'https://youtube.com/shorts/zjjw9Carw6A');
          return http.Response(jsonEncode({'ok': true, 'provider': 'steel', 'page': {'url': body['url']}}), 200);
        }
      }
      if (request.url.path == '/v1/video/analyze') {
        expect(body['provider'], 'steel');
        expect(body['url'], 'https://youtube.com/shorts/zjjw9Carw6A');
        expect(body.containsKey('session_id'), isFalse);
        return http.Response(jsonEncode({
          'analysis': 'Escenas observadas.',
          'answer': 'Análisis Steel y transcripción.',
          'frames_analyzed': 6,
          'conversation_id': 'steel-video-conversation',
          'audio_transcription_complete': true,
          'audio_segments_transcribed': 13,
          'audio_coverage_ms': 101000,
        }), 200);
      }
      return http.Response(jsonEncode({'error': 'unexpected_route'}), 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraChatScreen(
          uid: 'test-user',
          baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
          client: client,
          tokenProvider: () async => 'fake-firebase-id-token',
        ),
      ),
    ));
    await tester.enterText(
      find.byKey(const ValueKey('sara-chat-composer')),
      'Analiza este YouTube Short usando Steel Browser. Transcribe todo el audio: https://youtube.com/shorts/zjjw9Carw6A',
    );
    await tester.tap(find.byKey(const ValueKey('sara-chat-send')));
    await tester.pumpAndSettle();

    expect(paths, [
      '/v1/browser/steel/session',
      '/v1/browser/steel/session',
      '/v1/video/analyze',
    ]);
    expect(bodies[0]['action'], 'create');
    expect(bodies[1]['action'], 'navigate');
    expect(bodies[2]['provider'], 'steel');
    expect(find.textContaining('Transcripción completa: sí'), findsOneWidget);
    expect(paths, isNot(contains('/v1/browser/e2b/session/start')));
  });

  testWidgets('YouTube Short analysis captures E2B frames and calls the video analyzer',
      (tester) async {
    final paths = <String>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      if (request.url.path == '/v1/browser/e2b/session/start') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['url'],
            'https://youtube.com/shorts/0RYT60W-bYI?si=example');
        return http.Response(jsonEncode({
          'session_id': '00000000-0000-4000-8000-000000000003',
          'provider': 'e2b',
          'browser': 'chromium',
        }), 201);
      }
      if (request.url.path == '/v1/video/analyze') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['session_id'],
            '00000000-0000-4000-8000-000000000003');
        expect(body['url'],
            'https://youtube.com/shorts/0RYT60W-bYI?si=example');
        return http.Response(jsonEncode({
          'analysis': 'El Short muestra una escena de prueba.',
          'frames_analyzed': 6,
          'conversation_id': 'video-conversation-test',
          'audio_analyzed': false,
        }), 200);
      }
      return http.Response(jsonEncode({'error': 'unexpected_route'}), 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraChatScreen(
          uid: 'test-user',
          baseUri: Uri.parse(
              'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
          client: client,
          tokenProvider: () async => 'fake-firebase-id-token',
        ),
      ),
    ));

    await tester.enterText(
      find.byKey(const ValueKey('sara-chat-composer')),
      'Analiza este Short: https://youtube.com/shorts/0RYT60W-bYI?si=example',
    );
    await tester.tap(find.byKey(const ValueKey('sara-chat-send')));
    await tester.pumpAndSettle();

    expect(paths, [
      '/v1/browser/e2b/session/start',
      '/v1/video/analyze',
    ]);
    expect(find.textContaining('El Short muestra una escena de prueba.'),
        findsOneWidget);
    expect(find.textContaining('6 fotogramas'), findsOneWidget);
    expect(find.textContaining('audio todavía no se ha analizado'),
        findsOneWidget);
  });

  testWidgets('Composio approval_required response opens explicit approval review without executing', (tester) async {
    final requests = <http.Request>[];
    final deviceId = '123e4567-e89b-42d3-a456-426614174000';
    final approvalId = '223e4567-e89b-42d3-a456-426614174000';
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/v1/app/actions/resolve') {
        return http.Response(jsonEncode({'action': null}), 200);
      }
      if (request.url.path == '/v1/vault/devices') {
        expect(jsonDecode(request.body)['device_id'], deviceId);
        return http.Response(jsonEncode({'registered': true}), 201);
      }
      if (request.url.path == '/v1/chat') {
        expect(request.headers['x-sara-device-id'], deviceId);
        return http.Response(jsonEncode({
          'status': 'approval_required', 'provider': 'composio',
          'approval_id': approvalId, 'toolkit': 'notion',
          'tool_slug': 'NOTION_UPDATE_PAGE', 'risk': 'normal',
          'arguments': {'page_id': 'page-123', 'title': 'Flutter'},
          'conversation_id': 'approval-test',
        }), 202);
      }
      if (request.url.path == '/v1/integrations/composio/status') {
        return http.Response(jsonEncode({'connected_accounts': [], 'sessions': [], 'discovered_tools': []}), 200);
      }
      if (request.url.path == '/v1/integrations/composio/toolkits' ||
          request.url.path.startsWith('/v1/integrations/composio/toolkits?')) {
        return http.Response(jsonEncode({'items': []}), 200);
      }
      if (request.url.path == '/v1/integrations/composio/approvals/pending') {
        expect(request.headers['x-sara-device-id'], deviceId);
        return http.Response(jsonEncode({'approvals': [{
          'approval_id': approvalId, 'toolkit': 'notion',
          'tool_slug': 'NOTION_UPDATE_PAGE', 'risk': 'normal',
          'arguments': {'page_id': 'page-123', 'title': 'Flutter'},
        }]}), 200);
      }
      if (request.url.path.endsWith('/approve') || request.url.path.endsWith('/reject')) {
        return http.Response(jsonEncode({'status': 'executed'}), 200);
      }
      return http.Response(jsonEncode({'error': 'unexpected_route'}), 404);
    });

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SaraChatScreen(
      uid: 'test-user',
      baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
      client: client,
      tokenProvider: () async => 'fake-firebase-id-token',
      approvalDeviceIdProvider: () async => deviceId,
    ))));
    await tester.enterText(find.byKey(const ValueKey('sara-chat-composer')), 'Actualiza mi página de Flutter en Notion');
    await tester.tap(find.byKey(const ValueKey('sara-chat-send')));
    await tester.pumpAndSettle();

    expect(find.textContaining('pendiente de tu aprobación. No se ejecutó.'), findsOneWidget);
    expect(find.byKey(const ValueKey('sara-review-composio-approval')), findsOneWidget);
    expect(requests.any((request) => request.url.path.endsWith('/approve') || request.url.path.endsWith('/reject')), isFalse);
    await tester.tap(find.byKey(const ValueKey('sara-review-composio-approval')));
    await tester.pumpAndSettle();
    expect(find.text('Acciones que esperan tu aprobación'), findsOneWidget);
    expect(find.text('notion · NOTION_UPDATE_PAGE'), findsOneWidget);
    expect(find.text('Revisar'), findsOneWidget);
    expect(requests.any((request) => request.url.path.endsWith('/approve') || request.url.path.endsWith('/reject')), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('connected Notion page search stays in normal chat and reaches Composio routing',
      (tester) async {
    final paths = <String>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      if (request.url.path == '/v1/app/actions/resolve') {
        return http.Response(jsonEncode({'action': null}), 200);
      }
      if (request.url.path == '/v1/chat') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['prompt'],
            'Busca en mi Notion una página que contenga información sobre Flutter.');
        return http.Response(jsonEncode({
          'answer': 'Encontré una página de Notion sobre Flutter.',
          'conversation_id': 'notion-read-routing-test',
        }), 200);
      }
      return http.Response(jsonEncode({'error': 'unexpected_route'}), 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraChatScreen(
          uid: 'test-user',
          baseUri: Uri.parse(
              'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
          client: client,
          tokenProvider: () async => 'fake-firebase-id-token',
        ),
      ),
    ));

    await tester.enterText(
      find.byKey(const ValueKey('sara-chat-composer')),
      'Busca en mi Notion una página que contenga información sobre Flutter.',
    );
    await tester.tap(find.byKey(const ValueKey('sara-chat-send')));
    await tester.pumpAndSettle();

    expect(paths, ['/v1/app/actions/resolve', '/v1/chat']);
    expect(find.textContaining('Encontré una página de Notion sobre Flutter.'),
        findsOneWidget);
    expect(find.textContaining('He reconocido una tarea'), findsNothing);
    expect(find.text('Sara · Ejecutar tarea'), findsNothing);
  });

}