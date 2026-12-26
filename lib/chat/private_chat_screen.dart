import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'private_chat_conversation.dart';
import 'private_chat_repository.dart';
import 'private_chat_presence.dart';
import 'private_chat_repository.dart' as private_repo;
import 'chat_attachment_picker.dart';
import 'chat_voice_note.dart';
import 'chat_media_message.dart';
import 'chat_poll.dart';
import 'stream_chat_bridge.dart';
import 'stream_chat_productivity_widgets.dart';
import 'stream_chat_reaction_bar.dart';
import 'stream_chat_reminders.dart';

class PrivateChatScreen extends StatefulWidget {
  const PrivateChatScreen({
    super.key,
    required this.uid,
    required this.conversationId,
    required this.repository,
    required this.peerLabel,
  });

  final String uid;
  final String conversationId;
  final PrivateChatRepository repository;
  final String peerLabel;

  @override
  State<PrivateChatScreen> createState() => _PrivateChatScreenState();
}

class _PrivateChatScreenState extends State<PrivateChatScreen> {
  final TextEditingController _controller = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late final Stream<List<PrivateChatMessage>> _messages;
  late final Stream<PrivateChatPresence> _peerPresence;
  late final Stream<PrivateChatTyping> _peerTyping;
  Timer? _typingHeartbeat;
  Timer? _draftSaveDebounce;
  bool _typingActive = false;
  bool _sending = false;
  final ChatAttachmentPicker _attachmentPicker = DeviceChatAttachmentPicker();
  bool get _supportsMedia => widget.repository is private_repo.FirebasePrivateChatRepository;
  bool _searching = false;
  String? _sendError;

  String get _draftKey => 'private_chat_draft_${widget.uid}_${widget.conversationId}';

  Future<void> _restoreDraft() async {
    final prefs = await SharedPreferences.getInstance();
    String? draft;
    try {
      draft = await StreamChatBridge.instance.loadDraft(
        uid: widget.uid,
        channelId: widget.conversationId,
      );
    } catch (_) {
      // The local composer copy remains available if Stream is offline.
    }
    draft ??= prefs.getString(_draftKey);
    if (!mounted || draft == null || _controller.text.isNotEmpty) return;
    setState(() => _controller.text = draft!);
  }

  Future<void> _saveDraft() async {
    final prefs = await SharedPreferences.getInstance();
    final draft = _controller.text;
    if (draft.trim().isEmpty) {
      await prefs.remove(_draftKey);
    } else {
      await prefs.setString(_draftKey, draft);
    }
    try {
      await StreamChatBridge.instance.saveDraft(
        uid: widget.uid,
        channelId: widget.conversationId,
        text: draft,
      );
    } catch (_) {
      // Keep the local draft as the offline fallback.
    }
  }

  void _queueDraftSave() {
    _draftSaveDebounce?.cancel();
    _draftSaveDebounce = Timer(
      const Duration(milliseconds: 650),
      () => unawaited(_saveDraft()),
    );
  }

  @override
  void initState() {
    super.initState();
    unawaited(_restoreDraft());
    _messages = widget.repository.watchMessages(
      currentUid: widget.uid,
      conversationId: widget.conversationId,
    );
    final ids = widget.conversationId.split('__');
    final peerUid = ids.length == 2 ? ids.firstWhere((id) => id != widget.uid, orElse: () => '') : '';
    _peerPresence = peerUid.isEmpty ? Stream.value(const PrivateChatPresence(isOnline: false, lastSeenMilliseconds: 0)) : widget.repository.watchPresence(currentUid: widget.uid, conversationId: widget.conversationId, peerUid: peerUid);
    _peerTyping = peerUid.isEmpty ? Stream.value(PrivateChatTyping.inactive) : widget.repository.watchTyping(currentUid: widget.uid, conversationId: widget.conversationId, peerUid: peerUid);
    unawaited(widget.repository.markOnline(currentUid: widget.uid, conversationId: widget.conversationId).catchError((Object _) {}));
  }

