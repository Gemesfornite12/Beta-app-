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

  Future<List<Map<String, Object?>>> loadChannels({
    required String uid,
    required String displayName,
  }) async {
    final client = await connect(uid: uid, displayName: displayName);
    final channels = await client.queryChannels(
      filter: Filter.and([
        Filter.equal('type', 'messaging'),
        Filter.in_('members', [uid]),
      ]),
      channelStateSort: [SortOption<ChannelState>.desc('last_message_at')],
    ).first;
    return channels.map((channel) {
      final state = channel.state;
      final lastMessage = state?.lastMessage;
      final attachment = lastMessage == null || lastMessage.attachments.isEmpty
          ? null
          : lastMessage.attachments.first;
      final extra = attachment?.extraData ?? const <String, Object?>{};
      final originalType = extra['original_media_type'];
      final mediaType = originalType is String
          ? originalType
          : (attachment?.type ?? '');
      final members = state?.members
              .map((member) => member.userId ?? member.user?.id ?? '')
              .where((memberUid) => memberUid.isNotEmpty)
              .toSet() ??
          <String>{uid};
      final creatorUid = channel.createdBy?.id ?? '';
      return <String, Object?>{
        'id': channel.id ?? '',
        'name': channel.name ?? 'Conversación',
        'isDirect': channel.isOneToOne,
        'isGroup': channel.isGroup,
        'creatorUid': creatorUid,
        'membersByUid': {for (final memberUid in members) memberUid: true},
        'lastMessageText': lastMessage?.text ?? '',
        'lastMessageTimestamp':
            lastMessage?.createdAt.millisecondsSinceEpoch ?? 0,
        'lastMessageMediaType': mediaType,
        'lastMessageMediaUrl': attachment?.assetUrl ?? attachment?.imageUrl,
        'lastMessageMediaThumbnail': attachment?.thumbUrl,
      };
    }).where((channel) => (channel['id'] as String).isNotEmpty).toList();
  }

  Future<Stream<List<Map<String, Object?>>>> watchExistingMessages({
    required String uid,
    required String displayName,
    required String channelId,
  }) async {
    final client = await connect(uid: uid, displayName: displayName);
    final channels = await client.queryChannels(
      filter: Filter.and([
        Filter.equal('type', 'messaging'),
        Filter.equal('id', channelId),
        Filter.in_('members', [uid]),
      ]),
      channelStateSort: [SortOption<ChannelState>.desc('last_message_at')],
    ).first;
    Channel? channel;
    for (final candidate in channels) {
      if (candidate.id == channelId) {
        channel = candidate;
        break;
      }
    }
    if (channel == null) {
      throw StateError('No eres miembro de esta conversación en Stream.');
    }
    await channel.watch();
    final state = channel.state;
    if (state == null) {
      throw StateError('Stream no devolvió el estado de la conversación.');
    }
    return state.messagesStream.map((messages) => messages.map((message) {
          final attachment = message.attachments.isEmpty
              ? null
              : message.attachments.first;
          final extra = attachment?.extraData ?? const <String, Object?>{};
          final originalType = extra['original_media_type'];
          final mediaType = originalType is String
              ? originalType
              : (attachment?.type ?? '');
          return <String, Object?>{
            'id': message.id,
            'channelId': channelId,
            'senderName': message.user?.name ?? 'Usuario',
            'senderEmail': '',
            'senderId': message.user?.id ?? '',
            'text': message.text,
            'timestamp': message.createdAt.millisecondsSinceEpoch,
            'parentId': message.parentId,
            'mediaType': mediaType,
            'mediaUrl': attachment?.assetUrl ?? attachment?.imageUrl,
            'mediaThumbnail': attachment?.thumbUrl,
            'fileName': attachment?.title,
            'deliveryStatus': 'enviado',
          };
        }).toList(growable: false));
  }

  Future<Stream<List<Map<String, Object?>>>> watchMessages({
    required String uid,
    required String displayName,
    required String channelId,
    required String channelName,
    required List<String> memberUids,
  }) async {
    final channel = await _channel(
      uid: uid,
      displayName: displayName,
      channelId: channelId,
      channelName: channelName,
      memberUids: memberUids,
    );
    final state = channel.state;
    if (state == null) {
      throw StateError('Stream no devolvió el estado de la conversación.');
    }
    return state.messagesStream.map((messages) => messages.map((message) {
          final attachment = message.attachments.isEmpty
              ? null
              : message.attachments.first;
          final extra = attachment?.extraData ?? const <String, Object?>{};
          final originalType = extra['original_media_type'];
          final mediaType = originalType is String
              ? originalType
              : (attachment?.type ?? '');
          return <String, Object?>{
            'id': message.id,
            'channelId': channelId,
            'senderName': message.user?.name ?? 'Usuario',
            'senderEmail': '',
            'senderId': message.user?.id ?? '',
            'text': message.text,
            'timestamp': message.createdAt.millisecondsSinceEpoch,
            'mediaType': mediaType,
            'mediaUrl': attachment?.assetUrl ?? attachment?.imageUrl,
            'mediaThumbnail': attachment?.thumbUrl,
            'fileName': attachment?.title,
            'deliveryStatus': 'enviado',
          };
        }).toList(growable: false));
  }

  Future<void> sendText({
    required String uid,
    required String displayName,
    required String channelId,
    required String channelName,
    required List<String> memberUids,
    required String messageId,
    required String text,
    String? parentId,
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
        parentId: parentId,
        showInChannel: parentId != null,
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

  Future<Channel> _existingChannel({
    required String uid,
    required String displayName,
    required String channelId,
  }) async {
    final client = await connect(uid: uid, displayName: displayName);
    final channels = await client.queryChannels(
      filter: Filter.and([
        Filter.equal('type', 'messaging'),
        Filter.equal('id', channelId),
        Filter.in_('members', [uid]),
      ]),
      channelStateSort: [SortOption<ChannelState>.desc('last_message_at')],
    ).first;
    for (final channel in channels) {
      if (channel.id == channelId) {
        await channel.watch();
        return channel;
      }
    }
    throw StateError('Stream no reconoce la membresía de esta conversación.');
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
      return _existingChannel(
        uid: uid,
        displayName: displayName,
        channelId: channelId,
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

