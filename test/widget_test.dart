import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:omnistudio_flutter_prototype/auth/auth_gateway.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_attachment_picker.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_repository.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_screen.dart';
import 'package:omnistudio_flutter_prototype/chat/omnistudio_chat_home_screen.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_message_schema.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_video_player.dart';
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
  Future<LocalChatAttachment?> pickGif() async => null;

  @override
  Future<LocalChatAttachment?> pickVideo() async => video;

  @override
  Future<LocalChatAttachment?> pickFile() async => null;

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

  @override bool get isInitialized => initialized;
  @override bool get isPlaying => playing;
  @override double get aspectRatio => 16 / 9;
  @override String? get error => null;
  @override Widget buildVideo() => const ColoredBox(
        key: ValueKey('fake-chat-video-surface'), color: Colors.black);
  @override Future<void> initialize() async {
    initialized = true;
    for (final listener in List<VoidCallback>.of(listeners)) { listener(); }
  }
  @override Future<void> play() async {
    playing = true;
    for (final listener in List<VoidCallback>.of(listeners)) { listener(); }
  }
  @override Future<void> pause() async {
    playing = false;
    for (final listener in List<VoidCallback>.of(listeners)) { listener(); }
  }
  @override void addListener(VoidCallback listener) => listeners.add(listener);
  @override void removeListener(VoidCallback listener) => listeners.remove(listener);
  @override Future<void> dispose() async { disposed = true; }
}

