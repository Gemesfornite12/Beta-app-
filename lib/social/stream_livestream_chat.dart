import 'dart:async';
import 'package:flutter/material.dart';
import 'package:stream_chat_flutter/stream_chat_flutter.dart';
import '../chat/stream_chat_session.dart';
import '../chat/chat_video_player.dart';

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
            return Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: RichText(text: TextSpan(
              style: DefaultTextStyle.of(context).style,
              children: [
                TextSpan(text: (message.user?.name ?? 'Usuario') + ': ', style: const TextStyle(fontWeight: FontWeight.bold)),
                TextSpan(text: message.text),
              ],
            )));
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

class StreamLivestreamViewerScreen extends StatelessWidget {
  const StreamLivestreamViewerScreen({super.key, required this.uid, required this.displayName,
    required this.callId, required this.hlsUrl});
  final String uid, displayName, callId, hlsUrl;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Transmisión en vivo')),
    body: ListView(padding: const EdgeInsets.all(12), children: [
      AspectRatio(aspectRatio: 16 / 9, child: hlsUrl.startsWith('https://')
        ? ChatVideoPlayer(source: Uri.parse(hlsUrl), thumbnailUrl: null)
        : const Center(child: Text('La señal HLS aún no está disponible.'))),
      const SizedBox(height: 12),
      StreamLivestreamChatPanel(uid: uid, displayName: displayName, callId: callId, isHost: false),
    ]),
  );
}
