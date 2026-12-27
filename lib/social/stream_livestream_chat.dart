import 'dart:async';
import 'package:flutter/material.dart';
import 'package:stream_chat_flutter/stream_chat_flutter.dart';
import 'package:stream_video_flutter/stream_video_flutter.dart' as stream_video;
import '../chat/stream_chat_session.dart';
import '../chat/chat_video_player.dart';
import 'onvo_donation_checkout.dart';

String livestreamChatChannelId(String callId) {
  if (!RegExp(r'^live-\d+-[a-z0-9]{6}$').hasMatch(callId)) {
    throw ArgumentError.value(callId, 'callId', 'ID de transmisión no válido.');
  }
  return callId;
}
String? resolveLivestreamHlsUrl({String? eventUrl, String? stateUrl}) {
  for (final candidate in [eventUrl, stateUrl]) {
    final value = candidate?.trim();
    if (value != null && value.startsWith('https://')) return value;
  }
  return null;
}

const livestreamReactionTypes = <String>['like', 'love', 'haha', 'wow', 'sad'];

String? normalizeLivestreamComment(String value) {
  final clean = value.trim();
  return clean.isEmpty || clean.length > 500 ? null : clean;
}

class StreamLivestreamChatService {
  StreamLivestreamChatService({required this.uid, required this.displayName})
      : _sessions = StreamChatSessionService();
  final String uid, displayName;
  final StreamChatSessionService _sessions;
  StreamChatClient? _client;

  Future<StreamChatClient> connect() async {
    final current = _client;
    if (current?.state.currentUser?.id == uid) return current!;
    final session = await _sessions.createSession(expectedUserId: uid);
    final client = StreamChatClient(session.apiKey, logLevel: Level.OFF);
    await client.connectUserWithProvider(
      User(id: uid, name: displayName.trim().isEmpty ? uid : displayName.trim()),
      (requestedUid) async {
        if (requestedUid != uid) throw StateError('UID de Stream no coincide.');
        return session.token;
      },
    );
    _client = client;
    return client;
  }

  Future<Channel> openRoom({required String callId, required bool host, String? hlsUrl}) async {
    final client = await connect();
    final channel = client.channel('livestream', id: livestreamChatChannelId(callId),
      extraData: {
        if (host) 'name': 'Directo de ' + displayName,
        if (host) 'host_uid': uid,
        if (host) 'host_name': displayName,
        if (host) 'hls_url': hlsUrl ?? '',
        if (host) 'is_live': true,
      });
    await channel.watch();
    return channel;
  }

  Future<List<Channel>> loadLiveRooms() async {
    final client = await connect();
    return client.queryChannels(
      filter: Filter.and([Filter.equal('type', 'livestream'), Filter.equal('is_live', true)]),
      channelStateSort: [SortOption<ChannelState>.desc('last_message_at')],
      paginationParams: const PaginationParams(limit: 30),
    ).first;
  }

  Future<void> close({Channel? hostChannel}) async {
    if (hostChannel != null) {
      try { await hostChannel.updatePartial(set: {'is_live': false}); } catch (_) {}
    }
    final client = _client;
    _client = null;
    if (client?.state.currentUser != null) await client!.disconnectUser();
    _sessions.close();
  }
}

