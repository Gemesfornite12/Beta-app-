import 'package:stream_chat_flutter/stream_chat_flutter.dart';
import 'package:stream_chat_persistence/stream_chat_persistence.dart';

import 'stream_chat_session.dart';

/// Owns one Stream client for the signed-in Firebase user and sends messages
/// with the stable local outbox ID shared by Firebase.
class StreamChatBridge {
  StreamChatBridge._({StreamChatSessionService? sessionService})
      : _sessionService = sessionService ?? StreamChatSessionService();

  static final StreamChatBridge instance = StreamChatBridge._();

  final StreamChatSessionService _sessionService;
  StreamChatClient? _client;

  StreamChatClient? get client => _client;

  Future<StreamChatClient> connect({
    required String uid,
    required String displayName,
  }) async {
    if (uid.trim().isEmpty) throw StateError('UID Firebase vacío.');
    final current = _client;
    if (current?.state.currentUser?.id == uid) return current!;

    if (current?.state.currentUser != null) {
      await current!.disconnectUser();
    }
    _client = null;

    final initialSession =
        await _sessionService.createSession(expectedUserId: uid);
    StreamChatSession? unusedInitialSession = initialSession;
    final client = StreamChatClient(
      initialSession.apiKey,
      logLevel: Level.OFF,
    )..chatPersistenceClient = StreamChatPersistenceClient(
        logLevel: Level.OFF,
        connectionMode: ConnectionMode.regular,
      );

    await client.connectUserWithProvider(
      User(id: uid, name: displayName.trim().isEmpty ? uid : displayName.trim()),
      (requestedUid) async {
        if (requestedUid != uid) {
          throw StateError('Stream solicitó un UID distinto al usuario Firebase.');
        }
        final session = unusedInitialSession;
        if (session != null) {
          unusedInitialSession = null;
          return session.token;
        }
        final refreshed =
            await _sessionService.createSession(expectedUserId: uid);
        if (refreshed.apiKey != initialSession.apiKey ||
            refreshed.userId != uid) {
          throw const FormatException('La renovación de Stream no coincide con la sesión.');
        }
        return refreshed.token;
      },
    );
    _client = client;
    return client;
  }

  Future<void> sendText({
    required String uid,
    required String displayName,
    required String channelId,
    required String channelName,
    required List<String> memberUids,
    required String messageId,
    required String text,
  }) async {
    final channel = await _channel(
      uid: uid,
      displayName: displayName,
      channelId: channelId,
      channelName: channelName,
      memberUids: memberUids,
    );
    final response = await channel.sendMessage(
      Message(
        id: messageId,
        text: text,
        extraData: {'firebase_message_id': messageId},
      ),
    );
    if (response.message.id != messageId) {
      throw StateError('Stream no confirmó el identificador estable del mensaje.');
    }
  }

  Future<void> sendAttachment({
    required String uid,
    required String displayName,
    required String channelId,
    required String channelName,
    required List<String> memberUids,
    required String messageId,
    required String caption,
    required String mediaType,
    required String mediaUrl,
    required String mimeType,
    String? thumbnailUrl,
    String? fileName,
  }) async {
    final type = switch (mediaType) {
      'image' || 'gif' => 'image',
      'video' => 'video',
      'audio' => 'audio',
      'document' => 'file',
      _ => throw ArgumentError.value(mediaType, 'mediaType'),
    };
    if (mediaUrl.trim().isEmpty) {
      throw ArgumentError('La URL del archivo no puede estar vacía.');
    }
    final channel = await _channel(
      uid: uid,
      displayName: displayName,
      channelId: channelId,
      channelName: channelName,
      memberUids: memberUids,
    );
    final attachment = Attachment(
      type: type,
      assetUrl: mediaUrl,
      imageUrl: type == 'image' ? mediaUrl : null,
      thumbUrl: thumbnailUrl,
      title: fileName,
      extraData: {
        'mime_type': mimeType,
        'original_media_type': mediaType,
      },
    );
    final response = await channel.sendMessage(
      Message(
        id: messageId,
        text: caption,
        attachments: [attachment],
        extraData: {
          'firebase_message_id': messageId,
          'original_file_name': fileName ?? '',
        },
      ),
    );
    if (response.message.id != messageId) {
      throw StateError('Stream no confirmó el identificador estable del adjunto.');
    }
  }

  Future<Channel> _channel({
    required String uid,
    required String displayName,
    required String channelId,
    required String channelName,
    required List<String> memberUids,
  }) async {
    if (!RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(channelId)) {
      throw ArgumentError.value(channelId, 'channelId', 'ID de canal no válido para Stream.');
    }
    final members = <String>{
      uid,
      ...memberUids.map((member) => member.trim()).where((member) => member.isNotEmpty),
    };
    if (members.length < 2) {
      throw StateError(
        'No se puede crear el canal Stream sin los UID verificados de todos sus participantes.',
      );
    }
    final client = await connect(uid: uid, displayName: displayName);
    final channel = client.channel(
      'messaging',
      id: channelId,
      extraData: {
        'members': members.toList(growable: false),
        if (channelName.trim().isNotEmpty) 'name': channelName.trim(),
        'firebase_channel_id': channelId,
      },
    );
    await channel.watch();
    return channel;
  }

  Future<void> disconnect() async {
    final current = _client;
    _client = null;
    if (current?.state.currentUser != null) {
      await current!.disconnectUser();
    }
  }
}
