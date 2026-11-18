import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
      caption: 'PublicaciÃ³n de prueba',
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
  Future<LocalChatAttachment?> pickGif() async => null;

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

    final drawerList = find.descendant(
      of: find.byType(Drawer),
      matching: find.byType(Scrollable),
    );
    for (final section in BetaSection.values) {
      final item = find.byKey(ValueKey('drawer-item-${section.id}'));
      await tester.scrollUntilVisible(item, 240, scrollable: drawerList);
      expect(item, findsOneWidget);
      expect(find.text(section.label), findsWidgets);
    }
  });

  testWidgets('local productivity modules open from navigation', (tester) async {
    debugPrint('DIAG local-modules: start');
    final documentsDirectory = Directory(
      '${Directory.current.path}/.dart_tool/omnistudio-widget-test-${pid}-${DateTime.now().microsecondsSinceEpoch}',
    );
    await documentsDirectory.create(recursive: true);
    debugPrint('DIAG local-modules: workspace temp directory ready');
    const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProviderChannel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return documentsDirectory.path;
      }
      return null;
    });
    addTearDown(() async {
      messenger.setMockMethodCallHandler(pathProviderChannel, null);
      if (await documentsDirectory.exists()) {
        await documentsDirectory.delete(recursive: true);
      }
    });
    await tester.pumpWidget(authenticatedWidgetApp());
    debugPrint('DIAG local-modules: app mounted');

    await tester.tap(find.byKey(const ValueKey('open-navigation-menu')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    debugPrint('DIAG local-modules: documents drawer opened');
    await tester.tap(find.byKey(const ValueKey('drawer-item-documentos')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // The document screen owns an indeterminate loading indicator while its
    // local directory is being resolved; pump a frame without waiting for all
    // animations in the app to become idle.
    for (var attempt = 0;
        attempt < 60 && find.text('Buscar documentos').evaluate().isEmpty;
        attempt++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Nuevo documento'), findsOneWidget);
    expect(find.byKey(const ValueKey('social-feed-search')), findsNothing);
    expect(find.text('Buscar documentos'), findsOneWidget);
    debugPrint('DIAG local-modules: documents screen ready');

    await tester.tap(find.byKey(const ValueKey('open-navigation-menu')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    debugPrint('DIAG local-modules: music drawer opened');
    await tester.tap(find.byKey(const ValueKey('drawer-item-musica')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Importar audio'), findsOneWidget);
    debugPrint('DIAG local-modules: music screen ready');

    await tester.tap(find.byKey(const ValueKey('open-navigation-menu')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final drawerList = find.descendant(
      of: find.byType(Drawer),
      matching: find.byType(Scrollable),
    );
    final downloadsItem = find.byKey(const ValueKey('drawer-item-descargas-ajustes'));
    debugPrint('DIAG local-modules: before scroll to downloads/settings');
    await tester.scrollUntilVisible(downloadsItem, 240, scrollable: drawerList);
    debugPrint('DIAG local-modules: downloads/settings item visible');
    await tester.tap(downloadsItem);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Descargar'), findsOneWidget);
    debugPrint('DIAG local-modules: downloads screen ready');
    debugPrint('DIAG local-modules: before settings tab tap');
    await tester.tap(find.text('Ajustes'));
    debugPrint('DIAG local-modules: settings tab tapped');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Preferencias de este dispositivo'), findsOneWidget);
    debugPrint('DIAG local-modules: settings screen ready');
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
    expect(find.textContaining('conversaciones directas y grupos en tiempo real'), findsOneWidget);
    expect(repository.loadedUids, ['widget-user']);

    await tester.tap(find.byKey(const ValueKey('chat-channel-channel-1')));
    await tester.pumpAndSettle();
    expect(find.text('Hola desde el mock'), findsOneWidget);
    expect(find.textContaining('reacciones bÃ¡sicas'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-back-to-channels')), findsOneWidget);
    expect(repository.watchedChannels, ['channel-1']);
    expect(repository.sentTexts, isEmpty);

    repository.publishMessage(const ChatMessage(
      id: 'live-2',
      channelId: 'channel-1',
      senderName: 'Leo',
      senderEmail: 'leo@example.test',
      text: 'LlegÃ³ en vivo',
      timestamp: 20,
    ));
    await tester.pump();
    expect(find.text('LlegÃ³ en vivo'), findsOneWidget);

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

  testWidgets('Chat search filters messages by text and participant', (tester) async {
    final repository = FakeChatRepository(
      channels: mockChatRepository.channels,
      messages: mockChatRepository.messages,
    );
    await tester.pumpWidget(authenticatedWidgetApp(chatRepository: repository));
    await tester.tap(find.text('Chat'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-channel-channel-1')));
    await tester.pumpAndSettle();

    expect(find.text('Hola desde el mock'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('chat-message-search')), 'ana');
    await tester.pumpAndSettle();
    expect(find.text('Hola desde el mock'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('chat-message-search')), 'no-existe');
    await tester.pumpAndSettle();
    expect(find.text('No hay coincidencias'), findsOneWidget);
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

  testWidgets('direct and group channels show their last-message preview and send media to that channel',
      (tester) async {
    final channels = [
      const ChatChannel(
        id: 'direct-1',
        name: 'Amiga',
        isDirect: true,
        lastMessage: 'ð· Foto adjunta',
        lastMessageTimestamp: 30,
        lastMessageMediaType: 'image',
        lastMessageMediaUrl: 'https://media.example.test/latest.jpg',
      ),
      const ChatChannel(
        id: 'group-1',
        name: 'Equipo',
        isGroup: true,
        lastMessage: 'ð­ GIF adjunto',
        lastMessageTimestamp: 20,
        lastMessageMediaType: 'gif',
        lastMessageMediaUrl: 'https://media.example.test/latest.gif',
      ),
    ];
    final repository = FakeChatRepository(channels: channels);
    final picker = FakeChatAttachmentPicker()
      ..image = const LocalChatAttachment(
        filePath: '/mock/selected.gif',
        fileName: 'selected.gif',
        mimeType: 'image/gif',
        mediaType: 'gif',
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

    expect(find.text('ð· Foto adjunta'), findsOneWidget);
    expect(find.text('ð­ GIF adjunto'), findsOneWidget);
    expect(find.byIcon(Icons.image_outlined), findsOneWidget);
    expect(find.text('GIF'), findsOneWidget);
    final latestGifPreview = tester.widget<Image>(
      find.byKey(const ValueKey('chat-channel-preview-group-1')),
    );
    expect((latestGifPreview.image as NetworkImage).url,
        'https://media.example.test/latest.gif');

    await tester.tap(find.byKey(const ValueKey('chat-channel-group-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-attach-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pick-chat-image')));
    await tester.pumpAndSettle();
    expect(find.text('GIF animado listo para revisar'), findsOneWidget);
    expect(repository.sentAttachments, isEmpty);
    await tester.tap(find.byKey(const ValueKey('chat-send-button')));
    await tester.pumpAndSettle();
    expect(repository.sentAttachments.single.channelId, 'group-1');
    expect(repository.sentAttachments.single.mediaType, 'gif');

    // Let the success SnackBar time out before tapping controls at the bottom
    // of the next conversation; it can otherwise intercept the hit test.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-back-to-channels')));
    await tester.pumpAndSettle();
    picker.image = const LocalChatAttachment(
      filePath: '/mock/selected.jpg',
      fileName: 'selected.jpg',
      mimeType: 'image/jpeg',
      mediaType: 'image',
    );
    await tester.tap(find.byKey(const ValueKey('chat-channel-direct-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-attach-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pick-chat-image')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-send-button')));
    await tester.pumpAndSettle();
    expect(repository.sentAttachments.last.channelId, 'direct-1');
    expect(repository.sentAttachments.last.mediaType, 'image');
    await repository.dispose();
  });

  testWidgets('GIF messages render the uploaded animated media URL as their preview',
      (tester) async {
    final repository = FakeChatRepository(
      channels: const [ChatChannel(id: 'group-1', name: 'Equipo', isGroup: true)],
      messages: const [
        ChatMessage(
          id: 'gif-1',
          channelId: 'group-1',
          senderName: 'Ana',
          senderEmail: 'ana@example.test',
          text: 'ð­ GIF adjunto',
          timestamp: 10,
          mediaType: 'gif',
          mediaUrl: 'https://media.example.test/reaction.gif',
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ChatScreen(
          uid: 'widget-user',
          email: 'test@example.test',
          repository: repository,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-channel-group-1')));
    await tester.pumpAndSettle();

    expect(find.text('GIF animado'), findsOneWidget);
    final preview = tester.widget<Image>(
      find.byKey(const ValueKey('chat-media-preview-gif-1')),
    );
    expect((preview.image as NetworkImage).url,
        'https://media.example.test/reaction.gif');
    expect(find.text('ð­ GIF adjunto'), findsOneWidget);
    await repository.dispose();
  });

  testWidgets('opening and receiving messages follows latest unless scrolled up, then jump button returns',
      (tester) async {
    final initial = List<ChatMessage>.generate(
      24,
      (index) => ChatMessage(
        id: 'older-$index',
        channelId: 'group-scroll',
        senderName: 'Ana',
        senderEmail: 'ana@example.test',
        text: 'Mensaje anterior $index ' * 5,
        timestamp: index + 1,
      ),
    );
    final repository = FakeChatRepository(
      channels: const [ChatChannel(id: 'group-scroll', name: 'Grupo', isGroup: true)],
      messages: initial,
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ChatScreen(
          uid: 'widget-user',
          email: 'test@example.test',
          repository: repository,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-channel-group-scroll')));
    await tester.pumpAndSettle();

    expect(
      find.text(List<String>.filled(5, 'Mensaje anterior 23 ').join()),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('chat-jump-to-latest')), findsNothing);
    await tester.drag(find.byKey(const ValueKey('chat-message-list')), const Offset(0, 1200));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-to-latest')), findsOneWidget);

    repository.publishMessage(const ChatMessage(
      id: 'newest-live',
      channelId: 'group-scroll',
      senderName: 'Leo',
      senderEmail: 'leo@example.test',
      text: 'Mensaje nuevo mientras leo arriba',
      timestamp: 100,
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-to-latest')), findsOneWidget);
    expect(find.text('Mensaje nuevo mientras leo arriba'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('chat-jump-to-latest')));
    await tester.pumpAndSettle();
    expect(find.text('Mensaje nuevo mientras leo arriba'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-jump-to-latest')), findsNothing);
    await repository.dispose();
  });

  testWidgets('Social shows the mock feed and labels unavailable private media',
      (tester) async {
    final repository = FakeSocialRepository(posts: mockSocialRepository.posts);
    await tester.pumpWidget(authenticatedWidgetApp(socialRepository: repository));
    await tester.tap(find.text('Social'));
    await tester.pumpAndSettle();

    expect(find.text('PublicaciÃ³n de prueba'), findsOneWidget);
    expect(find.textContaining('vista previa privada pendiente'), findsOneWidget);
    expect(find.textContaining('publicaciones de texto'), findsOneWidget);
    expect(repository.loadedUids, ['widget-user']);

    await tester.tap(find.text('CÃ¡mara'));
    await tester.pump();
    expect(find.byKey(const ValueKey('capture-photo')), findsOneWidget);
  });

  testWidgets('Social search filters feed by author, caption and topic', (tester) async {
    final repository = FakeSocialRepository(posts: mockSocialRepository.posts);
    await tester.pumpWidget(authenticatedWidgetApp(socialRepository: repository));
    await tester.tap(find.text('Social'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey('social-feed-search')), 'amiga');
    await tester.pumpAndSettle();
    expect(find.text('PublicaciÃ³n de prueba'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('social-feed-search')), 'sin-coincidencia');
    await tester.pumpAndSettle();
    expect(find.text('No hay publicaciones que coincidan con la bÃºsqueda.'), findsOneWidget);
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
    expect(find.text('Chat Â· texto, medios, GIFs, reacciones y bÃºsqueda'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Feed Â· publicaciones, Me gusta y bÃºsqueda'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Feed Â· publicaciones, Me gusta y bÃºsqueda'), findsOneWidget);
    await tester.tap(find.text('Chat'));
    await tester.pumpAndSettle();
    expect(find.textContaining('conversaciones directas y grupos en tiempo real'), findsOneWidget);
  });
}
