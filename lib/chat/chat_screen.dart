import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'chat_attachment_picker.dart';
import 'chat_repository.dart';
import 'chat_video_player.dart';
import 'chat_voice_note.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.uid,
    required this.email,
    required this.repository,
    this.attachmentPicker,
    this.videoControllerFactory = const PlatformChatVideoControllerFactory(),
  });

  final String uid;
  final String? email;
  final ChatRepository repository;
  final ChatAttachmentPicker? attachmentPicker;
  final ChatVideoControllerFactory videoControllerFactory;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  late Future<List<ChatChannel>> _channels;
  ChatChannel? _selectedChannel;
  Stream<List<ChatMessage>>? _messages;
  final _messageController = TextEditingController();
  bool _sending = false;
  String? _sendError;
  LocalChatAttachment? _pendingAttachment;
  late final ChatAttachmentPicker _attachmentPicker;
  final ScrollController _messageScrollController = ScrollController();
  String? _lastRenderedMessageId;
  bool _hasRenderedInitialMessages = false;
  bool _autoScrollAfterSend = false;
  bool _showJumpToLatest = false;
  List<ChatMessage> _olderMessages = const [];
  List<ChatMessage> _liveMessages = const [];
  bool _hasOlderMessages = true;
  bool _olderHistoryExhausted = false;
  bool _olderAutoLoadArmed = true;
  bool _loadingOlderMessages = false;
  int _channelGeneration = 0;
  String? _olderMessagesError;
  Stream<List<String>>? _typingUsers;
  Stream<List<ChatPresence>>? _presenceUsers;
  Timer? _typingTimer;
  Timer? _presenceTimer;
  String? _typingActiveChannelId;
  String? _activityError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _attachmentPicker = widget.attachmentPicker ?? DeviceChatAttachmentPicker();
    _channels = widget.repository.loadChannels(widget.uid);
    _messageScrollController.addListener(_onMessageScroll);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopTyping();
    _typingTimer?.cancel();
    _presenceTimer?.cancel();
    final pending = _pendingAttachment;
    if (pending != null && !_sending) {
      unawaited(_attachmentPicker.deleteTemporaryPreview(pending));
    }
    _messageController.dispose();
    _messageScrollController
      ..removeListener(_onMessageScroll)
      ..dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final channel = _selectedChannel;
      if (channel != null) {
        unawaited(_publishPresence(channel.id));
        _startPresenceHeartbeat(channel.id);
      }
      return;
    }

    _presenceTimer?.cancel();
    _presenceTimer = null;
    _stopTyping();
  }

  void _startPresenceHeartbeat(String channelId) {
    _presenceTimer?.cancel();
    _presenceTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (!mounted ||
          _selectedChannel?.id != channelId ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      unawaited(_publishPresence(channelId));
    });
  }

  bool get _isNearLatest {
    if (!_messageScrollController.hasClients) return true;
    final position = _messageScrollController.position;
    return position.maxScrollExtent - position.pixels <= 120;
  }

  void _updateJumpButton() {
    if (!_hasRenderedInitialMessages || !_messageScrollController.hasClients) return;
    final shouldShow = !_isNearLatest;
    if (shouldShow != _showJumpToLatest && mounted) {
      setState(() => _showJumpToLatest = shouldShow);
    }
  }

  void _onMessageScroll() {
    _updateJumpButton();
    if (!_hasRenderedInitialMessages || !_messageScrollController.hasClients) return;
    final position = _messageScrollController.position;
    if (position.pixels > 160) {
      _olderAutoLoadArmed = true;
      return;
    }
    if (position.pixels <= 80 &&
        _olderAutoLoadArmed &&
        _hasOlderMessages &&
        !_loadingOlderMessages) {
      _olderAutoLoadArmed = false;
      unawaited(_loadOlderMessages());
    }
  }

  void _handleMessageUpdate(List<ChatMessage> liveMessages) {
    final latestKeys = liveMessages
        .map((message) => message.databaseKey.isNotEmpty
            ? message.databaseKey
            : message.id)
        .toSet();
    final rolledOff = _liveMessages
        .where((message) => !latestKeys.contains(
              message.databaseKey.isNotEmpty ? message.databaseKey : message.id,
            ))
        .toList();
    if (rolledOff.isNotEmpty) {
      _olderMessages = [..._olderMessages, ...rolledOff]
        ..sort(compareChatMessages);
    }
    _liveMessages = List<ChatMessage>.unmodifiable(liveMessages);
    if (_olderMessages.isEmpty && !_olderHistoryExhausted) {
      _hasOlderMessages = liveMessages.length >= chatMessagePageSize;
    }
    final messages = _mergeMessagePages(liveMessages);
    final latest = messages.isEmpty ? null : messages.last;
    final latestId = latest == null
        ? null
        : (latest.databaseKey.isNotEmpty ? latest.databaseKey : latest.id);
    if (latestId == _lastRenderedMessageId && _hasRenderedInitialMessages) return;
    final shouldScroll = !_hasRenderedInitialMessages || _autoScrollAfterSend || _isNearLatest;
    _lastRenderedMessageId = latestId;
    _hasRenderedInitialMessages = true;
    _autoScrollAfterSend = false;
    if (shouldScroll) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToLatest(animate: false));
    } else {
      // Re-evaluate after the updated list has laid out; mutating this flag during
      // StreamBuilder.build can expose the jump control while still at the latest item.
      WidgetsBinding.instance.addPostFrameCallback((_) => _updateJumpButton());
    }
  }

  List<ChatMessage> _mergeMessagePages(List<ChatMessage> liveMessages) {
    final byKey = <String, ChatMessage>{};
    for (final message in [..._olderMessages, ...liveMessages]) {
      final key = message.databaseKey.isNotEmpty ? message.databaseKey : message.id;
      byKey[key] = message;
    }
    return byKey.values.toList()..sort(compareChatMessages);
  }

  Future<void> _loadOlderMessages() async {
    final channel = _selectedChannel;
    final generation = _channelGeneration;
    final messages = _mergeMessagePages(_liveMessages);
    if (channel == null || messages.isEmpty || !_hasOlderMessages || _loadingOlderMessages) {
      return;
    }
    final wasNearOldestEdge = _messageScrollController.hasClients &&
        _messageScrollController.position.pixels <= 160;
    setState(() {
      _loadingOlderMessages = true;
      _olderMessagesError = null;
    });
    try {
      final page = await widget.repository.loadOlderMessages(
        uid: widget.uid,
        channelId: channel.id,
        before: messages.first,
      );
      if (!mounted ||
          _channelGeneration != generation ||
          _selectedChannel?.id != channel.id) {
        return;
      }
      final existingKeys = messages
          .map((message) => message.databaseKey.isNotEmpty
              ? message.databaseKey
              : message.id)
          .toSet();
      final additions = page.messages
          .where((message) => !existingKeys.contains(
                message.databaseKey.isNotEmpty ? message.databaseKey : message.id,
              ))
          .toList()
        ..sort(compareChatMessages);
      if (!mounted) return;
      setState(() {
        _olderMessages = [...additions, ..._olderMessages]
          ..sort(compareChatMessages);
        _hasOlderMessages = page.hasMore;
        _olderHistoryExhausted = !page.hasMore;
      });
      if (wasNearOldestEdge) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              _channelGeneration != generation ||
              _selectedChannel?.id != channel.id ||
              !_messageScrollController.hasClients) {
            return;
          }
          // Keep the newly prepended page in view after the list rebuilds.
          _messageScrollController.jumpTo(0);
        });
      }
    } catch (error) {
      if (mounted &&
          _channelGeneration == generation &&
          _selectedChannel?.id == channel.id) {
        setState(() => _olderMessagesError = error.toString());
      }
    } finally {
      if (mounted &&
          _channelGeneration == generation &&
          _selectedChannel?.id == channel.id) {
        setState(() => _loadingOlderMessages = false);
      }
    }
  }

  void _scrollToLatest({bool animate = true}) {
    if (!_messageScrollController.hasClients) return;
    final position = _messageScrollController.position;
    if (animate) {
      unawaited(_messageScrollController.animateTo(
        position.maxScrollExtent,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      ).whenComplete(() {
        if (!mounted || !_messageScrollController.hasClients) return;
        // ListView.builder can revise maxScrollExtent while lazily laying out
        // the newest children. Reconcile to the final extent before deciding
        // whether the jump control should disappear.
        final latestPosition = _messageScrollController.position;
        if (latestPosition.pixels != latestPosition.maxScrollExtent) {
          _messageScrollController.jumpTo(latestPosition.maxScrollExtent);
        }
        _updateJumpButton();
      }));
    } else {
      _messageScrollController.jumpTo(position.maxScrollExtent);
      // A lazy list may refine its extent after the first jump. Reconcile on
      // the next frame so the latest message is actually visible on open.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_messageScrollController.hasClients) {
          return;
        }
        final latestPosition = _messageScrollController.position;
        if (latestPosition.pixels != latestPosition.maxScrollExtent) {
          _messageScrollController.jumpTo(latestPosition.maxScrollExtent);
        }
        _updateJumpButton();
      });
    }
  }

  void _reload() {
    setState(() {
      if (_selectedChannel case final channel?) {
        _messages = widget.repository.watchMessages(widget.uid, channel.id);
      } else {
        _channels = widget.repository.loadChannels(widget.uid);
      }
    });
  }

  Future<void> _refreshMessages() async {
    _reload();
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }

  void _openChannel(ChatChannel channel) {
    _channelGeneration++;
    _stopTyping();
    _lastRenderedMessageId = null;
    _hasRenderedInitialMessages = false;
    _autoScrollAfterSend = false;
    _olderMessages = const [];
    _liveMessages = const [];
    _hasOlderMessages = true;
    _olderHistoryExhausted = false;
    _olderAutoLoadArmed = true;
    _loadingOlderMessages = false;
    _olderMessagesError = null;
    setState(() {
      _selectedChannel = channel;
      _messages = widget.repository.watchMessages(widget.uid, channel.id);
      _typingUsers = widget.repository.watchTyping(widget.uid, channel.id);
      _presenceUsers = widget.repository.watchPresence(widget.uid, channel.id);
      _sendError = null;
      _activityError = null;
      _showJumpToLatest = false;
    });
    unawaited(_publishPresence(channel.id));
    _startPresenceHeartbeat(channel.id);
  }

  void _leaveChannel() {
    _channelGeneration++;
    _presenceTimer?.cancel();
    _presenceTimer = null;
    _stopTyping();
    setState(() {
      _selectedChannel = null;
      _messages = null;
      _typingUsers = null;
      _presenceUsers = null;
      _channels = widget.repository.loadChannels(widget.uid);
      _sendError = null;
      _activityError = null;
      _lastRenderedMessageId = null;
      _hasRenderedInitialMessages = false;
      _olderMessages = const [];
      _liveMessages = const [];
      _hasOlderMessages = true;
      _olderHistoryExhausted = false;
      _olderAutoLoadArmed = true;
      _loadingOlderMessages = false;
      _olderMessagesError = null;
      _showJumpToLatest = false;
    });
  }

  void _onMessageChanged(String value) {
    setState(() {
      if (_sendError != null) _sendError = null;
    });
    final channel = _selectedChannel;
    if (channel == null) return;
    _typingTimer?.cancel();
    if (value.trim().isEmpty) {
      _stopTyping(channelId: channel.id);
      return;
    }
    if (_typingActiveChannelId != channel.id) {
      _stopTyping();
      _typingActiveChannelId = channel.id;
      unawaited(_publishTyping(channel.id, true));
    }
    _typingTimer = Timer(const Duration(milliseconds: 3500),
        () => _stopTyping(channelId: channel.id));
  }

  void _stopTyping({String? channelId}) {
    _typingTimer?.cancel();
    _typingTimer = null;
    final activeChannelId = _typingActiveChannelId;
    if (activeChannelId == null ||
        (channelId != null && channelId != activeChannelId)) {
      return;
    }
    _typingActiveChannelId = null;
    unawaited(_publishTyping(activeChannelId, false));
  }

  Future<void> _publishTyping(String channelId, bool isTyping) async {
    try {
      await widget.repository.setTyping(widget.uid, channelId, isTyping);
    } catch (error) {
      if (mounted && _selectedChannel?.id == channelId) {
        setState(() => _activityError = error.toString());
      }
    }
  }

  Future<void> _publishPresence(String channelId) async {
    try {
      await widget.repository.updatePresence(widget.uid, channelId);
    } catch (error) {
      if (mounted && _selectedChannel?.id == channelId) {
        setState(() => _activityError = error.toString());
      }
    }
  }

  Widget _buildOlderMessagesHeader() {
    if (_loadingOlderMessages) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (_olderMessagesError != null) {
      return Center(
        child: TextButton(
          key: const ValueKey('retry-older-chat-messages'),
          onPressed: _loadOlderMessages,
          child: const Text('No se pudieron cargar; volver a intentar'),
        ),
      );
    }
    if (!_hasOlderMessages) return const SizedBox.shrink();
    return Center(
      child: TextButton.icon(
        key: const ValueKey('load-older-chat-messages'),
        onPressed: _loadOlderMessages,
        icon: const Icon(Icons.history),
        label: const Text('Cargar mensajes anteriores'),
      ),
    );
  }

  Widget _buildConversationActivity() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_activityError != null)
              Text(
                'No se pudo actualizar la actividad: $_activityError',
                key: const ValueKey('chat-activity-error'),
                style: const TextStyle(color: Colors.orangeAccent, fontSize: 12),
              ),
            StreamBuilder<List<String>>(
              stream: _typingUsers,
              builder: (context, snapshot) {
                final names = snapshot.data ?? const <String>[];
                if (snapshot.hasError || names.isEmpty) {
                  return const SizedBox.shrink();
                }
                return Text(
                  '${names.join(', ')} está escribiendo…',
                  key: const ValueKey('chat-typing-indicator'),
                  style: const TextStyle(color: Colors.lightBlueAccent, fontSize: 12),
                );
              },
            ),
            StreamBuilder<List<ChatPresence>>(
              stream: _presenceUsers,
              builder: (context, snapshot) {
                final users = snapshot.data ?? const <ChatPresence>[];
                if (snapshot.hasError || users.isEmpty) {
                  return const SizedBox.shrink();
                }
                return Text(
                  'En línea: ${users.map((user) => user.name).join(', ')}',
                  key: const ValueKey('chat-presence-indicator'),
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                );
              },
            ),
          ],
        ),
      );

  Future<void> _selectAttachment() async {
    final mediaType = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF242132),
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            key: const ValueKey('pick-chat-image'),
            leading: const Icon(Icons.image_outlined),
            title: const Text('Elegir foto o GIF'),
            onTap: () => Navigator.pop(context, 'image'),
          ),
          ListTile(
            key: const ValueKey('pick-chat-video'),
            leading: const Icon(Icons.video_library_outlined),
            title: const Text('Elegir video'),
            onTap: () => Navigator.pop(context, 'video'),
          ),
        ]),
      ),
    );
    if (mediaType == null || !mounted) return;
    try {
      final selected = mediaType == 'image'
          ? await _attachmentPicker.pickImage()
          : await _attachmentPicker.pickVideo();
      if (selected == null) return;
      if (!mounted) {
        await _attachmentPicker.deleteTemporaryPreview(selected);
        return;
      }
      final previous = _pendingAttachment;
      setState(() {
        _pendingAttachment = selected;
        _sendError = null;
      });
      if (previous != null) await _attachmentPicker.deleteTemporaryPreview(previous);
    } catch (error) {
      if (mounted) setState(() => _sendError = error.toString());
    }
  }

  Future<void> _removeAttachment() async {
    final previous = _pendingAttachment;
    setState(() {
      _pendingAttachment = null;
      _sendError = null;
    });
    if (previous != null) await _attachmentPicker.deleteTemporaryPreview(previous);
  }

  Future<void> _sendAttachment() async {
    final channel = _selectedChannel;
    final attachment = _pendingAttachment;
    if (channel == null || attachment == null || _sending) return;
    _stopTyping(channelId: channel.id);
    setState(() {
      _sending = true;
      _sendError = null;
      _autoScrollAfterSend = true;
    });
    var sendConfirmed = false;
    try {
      await widget.repository.sendAttachment(
        uid: widget.uid,
        channelId: channel.id,
        filePath: attachment.filePath,
        fileName: attachment.fileName,
        mimeType: attachment.mimeType,
        mediaType: attachment.mediaType,
        thumbnailPath: attachment.thumbnailPath,
        caption: _messageController.text,
      );
      sendConfirmed = true;
      if (!mounted) return;
      if (identical(_pendingAttachment, attachment)) {
        setState(() {
          _pendingAttachment = null;
          _messageController.clear();
        });
      }
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToLatest());
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Archivo enviado y confirmado por Firebase')),
      );
    } catch (error) {
      if (mounted) {
        setState(() {
          _sendError = error.toString();
          _autoScrollAfterSend = false;
        });
      }
    } finally {
      if (sendConfirmed || !mounted) {
        await _attachmentPicker.deleteTemporaryPreview(attachment);
      }
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendVoiceNote(ChatVoiceRecording recording) async {
    final channel = _selectedChannel;
    if (channel == null || _sending) return;
    setState(() {
      _sending = true;
      _sendError = null;
      _autoScrollAfterSend = true;
    });
    try {
      await widget.repository.sendVoiceNote(
        uid: widget.uid,
        channelId: channel.id,
        filePath: recording.filePath,
        mimeType: recording.mimeType,
        durationMs: recording.durationMs,
        waveform: recording.waveform,
      );
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToLatest());
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nota de voz enviada y confirmada por Firebase')),
      );
    } catch (error) {
      if (mounted) {
        setState(() {
          _sendError = error.toString();
          _autoScrollAfterSend = false;
        });
      }
      rethrow;
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendMessage() async {
    if (_sending) return;
    if (_pendingAttachment != null) {
      await _sendAttachment();
      return;
    }
    final channel = _selectedChannel;
    final text = _messageController.text.trim();
    if (channel == null || text.isEmpty) return;
    _stopTyping(channelId: channel.id);
    setState(() {
      _sending = true;
      _sendError = null;
      _autoScrollAfterSend = true;
    });
    try {
      await widget.repository.sendText(widget.uid, channel.id, text);
      if (!mounted) return;
      _messageController.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToLatest());
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Mensaje enviado y confirmado por Firebase')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sendError = error.toString();
        _autoScrollAfterSend = false;
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final channel = _selectedChannel;
    if (channel != null) return _buildMessages(channel);
    return Column(
      children: [
        const _ReadOnlyNotice(
          text: 'Chat · conversaciones directas y grupos en tiempo real. Puedes '
              'enviar texto, fotos, videos, GIFs y notas de voz. Las llamadas '
              'y la administración de grupos siguen pendientes.',
        ),
        Expanded(
          child: FutureBuilder<List<ChatChannel>>(
            future: _channels,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return _LoadError(onRetry: _reload);
              }
              final channels = snapshot.data ?? const <ChatChannel>[];
              if (channels.isEmpty) {
                return const _EmptyState(
                  icon: Icons.chat_bubble_outline,
                  title: 'No hay conversaciones disponibles',
                  detail: 'Se muestran solo canales donde tu correo autenticado '
                      'figura como integrante o creador.',
                );
              }
              return RefreshIndicator(
                onRefresh: () async => _reload(),
                child: ListView.separated(
                  key: const ValueKey('chat-channel-list'),
                  padding: const EdgeInsets.all(16),
                  itemCount: channels.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = channels[index];
                    final previewText = item.lastMessage.isNotEmpty
                        ? item.lastMessage
                        : item.description.isNotEmpty
                            ? item.description
                            : item.isGroup
                                ? 'Grupo'
                                : item.isDirect
                                    ? 'Chat directo'
                                    : 'Canal';
                    final mediaType = item.lastMessage.isNotEmpty
                        ? item.lastMessageMediaType
                        : '';
                    final previewUrl = item.lastMessagePreviewUrl;
                    return Card(
                      child: ListTile(
                        key: ValueKey('chat-channel-${item.id}'),
                        leading: previewUrl != null
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(24),
                                child: Image.network(
                                  previewUrl,
                                  key: ValueKey('chat-channel-preview-${item.id}'),
                                  width: 48,
                                  height: 48,
                                  fit: BoxFit.cover,
                                  errorBuilder: (context, error, stackTrace) =>
                                      CircleAvatar(child: Text(item.iconEmoji)),
                                ),
                              )
                            : CircleAvatar(child: Text(item.iconEmoji)),
                        title: Text(item.name),
                        subtitle: Row(
                          children: [
                            if (mediaType == 'image')
                              const Icon(Icons.image_outlined, size: 16),
                            if (mediaType == 'video')
                              const Icon(Icons.videocam_outlined, size: 16),
                            if (mediaType == 'gif')
                              const Text('GIF', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                            if (mediaType.isNotEmpty) const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                previewText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _openChannel(item),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildMessages(ChatChannel channel) => Column(
        children: [
          Material(
            color: const Color(0xFF191724),
            child: Row(
              children: [
                IconButton(
                  key: const ValueKey('chat-back-to-channels'),
                  tooltip: 'Volver a conversaciones',
                  onPressed: _leaveChannel,
                  icon: const Icon(Icons.arrow_back),
                ),
                Expanded(
                  child: Text(channel.name,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                IconButton(
                  key: const ValueKey('chat-refresh-messages'),
                  tooltip: 'Actualizar mensajes',
                  onPressed: _refreshMessages,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
          ),
          const _ReadOnlyNotice(
            text: 'Conversación directa o grupo · puedes enviar texto, fotos, videos, GIFs y notas de voz. '
                'Las llamadas y la administración de grupos siguen pendientes.',
          ),
          _buildConversationActivity(),
          Expanded(
            child: StreamBuilder<List<ChatMessage>>(
              key: ValueKey('chat-message-stream-${channel.id}'),
              stream: _messages,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) return _LoadError(onRetry: _reload);
                final liveMessages = snapshot.data ?? const <ChatMessage>[];
                _handleMessageUpdate(liveMessages);
                final messages = _mergeMessagePages(liveMessages);
                return RefreshIndicator(
                  onRefresh: _refreshMessages,
                  child: Stack(
                    children: [
                      messages.isEmpty
                          ? ListView(
                              controller: _messageScrollController,
                              physics: const AlwaysScrollableScrollPhysics(),
                              children: const [
                                SizedBox(height: 110),
                                _EmptyState(
                                  icon: Icons.forum_outlined,
                                  title: 'Todavía no hay mensajes',
                                  detail: 'Los mensajes aparecerán aquí cuando se '
                                      'envíen o lleguen al canal.',
                                ),
                              ],
                            )
                          : ListView.builder(
                              key: const ValueKey('chat-message-list'),
                              controller: _messageScrollController,
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.all(16),
                              itemCount: messages.length +
                                  (_hasOlderMessages ||
                                          _loadingOlderMessages ||
                                          _olderMessagesError != null
                                      ? 1
                                      : 0),
                              itemBuilder: (context, index) {
                                final hasOlderHeader = _hasOlderMessages ||
                                    _loadingOlderMessages ||
                                    _olderMessagesError != null;
                                if (hasOlderHeader && index == 0) {
                                  return _buildOlderMessagesHeader();
                                }
                                final messageIndex = index - (hasOlderHeader ? 1 : 0);
                                final message = messages[messageIndex];
                                final messageKey = message.databaseKey.isNotEmpty
                                    ? message.databaseKey
                                    : message.id;
                                return _MessageTile(
                                  key: ValueKey('chat-message-$messageKey'),
                                  message: message,
                                  ownEmail: widget.email,
                                  repository: widget.repository,
                                  uid: widget.uid,
                                  videoControllerFactory: widget.videoControllerFactory,
                                );
                              },
                            ),
                      if (_showJumpToLatest && messages.isNotEmpty)
                        Positioned(
                          right: 16,
                          bottom: 16,
                          child: FloatingActionButton.small(
                            key: const ValueKey('chat-jump-to-latest'),
                            tooltip: 'Ir al mensaje más reciente',
                            onPressed: () => _scrollToLatest(),
                            child: const Icon(Icons.keyboard_double_arrow_down),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          if (_sendError != null)
            Container(
              key: const ValueKey('chat-send-error'),
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                'No se pudo enviar: $_sendError',
                style: const TextStyle(color: Colors.redAccent),
              ),
            ),
          if (_pendingAttachment case final attachment?)
            Container(
              key: const ValueKey('chat-attachment-preview'),
              margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF201D30),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.file(
                    File(attachment.previewPath),
                    key: const ValueKey('chat-attachment-preview-image'),
                    width: 88,
                    height: 68,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) => const SizedBox(
                      width: 88,
                      height: 68,
                      child: Center(child: Text('Vista previa no disponible')),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    attachment.mediaType == 'video'
                        ? 'Video · miniatura real lista para revisar'
                        : attachment.mediaType == 'gif'
                            ? 'GIF animado listo para revisar'
                            : 'Foto lista para revisar',
                    key: const ValueKey('chat-attachment-preview-label'),
                  ),
                ),
                IconButton(
                  key: const ValueKey('remove-chat-attachment'),
                  tooltip: 'Quitar archivo',
                  onPressed: _sending ? null : _removeAttachment,
                  icon: const Icon(Icons.close),
                ),
              ]),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      IconButton(
                        key: const ValueKey('chat-attach-button'),
                        tooltip: 'Adjuntar foto, video o GIF',
                        onPressed: _sending ? null : _selectAttachment,
                        icon: const Icon(Icons.attach_file),
                      ),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('chat-message-input'),
                          controller: _messageController,
                          minLines: 1,
                          maxLines: 5,
                          textInputAction: TextInputAction.newline,
                          onChanged: _onMessageChanged,
                          decoration: const InputDecoration(
                            hintText: 'Escribe un mensaje o leyenda',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (_messageController.text.trim().isNotEmpty || _pendingAttachment != null)
                        IconButton.filled(
                          key: const ValueKey('chat-send-button'),
                          tooltip: _pendingAttachment == null ? 'Enviar mensaje' : 'Subir y enviar archivo',
                          onPressed: _sending ? null : _sendMessage,
                          icon: _sending
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.send),
                        ),
                    ],
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: ChatVoiceNoteComposer(
                      key: ValueKey('chat-voice-composer-${channel.id}'),
                      enabled: _messageController.text.trim().isEmpty && _pendingAttachment == null,
                      busy: _sending,
                      onSend: _sendVoiceNote,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
}

class _MessageTile extends StatefulWidget {
  const _MessageTile({
    super.key,
    required this.message,
    required this.ownEmail,
    required this.repository,
    required this.uid,
    required this.videoControllerFactory,
  });
  final ChatMessage message;
  final String? ownEmail;
  final ChatRepository repository;
  final String uid;
  final ChatVideoControllerFactory videoControllerFactory;

  @override
  State<_MessageTile> createState() => _MessageTileState();
}

class _MessageTileState extends State<_MessageTile> {
  bool _showVideoPlayer = false;
  bool _savingReaction = false;
  String? _reactionError;

  Future<void> _chooseReaction() async {
    final emoji = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF242132),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            children: allowedChatReactionEmojis.map((emoji) => IconButton(
              key: ValueKey('chat-reaction-option-$emoji'),
              tooltip: 'Reaccionar con $emoji',
              onPressed: () => Navigator.pop(context, emoji),
              icon: Text(emoji, style: const TextStyle(fontSize: 28)),
            )).toList(),
          ),
        ),
      ),
    );
    if (emoji == null || !mounted) return;
    setState(() {
      _savingReaction = true;
      _reactionError = null;
    });
    try {
      await widget.repository.toggleReaction(
        uid: widget.uid,
        channelId: widget.message.channelId,
        messageId: widget.message.id,
        emoji: emoji,
      );
    } catch (error) {
      if (mounted) setState(() => _reactionError = error.toString());
    } finally {
      if (mounted) setState(() => _savingReaction = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final isOwn = widget.ownEmail != null &&
        widget.ownEmail!.trim().toLowerCase() == message.senderEmail.toLowerCase();
    final mediaLabel = switch (message.mediaType) {
      'image' => '',
      'gif' => 'GIF animado',
      _ => '',
    };
    return Align(
      alignment: isOwn ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 340),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isOwn ? const Color(0xFF40358F) : const Color(0xFF242132),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(isOwn ? 'Tú' : message.senderName,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
            if (message.text.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(message.text),
            ],
            if (message.mediaType == 'image' || message.mediaType == 'video' || message.mediaType == 'gif') ...[
              const SizedBox(height: 8),
              if (message.mediaType == 'video' && _showVideoPlayer &&
                  message.mediaUrl != null && message.mediaUrl!.isNotEmpty)
                ChatVideoPlayer(
                  key: ValueKey('chat-video-player-${message.id}'),
                  source: Uri.parse(message.mediaUrl!),
                  thumbnailUrl: message.mediaThumbnail,
                  controllerFactory: widget.videoControllerFactory,
                )
              else
                _mediaPreview(message),
            ],
            if (message.mediaType == 'audio' &&
                message.mediaUrl != null && message.mediaUrl!.isNotEmpty) ...[
              const SizedBox(height: 8),
              ChatVoiceNotePlayer(
                key: ValueKey('chat-voice-note-player-${message.id}'),
                message: message,
              ),
            ],
            if (mediaLabel.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(mediaLabel, style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ],
            if (message.reactions.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(message.reactions, key: ValueKey('chat-reactions-${message.id}'),
                  style: const TextStyle(fontSize: 16)),
            ],
            const SizedBox(height: 2),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: ValueKey('chat-add-reaction-${message.id}'),
                onPressed: _savingReaction ? null : _chooseReaction,
                icon: _savingReaction
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.add_reaction_outlined, size: 18),
                label: const Text('Reaccionar'),
              ),
            ),
            if (_reactionError != null)
              Text('No se guardó la reacción: $_reactionError',
                  key: ValueKey('chat-reaction-error-${message.id}'),
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
          ],
        ),
      ),
    );
  }

  Widget _mediaPreview(ChatMessage message) {
    final url = message.mediaType == 'video' ? message.mediaThumbnail : message.mediaUrl;
    if (url == null || url.trim().isEmpty) {
      return Text(
        message.mediaType == 'video'
            ? 'La miniatura real de este video no está disponible.'
            : 'La vista previa de esta imagen no está disponible.',
        style: const TextStyle(color: Colors.white70, fontSize: 12),
      );
    }
    final preview = ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 300,
        height: 210,
        child: Stack(alignment: Alignment.center, children: [
          Positioned.fill(
            child: Image.network(
              url,
              key: ValueKey('chat-media-preview-${message.id}'),
              fit: BoxFit.contain,
              loadingBuilder: (context, child, progress) => progress == null
                  ? child
                  : const Center(child: CircularProgressIndicator()),
              errorBuilder: (context, error, stackTrace) => const Center(
                child: Text('No se pudo cargar la vista previa real.'),
              ),
            ),
          ),
          if (message.mediaType == 'video')
            const CircleAvatar(backgroundColor: Colors.black54,
                child: Icon(Icons.play_arrow, color: Colors.white)),
        ]),
      ),
    );
    if (message.mediaType != 'video' || message.mediaUrl == null || message.mediaUrl!.isEmpty) {
      return preview;
    }
    return Semantics(
      button: true,
      label: 'Reproducir video',
      child: GestureDetector(
        key: ValueKey('chat-video-open-${message.id}'),
        onTap: () => setState(() => _showVideoPlayer = true),
        child: preview,
      ),
    );
  }
}

class _ReadOnlyNotice extends StatelessWidget {
  const _ReadOnlyNotice({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF201D30),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(text,
            style: const TextStyle(color: Colors.white70, fontSize: 12)),
      );
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('No se pudieron cargar los datos de esta sección.'),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Reintentar'),
          ),
        ]),
      );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.icon, required this.title, required this.detail});
  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 48, color: const Color(0xFFB6A9FF)),
            const SizedBox(height: 14),
            Text(title, textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
            const SizedBox(height: 8),
            Text(detail, textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70)),
          ]),
        ),
      );
}

