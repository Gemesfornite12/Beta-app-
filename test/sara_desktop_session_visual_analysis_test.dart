import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_desktop_session_screen.dart';

void main() {
  testWidgets(
    'Sara visual analysis uses the existing E2B session on Staging',
    (tester) async {
      const sessionId = 'bf0b87b7-634b-4679-a5c2-39cd110c965d';
      const targetUrl = 'https://www.youtube.com/watch?v=aqz-KE-bpKQ';
      Uri? visualUri;
      Map<String, dynamic>? visualBody;

      final client = MockClient((request) async {
        if (request.url.path == '/v1/browser/e2b/session/desktop-stream') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'stream_url': 'https://desktop.example.test/view',
              'session_id': sessionId,
              'view_only': false,
            }),
            200,
          );
        }
        if (request.url.path ==
            '/v1/browser/e2b/session/visual-analyze') {
          visualUri = request.url;
          visualBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'ok': true,
              'visual_analysis': true,
              'provider': 'e2b',
              'browser': 'chromium',
              'session_id': sessionId,
              'url': targetUrl,
              'screenshot': {
                'content_type': 'image/jpeg',
                'width': 1280,
                'height': 900,
              },
              'analysis':
                  'Veo la página de YouTube con un reproductor de vídeo y controles.',
              'image_stored': false,
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'error': 'unexpected_path'}), 404);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: SaraDesktopSessionScreen(
            uid: 'firebase-user-1',
            sessionId: sessionId,
            targetUrl: targetUrl,
            baseUri: Uri.parse(
              'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
            ),
            client: client,
            tokenProvider: () async => 'test-firebase-id-token',
            autoStartLiveView: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final analyzeButton = find.byKey(
        const ValueKey('sara-analyze-current-page'),
      );
      expect(analyzeButton, findsOneWidget);
      await tester.tap(analyzeButton);
      await tester.pumpAndSettle();

      expect(
        visualUri?.host,
        'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
      );
      expect(
        visualUri?.path,
        '/v1/browser/e2b/session/visual-analyze',
      );
      expect(visualBody?['session_id'], sessionId);
      expect(visualBody?['url'], targetUrl);
      expect(
        find.byKey(const ValueKey('sara-visual-analysis-result')),
        findsOneWidget,
      );
      expect(
        find.textContaining('Veo la página de YouTube'),
        findsOneWidget,
      );
    },
  );
}