class StreamLivestreamChatPanel extends StatefulWidget {
  const StreamLivestreamChatPanel({super.key, required this.uid, required this.displayName,
    required this.callId, required this.isHost, this.hlsUrl});
  final String uid, displayName, callId;
  final bool isHost;
  final String? hlsUrl;
  @override
  State<StreamLivestreamChatPanel> createState() => _StreamLivestreamChatPanelState();
}
class _StreamLivestreamChatPanelState extends State<StreamLivestreamChatPanel> {
  late final StreamLivestreamChatService _service;
  Channel? _channel;
  Stream<List<Message>>? _messages;
  final _composer = TextEditingController();
  bool _loading = true, _sending = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _service = StreamLivestreamChatService(uid: widget.uid, displayName: widget.displayName);
    unawaited(_open());
  }
  Future<void> _open() async {
    try {
      final channel = await _service.openRoom(callId: widget.callId, host: widget.isHost, hlsUrl: widget.hlsUrl);
      if (!mounted) return;
      setState(() { _channel = channel; _messages = channel.state!.messagesStream; _loading = false; });
    } catch (error) {
      if (mounted) setState(() { _error = error.toString(); _loading = false; });
    }
  }
  @override
  void didUpdateWidget(covariant StreamLivestreamChatPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextUrl = widget.hlsUrl;
    if (widget.isHost && nextUrl != null && nextUrl != oldWidget.hlsUrl) {
      unawaited(_updateHostHlsUrl(nextUrl));
    }
  }

  Future<void> _updateHostHlsUrl(String url) async {
    final channel = _channel;
    if (channel == null) return;
    try {
      await channel.updatePartial(set: {'hls_url': url, 'is_live': true});
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _toggleCommentReaction(Message message, String type) async {
    final channel = _channel;
    if (channel == null || message.id.isEmpty) return;
    try {
      final own = message.ownReactions ?? const <Reaction>[];
      final alreadyReacted = own.any((reaction) => reaction.type == type);
      if (alreadyReacted) {
        final reaction = own.firstWhere((item) => item.type == type);
        await channel.deleteReaction(message, reaction);
      } else {
        await channel.sendReaction(
          message,
          Reaction(type: type),
          enforceUnique: true,
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'No se pudo actualizar la reacción: $error');
    }
  }

  Future<void> _moderateComment(Message message) async {
    final channel = _channel;
    if (!widget.isHost || channel == null || message.id.isEmpty) return;
    try {
      await channel.deleteMessage(message);
    } catch (error) {
      if (mounted) setState(() => _error = 'No se pudo moderar el comentario: $error');
    }
  }

  Future<void> _send() async {
    final channel = _channel;
    final text = normalizeLivestreamComment(_composer.text);
    if (channel == null || text == null || _sending) return;
    setState(() => _sending = true);
    try { await channel.sendMessage(Message(text: text)); _composer.clear(); }
    catch (error) { if (mounted) setState(() => _error = error.toString()); }
    finally { if (mounted) setState(() => _sending = false); }
  }
  @override
  void dispose() {
    _composer.dispose();
    unawaited(_service.close(hostChannel: widget.isHost ? _channel : null));
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    if (_loading) return const SizedBox(height: 160, child: Center(child: CircularProgressIndicator()));
    if (_channel == null) return Padding(padding: const EdgeInsets.all(12), child: Text(_error ?? 'Chat no disponible.'));
    return SizedBox(height: 340, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const ListTile(leading: Icon(Icons.chat_bubble_outline), title: Text('Chat público en vivo'),
        subtitle: Text('Todos los espectadores pueden leer y comentar.')),
      const Divider(),
      Expanded(child: StreamBuilder<List<Message>>(stream: _messages, initialData: _channel!.state!.messages,
        builder: (context, snapshot) {
          final messages = snapshot.data ?? const <Message>[];
          if (messages.isEmpty) return const Center(child: Text('Sé el primero en comentar.'));
          return ListView.builder(reverse: true, itemCount: messages.length, itemBuilder: (context, index) {
            final message = messages[messages.length - 1 - index];
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RichText(text: TextSpan(
                    style: DefaultTextStyle.of(context).style,
                    children: [
                      TextSpan(text: (message.user?.name ?? 'Usuario') + ': ', style: const TextStyle(fontWeight: FontWeight.bold)),
                      TextSpan(text: message.text),
                    ],
                  )),
                  Wrap(
                    spacing: 2,
                    runSpacing: 0,
                    children: [
                      for (final type in livestreamReactionTypes)
                        Builder(builder: (context) {
                          final reacted = (message.ownReactions ?? const <Reaction>[])
                              .any((reaction) => reaction.type == type);
                          final count = message.reactionGroups?[type]?.count ?? 0;
                          final emoji = switch (type) {
                            'like' => '👍',
                            'love' => '❤️',
                            'haha' => '😂',
                            'wow' => '😮',
                            _ => '😢',
                          };
                          return TextButton(
                            key: ValueKey('livestream-reaction-$type-${message.id}'),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              minimumSize: const Size(32, 32),
                            ),
                            onPressed: () => _toggleCommentReaction(message, type),
                            child: Text(
                              '$emoji $count',
                              style: TextStyle(
                                fontWeight: reacted ? FontWeight.bold : FontWeight.normal,
                                color: reacted ? Theme.of(context).colorScheme.primary : null,
                              ),
                            ),
                          );
                        }),
                      if (widget.isHost)
                        IconButton(
                          key: ValueKey('livestream-moderate-${message.id}'),
                          tooltip: 'Eliminar comentario',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _moderateComment(message),
                          icon: const Icon(Icons.delete_outline, size: 18),
                        ),
                    ],
                  ),
                ],
              ),
            );
          });
        })),
      if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      Row(children: [
        Expanded(child: TextField(controller: _composer, maxLength: 500,
          decoration: const InputDecoration(hintText: 'Escribe un comentario…', counterText: ''),
          onSubmitted: (_) => _send())),
        IconButton(tooltip: 'Enviar a todos', onPressed: _sending ? null : _send,
          icon: _sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send)),
      ]),
    ]));
  }
}

