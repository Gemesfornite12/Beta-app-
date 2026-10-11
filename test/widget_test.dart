import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/auth/auth_gateway.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_attachment_picker.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_repository.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_screen.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_video_player.dart';
import 'package:omnistudio_flutter_prototype/main.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_repository.dart';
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

class FakeSaraConversationRepository implements SaraConversationRepository {
  final List<String> watchedUids = [];
  final List<String> sentUids = [];
  final List<String> sentTexts = [];

  @override
  Stream<List<SaraMessage>> watchHistory(String uid) {
    watchedUids.add(uid);
    return Stream.value(const <SaraMessage>[]);
  }

  @override
  Future<void> sendMessage(String uid, String text) async {
    sentUids.add(uid);
    sentTexts.add(text);
  }
}

Future<void> scrollDrawerItemIntoView(WidgetTester tester, BetaSection section) async {
  final drawerScrollable = find.descendant(
    of: find.byType(Drawer),
    matching: find.byType(Scrollable),
  );
  await tester.scrollUntilVisible(
    find.byKey(ValueKey('drawer-item-${section.id}')),
    100,
    scrollable: drawerScrollable,
  );
}

OmniStudioPrototypeApp authenticatedWidgetApp({
  FakeChatRepository? chatRepository,
  FakeSocialRepository? socialRepository,
  SaraConversationRepository? saraRepository,
}) => OmniStudioPrototypeApp(
      authGateway: FakeAuthGateway(
        initialUser: const AuthIdentity(uid: 'widget-user', email: 'test@example.test'),
      ),
      chatRepository: chatRepository ?? mockChatRepository,
      socialRepository: socialRepository ?? mockSocialRepository,
      saraRepository: saraRepository ?? FakeSaraConversationRepository(),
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

class FakeChatVideoController implements ChatVideoController {
  bool initialized = false;
  bool playing = false;
  bool disposed = false;
  final listeners = <VoidCallback>[];

  @override
  bool get isInitialized => initialized;
  @override
  bool get isPlaying => playing;
  @override
  double get aspectRatio => 16 / 9;
  @override
  String? get error => null;
  @override
  Widget buildVideo() => const ColoredBox(
        key: ValueKey('fake-chat-video-surface'),
        color: Colors.black,
      );
  @override
  Future<void> initialize() async {
    initialized = true;
    for (final listener in List<VoidCallback>.of(listeners)) { listener(); }
  }
  @override
  Future<void> play() async {
    playing = true;
    for (final listener in List<VoidCallback>.of(listeners)) { listener(); }
  }
  @override
  Future<void> pause() async {
    playing = false;
    for (final listener in List<VoidCallback>.of(listeners)) { listener(); }
  }
  @override
  void addListener(VoidCallback listener) => listeners.add(listener);
  @override
  void removeListener(VoidCallback listener) => listeners.remove(listener);
  @override
  Future<void> dispose() async { disposed = true; }
}

class FakeChatVideoControllerFactory implements ChatVideoControllerFactory {
  FakeChatVideoController? controller;
  Uri? receivedSource;
  @override
  ChatVideoController create(Uri source) {
    receivedSource = source;
    return controller = FakeChatVideoController();
  }
}

void main() {
  testWidgets('shows every major Beta section in the navigation menu', (tester) async {
    await tester.pumpWidget(authenticatedWidgetApp());
    await tester.tap(find.byKey(const ValueKey('open-navigation-menu')));
    await tester.pumpAndSettle();

    for (final section in BetaSection.values) {
      // Drawer ListView lazily builds off-screen rows; scroll each row into
      // its viewport before expecting its keyed element to exist.
      await scrollDrawerItemIntoView(tester, section);
      expect(find.byKey(ValueKey('drawer-item-${section.id}')), findsOneWidget);
      expect(find.text(section.label), findsWidgets);
    }
  });

  testWidgets('Documents opens the real TXT export screen', (tester) async {
    await tester.pumpWidget(authenticatedWidgetApp());
    await tester.tap(find.byKey(const ValueKey('open-navigation-menu')));
    await tester.pumpAndSettle();
    await scrollDrawerItemIntoView(tester, BetaSection.documentos);
    await tester.tap(find.byKey(const ValueKey('drawer-item-documentos')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('section-title-documentos')), findsOneWidget);
    expect(find.byKey(const ValueKey('document-title')), findsOneWidget);
    expect(find.byKey(const ValueKey('document-content')), findsOneWidget);
    expect(find.byKey(const ValueKey('export-document-txt')), findsOneWidget);
    expect(find.text('Siguiente fase · aún no conectado'), findsNothing);
  });

  testWidgets('Sara chat uses an injected repository in widget tests', (tester) async {
    final repository = FakeSaraConversationRepository();
    await tester.pumpWidget(authenticatedWidgetApp(saraRepository: repository));
    await tester.tap(find.byKey(const ValueKey('open-navigation-menu')));
    await tester.pumpAndSettle();
    await scrollDrawerItemIntoView(tester, BetaSection.sara);
    await tester.tap(find.byKey(const ValueKey('drawer-item-sara')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('section-title-sara')), findsOneWidget);
    expect(find.byKey(const ValueKey('sara-message-input')), findsOneWidget);
    expect(repository.watchedUids, ['widget-user']);
    await tester.enterText(find.byKey(const ValueKey('sara-message-input')), 'Hola Sara');
    await tester.tap(find.byKey(const ValueKey('sara-send-button')));
    await tester.pumpAndSettle();
    expect(repository.sentUids, ['widget-user']);
    expect(repository.sentTexts, ['Hola Sara']);
  });

  testWidgets('unported destinations remain honestly marked as placeholders', (tester) async {
    await tester.pumpWidget(authenticatedWidgetApp());

    for (final section in BetaSection.values.where((item) =>
        item != BetaSection.inicio &&
        item != BetaSection.socialCamera &&
        item != BetaSection.memberDirectory &&
        item != BetaSection.chat &&
        item != BetaSection.sara &&
        item != BetaSection.documentos)) {
      await tester.tap(find.byKey(const ValueKey('open-navigation-menu')));
      await tester.pumpAndSettle();
      await scrollDrawerItemIntoView(tester, section);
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
    expect(find.textContaining('texto, fotos, videos, GIFs y notas de voz'), findsOneWidget);
    expect(repository.loadedUids, ['widget-user']);

    await tester.tap(find.byKey(const ValueKey('chat-channel-channel-1')));
    await tester.pumpAndSettle();
    expect(find.text('Hola desde el mock'), findsOneWidget);
    expect(find.textContaining('puedes enviar texto, fotos, videos, GIFs y notas de voz'), findsOneWidget);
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
    await tester.pump(); // The Send button is conditionally built for non-empty text.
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
        lastMessage: '📷 Foto adjunta',
        lastMessageTimestamp: 30,
        lastMessageMediaType: 'image',
        lastMessageMediaUrl: 'https://media.example.test/latest.jpg',
      ),
      const ChatChannel(
        id: 'group-1',
        name: 'Equipo',
        isGroup: true,
        lastMessage: '🎭 GIF adjunto',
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

    expect(find.text('📷 Foto adjunta'), findsOneWidget);
    expect(find.text('🎭 GIF adjunto'), findsOneWidget);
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
          text: '🎭 GIF adjunto',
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
    expect(find.text('🎭 GIF adjunto'), findsOneWidget);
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
    final messageList = tester.widget<ListView>(
      find.byKey(const ValueKey('chat-message-list')),
    );
    expect(
      messageList.controller!.position.maxScrollExtent -
          messageList.controller!.position.pixels,
      lessThanOrEqualTo(1),
      reason: 'Jump-to-latest must settle at the current end after lazy layout.',
    );
    expect(find.byKey(const ValueKey('chat-jump-to-latest')), findsNothing);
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
    expect(find.text('Chat · texto, fotos, videos, GIFs y reproducción en tiempo real'), findsOneWidget);
    expect(find.text('Feed, texto y Me gusta · cámara local'), findsOneWidget);
    await tester.tap(find.text('Chat'));
    await tester.pumpAndSettle();
    expect(find.text('Equipo'), findsOneWidget);
  });
  testWidgets('video attachment plays and pauses through its uploaded URL', (tester) async {
    const video = ChatMessage(
      id: 'video-1', channelId: 'group-1', senderName: 'Ana',
      senderEmail: 'ana@example.test', text: 'Clip', timestamp: 10,
      mediaType: 'video', mediaUrl: 'https://media.example.test/clip.mp4',
      mediaThumbnail: 'https://media.example.test/frame.jpg',
    );
    final repository = FakeChatRepository(
      channels: const [ChatChannel(id: 'group-1', name: 'Equipo', isGroup: true)],
      messages: const [video],
    );
    final playerFactory = FakeChatVideoControllerFactory();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ChatScreen(
        uid: 'widget-user', email: 'test@example.test', repository: repository,
        videoControllerFactory: playerFactory,
      )),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-channel-group-1')));
    await tester.pumpAndSettle();
    expect(find.text('Video · reproducción pendiente'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('chat-video-open-video-1')));
    await tester.pumpAndSettle();
    expect(playerFactory.receivedSource, Uri.parse(video.mediaUrl!));
    expect(find.byKey(const ValueKey('fake-chat-video-surface')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chat-video-play-pause')));
    await tester.pumpAndSettle();
    expect(playerFactory.controller!.playing, isTrue);
    await tester.tap(find.byKey(const ValueKey('chat-video-play-pause')));
    await tester.pumpAndSettle();
    expect(playerFactory.controller!.playing, isFalse);
    await repository.dispose();
  });

  testWidgets('message reactions toggle via Beta schema', (tester) async {
    final repository = FakeChatRepository(
      channels: const [ChatChannel(id: 'group-1', name: 'Equipo', isGroup: true)],
      messages: const [ChatMessage(
        id: 'message-react', channelId: 'group-1', senderName: 'Ana',
        senderEmail: 'ana@example.test', text: 'Hola', timestamp: 10,
      )],
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ChatScreen(
        uid: 'widget-user', email: 'test@example.test', repository: repository,
      )),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-channel-group-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-add-reaction-message-react')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-reaction-option-😂')));
    await tester.pumpAndSettle();
    expect(repository.reactionWrites, [(
      uid: 'widget-user', channelId: 'group-1', messageId: 'message-react', emoji: '😂',
    )]);
    expect(find.text('😂'), findsOneWidget);
    await repository.dispose();
  });

}
