import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/auth/auth_gateway.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_attachment_picker.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_repository.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_screen.dart';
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

class FakeChatAttachmentPicker implements ChatAttachmentPicker {
  LocalChatAttachment? image;
  LocalChatAttachment? video;
  final List<LocalChatAttachment> deletedPreviews = [];

  @override
  Future<LocalChatAttachment?> pickImage() async => image;

  @override
  Future<LocalChatAttachment?> pickVideo() async => video;

  @override
  Future<void> deleteTemporaryPreview(LocalChatAttachment attachment) async {
    deletedPreviews.add(attachment);
  }
}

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
    expect(find.textContaining('texto, imágenes y videos'), findsOneWidget);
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

  testWidgets('Chat uploads a selected video only on Send and confirms after the mock write',
      (tester) async {
    final gate = Completer<void>();
    final repository = FakeChatRepository(
      channels: mockChatRepository.channels,
      attachmentGate: gate.future,
    );
    final picker = FakeChatAttachmentPicker()
      ..video = const LocalChatAttachment(
        filePath: '/mock/selected.mp4',
        fileName: 'selected.mp4',
        mimeType: 'video/mp4',
        mediaType: 'video',
        thumbnailPath: '/mock/real-frame.jpg',
      );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ChatScreen(
          uid: 'widget-user',
          email: 'test@example.test',
          repository: repository,
          attachmentPicker: picker,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-channel-channel-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-attach-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pick-chat-video')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('chat-attachment-preview')), findsOneWidget);
    final preview = tester.widget<Image>(
      find.byKey(const ValueKey('chat-attachment-preview-image')),
    );
    expect((preview.image as FileImage).file.path, '/mock/real-frame.jpg');
    expect(repository.sentAttachments, isEmpty);

    await tester.enterText(find.byKey(const ValueKey('chat-message-input')), 'Clip real');
    await tester.tap(find.byKey(const ValueKey('chat-send-button')));
    await tester.pump();
    expect(repository.sentAttachments, hasLength(1));
    expect(repository.sentAttachments.single, (
      uid: 'widget-user',
      channelId: 'channel-1',
      filePath: '/mock/selected.mp4',
      fileName: 'selected.mp4',
      mimeType: 'video/mp4',
      mediaType: 'video',
      thumbnailPath: '/mock/real-frame.jpg',
      caption: 'Clip real',
    ));
    expect(find.text('Archivo enviado y confirmado por Firebase'), findsNothing);

    gate.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Archivo enviado y confirmado por Firebase'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-attachment-preview')), findsNothing);
    expect(picker.deletedPreviews, hasLength(1));
    await repository.dispose();
  });

  testWidgets('Chat surfaces a mock attachment-upload/write failure without false success',
      (tester) async {
    final repository = FakeChatRepository(
      channels: mockChatRepository.channels,
      attachmentError: StateError('secure upload rejected with HTTP 413'),
    );
    final picker = FakeChatAttachmentPicker()
      ..image = const LocalChatAttachment(
        filePath: '/mock/selected.jpg',
        fileName: 'selected.jpg',
        mimeType: 'image/jpeg',
        mediaType: 'image',
      );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ChatScreen(
          uid: 'widget-user',
          email: 'test@example.test',
          repository: repository,
          attachmentPicker: picker,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-channel-channel-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-attach-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pick-chat-image')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-send-button')));
    await tester.pumpAndSettle();

    expect(repository.sentAttachments, hasLength(1));
    expect(find.textContaining('secure upload rejected with HTTP 413'), findsOneWidget);
    expect(find.text('Archivo enviado y confirmado por Firebase'), findsNothing);
    expect(find.byKey(const ValueKey('chat-attachment-preview')), findsOneWidget);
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
    expect(find.textContaining('publicaciones de texto'), findsOneWidget);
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
    expect(find.text('Chat · texto, imágenes y videos en tiempo real'), findsOneWidget);
    expect(find.text('Feed, texto y Me gusta · cámara local'), findsOneWidget);
    await tester.tap(find.text('Chat'));
    await tester.pumpAndSettle();
    expect(find.text('Chat · canales y mensajes en tiempo real. Puedes enviar texto, imágenes y videos. Notas de voz, llamadas, reacciones y cambios de grupos siguen pendientes.'), findsOneWidget);
  });
}