class StreamLiveDirectory extends StatefulWidget {
  const StreamLiveDirectory({super.key, required this.uid, required this.displayName});
  final String uid, displayName;
  @override
  State<StreamLiveDirectory> createState() => _StreamLiveDirectoryState();
}
class _StreamLiveDirectoryState extends State<StreamLiveDirectory> {
  late final StreamLivestreamChatService _service;
  late final Future<List<Channel>> _rooms;
  @override
  void initState() {
    super.initState();
    _service = StreamLivestreamChatService(uid: widget.uid, displayName: widget.displayName);
    _rooms = _service.loadLiveRooms();
  }
  @override
  void dispose() { unawaited(_service.close()); super.dispose(); }
  @override
  Widget build(BuildContext context) => FutureBuilder<List<Channel>>(future: _rooms, builder: (context, snapshot) {
    if (snapshot.connectionState != ConnectionState.done) return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
    if (snapshot.hasError) return Padding(padding: const EdgeInsets.all(12), child: Text('No se pudieron cargar los directos: ' + snapshot.error.toString()));
    final rooms = snapshot.data ?? const <Channel>[];
    if (rooms.isEmpty) return const ListTile(leading: Icon(Icons.live_tv), title: Text('Directos disponibles'), subtitle: Text('No hay transmisiones en vivo ahora.'));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const ListTile(leading: Icon(Icons.live_tv), title: Text('Directos disponibles'), subtitle: Text('Entra y conversa con todos los espectadores.')),
      for (final room in rooms)
        ListTile(
          leading: const CircleAvatar(child: Icon(Icons.play_arrow)),
          title: Text((room.extraData['host_name'] ?? room.name ?? 'Transmisión').toString()),
          subtitle: const Text('EN VIVO · Chat público'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) =>
            StreamLivestreamViewerScreen(uid: widget.uid, displayName: widget.displayName,
              callId: room.id ?? '', hlsUrl: room.extraData['hls_url']?.toString() ?? ''))),
        ),
    ]);
  });
}

class StreamLivestreamViewerScreen extends StatefulWidget {
  const StreamLivestreamViewerScreen({
    super.key,
    required this.uid,
    required this.displayName,
    required this.callId,
    required this.hlsUrl,
  });

  final String uid, displayName, callId, hlsUrl;

  @override
  State<StreamLivestreamViewerScreen> createState() =>
      _StreamLivestreamViewerScreenState();
}

