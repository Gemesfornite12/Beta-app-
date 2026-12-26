import 'dart:async';

import 'package:stream_chat_flutter/stream_chat_flutter.dart';
import 'package:stream_chat_persistence/stream_chat_persistence.dart';

import 'chat_poll.dart';
import '../notifications/omni_push_notifications.dart';

import 'stream_chat_session.dart';

/// Converts Stream's reaction groups into the compact summary used by the
/// existing chat bubble UI. Kept pure so the mapping can be unit tested.
int streamAudioDurationMs(Object? value) {
  if (value is! num || !value.isFinite || value < 0) return 0;
  return value.toInt();
}

List<double> streamAudioWaveform(Object? value) {
  if (value is! List ||
      value.any((sample) =>
          sample is! num || !sample.isFinite || sample < 0 || sample > 1)) {
    return const [];
  }
  return value.map((sample) => (sample as num).toDouble()).toList(growable: false);
}

String streamReactionSummary(Map<String, ReactionGroup>? groups) {
  if (groups == null || groups.isEmpty) return '';
  return groups.entries
      .where((entry) => entry.value.count > 0)
      .map((entry) => '${entry.key} ${entry.value.count}')
      .join('  ');
}

/// Preserves the most recent per-user reaction details for compatibility with
/// the existing Firebase chat message model.
Map<String, String> streamReactionByUid(Iterable<Reaction>? reactions) {
  final result = <String, String>{};
  for (final reaction in reactions ?? const <Reaction>[]) {
    final userId = reaction.userId;
    if (userId != null && userId.isNotEmpty) {
      result[userId] = reaction.type;
    }
  }
  return result;
}


/// Owns one Stream client for the signed-in Firebase user and sends messages
/// with the stable local outbox ID shared by Firebase.
class StreamChatBridge {
  StreamChatBridge._({StreamChatSessionService? sessionService})
      : _sessionService = sessionService ?? StreamChatSessionService();

  static final StreamChatBridge instance = StreamChatBridge._();

  final StreamChatSessionService _sessionService;
  StreamChatClient? _client;

  StreamChatClient? get client => _client;

  Completer<void>? _connectLock;