class FakeChatVideoControllerFactory implements ChatVideoControllerFactory {
  FakeChatVideoController? controller;
  Uri? receivedSource;
  @override ChatVideoController create(Uri source) {
    receivedSource = source;
    return controller = FakeChatVideoController();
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
    final documentsDirectory = Directory(
      '${Directory.current.path}/.dart_tool/omnistudio-widget-test-$pid-${DateTime.now().microsecondsSinceEpoch}',
    );
    await tester.runAsync(() => documentsDirectory.create(recursive: true));
    const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProviderChannel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return documentsDirectory.path;
      }
      return null;
    });
    SharedPreferences.setMockInitialValues({});
    await SharedPreferences.getInstance();
    addTearDown(() async {
      messenger.setMockMethodCallHandler(pathProviderChannel, null);
      await tester.runAsync(() async {
        if (await documentsDirectory.exists()) {
          await documentsDirectory.delete(recursive: true);
        }
      });
    });
    await tester.pumpWidget(authenticatedWidgetApp());

    await tester.tap(find.byKey(const ValueKey('open-navigation-menu')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final drawerList = find.descendant(
      of: find.byType(Drawer),
      matching: find.byType(Scrollable),
    );
    final documentsItem = find.byKey(const ValueKey('drawer-item-documentos'));
    await tester.scrollUntilVisible(documentsItem, 240, scrollable: drawerList);
    await tester.tap(documentsItem);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // The documents screen can still be resolving its local directory here.
    // Its persistent action identifies the module without coupling this
    // navigation test to the asynchronous filesystem-backed search field.
    expect(find.text('Nuevo documento'), findsOneWidget);
    expect(find.byKey(const ValueKey('social-feed-search')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('open-navigation-menu')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final musicItem = find.byKey(const ValueKey('drawer-item-musica'));
    await tester.scrollUntilVisible(musicItem, 240, scrollable: drawerList);
    await tester.tap(musicItem);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Importar audio'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('open-navigation-menu')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final downloadsItem = find.byKey(const ValueKey('drawer-item-descargas-ajustes'));
    await tester.scrollUntilVisible(downloadsItem, 240, scrollable: drawerList);
    await tester.tap(downloadsItem);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Descargar'), findsOneWidget);
    await tester.tap(find.text('Ajustes'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final settingsTabContext = tester.element(find.text('Ajustes'));
    expect(DefaultTabController.of(settingsTabContext).index, 1);
  });

  testWidgets('Chat watches messages and sends text only after explicit tap',
      (tester) async {
    final repository = FakeChatRepository(
      channels: mockChatRepository.channels,
      messages: mockChatRepository.messages,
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

    expect(find.text('Equipo'), findsOneWidget);
    expect(find.text('Tus conversaciones'), findsOneWidget);
    expect(find.text('Normal'), findsOneWidget);
    expect(find.text('Privado'), findsOneWidget);
    expect(find.text('Grupos'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-channel-search')), findsOneWidget);
    expect(repository.loadedUids, ['widget-user']);

    await tester.tap(find.byKey(const ValueKey('chat-channel-channel-1')));
    await tester.pumpAndSettle();
    expect(find.text('Hola desde el mock'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-add-reaction-message-1')), findsOneWidget);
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
    expect(find.text('Mensaje guardado localmente y aceptado por al menos un servicio. La sincronización completa continúa en segundo plano.'), findsOneWidget);
    expect(find.text('Mi mensaje'), findsOneWidget);
    await repository.dispose();
  });

  testWidgets('Chat search filters messages by text and participant', (tester) async {
    final repository = FakeChatRepository(
      channels: mockChatRepository.channels,
      messages: mockChatRepository.messages,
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

  testWidgets('Chat searches only the conversations already loaded', (tester) async {
    final repository = FakeChatRepository(
      channels: const [
        ChatChannel(id: 'channel-project', name: 'Proyecto', description: 'Equipo escolar'),
        ChatChannel(id: 'channel-family', name: 'Familia', lastMessage: 'Nos vemos luego'),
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

    expect(find.byKey(const ValueKey('chat-channel-channel-project')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-channel-channel-family')), findsOneWidget);
    expect(repository.loadedUids, ['widget-user']);

    await tester.enterText(find.byKey(const ValueKey('chat-channel-search')), 'proy');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-channel-channel-project')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-channel-channel-family')), findsNothing);
    expect(repository.loadedUids, ['widget-user']);

    await tester.enterText(find.byKey(const ValueKey('chat-channel-search')), 'no-coincide');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-channel-search-empty')), findsOneWidget);
    expect(repository.loadedUids, ['widget-user']);
    await repository.dispose();
  });

  testWidgets('Chat shows actual repository write errors without false confirmation',
      (tester) async {
    final repository = FakeChatRepository(
      channels: mockChatRepository.channels,
      sendError: Exception('fake permission denied'),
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
    await tester.tap(find.byKey(const ValueKey('chat-channel-channel-1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('chat-message-input')), 'No simulado');
    await tester.pump();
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
    expect(find.text('Archivo guardado localmente y aceptado por al menos un servicio. La sincronización completa continúa en segundo plano.'), findsOneWidget);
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

  testWidgets('video attachment plays and pauses through its uploaded URL', (tester) async {
    const video = ChatMessage(
      id: 'video-stage2', channelId: 'group-1', senderName: 'Ana',
      senderEmail: 'ana@example.test', text: 'Clip', timestamp: 10,
      mediaType: 'video', mediaUrl: 'https://media.example.test/clip.mp4',
      mediaThumbnail: 'https://media.example.test/frame.jpg',
    );
    final repository = FakeChatRepository(
      channels: const [ChatChannel(id: 'group-1', name: 'Equipo', isGroup: true)],
      messages: const [video],
    );
    final factory = FakeChatVideoControllerFactory();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ChatScreen(
      uid: 'widget-user', email: 'test@example.test', repository: repository,
      videoControllerFactory: factory,
    ))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-channel-group-1')));
    await tester.pumpAndSettle();
    expect(find.text('Video · reproducción pendiente'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('chat-video-open-video-stage2')));
    await tester.pumpAndSettle();
    expect(factory.receivedSource, Uri.parse(video.mediaUrl!));
    expect(find.byKey(const ValueKey('fake-chat-video-surface')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chat-video-play-pause')));
    await tester.pumpAndSettle();
    expect(factory.controller!.playing, isTrue);
    await tester.tap(find.byKey(const ValueKey('chat-video-play-pause')));
    await tester.pumpAndSettle();
    expect(factory.controller!.playing, isFalse);
    await repository.dispose();
  });

  testWidgets('visible reaction selector writes a reaction scoped to this UID', (tester) async {
    final repository = FakeChatRepository(
      channels: const [ChatChannel(id: 'group-1', name: 'Equipo', isGroup: true)],
      messages: const [ChatMessage(
        id: 'message-react', channelId: 'group-1', senderName: 'Ana',
        senderEmail: 'ana@example.test', text: 'Hola', timestamp: 10,
      )],
    );
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ChatScreen(
      uid: 'widget-user', email: 'test@example.test', repository: repository,
    ))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-channel-group-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-add-reaction-message-react')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Reaccionar 😂'));
    await tester.pumpAndSettle();
    expect(repository.reactionWrites, [(
      uid: 'widget-user', channelId: 'group-1',
      messageId: 'message-react', reaction: '😂',
    )]);
    expect(repository.reactionsByMessageAndUid['group-1/message-react'], {'widget-user': '😂'});
    await repository.setReaction(
      uid: 'another-member', channelId: 'group-1',
      messageId: 'message-react', reaction: '😂',
    );
    await tester.pumpAndSettle();
    expect(repository.reactionsByMessageAndUid['group-1/message-react'], {
      'widget-user': '😂', 'another-member': '😂',
    });
    expect(find.text('😂 2'), findsOneWidget);
    await repository.dispose();
  });

  test('voice-note serializer requires sender UID and valid waveform', () {
    final message = betaChatVoiceNoteMessage(
      messageId: 'voice-1', channelId: 'channel-1', senderId: 'uid-1',
      senderName: 'Cris', senderEmail: 'cris@example.test', timestamp: 10,
      mediaUrl: 'https://media.example.test/voice.ogg', durationMs: 5120,
      waveform: const [0.1, 0.4, 0.8],
    );
    final parsed = ChatMessage.fromMap('key', 'channel-1', message);
    expect(parsed.mediaType, 'audio');
    expect(parsed.audioDurationMs, 5120);
    expect(parsed.audioWaveform, [0.1, 0.4, 0.8]);
    expect(() => betaChatVoiceNoteMessage(
      messageId: 'voice-1', channelId: 'channel-1', senderId: '',
      senderName: 'Cris', senderEmail: 'cris@example.test', timestamp: 10,
      mediaUrl: 'https://media.example.test/voice.ogg', durationMs: 5120,
      waveform: const [0.1],
    ), throwsArgumentError);
  });

  testWidgets('Social shows the mock feed and labels unavailable private media',
      (tester) async {
    final repository = FakeSocialRepository(posts: mockSocialRepository.posts);
    await tester.pumpWidget(authenticatedWidgetApp(socialRepository: repository));
    await tester.tap(find.text('Social'));
    await tester.pumpAndSettle();

    expect(find.text('Publicación de prueba'), findsOneWidget);
    expect(find.textContaining('Imagen de publicación clásica'), findsOneWidget);
    expect(find.textContaining('publicaciones de texto'), findsOneWidget);
    expect(repository.loadedUids, ['widget-user']);

    await tester.tap(find.text('Cámara'));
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
    expect(find.text('Publicación de prueba'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('social-feed-search')), 'sin-coincidencia');
    await tester.pumpAndSettle();
    expect(find.text('No hay publicaciones que coincidan con la búsqueda.'), findsOneWidget);
  });

  testWidgets('camera capture path is rendered as a local image preview', (tester) async {
    const path = '/private/cache/omnistudio_capture.jpg';
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: CapturedPhotoPreview(path: path, fit: BoxFit.cover)),
    ));

    final preview = tester.widget<Image>(find.byKey(const ValueKey('captured-photo-preview')));
    expect((preview.image as FileImage).file.path, path);
    expect(preview.fit, BoxFit.cover);
  });

  testWidgets('home cards identify active Chat and visibly pending Social scope', (tester) async {
    await tester.pumpWidget(authenticatedWidgetApp());
    expect(find.text('Chat · texto, medios, notas de voz, reacciones y búsqueda'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Feed · publicaciones, Me gusta y búsqueda'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Feed · publicaciones, Me gusta y búsqueda'), findsOneWidget);
    await tester.tap(find.text('Chat'));
    await tester.pumpAndSettle();
    expect(find.byType(OmniStudioChatHomeScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('section-title-chat')), findsOneWidget);
    expect(find.text('Tus conversaciones'), findsNothing);
    expect(find.byKey(const ValueKey('chat-channel-search')), findsNothing);
  });
}

  