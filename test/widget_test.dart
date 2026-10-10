import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/auth/auth_gateway.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_repository.dart';
import 'package:omnistudio_flutter_prototype/main.dart';
import 'package:omnistudio_flutter_prototype/social/social_repository.dart';
import 'support/fake_auth_gateway.dart';
import 'support/fake_content_repositories.dart';

final mockChatRepository = FakeChatRepository(
  channels: const [
    ChatChannel(
      id: 'channel-1',
      name: 'Equipo',
      description: 'Canal de prueba',
      isGroup: true,
    ),
  ],
  messages: const [
    ChatMessage(
      id: 'message-1',
      channelId: 'channel-1',
      senderName: 'Ana',
      senderEmail: 'ana@example.test',
      text: 'Hola desde el mock',
      timestamp: 10,
    ),
  ],
);

final mockSocialRepository = FakeSocialRepository(
  posts: const [
    SocialPost(
      id: 'post-1',
      ownerUid: 'author-1',
      username: 'amiga',
      displayName: 'Amiga',
      caption: 'Publicación de prueba',
      createdAt: 10,
      mediaType: 'image',
      mediaPath: 'social-test-media/example.jpg',
    ),
  ],
);

OmniStudioPrototypeApp authenticatedWidgetApp({
  FakeChatRepository? chatRepository,
  FakeSocialRepository? socialRepository,
}) => OmniStudioPrototypeApp(
      authGateway: FakeAuthGateway(
        initialUser: const AuthIdentity(uid: 'widget-user', email: 'test@example.test'),
      ),
      chatRepository: chatRepository ?? mockChatRepository,
      socialRepository: socialRepository ?? mockSocialRepository,
    );

void main() {
  testWidgets('shows every major Beta section in the navigation menu', (tester) async {
    await tester.pumpWidget(authenticatedWidgetApp());
    await tester.tap(find.byKey(const ValueKey('open-navigation-menu')));
    await tester.pumpAndSettle();

    for (final section in BetaSection.values) {
      expect(find.byKey(ValueKey('drawer-item-${section.id}')), findsOneWidget);
      expect(find.text(section.label), findsWidgets);
    }
  });

  testWidgets('unported destinations remain honestly marked as placeholders', (tester) async {
    await tester.pumpWidget(authenticatedWidgetApp());

    for (final section in BetaSection.values.where((item) =>
        item != BetaSection.inicio &&
        item != BetaSection.socialCamera &&
        item != BetaSection.chat)) {
      await tester.tap(find.byKey(const ValueKey('open-navigation-menu')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(ValueKey('drawer-item-${section.id}')));
      await tester.tap(find.byKey(ValueKey('drawer-item-${section.id}')));
      await tester.pumpAndSettle();

      expect(find.byKey(ValueKey('section-title-${section.id}')), findsOneWidget);
      expect(find.text('Siguiente fase · aún no conectado'), findsOneWidget);
    }
  });

  testWidgets('Chat watches messages and sends text only after explicit tap',
      (tester) async {
    final repository = FakeChatRepository(
      channels: mockChatRepository.channels,
      messages: mockChatRepository.messages,
    );
    await tester.pumpWidget(authenticatedWidgetApp(chatRepository: repository));
    await tester.tap(find.text('Chat'));
    await tester.pumpAndSettle();

    expect(find.text('Equipo'), findsOneWidget);
    expect(find.textContaining('Envío de texto disponible'), findsOneWidget);
    expect(repository.loadedUids, ['widget-user']);

    await tester.tap(find.byKey(const ValueKey('chat-channel-channel-1')));
    await tester.pumpAndSettle();
    expect(find.text('Hola desde el mock'), findsOneWidget);
    expect(find.textContaining('puedes enviar texto'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-back-to-channels')), findsOneWidget);
    expect(repository.watchedChannels, ['channel-1']);
    expect(repository.sentTexts, isEmpty);

    repository.publishMessage(const ChatMessage(
      id: 'live-2',
      channelId: 'channel-1',
      senderName: 'Leo',
      senderEmail: 'leo@example.test',
      text: 'Llegó en vivo',
      timestamp: 20,
    ));
    await tester.pump();
    expect(find.text('Llegó en vivo'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('chat-refresh-messages')));
    await tester.pumpAndSettle();
    expect(repository.watchedChannels, ['channel-1', 'channel-1']);

    await tester.enterText(find.byKey(const ValueKey('chat-message-input')), '  Mi mensaje  ');
    await tester.pump();
    expect(repository.sentTexts, isEmpty);
    await tester.tap(find.byKey(const ValueKey('chat-send-button')));
    await tester.pumpAndSettle();
    expect(repository.sentTexts, [
      (uid: 'widget-user', channelId: 'channel-1', text: 'Mi mensaje'),
    ]);
    expect(find.text('Mensaje enviado y confirmado por Firebase'), findsOneWidget);
    expect(find.text('Mi mensaje'), findsOneWidget);
    await repository.dispose();
  });

  testWidgets('Chat shows actual repository write errors without false confirmation',
      (tester) async {
    final repository = FakeChatRepository(
      channels: mockChatRepository.channels,
      sendError: Exception('fake permission denied'),
    );
    await tester.pumpWidget(authenticatedWidgetApp(chatRepository: repository));
    await tester.tap(find.text('Chat'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-channel-channel-1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('chat-message-input')), 'No simulado');
    await tester.tap(find.byKey(const ValueKey('chat-send-button')));
    await tester.pumpAndSettle();

    expect(repository.sentTexts, hasLength(1));
    expect(find.byKey(const ValueKey('chat-send-error')), findsOneWidget);
    expect(find.textContaining('fake permission denied'), findsOneWidget);
    expect(find.text('Mensaje enviado y confirmado por Firebase'), findsNothing);
    await repository.dispose();
  });

  testWidgets('Social shows the mock feed and labels unavailable private media',
      (tester) async {
    final repository = FakeSocialRepository(posts: mockSocialRepository.posts);
    await tester.pumpWidget(authenticatedWidgetApp(socialRepository: repository));
    await tester.tap(find.text('Social'));
    await tester.pumpAndSettle();

    expect(find.text('Publicación de prueba'), findsOneWidget);
    expect(find.textContaining('vista previa privada pendiente'), findsOneWidget);
    expect(find.textContaining('feed de solo lectura desde social_test'), findsOneWidget);
    expect(repository.loadedUids, ['widget-user']);

    await tester.tap(find.text('Cámara'));
    await tester.pump();
    expect(find.byKey(const ValueKey('capture-photo')), findsOneWidget);
  });

  testWidgets('camera capture path is rendered as a local image preview', (tester) async {
    const path = '/private/cache/omnistudio_capture.jpg';
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: CapturedPhotoPreview(path: path)),
    ));

    final preview = tester.widget<Image>(find.byKey(const ValueKey('captured-photo-preview')));
    expect((preview.image as FileImage).file.path, path);
    expect(preview.fit, BoxFit.contain);
  });

  testWidgets('home cards identify active Chat and visibly pending Social scope', (tester) async {
    await tester.pumpWidget(authenticatedWidgetApp());
    expect(find.text('Chat · texto y mensajes en tiempo real'), findsOneWidget);
    expect(find.text('Feed de solo lectura · cámara local'), findsOneWidget);
    await tester.tap(find.text('Chat'));
    await tester.pumpAndSettle();
    expect(find.text('Chat · canales y mensajes en tiempo real. Envío de texto disponible; adjuntos, llamadas, reacciones y cambios de grupos siguen pendientes.'), findsOneWidget);
  });
}