  @override
  void dispose() {
    _typingHeartbeat?.cancel();
    _draftSaveDebounce?.cancel();
    unawaited(_saveDraft());
    unawaited(widget.repository.setTyping(currentUid: widget.uid, conversationId: widget.conversationId, isTyping: false).catchError((Object _) {}));
    unawaited(widget.repository.markOffline(currentUid: widget.uid, conversationId: widget.conversationId).catchError((Object _) {}));
    _controller.dispose();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _updateTyping(String value) {
    final active = value.trim().isNotEmpty;
    if (!active) {
      _typingHeartbeat?.cancel();
      _typingHeartbeat = null;
      _typingActive = false;
      unawaited(widget.repository.setTyping(currentUid: widget.uid, conversationId: widget.conversationId, isTyping: false).catchError((Object _) {}));
      return;
    }
    if (!_typingActive) {
      _typingActive = true;
      unawaited(widget.repository.setTyping(currentUid: widget.uid, conversationId: widget.conversationId, isTyping: true).catchError((Object _) {}));
    }
    _typingHeartbeat ??= Timer.periodic(const Duration(seconds: 3), (_) {
      if (_typingActive) unawaited(widget.repository.setTyping(currentUid: widget.uid, conversationId: widget.conversationId, isTyping: true).catchError((Object _) {}));
    });
  }


  Future<void> _createPoll() async {
    if (_sending || !_supportsMedia) return;
    final draft = await showChatPollComposer(context);
    if (draft == null || !mounted) return;
    setState(() { _sending = true; _sendError = null; });
    try {
      await widget.repository.createPoll(
        currentUid: widget.uid,
        conversationId: widget.conversationId,
        channelName: widget.peerLabel,
        draft: draft,
      );
      if (mounted) setState(() => _sending = false);
    } catch (error) {
      if (mounted) setState(() { _sending = false; _sendError = error.toString(); });
    }
  }

  Future<void> _pickAttachment(String kind) async {
    if (_sending || !_supportsMedia) return;
    LocalChatAttachment? attachment;
    try {
      attachment = switch (kind) {
        'image' => await _attachmentPicker.pickImage(),
        'gif' => await _attachmentPicker.pickGif(),
        'video' => await _attachmentPicker.pickVideo(),
        _ => await _attachmentPicker.pickFile(),
      };
      if (attachment == null || !mounted) return;
      setState(() { _sending = true; _sendError = null; });
      await (widget.repository as private_repo.FirebasePrivateChatRepository).sendAttachment(
        currentUid: widget.uid,
        conversationId: widget.conversationId,
        filePath: attachment.filePath,
        fileName: attachment.fileName,
        mimeType: attachment.mimeType,
        mediaType: attachment.mediaType,
        thumbnailPath: attachment.thumbnailPath,
        caption: _controller.text,
      );
      if (!mounted) return;
      setState(() { _controller.clear(); _sending = false; });
      unawaited(_saveDraft());
    } catch (error) {
      if (mounted) setState(() { _sending = false; _sendError = error.toString(); });
    } finally {
      if (attachment != null) await _attachmentPicker.deleteTemporaryPreview(attachment);
    }
  }

  Future<void> _sendVoiceRecording(ChatVoiceRecording recording) async {
    if (!_supportsMedia) throw StateError('El repositorio privado no admite multimedia.');
    setState(() { _sending = true; _sendError = null; });
    try {
      final extension = recording.mimeType.toLowerCase().contains('mp4') ? 'm4a' : 'ogg';
      await (widget.repository as private_repo.FirebasePrivateChatRepository).sendAttachment(
        currentUid: widget.uid,
        conversationId: widget.conversationId,
        filePath: recording.filePath,
        fileName: 'voice-note.$extension',
        mimeType: recording.mimeType,
        mediaType: 'audio',
        audioDurationMs: recording.durationMs,
        audioWaveform: recording.waveform,
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _send() async {
    if (_sending || _controller.text.trim().isEmpty) return;
    final text = _controller.text;
    setState(() {
      _sending = true;
      _sendError = null;
    });
    try {
      // Keep the existing repository path: every message is written through
      // the Staging dual-delivery pipeline (Stream + Firebase/outbox).
      await widget.repository.sendText(
        currentUid: widget.uid,
        conversationId: widget.conversationId,
        text: text,
      );
      if (!mounted) return;
      setState(() {
        _controller.clear();
        _sending = false;
        unawaited(_saveDraft());
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
          );
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _sendError = error.toString();
      });
    }
  }

  Future<void> _openThread(PrivateChatMessage parent) async {
    await showModalBottomSheet<void>(context: context, isScrollControlled: true, useSafeArea: true, builder: (context) => _PrivateThreadSheet(uid: widget.uid, conversationId: widget.conversationId, repository: widget.repository, parent: parent, timeLabel: _timeLabel));
  }

  String _dayLabel(DateTime value, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(value.year, value.month, value.day);
    if (day == today) return 'HOY';
    if (day == today.subtract(const Duration(days: 1))) return 'AYER';
    return '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';
  }

  String _timeLabel(int timestamp) {
    final value = DateTime.fromMillisecondsSinceEpoch(timestamp).toLocal();
    return '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _copyMessage(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Mensaje copiado')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: colors.primaryContainer,
              child: Text(
                widget.peerLabel.trim().isEmpty
                    ? '?'
                    : widget.peerLabel.trim().characters.first.toUpperCase(),
                style: TextStyle(color: colors.onPrimaryContainer, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(widget.peerLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
                  StreamBuilder<PrivateChatTyping>(
                    stream: _peerTyping,
                    builder: (context, typing) => typing.data?.isTyping == true
                      ? const Text('escribiendo…', style: TextStyle(fontSize: 12, color: Colors.greenAccent))
                      : StreamBuilder<PrivateChatPresence>(
                          stream: _peerPresence,
                          builder: (context, presence) {
                            final p = presence.data;
                            final label = p?.isOnline == true ? 'En línea' : p?.lastSeen == null ? 'Desconectado' : 'Últ. vez ' + formatPrivateLastSeen(p!.lastSeen!, DateTime.now());
                            return Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p?.isOnline == true ? Colors.greenAccent : colors.onSurfaceVariant));
                          },
                        ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            key: const ValueKey('private-chat-reminders'),
            tooltip: 'Guardados y recordatorios',
            onPressed: () => showStreamChatReminders(context: context, uid: widget.uid),
            icon: const Icon(Icons.bookmarks_outlined),
          ),
          IconButton(
            key: const ValueKey('private-chat-search-toggle'),
            tooltip: _searching ? 'Cerrar búsqueda' : 'Buscar en conversación',
            onPressed: () => setState(() {
              _searching = !_searching;
              _searchController.clear();
            }),
            icon: Icon(_searching ? Icons.close : Icons.search),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [colors.surface, colors.surface.withValues(alpha: .96)],
          ),
        ),
        child: Column(
          children: [
            if (_searching)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                child: TextField(
                  key: const ValueKey('private-chat-search-field'),
                  controller: _searchController,
                  autofocus: true,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Buscar mensajes',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: IconButton(
                      tooltip: 'Buscar en Stream',
                      onPressed: () => showStreamChatMessageSearch(
                        context: context,
                        uid: widget.uid,
                        channelId: widget.conversationId,
                      ),
                      icon: const Icon(Icons.manage_search),
                    ),
                    filled: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
            Expanded(
              child: StreamBuilder<List<PrivateChatMessage>>(
                stream: _messages,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.cloud_off_outlined, size: 42, color: colors.error),
                            const SizedBox(height: 12),
                            const Text('No se pudo abrir esta conversación privada.'),
                          ],
                        ),
                      ),
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final query = _searchController.text.trim().toLowerCase();
                  final allMessages = snapshot.data ?? const <PrivateChatMessage>[];
                  final messages = allMessages.where((message) => message.parentId == null)
                      .where((message) => query.isEmpty || message.text.toLowerCase().contains(query)).toList(growable: false);
                  if (messages.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                color: colors.primaryContainer.withValues(alpha: .55),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                query.isEmpty ? Icons.forum_outlined : Icons.search_off,
                                size: 34,
                                color: colors.primary,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              query.isEmpty ? 'Tu conversación privada' : 'Sin resultados',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              query.isEmpty
                                  ? 'Envía un mensaje para empezar a conversar.'
                                  : 'Prueba con otra palabra.',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  final now = DateTime.now();
                  return ListView.builder(
                    key: const ValueKey('private-chat-messages'),
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(14, 16, 14, 20),
                    itemCount: messages.length,
                    itemBuilder: (context, index) {
                      final message = messages[index];
                      final mine = message.senderUid == widget.uid;
                      final date = DateTime.fromMillisecondsSinceEpoch(message.timestamp).toLocal();
                      final previousDate = index == 0
                          ? null
                          : DateTime.fromMillisecondsSinceEpoch(messages[index - 1].timestamp).toLocal();
                      final isNewDay = previousDate == null ||
                          previousDate.year != date.year ||
                          previousDate.month != date.month ||
                          previousDate.day != date.day;
                      return Column(
                        children: [
                          if (isNewDay)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: colors.surfaceContainerHighest.withValues(alpha: .75),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                  child: Text(
                                    _dayLabel(date, now),
                                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                          letterSpacing: .7,
                                          fontWeight: FontWeight.w700,
                                          color: colors.onSurfaceVariant,
                                        ),
                                  ),
                                ),
                              ),
                            ),
                          Align(
                            alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                            child: GestureDetector(
                              onLongPress: () => _copyMessage(message.text),
                              child: Container(
                                constraints: BoxConstraints(
                                  maxWidth: MediaQuery.sizeOf(context).width * .78,
                                ),
                                margin: const EdgeInsets.symmetric(vertical: 3),
                                padding: const EdgeInsets.fromLTRB(14, 10, 12, 8),
                                decoration: BoxDecoration(
                                  gradient: mine
                                      ? LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          colors: [colors.primary, colors.primary.withValues(alpha: .82)],
                                        )
                                      : null,
                                  color: mine ? null : colors.surfaceContainerHighest,
                                  borderRadius: BorderRadius.only(
                                    topLeft: const Radius.circular(19),
                                    topRight: const Radius.circular(19),
                                    bottomLeft: Radius.circular(mine ? 19 : 5),
                                    bottomRight: Radius.circular(mine ? 5 : 19),
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: .08),
                                      blurRadius: 8,
                                      offset: const Offset(0, 3),
                                    ),
                                  ],
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    if (message.poll != null)
                                      ChatPollMessage(
                                        poll: message.poll!,
                                        onVote: (option) => widget.repository.castPollVote(
                                          currentUid: widget.uid,
                                          conversationId: widget.conversationId,
                                          messageId: message.id,
                                          pollId: message.poll!.id,
                                          optionId: option.id ?? '',
                                        ),
                                      ),
                                    if (message.mediaType.isNotEmpty)
                                      ChatMediaMessage(
                                        mediaType: message.mediaType,
                                        mediaUrl: message.mediaUrl,
                                        thumbnailUrl: message.mediaThumbnail,
                                        fileName: message.fileName,
                                        audioDurationMs: message.audioDurationMs,
                                        audioWaveform: message.audioWaveform,
                                      ),
                                    if (message.text.trim().isNotEmpty)
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          message.text,
                                        style: TextStyle(
                                          color: mine ? colors.onPrimary : colors.onSurface,
                                          height: 1.3,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          _timeLabel(message.timestamp),
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: mine
                                                ? colors.onPrimary.withValues(alpha: .72)
                                                : colors.onSurfaceVariant,
                                          ),
                                        ),
                                        StreamChatReactionBar(
                                          uid: widget.uid,
                                          channelId: widget.conversationId,
                                          messageId: message.id,
                                          reactions: message.reactions,
                                          reactionByUid: message.reactionByUid,
                                          iconColor: mine ? colors.onPrimary : colors.onSurfaceVariant,
                                        ),
                                        StreamChatMessageActions(
                                          uid: widget.uid,
                                          channelId: widget.conversationId,
                                          messageId: message.id,
                                          messageText: message.text,
                                          senderUserId: message.senderUid,
                                          iconColor: mine
                                              ? colors.onPrimary.withValues(alpha: .75)
                                              : colors.onSurfaceVariant,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Align(alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                            child: TextButton.icon(key: ValueKey('private-thread-${message.id}'), onPressed: () => _openThread(message),
                              icon: const Icon(Icons.forum_outlined, size: 16),
                              label: Text('Responder · ${allMessages.where((reply) => reply.parentId == message.id).length}'))),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
            if (_sendError != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(14, 4, 14, 0),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'No se pudo completar el envío: $_sendError',
                  style: TextStyle(color: colors.onErrorContainer),
                ),
              ),
            SafeArea(
              top: false,
              child: Container(
                margin: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                padding: const EdgeInsets.fromLTRB(8, 4, 6, 4),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: colors.outlineVariant.withValues(alpha: .55)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (_supportsMedia)
                          IconButton(
                            tooltip: 'Crear encuesta',
                            onPressed: _sending ? null : _createPoll,
                            icon: const Icon(Icons.poll_outlined),
                          ),
                        if (_supportsMedia)
                          PopupMenuButton<String>(
                            tooltip: 'Adjuntar archivo',
                            enabled: !_sending,
                            onSelected: _pickAttachment,
                            itemBuilder: (context) => const [
                              PopupMenuItem(value: 'image', child: Text('Galería / imagen')),
                              PopupMenuItem(value: 'gif', child: Text('GIF')),
                              PopupMenuItem(value: 'video', child: Text('Video')),
                              PopupMenuItem(value: 'document', child: Text('Documento')),
                            ],
                            icon: const Icon(Icons.attach_file),
                          ),
                        Expanded(
                          child: TextField(
                        key: const ValueKey('private-chat-composer'),
                        controller: _controller,
                        minLines: 1,
                        maxLines: 5,
                        maxLength: 4000,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: (value) { _updateTyping(value); _queueDraftSave(); setState(() {}); },
                        decoration: const InputDecoration(
                          hintText: 'Escribe un mensaje…',
                          border: InputBorder.none,
                          counterText: '',
                          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                        ),
                      ),
                        ),
                        const SizedBox(width: 4),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: IconButton.filled(
                        key: const ValueKey('private-chat-send'),
                        tooltip: 'Enviar mensaje',
                        onPressed: _sending || _controller.text.trim().isEmpty ? null : _send,
                        icon: _sending
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.arrow_upward_rounded),
                          ),
                        ),
                      ],
                    ),
                    if (_supportsMedia)
                      Align(
                        alignment: Alignment.centerRight,
                        child: ChatVoiceNoteComposer(
                          enabled: !_sending,
                          busy: _sending,
                          onSend: _sendVoiceRecording,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}



class _PrivateThreadSheet extends StatefulWidget {
  const _PrivateThreadSheet({required this.uid, required this.conversationId, required this.repository, required this.parent, required this.timeLabel});
  final String uid; final String conversationId; final PrivateChatRepository repository; final PrivateChatMessage parent;
  final String Function(int) timeLabel;
  @override State<_PrivateThreadSheet> createState() => _PrivateThreadSheetState();
}
class _PrivateThreadSheetState extends State<_PrivateThreadSheet> {
  late final Stream<List<PrivateChatMessage>> _messages;
  @override void initState() { super.initState(); _messages = widget.repository.watchMessages(currentUid: widget.uid, conversationId: widget.conversationId); }
  final TextEditingController _replyController = TextEditingController(); bool _sending = false; String? _error;
  @override void dispose() { _replyController.dispose(); super.dispose(); }
  Future<void> _sendReply() async {
    final text = _replyController.text.trim(); if (text.isEmpty || _sending) return;
    setState(() { _sending = true; _error = null; });
    try { await widget.repository.sendText(currentUid: widget.uid, conversationId: widget.conversationId, text: text, parentId: widget.parent.id); if (mounted) { _replyController.clear(); setState(() => _sending = false); } }
    catch (error) { if (mounted) setState(() { _sending = false; _error = error.toString(); }); }
  }
  @override Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom), child: SizedBox(height: MediaQuery.sizeOf(context).height * .76, child: Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(18, 14, 10, 12), child: Row(children: [const Icon(Icons.forum_outlined), const SizedBox(width: 10), const Expanded(child: Text('Hilo de respuestas', style: TextStyle(fontWeight: FontWeight.w700))), IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close))])),
      Container(width: double.infinity, margin: const EdgeInsets.symmetric(horizontal: 14), padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: colors.surfaceContainerHighest, borderRadius: BorderRadius.circular(14)), child: Text(widget.parent.text)),
      const Divider(height: 20),
      Expanded(child: StreamBuilder<List<PrivateChatMessage>>(stream: _messages, builder: (context, snapshot) {
        if (snapshot.hasError) return const Center(child: Text('No se pudieron cargar las respuestas.'));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final replies = snapshot.data!.where((m) => m.parentId == widget.parent.id).toList();
        if (replies.isEmpty) return const Center(child: Text('Aún no hay respuestas.'));
        return ListView.builder(padding: const EdgeInsets.symmetric(horizontal: 14), itemCount: replies.length, itemBuilder: (context, index) {
          final reply = replies[index]; final mine = reply.senderUid == widget.uid;
          return Align(alignment: mine ? Alignment.centerRight : Alignment.centerLeft, child: Container(constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .78), margin: const EdgeInsets.symmetric(vertical: 4), padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: mine ? colors.primaryContainer : colors.surfaceContainerHighest, borderRadius: BorderRadius.circular(16)), child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [Align(alignment: Alignment.centerLeft, child: Text(reply.text)), const SizedBox(height: 4), Text(widget.timeLabel(reply.timestamp), style: Theme.of(context).textTheme.labelSmall)])));
        });
      })),
      if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text('No se pudo enviar: $_error')),
      SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 10), child: Row(children: [Expanded(child: TextField(controller: _replyController, minLines: 1, maxLines: 4, maxLength: 4000, decoration: const InputDecoration(hintText: 'Responder en el hilo…', counterText: ''), onChanged: (_) => setState(() {}), onSubmitted: (_) => _sendReply())), IconButton.filled(tooltip: 'Enviar respuesta', onPressed: _sending || _replyController.text.trim().isEmpty ? null : _sendReply, icon: _sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.arrow_upward_rounded))]))),
    ])));
  }
}
