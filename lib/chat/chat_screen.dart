import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import '../connectivity/satellite_connectivity.dart';
import 'package:url_launcher/url_launcher.dart';

import 'chat_attachment_picker.dart';
import 'chat_call_screen.dart';
import 'chat_call_service.dart';
import 'chat_video_player.dart';
import 'chat_voice_note.dart';
import 'chat_repository.dart';
import 'chat_outbox.dart';
import 'chat_channel_filter.dart';
import 'gif_file_validation.dart';
import 'private_chat_privacy.dart';
import 'private_chat_conversation.dart';
import 'private_chat_repository.dart';
import 'private_chat_presence.dart';
import 'private_chat_request.dart';
import 'private_chat_request_repository.dart';
import 'private_chat_user_search_screen.dart';
import 'group_chat.dart';
import 'group_chat_screen.dart';
import '../social/social_repository.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.uid,
    required this.email,
    required this.repository,
    this.attachmentPicker,
    this.callService,
    this.onCallScreenChanged,
    this.privateChatPrivacyPreferences,
    this.privateChatRepository,
    this.privateChatRequestRepository,
    this.socialRepository,
    this.groupChatRepository,
    this.videoControllerFactory = const PlatformChatVideoControllerFactory(),
  });

  final String uid;
  final String? email;
  final ChatRepository repository;
  final ChatAttachmentPicker? attachmentPicker;
  final ChatCallService? callService;
  final ValueChanged<bool>? onCallScreenChanged;
  final PrivateChatPrivacyPreferences? privateChatPrivacyPreferences;
  final PrivateChatRepository? privateChatRepository;
  final PrivateChatRequestRepository? privateChatRequestRepository;
  final SocialRepository? socialRepository;
  final GroupChatRepository? groupChatRepository;
  final ChatVideoControllerFactory videoControllerFactory;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  late Future<List<ChatChannel>> _channels;
  ChatChannel? _selectedChannel;
  ChatChannelFilter _channelFilter = ChatChannelFilter.all;
  String? _privateConversationId;
  Stream<PrivateChatPresence>? _peerPresenceStream;
  Stream<PrivateChatTyping>? _peerTypingStream;
  Stream<List<ChatMessage>>? _messages;
  StreamSubscription<bool>? _privateConnectionSubscription;
  Timer? _privateTypingDebounce;
  Timer? _presenceClockTimer;
  bool _localTypingPublished = false;
  final _messageController = TextEditingController();
  final _messageSearchController = TextEditingController();
  final _channelSearchController = TextEditingController();
  bool _sending = false;
  String? _sendError;
  LocalChatAttachment? _pendingAttachment;
  late final ChatAttachmentPicker _attachmentPicker;
  final ScrollController _messageScrollController = ScrollController();
  String? _lastRenderedMessageId;
  bool _hasRenderedInitialMessages = false;
  bool _autoScrollAfterSend = false;
  bool _showJumpToLatest = false;
  late final ChatCallService _callService;
  Timer? _callPollTimer;
  String? _activeCallId;
  String? _activeCallMode;
  bool _protectIpInCalls = false;
  bool _privacyPreferenceLoading = false;
  late final PrivateChatPrivacyPreferences _privacyPreferences;

  @override
  void initState() {
    super.initState();
    _attachmentPicker = widget.attachmentPicker ?? DeviceChatAttachmentPicker();
    _callService = widget.callService ?? ChatCallService.forCurrentUser();
    _privacyPreferences = widget.privateChatPrivacyPreferences ??
        SharedPreferencesPrivateChatPrivacyPreferences();
    _channels = widget.repository.loadChannels(widget.uid);
    _messageScrollController.addListener(_updateJumpButton);
  }

  @override
  void dispose() {
    final pending = _pendingAttachment;
    if (pending != null && !_sending) {
      unawaited(_attachmentPicker.deleteTemporaryPreview(pending));
    }
    _callPollTimer?.cancel();
    _privateTypingDebounce?.cancel();
    _presenceClockTimer?.cancel();
    unawaited(_stopPrivateRealtime());
    _messageController.dispose();
    _messageSearchController.dispose();
    _channelSearchController.dispose();
    _messageScrollController
      ..removeListener(_updateJumpButton)
      ..dispose();
    super.dispose();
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

  void _handleMessageUpdate(List<ChatMessage> messages) {
    final latestId = messages.isEmpty ? null : messages.last.id;
    if (latestId == _lastRenderedMessageId && _hasRenderedInitialMessages) return;
    final shouldScroll = !_hasRenderedInitialMessages || _autoScrollAfterSend || _isNearLatest;
    _lastRenderedMessageId = latestId;
    _hasRenderedInitialMessages = true;
    _autoScrollAfterSend = false;
    if (shouldScroll) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToLatest(animate: false));
    } else if (!_showJumpToLatest) {
      // This runs from the StreamBuilder build; its current build will render the button.
      _showJumpToLatest = true;
    }
  }

  Future<void> _scrollToLatest({bool animate = true}) async {
    // ListView.builder may refine maxScrollExtent as lazy children are laid out.
    // Re-read the extent after each frame so the final message is actually reached.
    for (var attempt = 0; attempt < 6; attempt++) {
      if (!_messageScrollController.hasClients) return;
      final position = _messageScrollController.position;
      final target = position.maxScrollExtent;
      if (animate) {
        await _messageScrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOut,
        );
      } else {
        _messageScrollController.jumpTo(target);
      }
      await WidgetsBinding.instance.endOfFrame;
      if (!_messageScrollController.hasClients) return;
      if (_isNearLatest) {
        _updateJumpButton();
        return;
      }
    }
    _updateJumpButton();
  }

  void _reload() {
    setState(() {
      if (_selectedChannel case final channel?) {
        if (_privateConversationId case final conversationId?) {
          final privateChats = widget.privateChatRepository;
          _messages = privateChats?.watchMessages(
            currentUid: widget.uid,
            conversationId: conversationId,
          ).map((items) => items
              .map((item) => privateChatMessageToChatMessage(item, conversationId))
              .toList(growable: false));
        } else {
          _messages = widget.repository.watchMessages(widget.uid, channel.id);
        }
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
    unawaited(_stopPrivateRealtime());
    _privateConversationId = null;
    _callPollTimer?.cancel();
    _lastRenderedMessageId = null;
    _hasRenderedInitialMessages = false;
    _autoScrollAfterSend = false;
    setState(() {
      _selectedChannel = channel;
      _messages = widget.repository.watchMessages(widget.uid, channel.id);
      _sendError = null;
      _showJumpToLatest = false;
      _activeCallId = null;
      _activeCallMode = null;
      _protectIpInCalls = false;
      _privacyPreferenceLoading = channel.isDirect;
    });
    unawaited(_loadPrivateChatPrivacy(channel));
    unawaited(_refreshActiveCall());
    _callPollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      unawaited(_refreshActiveCall());
    });
  }

  Future<void> _loadPrivateChatPrivacy(ChatChannel channel) async {
    if (!channel.isDirect) return;
    try {
      final enabled = await _privacyPreferences.protectIpInCalls(widget.uid, channel.id);
      if (!mounted || _selectedChannel?.id != channel.id) return;
      setState(() {
        _protectIpInCalls = enabled;
        _privacyPreferenceLoading = false;
      });
    } catch (error) {
      if (!mounted || _selectedChannel?.id != channel.id) return;
      setState(() => _privacyPreferenceLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo leer la preferencia de privacidad: $error')),
      );
    }
  }

  Future<void> _openPrivateChatPrivacy() async {
    final channel = _selectedChannel;
    if (channel == null || !channel.isDirect || _privacyPreferenceLoading) return;
    var enabled = _protectIpInCalls;
    var saving = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          key: const ValueKey('private-chat-privacy-dialog'),
          title: const Text('Privacidad del chat privado'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile.adaptive(
                key: const ValueKey('private-chat-protect-ip-switch'),
                contentPadding: EdgeInsets.zero,
                value: enabled,
                onChanged: saving ? null : (next) async {
                  setDialogState(() => saving = true);
                  try {
                    await _privacyPreferences.setProtectIpInCalls(widget.uid, channel.id, next);
                    if (!mounted) return;
                    setDialogState(() {
                      enabled = next;
                      saving = false;
                    });
                    setState(() => _protectIpInCalls = next);
                  } catch (error) {
                    setDialogState(() => saving = false);
                    if (mounted) {
                      ScaffoldMessenger.of(this.context).showSnackBar(
                        SnackBar(content: Text('No se guardó el ajuste: $error')),
                      );
                    }
                  }
                },
                title: const Text('Proteger IP en llamadas'),
                subtitle: Text(enabled
                    ? 'Llamadas solo por relay TURN. Si Metered no entrega TURN, no conectará por vía directa.'
                    : 'Una llamada podría conectarse directamente y mostrar tu IP a la otra persona.'),
              ),
              const SizedBox(height: 8),
              const Text(
                'Prueba de Staging: tu plan Metered Free tiene 20 GB al mes. Los servidores gratuitos son para desarrollo y pruebas, no producción. La llamada puede tener más latencia y se detendrá si no hay relay.',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Listo')),
          ],
        ),
      ),
    );
  }

  Future<void> _refreshActiveCall() async {
    final channel = _selectedChannel;
    if (channel == null || (!channel.isDirect && !channel.isGroup)) return;
    try {
      final result = await _callService.active(channel.id);
      final active = result['active'] == true;
      final call = result['call'];
      final id = active && call is Map ? call['id']?.toString() : null;
      final mode = active && call is Map ? call['mode']?.toString() : null;
      if (!mounted) return;
      if (_activeCallId != id || _activeCallMode != mode) {
        setState(() {
          _activeCallId = id;
          _activeCallMode = mode;
        });
      }
    } catch (_) {}
  }

  String _newCallId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<void> _startCall(String mode) async {
    final channel = _selectedChannel;
    final email = widget.email?.trim().toLowerCase() ?? '';
    if (channel == null || email.isEmpty) return;
    try {
      final invitees = channel.memberEmails.where((value) => value != email).toList();
      final callId = _newCallId();
      await _callService.create(
        chatId: channel.id,
        callId: callId,
        mode: mode,
        inviteEmails: invitees,
      );
      if (!mounted) return;
      setState(() {
        _activeCallId = callId;
        _activeCallMode = mode;
      });
      await _openCall(callId, mode);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _joinActiveCall() async {
    final id = _activeCallId;
    final mode = _activeCallMode;
    if (id == null || mode == null) return;
    await _openCall(id, mode);
  }

  Future<void> _openCall(String callId, String mode) async {
    final email = widget.email?.trim().toLowerCase() ?? '';
    final channel = _selectedChannel;
    if (email.isEmpty || channel == null) return;
    widget.onCallScreenChanged?.call(true);
    try {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ChatCallScreen(
          service: _callService,
          callId: callId,
          chatId: channel.id,
          mode: mode,
          email: email,
          protectIp: channel.isDirect && _protectIpInCalls,
        ),
      ));
    } finally {
      widget.onCallScreenChanged?.call(false);
    }
    if (mounted) await _refreshActiveCall();
  }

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
            key: const ValueKey('pick-chat-gif'),
            leading: const Icon(Icons.gif_box_outlined),
            title: const Text('Elegir GIF animado'),
            subtitle: const Text('Conserva la animación original'),
            onTap: () => Navigator.pop(context, 'gif'),
          ),
          ListTile(
            key: const ValueKey('pick-chat-video'),
            leading: const Icon(Icons.video_library_outlined),
            title: const Text('Elegir video'),
            onTap: () => Navigator.pop(context, 'video'),
          ),
          ListTile(
            key: const ValueKey('pick-chat-document'),
            leading: const Icon(Icons.attach_file),
            title: const Text('Elegir documento o archivo'),
            subtitle: const Text('PDF, Office, TXT, CSV, JSON o ZIP · hasta 50 MiB'),
            onTap: () => Navigator.pop(context, 'document'),
          ),
        ]),
      ),
    );
    if (mediaType == null || !mounted) return;
    try {
      final selected = switch (mediaType) {
        'image' => await _attachmentPicker.pickImage(),
        'gif' => await _attachmentPicker.pickGif(),
        'document' => await _attachmentPicker.pickFile(),
        _ => await _attachmentPicker.pickVideo(),
      };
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

  /// Receives GIF bytes committed by Android keyboards such as Gboard.
  /// Flutter's Android text-input engine handles the native Content API and
  /// forwards the MIME type and bytes here; iOS is not changed.
  Future<void> _handleKeyboardContent(KeyboardInsertedContent content) async {
    if (_sending) return;
    final mimeType = content.mimeType.split(';').first.trim().toLowerCase();
    if (mimeType != 'image/gif') {
      if (mounted) {
        setState(() => _sendError = 'El teclado insertó un formato no compatible. Usa un GIF.');
      }
      return;
    }
    final bytes = content.data;
    if (bytes == null || bytes.length < 6 || bytes.length > 50 * 1024 * 1024) {
      if (mounted) {
        setState(() => _sendError = 'El GIF del teclado está vacío o supera 50 MiB.');
      }
      return;
    }
    if (!hasValidGifSignature(bytes)) {
      if (mounted) {
        setState(() => _sendError = 'El contenido recibido no tiene una cabecera GIF válida.');
      }
      return;
    }

    final directory = Directory(
      '${Directory.systemTemp.path}/omni_chat_keyboard_gif_${DateTime.now().microsecondsSinceEpoch}',
    );
    try {
      await directory.create(recursive: true);
      final path = '${directory.path}/keyboard.gif';
      await File(path).writeAsBytes(bytes, flush: true);
      final attachment = LocalChatAttachment(
        filePath: path,
        fileName: 'keyboard.gif',
        mimeType: 'image/gif',
        mediaType: 'gif',
        temporaryDirectoryPath: directory.path,
      );
      if (!mounted) {
        await directory.delete(recursive: true);
        return;
      }
      final previous = _pendingAttachment;
      setState(() {
        _pendingAttachment = attachment;
        _sendError = null;
      });
      if (previous != null) await _attachmentPicker.deleteTemporaryPreview(previous);
    } catch (error) {
      if (await directory.exists()) await directory.delete(recursive: true);
      if (mounted) setState(() => _sendError = 'No se pudo preparar el GIF del teclado: $error');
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
    if (_privateConversationId != null) return;
    final attachment = _pendingAttachment;
    if (channel == null || attachment == null || _sending) return;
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
        const SnackBar(content: Text('Archivo guardado localmente y aceptado por al menos un servicio. La sincronización completa continúa en segundo plano.')),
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

  Future<void> _reactToMessage(ChatMessage message) async {
    final repository = widget.repository;
    final reaction = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          alignment: WrapAlignment.spaceEvenly,
          children: [
            for (final emoji in const ['👍', '❤️', '😂', '😍', '😮', '😢', '🙏', '😀'])
              IconButton(
                tooltip: 'Reaccionar $emoji',
                icon: Text(emoji, style: const TextStyle(fontSize: 28)),
                onPressed: () => Navigator.pop(context, emoji),
              ),
            TextButton(
              onPressed: () => Navigator.pop(context, ''),
              child: const Text('Quitar reacción'),
            ),
          ],
        ),
      ),
    );
    if (reaction == null || !mounted) return;
    try {
      await repository.setReaction(
        uid: widget.uid,
        channelId: message.channelId,
        messageId: message.id,
        reaction: reaction,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo guardar la reacción.')),
        );
      }
    }
  }

  Future<void> _sendVoiceNote(ChatVoiceRecording recording) async {
    final channel = _selectedChannel;
    if (channel == null || _sending || _privateConversationId != null) return;
    setState(() { _sending = true; _sendError = null; _autoScrollAfterSend = true; });
    try {
      await widget.repository.sendVoiceNote(uid: widget.uid, channelId: channel.id, filePath: recording.filePath, mimeType: recording.mimeType, durationMs: recording.durationMs, waveform: recording.waveform);
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToLatest());
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nota de voz guardada localmente y aceptada por al menos un servicio. La sincronización completa continúa en segundo plano.')));
    } catch (error) {
      if (mounted) setState(() { _sendError = error.toString(); _autoScrollAfterSend = false; });
      rethrow;
    } finally { if (mounted) setState(() => _sending = false); }
  }

  Future<void> _respondToPrivateRequest(
    PrivateChatRequest request,
    PrivateChatRequestStatus status,
  ) async {
    final requests = widget.privateChatRequestRepository;
    final privateChats = widget.privateChatRepository;
    if (requests == null || privateChats == null) return;
    try {
      await requests.respond(
        recipientUid: widget.uid,
        request: request,
        status: status,
      );
      if (status == PrivateChatRequestStatus.accepted) {
        final conversationId = await privateChats.ensureConversation(
          currentUid: widget.uid,
          request: request,
        );
        if (!mounted) return;
        _openPrivateConversation(conversationId, request.requesterUid);
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Solicitud privada rechazada.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo responder la solicitud: $error')),
        );
      }
    }
  }

  void _openPrivateConversation(String conversationId, String peerUid) {
    final privateChats = widget.privateChatRepository;
    if (privateChats == null) return;
    unawaited(_stopPrivateRealtime());
    final channel = ChatChannel(
      id: conversationId,
      name: 'Chat privado · $peerUid',
      isDirect: true,
      memberUids: [widget.uid, peerUid],
    );
    _callPollTimer?.cancel();
    _privateConversationId = conversationId;
    _peerPresenceStream = privateChats.watchPresence(
      currentUid: widget.uid,
      conversationId: conversationId,
      peerUid: peerUid,
    );
    _peerTypingStream = privateChats.watchTyping(
      currentUid: widget.uid,
      conversationId: conversationId,
      peerUid: peerUid,
    );
    _lastRenderedMessageId = null;
    _hasRenderedInitialMessages = false;
    _autoScrollAfterSend = false;
    _messageSearchController.clear();
    setState(() {
      _selectedChannel = channel;
      _messages = privateChats.watchMessages(
        currentUid: widget.uid,
        conversationId: conversationId,
      ).map((items) => items
          .map((item) => privateChatMessageToChatMessage(item, conversationId))
          .toList(growable: false));
      _sendError = null;
      _showJumpToLatest = false;
      _activeCallId = null;
      _activeCallMode = null;
      _protectIpInCalls = false;
      _privacyPreferenceLoading = false;
    });
    _presenceClockTimer?.cancel();
    _presenceClockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && _privateConversationId == conversationId) setState(() {});
    });
    _privateConnectionSubscription = privateChats.watchConnection().listen((connected) {
      if (!mounted || _privateConversationId != conversationId) return;
      if (connected) {
        unawaited(privateChats.markOnline(
          currentUid: widget.uid,
          conversationId: conversationId,
        ).catchError((Object _) {}));
      } else {
        unawaited(privateChats.setTyping(
          currentUid: widget.uid,
          conversationId: conversationId,
          isTyping: false,
        ).catchError((Object _) {}));
      }
    });
  }

  Future<void> _stopPrivateRealtime() async {
    final previousConversationId = _privateConversationId;
    _privateConversationId = null;
    _peerPresenceStream = null;
    _peerTypingStream = null;
    _privateTypingDebounce?.cancel();
    _privateTypingDebounce = null;
    _presenceClockTimer?.cancel();
    _presenceClockTimer = null;
    _localTypingPublished = false;
    final subscription = _privateConnectionSubscription;
    _privateConnectionSubscription = null;
    await subscription?.cancel();
    if (previousConversationId != null) {
      final privateChats = widget.privateChatRepository;
      if (privateChats != null) {
        try {
          await privateChats.markOffline(
            currentUid: widget.uid,
            conversationId: previousConversationId,
          );
        } catch (_) {
          // onDisconnect remains registered and is the fallback on network loss.
        }
      }
    }
  }

  void _publishPrivateTyping(bool isTyping) {
    final conversationId = _privateConversationId;
    final privateChats = widget.privateChatRepository;
    if (conversationId == null || privateChats == null ||
        _localTypingPublished == isTyping) return;
    _localTypingPublished = isTyping;
    unawaited(privateChats.setTyping(
      currentUid: widget.uid,
      conversationId: conversationId,
      isTyping: isTyping,
    ).catchError((Object _) {}));
  }

  void _handlePrivateTypingInput(String value) {
    if (_privateConversationId == null) return;
    _privateTypingDebounce?.cancel();
    final hasText = value.trim().isNotEmpty;
    if (hasText) {
      _publishPrivateTyping(true);
      final conversationId = _privateConversationId;
      _privateTypingDebounce = Timer(const Duration(seconds: 3), () {
        if (mounted && _privateConversationId == conversationId) {
          _publishPrivateTyping(false);
        }
      });
    } else {
      _publishPrivateTyping(false);
    }
  }

  Widget _buildPrivatePresence() {
    final stream = _peerPresenceStream;
    if (stream == null) return const SizedBox.shrink();
    return StreamBuilder<PrivateChatPresence>(
      stream: stream,
      builder: (context, snapshot) {
        final presence = snapshot.data;
        if (snapshot.hasError || presence == null) {
          return const Text('Estado no disponible',
              style: TextStyle(fontSize: 11, color: Colors.white54));
        }
        if (presence.isOnline) {
          return const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.circle, size: 8, color: Colors.lightGreenAccent),
              SizedBox(width: 5),
              Text('En línea', style: TextStyle(fontSize: 11, color: Colors.lightGreenAccent)),
            ],
          );
        }
        final lastSeen = presence.lastSeen;
        final detail = lastSeen == null
            ? 'Desconectado'
            : 'Desconectado · ${formatPrivateLastSeen(lastSeen, DateTime.now())}';
        return Text(detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11, color: Colors.white60));
      },
    );
  }

  Widget _buildPrivateTypingIndicator() {
    final stream = _peerTypingStream;
    if (stream == null) return const SizedBox.shrink();
    return StreamBuilder<PrivateChatTyping>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.data?.isTyping != true) return const SizedBox.shrink();
        return const Padding(
          padding: EdgeInsets.fromLTRB(18, 4, 18, 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text('Está escribiendo…',
                key: ValueKey('private-chat-typing-indicator'),
                style: TextStyle(fontSize: 12, color: Colors.white70)),
          ),
        );
      },
    );
  }

  Future<void> _openPrivateChatUserSearch() async {
    final requests = widget.privateChatRequestRepository;
    final social = widget.socialRepository;
    if (requests == null || social == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Solicitudes privadas no disponibles.')),
      );
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PrivateChatUserSearchScreen(
          uid: widget.uid,
          socialRepository: social,
          requestRepository: requests,
        ),
      ),
    );
  }

  Widget _buildIncomingPrivateRequests() {
    final requests = widget.privateChatRequestRepository;
    if (requests == null) return const SizedBox.shrink();
    return StreamBuilder<List<PrivateChatRequest>>(
      stream: requests.watchIncoming(widget.uid),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const ListTile(
            leading: Icon(Icons.lock_outline),
            title: Text('No se pudieron cargar las solicitudes privadas.'),
          );
        }
        final pending = snapshot.data ?? const <PrivateChatRequest>[];
        if (pending.isEmpty) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF292342), Color(0xFF1D1B2C)],
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: const Color(0xFF8B7BFF).withValues(alpha: .28)),
            boxShadow: const [
              BoxShadow(color: Color(0x22000000), blurRadius: 18, offset: Offset(0, 8)),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: const Color(0xFF8B7BFF).withValues(alpha: .18),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.mark_chat_unread_rounded, color: Color(0xFFC7BEFF)),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Solicitudes privadas',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                          SizedBox(height: 2),
                          Text('Tú decides quién puede iniciar un chat.',
                              style: TextStyle(fontSize: 12, color: Colors.white70)),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF8B7BFF).withValues(alpha: .2),
                        borderRadius: BorderRadius.circular(30),
                      ),
                      child: Text('${pending.length}',
                          style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFFD8D1FF))),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (var index = 0; index < pending.length; index++) ...[
                  if (index > 0)
                    Divider(height: 14, color: Colors.white.withValues(alpha: .09)),
                  Builder(builder: (context) {
                    final request = pending[index];
                    final label = request.requesterUid.trim();
                    return Row(
                      children: [
                        CircleAvatar(
                          radius: 21,
                          backgroundColor: const Color(0xFF494064),
                          child: Text(
                            label.isEmpty ? '?' : label.substring(0, 1).toUpperCase(),
                            style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.white),
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w700)),
                              const SizedBox(height: 3),
                              Text(
                                request.message.isEmpty
                                    ? 'Quiere iniciar una conversación privada.'
                                    : request.message,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12, color: Colors.white70),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton(
                          tooltip: 'Rechazar solicitud',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _respondToPrivateRequest(
                            request,
                            PrivateChatRequestStatus.rejected,
                          ),
                          icon: const Icon(Icons.close_rounded, color: Colors.white70),
                        ),
                        IconButton.filled(
                          tooltip: 'Aceptar y abrir en Chat',
                          visualDensity: VisualDensity.compact,
                          style: IconButton.styleFrom(
                            backgroundColor: const Color(0xFF7968E8),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () => _respondToPrivateRequest(
                            request,
                            PrivateChatRequestStatus.accepted,
                          ),
                          icon: const Icon(Icons.check_rounded),
                        ),
                      ],
                    );
                  }),
                ],
              ],
            ),
          ),
        );
      },
    );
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
    setState(() {
      _sending = true;
      _sendError = null;
      _autoScrollAfterSend = true;
    });
    try {
      if (_privateConversationId case final conversationId?) {
        final privateChats = widget.privateChatRepository;
        if (privateChats == null) throw StateError('Chat privado no disponible.');
        await privateChats.sendText(
          currentUid: widget.uid,
          conversationId: conversationId,
          text: text,
        );
      } else {
        await widget.repository.sendText(widget.uid, channel.id, text);
      }
      if (!mounted) return;
      _messageController.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToLatest());
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Mensaje guardado localmente y aceptado por al menos un servicio. La sincronización completa continúa en segundo plano.')),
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
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF51458C), Color(0xFF28233D), Color(0xFF1D1B2C)],
              ),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFFB4A8FF).withValues(alpha: .2)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .13),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(Icons.forum_rounded, color: Colors.white, size: 25),
                    ),
                    const Spacer(),
                    if (widget.groupChatRepository != null)
                      IconButton(
                        key: const ValueKey('open-firebase-group-chats'),
                        tooltip: 'Grupos y presencia',
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => GroupChatScreen(
                              uid: widget.uid,
                              repository: widget.groupChatRepository!,
                            ),
                          ),
                        ),
                        icon: const Icon(Icons.groups_rounded, color: Colors.white),
                      ),
                    const Icon(Icons.bolt_rounded, color: Color(0xFFE2D9FF), size: 18),
                    const SizedBox(width: 5),
                    const Text('OMNICHAT',
                        style: TextStyle(fontSize: 11, letterSpacing: 1.5, fontWeight: FontWeight.w800, color: Color(0xFFE2D9FF))),
                  ],
                ),
                const SizedBox(height: 15),
                const Text('Tus conversaciones',
                    style: TextStyle(fontSize: 23, height: 1.1, fontWeight: FontWeight.w800, color: Colors.white)),
                const SizedBox(height: 6),
                const Text('Todo conectado en un solo lugar.',
                    style: TextStyle(fontSize: 13, color: Colors.white70)),
                if (widget.privateChatRequestRepository != null &&
                    widget.socialRepository != null) ...[
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.tonalIcon(
                      key: const ValueKey('chat-new-private-chat'),
                      onPressed: _openPrivateChatUserSearch,
                      icon: const Icon(Icons.person_search_outlined),
                      label: const Text('Nuevo chat privado'),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: [
                    _ChatTypePill(
                      icon: Icons.forum_rounded,
                      label: 'Todos',
                      selected: _channelFilter == ChatChannelFilter.all,
                      onTap: () => setState(() => _channelFilter = ChatChannelFilter.all),
                    ),
                    _ChatTypePill(
                      icon: Icons.person_rounded,
                      label: 'Normal',
                      selected: _channelFilter == ChatChannelFilter.normal,
                      onTap: () => setState(() => _channelFilter = ChatChannelFilter.normal),
                    ),
                    _ChatTypePill(
                      icon: Icons.lock_rounded,
                      label: 'Privado',
                      selected: _channelFilter == ChatChannelFilter.private,
                      onTap: () => setState(() => _channelFilter = ChatChannelFilter.private),
                    ),
                    _ChatTypePill(
                      icon: Icons.groups_rounded,
                      label: 'Grupos',
                      selected: false,
                      onTap: () {
                        final repository = widget.groupChatRepository;
                        if (repository == null) return;
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => GroupChatScreen(
                              uid: widget.uid,
                              repository: repository,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        _buildIncomingPrivateRequests(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: TextField(
            key: const ValueKey('chat-channel-search'),
            controller: _channelSearchController,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: 'Buscar conversaciones',
              filled: true,
              fillColor: const Color(0xFF242135),
              contentPadding: const EdgeInsets.symmetric(vertical: 15),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Colors.white.withValues(alpha: .06))),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFF8B7BFF))),
              suffixIcon: _channelSearchController.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Limpiar búsqueda de conversaciones',
                      onPressed: () {
                        _channelSearchController.clear();
                        setState(() {});
                      },
                      icon: const Icon(Icons.close),
                    ),
            ),
          ),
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
              final query = _channelSearchController.text.trim().toLowerCase();
              final typeFiltered = filterChatChannels(channels, _channelFilter);
              final filteredChannels = typeFiltered.where((channel) => query.isEmpty ||
                  channel.name.toLowerCase().contains(query) ||
                  channel.description.toLowerCase().contains(query) ||
                  channel.lastMessage.toLowerCase().contains(query)).toList();
              if (filteredChannels.isEmpty) {
                return ListView(
                  key: const ValueKey('chat-channel-search-empty'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    SizedBox(height: 80),
                    _EmptyState(
                      icon: Icons.search_off,
                      title: 'No hay conversaciones que coincidan',
                      detail: 'Prueba con otro nombre, descripción o mensaje reciente.',
                    ),
                  ],
                );
              }
              return RefreshIndicator(
                onRefresh: () async => _reload(),
                child: ListView.separated(
                  key: const ValueKey('chat-channel-list'),
                  padding: const EdgeInsets.all(16),
                  itemCount: filteredChannels.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = filteredChannels[index];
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
                      elevation: 0,
                      color: const Color(0xFF211F30),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(color: Colors.white.withValues(alpha: .045)),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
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
                        trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 15, color: Colors.white54),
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
                  onPressed: () {
                    unawaited(_stopPrivateRealtime());
                    setState(() {
                    _selectedChannel = null;
                    _privateConversationId = null;
                    _messages = null;
                    _channels = widget.repository.loadChannels(widget.uid);
                    _sendError = null;
                    _lastRenderedMessageId = null;
                    _hasRenderedInitialMessages = false;
                    _showJumpToLatest = false;
                    _activeCallId = null;
                    _activeCallMode = null;
                    _protectIpInCalls = false;
                    _privacyPreferenceLoading = false;
                    _callPollTimer?.cancel();
                    });
                  },
                  icon: const Icon(Icons.arrow_back),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(channel.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                      if (_privateConversationId != null) _buildPrivatePresence(),
                    ],
                  ),
                ),
                if (channel.isDirect && _privateConversationId == null)
                  IconButton(
                    key: const ValueKey('private-chat-privacy-button'),
                    tooltip: _protectIpInCalls
                        ? 'Privacidad: proteger IP activado'
                        : 'Ajustes de privacidad del chat',
                    onPressed: _privacyPreferenceLoading ? null : _openPrivateChatPrivacy,
                    icon: Icon(
                      _protectIpInCalls ? Icons.shield : Icons.shield_outlined,
                      color: _protectIpInCalls ? Colors.lightGreenAccent : null,
                    ),
                  ),
                if (_privateConversationId == null && (channel.isDirect || channel.isGroup)) ...[
                  if (_activeCallId != null)
                    IconButton(
                      key: const ValueKey('chat-join-active-call'),
                      tooltip: 'Unirse a la llamada activa',
                      onPressed: _joinActiveCall,
                      icon: Icon(_activeCallMode == 'video' ? Icons.videocam : Icons.call),
                    ),
                  IconButton(
                    key: const ValueKey('chat-start-voice-call'),
                    tooltip: 'Iniciar llamada de voz',
                    onPressed: _activeCallId == null ? () => _startCall('audio') : null,
                    icon: const Icon(Icons.call),
                  ),
                  IconButton(
                    key: const ValueKey('chat-start-video-call'),
                    tooltip: 'Iniciar videollamada',
                    onPressed: _activeCallId == null ? () => _startCall('video') : null,
                    icon: const Icon(Icons.videocam),
                  ),
                ],
                IconButton(
                  key: const ValueKey('chat-refresh-messages'),
                  tooltip: 'Actualizar mensajes',
                  onPressed: _refreshMessages,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
          ),
          _ReadOnlyNotice(
            text: _privateConversationId == null
                ? 'Chat normal o grupal · texto, fotos, videos, GIFs, reacciones, notas de voz y llamadas.'
                : 'Chat privado seguro · mensajes de texto. Archivos, notas de voz, reacciones y llamadas se mantienen deshabilitados hasta conectarlos al canal privado protegido.',
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
            child: TextField(
              key: const ValueKey('chat-message-search'),
              controller: _messageSearchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: 'Buscar en esta conversación',
                suffixIcon: _messageSearchController.text.isEmpty ? null : IconButton(
                  tooltip: 'Limpiar búsqueda',
                  onPressed: () { _messageSearchController.clear(); setState(() {}); },
                  icon: const Icon(Icons.close),
                ),
              ),
            ),
          ),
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
                final messages = snapshot.data ?? const <ChatMessage>[];
                _handleMessageUpdate(messages);
                final query = _messageSearchController.text.trim().toLowerCase();
                final visibleMessages = query.isEmpty ? messages : messages.where((message) =>
                  message.text.toLowerCase().contains(query) ||
                  message.senderName.toLowerCase().contains(query) ||
                  message.senderEmail.toLowerCase().contains(query)).toList();
                return RefreshIndicator(
                  onRefresh: _refreshMessages,
                  child: Stack(
                    children: [
                      visibleMessages.isEmpty
                          ? ListView(
                              controller: _messageScrollController,
                              physics: const AlwaysScrollableScrollPhysics(),
                              children: [
                                const SizedBox(height: 110),
                                _EmptyState(
                                  icon: Icons.forum_outlined,
                                  title: query.isEmpty ? 'Todavía no hay mensajes' : 'No hay coincidencias',
                                  detail: query.isEmpty
                                      ? 'Los mensajes aparecerán aquí cuando se envíen o lleguen al canal.'
                                      : 'Prueba con otro texto o nombre de participante.',
                                ),
                              ],
                            )
                          : ListView.builder(
                              key: const ValueKey('chat-message-list'),
                              controller: _messageScrollController,
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.all(16),
                              itemCount: visibleMessages.length,
                              itemBuilder: (context, index) => _MessageTile(
                                message: visibleMessages[index],
                                channel: channel,
                                uid: widget.uid,
                                ownEmail: widget.email,
                                videoControllerFactory: widget.videoControllerFactory,
                                onReact: () => _reactToMessage(visibleMessages[index]),
                              ),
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
          if (_privateConversationId != null) _buildPrivateTypingIndicator(),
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
                  child: attachment.mediaType == 'document'
                      ? Container(
                          width: 88,
                          height: 68,
                          color: Colors.white12,
                          child: const Icon(Icons.description_outlined, size: 34),
                        )
                      : Image.file(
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
                            : attachment.mediaType == 'document'
                                ? attachment.fileName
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
          SafeArea(top: false, child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                if (_privateConversationId == null)
                  IconButton(key: const ValueKey('chat-attach-button'), tooltip: 'Adjuntar foto, video o GIF', onPressed: _sending ? null : _selectAttachment, icon: const Icon(Icons.attach_file)),
                Expanded(child: TextField(key: const ValueKey('chat-message-input'), controller: _messageController, minLines: 1, maxLines: 5, textInputAction: TextInputAction.newline, contentInsertionConfiguration: ContentInsertionConfiguration(allowedMimeTypes: const ['image/gif'], onContentInserted: _handleKeyboardContent), onChanged: (value) { if (_privateConversationId != null) _handlePrivateTypingInput(value); setState(() { if (_sendError != null) _sendError = null; }); }, decoration: const InputDecoration(hintText: 'Escribe un mensaje o leyenda', border: OutlineInputBorder(), isDense: true))),
                const SizedBox(width: 8),
                if (_messageController.text.trim().isNotEmpty || _pendingAttachment != null)
                  IconButton.filled(key: const ValueKey('chat-send-button'), tooltip: _pendingAttachment == null ? 'Enviar mensaje' : 'Subir y enviar archivo', onPressed: _sending ? null : _sendMessage, icon: _sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send)),
              ]),
              if (_privateConversationId == null)
                Align(alignment: Alignment.centerRight, child: ChatVoiceNoteComposer(key: ValueKey('chat-voice-composer-${channel.id}'), enabled: channel.includesUid(widget.uid) && _messageController.text.trim().isEmpty && _pendingAttachment == null, busy: _sending, onSend: _sendVoiceNote)),
            ]),
          )),
        ],
      );
}