  Future<StreamChatClient> connect({
    required String uid,
    required String displayName,
  }) async {
    if (uid.trim().isEmpty) throw StateError('UID Firebase vacío.');

    // Several chat screens can request a Stream connection during startup.
    // Serialize user switching and share the established client instead of
    // racing multiple connectUser calls and overwriting the singleton client.
    while (true) {
      final current = _client;
      if (current?.state.currentUser?.id == uid) return current!;

      final activeLock = _connectLock;
      if (activeLock != null) {
        await activeLock.future;
        continue;
      }

      final lock = Completer<void>();
      _connectLock = lock;
      try {
        final latest = _client;
        if (latest?.state.currentUser?.id == uid) return latest!;

        if (latest?.state.currentUser != null) {
          await latest!.disconnectUser();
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
          User(
            id: uid,
            name: displayName.trim().isEmpty ? uid : displayName.trim(),
          ),
          (requestedUid) async {
            if (requestedUid != uid) {
              throw StateError(
                'Stream solicitó un UID distinto al usuario Firebase.',
              );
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
              throw const FormatException(
                'La renovación de Stream no coincide con la sesión.',
              );
            }
            return refreshed.token;
          },
        );
        _client = client;
        unawaited(
          OmniPushNotifications.attachStreamClient(client, uid: uid)
              .catchError((Object _) {}),
        );
        return client;
      } finally {
        if (identical(_connectLock, lock)) _connectLock = null;
        if (!lock.isCompleted) lock.complete();
      }
    }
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
            'reactions': streamReactionSummary(message.reactionGroups),
            'reactionByUid': streamReactionByUid(message.latestReactions),
            'audioDurationMs': streamAudioDurationMs(extra['audio_duration_ms']),
            'audioWaveform': streamAudioWaveform(extra['audio_waveform']),
            'poll': message.poll?.toJson(),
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
            'parentId': message.parentId,
            'mediaType': mediaType,
            'mediaUrl': attachment?.assetUrl ?? attachment?.imageUrl,
            'mediaThumbnail': attachment?.thumbUrl,
            'fileName': attachment?.title,
            'deliveryStatus': 'enviado',
            'reactions': streamReactionSummary(message.reactionGroups),
            'reactionByUid': streamReactionByUid(message.latestReactions),
            'poll': message.poll?.toJson(),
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

  /// Creates a native Stream poll and attaches it to a message in this channel.
  /// Poll availability is read from Stream's channel capability; this method
  /// never changes channel-type settings or permissions.
  Future<Poll> createPoll({
    required String uid,
    required String displayName,
    required String channelId,
    required String channelName,
    required List<String> memberUids,
    required String messageId,
    required ChatPollDraft draft,
  }) async {
    if (messageId.trim().isEmpty) throw ArgumentError('ID de encuesta no válido.');
    final channel = await _channel(
      uid: uid,
      displayName: displayName,
      channelId: channelId,
      channelName: channelName,
      memberUids: memberUids,
    );
    if (!channel.canSendPoll) {
      throw StateError('Stream no tiene encuestas habilitadas para este tipo de canal.');
    }
    final client = _client;
    if (client == null) throw StateError('Stream no está conectado.');
    final created = await client.createPoll(draft.toStreamPoll());
    try {
      final response = await channel.sendMessage(Message(
        id: messageId,
        text: '',
        pollId: created.poll.id,
        extraData: {
          'firebase_message_id': messageId,
          'omni_message_kind': 'poll',
        },
      ));
      if (response.message.id != messageId) {
        throw StateError('Stream no confirmó el identificador de la encuesta.');
      }
      return created.poll;
    } catch (_) {
      await client.deletePoll(created.poll.id);
      rethrow;
    }
  }

  /// Casts a vote on a poll attached to a message in a verified member channel.
  Future<void> castPollVote({
    required String uid,
    required String channelId,
    required String messageId,
    required String pollId,
    required String optionId,
  }) async {
    final channel = await _existingChannel(
      uid: uid,
      displayName: uid,
      channelId: channelId,
    );
    final target = await _findMessage(channel, messageId);
    if (target.pollId != pollId) {
      throw StateError('La encuesta no pertenece al mensaje seleccionado.');
    }
    final client = _client;
    if (client == null) throw StateError('Stream no está conectado.');
    final poll = target.poll ?? (await client.getPoll(pollId)).poll;
    PollOption? selected;
    for (final option in poll.options) {
      if (option.id == optionId) {
        selected = option;
        break;
      }
    }
    if (selected == null) throw StateError('La opción ya no existe en esta encuesta.');
    await channel.castPollVote(target, poll, selected);
  }

  /// Sends or removes the current user's reaction on a Stream message.
  /// The caller remains responsible for mirroring the confirmed choice to
  /// Firebase RTDB for older clients and the existing Beta schema.
  Future<void> setReaction({
    required String uid,
    required String channelId,
    required String messageId,
    required String reaction,
  }) async {
    final channel = await _existingChannel(
      uid: uid,
      displayName: uid,
      channelId: channelId,
    );
    Message? target;
    for (final candidate in channel.state?.messages ?? const <Message>[]) {
      if (candidate.id == messageId) {
        target = candidate;
        break;
      }
    }
    if (target == null) {
      final response = await channel.getMessagesById([messageId]);
      for (final candidate in response.messages) {
        if (candidate.id == messageId) {
          target = candidate;
          break;
        }
      }
    }
    if (target == null) {
      throw StateError('Stream no encontró el mensaje para reaccionar.');
    }

    if (reaction.isEmpty) {
      final ownReactions = List<Reaction>.from(
        target.ownReactions ?? const <Reaction>[],
      );
      for (final existing in ownReactions) {
        await channel.deleteReaction(target, existing);
      }
      return;
    }

    await channel.sendReaction(
      target,
      Reaction(type: reaction),
      enforceUnique: true,
    );
  }

  /// Edits a message through Stream after verifying the caller is a channel member.
  Future<void> editMessage({
    required String uid,
    required String channelId,
    required String messageId,
    required String text,
  }) async {
    final content = text.trim();
    if (content.isEmpty) throw ArgumentError('El mensaje no puede quedar vacío.');
    final channel = await _existingChannel(
      uid: uid,
      displayName: uid,
      channelId: channelId,
    );
    final target = await _findMessage(channel, messageId);
    final client = _client;
    if (client == null) throw StateError('Stream no está conectado.');
    await client.updateMessage(Message(id: target.id, text: content));
  }

  /// Soft-deletes a message by default; hard deletion must be explicitly requested.
  Future<void> deleteMessage({
    required String uid,
    required String channelId,
    required String messageId,
    bool hard = false,
  }) async {
    final channel = await _existingChannel(
      uid: uid,
      displayName: uid,
      channelId: channelId,
    );
    final target = await _findMessage(channel, messageId);
    await channel.deleteMessage(target, hard: hard);
  }

  /// Pins or unpins a message. Stream enforces the channel's configured role permissions.
  Future<void> setMessagePinned({
    required String uid,
    required String channelId,
    required String messageId,
    required bool pinned,
  }) async {
    final channel = await _existingChannel(
      uid: uid,
      displayName: uid,
      channelId: channelId,
    );
    final target = await _findMessage(channel, messageId);
    if (pinned) {
      await channel.pinMessage(target);
    } else {
      await channel.unpinMessage(target);
    }
  }

  /// Marks the channel as read; Stream only accepts this when read events are enabled.
  Future<void> markChannelRead({
    required String uid,
    required String channelId,
  }) async {
    final channel = await _existingChannel(
      uid: uid,
      displayName: uid,
      channelId: channelId,
    );
    await channel.markRead();
  }

  /// Sends a debounced typing event for custom composers.
  Future<void> sendTyping({
    required String uid,
    required String channelId,
  }) async {
    final channel = await _existingChannel(
      uid: uid,
      displayName: uid,
      channelId: channelId,
    );
    await channel.keyStroke();
  }

  Future<Message> _findMessage(Channel channel, String messageId) async {
    for (final candidate in channel.state?.messages ?? const <Message>[]) {
      if (candidate.id == messageId) return candidate;
    }
    final response = await channel.getMessagesById([messageId]);
    for (final candidate in response.messages) {
      if (candidate.id == messageId) return candidate;
    }
    throw StateError('Stream no encontró el mensaje solicitado.');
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
    int audioDurationMs = 0,
    List<double> audioWaveform = const [],
  }) async {
    if (audioDurationMs < 0 ||
        audioWaveform.any((sample) => !sample.isFinite || sample < 0 || sample > 1)) {
      throw ArgumentError('Los metadatos de audio no son válidos.');
    }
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
        if (audioDurationMs > 0) 'audio_duration_ms': audioDurationMs,
        if (audioWaveform.isNotEmpty) 'audio_waveform': audioWaveform,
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


  /// Saves the current composer text as a native Stream draft.
  /// The caller may keep a local copy as an offline fallback.
  Future<void> saveDraft({
    required String uid,
    required String channelId,
    required String text,
    String? parentId,
  }) async {
    final channel = await _existingChannel(
      uid: uid,
      displayName: uid,
      channelId: channelId,
    );
    if (text.trim().isEmpty) {
      await channel.deleteDraft(parentId: parentId);
      return;
    }
    await channel.createDraft(DraftMessage(
      text: text,
      parentId: parentId,
    ));
  }

  /// Restores the current user's Stream draft for a channel or thread.
  Future<String?> loadDraft({
    required String uid,
    required String channelId,
    String? parentId,
  }) async {
    final channel = await _existingChannel(
      uid: uid,
      displayName: uid,
      channelId: channelId,
    );
    final response = await channel.getDraft(parentId: parentId);
    return response.draft.message.text;
  }

  /// Searches the full Stream message index for this channel, not only the
  /// messages currently loaded into the Flutter list.
  Future<List<Map<String, Object?>>> searchMessages({
    required String uid,
    required String channelId,
    required String query,
    int limit = 50,
  }) async {
    final normalized = query.trim();
    if (normalized.length < 2) return const [];
    if (limit < 1 || limit > 100) {
      throw ArgumentError.value(limit, 'limit', 'Debe estar entre 1 y 100.');
    }
    final channel = await _existingChannel(
      uid: uid,
      displayName: uid,
      channelId: channelId,
    );
    if (channel.config?.search != true) {
      throw StateError('La búsqueda de mensajes no está habilitada para este canal en Stream.');
    }
    final response = await channel.search(
      query: normalized,
      paginationParams: PaginationParams(limit: limit),
    );
    final results = <Map<String, Object?>>[];
    for (final hit in response.results) {
      final message = hit.message;
      final attachment = message.attachments.isEmpty
          ? null
          : message.attachments.first;
      results.add({
        'id': message.id,
        'senderId': message.user?.id ?? '',
        'senderName': message.user?.name ?? 'Usuario',
        'text': message.text ?? '',
        'timestamp': message.createdAt.millisecondsSinceEpoch,
        'parentId': message.parentId,
        'mediaType': attachment?.type?.toString().split('.').last ?? '',
        'mediaUrl': attachment?.assetUrl ?? attachment?.imageUrl,
        'mediaThumbnail': attachment?.thumbUrl,
        'fileName': attachment?.title,
        'poll': message.poll?.toJson(),
      });
    }
    return results;
  }

  /// Loads the signed-in user's Stream reminders and saved messages.
  Future<List<MessageReminder>> loadReminders({
    required String uid,
    int limit = 50,
  }) async {
    if (limit < 1 || limit > 100) {
      throw ArgumentError.value(limit, 'limit', 'Debe estar entre 1 y 100.');
    }
    final client = await connect(uid: uid, displayName: uid);
    final response = await client.queryReminders(
      pagination: PaginationParams(limit: limit),
    );
    return response.reminders;
  }

  /// Deletes one reminder/bookmark from the current user's Stream account.
  Future<void> deleteReminderById({
    required String uid,
    required String messageId,
  }) async {
    if (messageId.trim().isEmpty) {
      throw ArgumentError.value(messageId, 'messageId');
    }
    final client = await connect(uid: uid, displayName: uid);
    await client.deleteReminder(messageId);
  }

  /// Creates a Stream bookmark or scheduled reminder for an existing message.
  /// Stream requires user-message-reminders to be enabled on the channel type
  /// and Push V3 to be configured for scheduled push delivery.
  Future<void> createReminder({
    required String uid,
    required String channelId,
    required String messageId,
    DateTime? remindAt,
  }) async {
    if (messageId.trim().isEmpty) {
      throw ArgumentError.value(messageId, 'messageId');
    }
    if (remindAt != null && !remindAt.isAfter(DateTime.now())) {
      throw ArgumentError.value(remindAt, 'remindAt', 'La fecha debe estar en el futuro.');
    }
    final channel = await _existingChannel(
      uid: uid,
      displayName: uid,
      channelId: channelId,
    );
    if (channel.config?.userMessageReminders != true) {
      throw StateError('Stream Reminders no está habilitado en el tipo de canal o Push V3 no está configurado.');
    }
    await channel.createReminder(messageId, remindAt: remindAt);
  }

  /// Removes the current user's Stream reminder/bookmark for a message.
  Future<void> deleteReminder({
    required String uid,
    required String channelId,
    required String messageId,
  }) async {
    if (messageId.trim().isEmpty) {
      throw ArgumentError.value(messageId, 'messageId');
    }
    final channel = await _existingChannel(
      uid: uid,
      displayName: uid,
      channelId: channelId,
    );
    await channel.deleteReminder(messageId);
  }


  /// Reports a message to Stream's moderation review queue.
  Future<void> flagMessage({
    required String uid,
    required String channelId,
    required String messageId,
  }) async {
    await _existingChannel(uid: uid, displayName: uid, channelId: channelId);
    final client = _client;
    if (client == null) throw StateError('Stream no está conectado.');
    await client.flagMessage(messageId);
  }

  /// Reports another channel member to Stream's moderation review queue.
  Future<void> flagUser({
    required String uid,
    required String channelId,
    required String targetUserId,
  }) async {
    if (targetUserId.trim().isEmpty || targetUserId == uid) {
      throw ArgumentError.value(targetUserId, 'targetUserId');
    }
    await _existingChannel(uid: uid, displayName: uid, channelId: channelId);
    final client = _client;
    if (client == null) throw StateError('Stream no está conectado.');
    await client.flagUser(targetUserId);
  }

  /// Mutes another user for the current Stream user only.
  Future<void> muteUser({
    required String uid,
    required String channelId,
    required String targetUserId,
  }) async {
    if (targetUserId.trim().isEmpty || targetUserId == uid) {
      throw ArgumentError.value(targetUserId, 'targetUserId');
    }
    await _existingChannel(uid: uid, displayName: uid, channelId: channelId);
    final client = _client;
    if (client == null) throw StateError('Stream no está conectado.');
    await client.muteUser(targetUserId);
  }

  Future<void> disconnect() async {
    final current = _client;
    _client = null;
    if (current?.state.currentUser != null) {
      await current!.disconnectUser();
    }
  }
}