class _StreamLivestreamViewerScreenState
    extends State<StreamLivestreamViewerScreen> {
  stream_video.StreamVideo? _videoClient;
  stream_video.Call? _call;
  bool _loadingVideo = true;
  bool _useHlsFallback = false;
  String? _videoError;

  @override
  void initState() {
    super.initState();
    unawaited(_connectVideo());
  }

  Future<void> _connectVideo() async {
    stream_video.StreamVideo? pendingClient;
    StreamChatSessionService? sessions;
    try {
      sessions = StreamChatSessionService();
      final session = await sessions.createSession(expectedUserId: widget.uid);
      final client = stream_video.StreamVideo(
        session.apiKey,
        user: stream_video.User.regular(
          userId: widget.uid,
          name: widget.displayName,
        ),
        userToken: session.token,
        options: stream_video.StreamVideoOptions(autoConnect: false),
        failIfSingletonExists: false,
      );
      pendingClient = client;

      final connection = await client.connect();
      if (connection.isFailure) {
        throw StateError(
          connection.getErrorOrNull()?.message ??
              'No se pudo conectar al video en directo.',
        );
      }

      final call = client.makeCall(
        callType: stream_video.StreamCallType.liveStream(),
        id: widget.callId,
      );
      final result = await call.getOrCreate();
      if (result.isFailure) {
        throw StateError(
          result.getErrorOrNull()?.message ??
              'No se pudo abrir el directo en Stream Video.',
        );
      }

      if (!mounted) {
        await call.leave();
        await client.disconnect();
        await client.dispose();
        sessions.close();
        return;
      }
      setState(() {
        _videoClient = client;
        _call = call;
        _loadingVideo = false;
      });
      sessions.close();
    } catch (error) {
      final client = pendingClient;
      if (client != null) {
        await client.disconnect();
        await client.dispose();
      }
      sessions?.close();
      if (mounted) {
        setState(() {
          _videoError = error.toString();
          _loadingVideo = false;
          _useHlsFallback = widget.hlsUrl.startsWith('https://');
        });
      }
    }
  }

  Future<void> _closeVideo() async {
    final call = _call;
    if (call != null) await call.leave();
    final client = _videoClient;
    if (client != null) {
      await client.disconnect();
      await client.dispose();
    }
  }

  @override
  void dispose() {
    unawaited(_closeVideo());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final call = _call;
    final hasHls = widget.hlsUrl.startsWith('https://');
    return Scaffold(
      appBar: AppBar(
        title: const Text('Transmisión en vivo'),
        actions: [
          if (hasHls)
            TextButton(
              onPressed: () => setState(
                () => _useHlsFallback = !_useHlsFallback,
              ),
              child: Text(_useHlsFallback ? 'Ver pantalla' : 'Ver HLS'),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: _loadingVideo
                ? const Center(child: CircularProgressIndicator())
                : _useHlsFallback
                    ? ChatVideoPlayer(
                        source: Uri.parse(widget.hlsUrl),
                        thumbnailUrl: null,
                      )
                    : call != null
                        ? stream_video.LivestreamPlayer(
                            call: call,
                            showMultipleHosts: true,
                            screenShareMode:
                                stream_video.LivestreamScreenShareMode.spotlight,
                          )
                        : hasHls
                            ? ChatVideoPlayer(
                                source: Uri.parse(widget.hlsUrl),
                                thumbnailUrl: null,
                              )
                            : Center(
                                child: Text(
                                  _videoError ??
                                      'La señal de video aún no está disponible.',
                                ),
                              ),
          ),
          if (_videoError != null && !_useHlsFallback)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Video interactivo no disponible: $_videoError',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 12),
          OnvoDonationCheckoutButton(
            uid: widget.uid,
            livestreamId: widget.callId,
          ),
          const SizedBox(height: 12),
          StreamLivestreamChatPanel(
            uid: widget.uid,
            displayName: widget.displayName,
            callId: widget.callId,
            isHost: false,
          ),
        ],
      ),
    );
  }
}