class _MessageTile extends StatefulWidget {
  const _MessageTile({
    required this.message,
    required this.channel,
    required this.uid,
    required this.ownEmail,
    required this.onReact,
    required this.videoControllerFactory,
  });

  final ChatMessage message;
  final ChatChannel channel;
  final String uid;
  final String? ownEmail;
  final VoidCallback onReact;
  final ChatVideoControllerFactory videoControllerFactory;

  @override
  State<_MessageTile> createState() => _MessageTileState();
}

class _MessageTileState extends State<_MessageTile> {
  bool _showVideoPlayer = false;
  bool _showSatellitePreview = false;
  late Stream<ChatOutboxEntry?> _outboxEntryStream;

  @override
  void initState() {
    super.initState();
    _watchOutboxEntry();
  }

  @override
  void didUpdateWidget(covariant _MessageTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid || oldWidget.message.id != widget.message.id) {
      _watchOutboxEntry();
    }
  }

  void _watchOutboxEntry() {
    _outboxEntryStream = ChatOutboxStore().watchEntry(
      uid: widget.uid,
      id: widget.message.id,
    );
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final isOwn = message.senderId == widget.uid ||
        (widget.ownEmail != null &&
            widget.ownEmail!.trim().toLowerCase() == message.senderEmail.toLowerCase());
    final mediaLabel = switch (message.mediaType) {
      'image' || 'video' => '',
      'gif' => 'GIF animado',
      'document' => 'Documento adjunto',
      'call_voice' => 'Llamada de voz · reproducción pendiente',
      'call_video' => 'Videollamada · reproducción pendiente',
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
            if (message.mediaType == 'image' ||
                message.mediaType == 'video' ||
                message.mediaType == 'gif') ...[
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
              if (message.mediaType == 'video' && !_showVideoPlayer) ...[
                const SizedBox(height: 4),
                const Text('Toca la miniatura para reproducir el video',
                    style: TextStyle(color: Colors.white70, fontSize: 12)),
              ],
            ],
            if (message.mediaType == 'document' &&
                message.mediaUrl != null &&
                message.mediaUrl!.isNotEmpty) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: ValueKey('chat-document-open-${message.id}'),
                onPressed: () {
                  final uri = Uri.tryParse(message.mediaUrl!);
                  if (uri != null && uri.scheme == 'https') {
                    launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                },
                icon: const Icon(Icons.download_outlined),
                label: Text(message.mediaFileName ?? 'Abrir documento'),
              ),
            ],
            if (widget.channel.includesUid(widget.uid) && message.mediaType == 'audio' && message.mediaUrl != null && message.mediaUrl!.isNotEmpty) ...[
              const SizedBox(height: 8),
              ChatVoiceNotePlayer(key: ValueKey('chat-voice-note-player-${message.id}'), message: message),
            ],
            if (mediaLabel.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(mediaLabel,
                  style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ],
            if (message.reactionSummary.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(message.reactionSummary,
                  key: ValueKey('chat-reactions-${message.id}'),
                  style: const TextStyle(fontSize: 16)),
            ],
            if (isOwn)
              StreamBuilder<ChatOutboxEntry?>(
                stream: _outboxEntryStream,
                builder: (context, snapshot) {
                  final entry = snapshot.data;
                  if (entry == null || entry.channelId != widget.channel.id) {
                    return const SizedBox.shrink();
                  }
                  final label = entry.fullySynced
                      ? 'Sincronizado'
                      : entry.streamSynced || entry.firebaseSynced
                          ? 'Sincronización parcial'
                          : 'Pendiente';
                  return Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      label,
                      key: ValueKey('chat-delivery-status-${message.id}'),
                      style: const TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                  );
                },
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: ValueKey('chat-add-reaction-${message.id}'),
                onPressed: widget.onReact,
                icon: const Icon(Icons.add_reaction_outlined, size: 18),
                label: const Text('Reaccionar'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _mediaPreview(ChatMessage message) {
    if (SatelliteConnectivityScope.isSatelliteOf(context) &&
        !_showSatellitePreview) {
      return OutlinedButton.icon(
        key: ValueKey('chat-satellite-preview-${message.id}'),
        onPressed: () => setState(() => _showSatellitePreview = true),
        icon: const Icon(Icons.download_outlined),
        label: Text(message.mediaType == 'video'
            ? 'Cargar miniatura (datos satelitales)'
            : 'Cargar imagen (datos satelitales)'),
      );
    }
    final url = message.mediaType == 'video'
        ? message.mediaThumbnail
        : message.mediaUrl;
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
        child: Stack(
          alignment: Alignment.center,
          children: [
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
              const CircleAvatar(
                backgroundColor: Colors.black54,
                child: Icon(Icons.play_arrow, color: Colors.white),
              ),
          ],
        ),
      ),
    );
    if (message.mediaType != 'video' ||
        message.mediaUrl == null ||
        message.mediaUrl!.isEmpty) {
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

class _ChatTypePill extends StatelessWidget {
  const _ChatTypePill({required this.icon, required this.label, required this.selected, required this.onTap});

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: selected ? const Color(0xFF8B7BFF) : Colors.white.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(30),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(30),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(30),
              border: Border.all(
                color: selected ? const Color(0xFFD5CEFF) : Colors.white.withValues(alpha: .10),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: Colors.white),
                const SizedBox(width: 5),
                Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
              ],
            ),
          ),
        ),
      );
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



