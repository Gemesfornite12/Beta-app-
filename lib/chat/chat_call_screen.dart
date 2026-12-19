import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:metered_realtime/metered_realtime.dart';

import 'chat_call_service.dart';
import 'private_chat_privacy.dart';

class ChatCallScreen extends StatefulWidget {
  const ChatCallScreen({
    super.key,
    required this.service,
    required this.callId,
    required this.chatId,
    required this.mode,
    required this.email,
    this.protectIp = false,
  });

  final ChatCallService service;
  final String callId;
  final String chatId;
  final String mode;
  final String email;
  final bool protectIp;

  @override
  State<ChatCallScreen> createState() => _ChatCallScreenState();
}

class _ChatCallScreenState extends State<ChatCallScreen> {
  MeteredPeer? _peer;
  MediaStream? _localStream;
  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final Map<String, _RemoteVideo> _remote = {};
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  bool _connecting = true;
  bool _muted = false;
  bool _cameraOff = false;
  bool _joinedRoom = false;
  bool _leaving = false;
  bool _allowPop = false;
  Timer? _roomPollTimer;
  String? _error;
  Map<String, dynamic> _room = const {};

  bool get _isVideo => widget.mode == 'video';
  String get _role => (_room['participants'] is Map)
      ? ((_room['participants'] as Map)[widget.email.toLowerCase()]?['role']?.toString() ?? 'participant')
      : 'participant';
  bool get _isOwner => _role == 'owner';
  bool get _isAdmin => _role == 'admin' || _isOwner;

  @override
  void initState() {
    super.initState();
    unawaited(_connect());
  }

  Future<void> _connect() async {
    try {
      await _localRenderer.initialize();
      await widget.service.join(widget.callId);
      _joinedRoom = true;
      final initialCredentials = await widget.service.token(widget.callId);
      var useInitialToken = true;
      final peer = MeteredPeer(
        MeteredPeerOptions(
          rtcPeerConnectionFactory: (configuration) =>
              createPrivateCallPeerConnection(
                configuration,
                protectIp: widget.protectIp,
                onMissingTurn: () {
                  if (mounted) {
                    setState(() => _error =
                        'Metered no entregó TURN. Se bloqueó la conexión directa para proteger tu IP. Revisá Auto-inject TURN en la clave de Staging.');
                  }
                },
              ),
          tokenProvider: () async {
            if (useInitialToken) {
              useInitialToken = false;
              return initialCredentials['token']!;
            }
            final credentials = await widget.service.token(widget.callId);
            return credentials['token']!;
          },
        ),
      );
      _peer = peer;
      _subscriptions
        ..add(peer.onPeerJoined.listen((remote) => unawaited(_attachRemote(remote))))
        ..add(peer.onPeerLeft.listen((remote) => unawaited(_removeRemote(remote.id))))
        ..add(peer.onError.listen((error) {
          if (mounted) setState(() => _error = 'Conexión: $error');
        }));
      await peer.join(initialCredentials['channel']!);
      final stream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': _isVideo,
      });
      _localStream = stream;
      _localRenderer.srcObject = stream;
      await peer.addStream(
        wrapMediaStream(stream),
        metadata: {'role': 'camera', 'mode': widget.mode},
      );
      await _refreshRoom();
      _roomPollTimer = Timer.periodic(const Duration(seconds: 10), (_) {
        unawaited(_refreshRoom());
      });
      if (mounted) {
        setState(() => _connecting = false);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = error.toString();
        });
      }
    }
  }

  Future<void> _attachRemote(dynamic remote) async {
    final view = _RemoteVideo();
    await view.renderer.initialize();
    final sub = remote.onStreamAdded.listen((event) {
      final stream = event.stream;
      if (stream is FlutterWebrtcMediaStream) {
        view.renderer.srcObject = stream.native;
        if (mounted) setState(() {});
      }
    });
    view.subscription = sub;
    final old = _remote[remote.id];
    if (old != null) await old.dispose();
    _remote[remote.id] = view;
    if (mounted) setState(() {});
  }

  Future<void> _removeRemote(String id) async {
    final view = _remote.remove(id);
    if (view != null) await view.dispose();
    if (mounted) setState(() {});
  }

  Future<void> _refreshRoom() async {
    try {
      final data = await widget.service.state(widget.callId);
      final room = data['room'];
      if (mounted && room is Map) {
        setState(() => _room = Map<String, dynamic>.from(room));
      }
    } catch (error) {
      if (mounted &&
          !_leaving &&
          error is ChatCallException &&
          (error.code == 'not_a_participant' || error.code == 'call_not_active')) {
        await _closeAndPop();
      }
    }
  }

  Future<void> _toggleMute() async {
    final next = !_muted;
    for (final track in _localStream?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      track.enabled = !next;
    }
    if (mounted) setState(() => _muted = next);
  }

  Future<void> _toggleCamera() async {
    final next = !_cameraOff;
    for (final track in _localStream?.getVideoTracks() ?? <MediaStreamTrack>[]) {
      track.enabled = !next;
    }
    if (mounted) setState(() => _cameraOff = next);
  }

  Future<void> _invite() async {
    final controller = TextEditingController();
    final email = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Invitar a la llamada'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(labelText: 'Correo del integrante del chat'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('Invitar')),
        ],
      ),
    );
    controller.dispose();
    if (email == null || email.isEmpty) return;
    try {
      await widget.service.invite(widget.callId, widget.chatId, email);
      await _refreshRoom();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Invitación registrada.')));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _participantActions(String email, Map<String, dynamic> person) async {
    final role = person['role']?.toString() ?? 'participant';
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(children: [
          ListTile(title: Text(email), subtitle: Text('Rol: $role')),
          if (_isOwner && role != 'owner')
            ListTile(leading: const Icon(Icons.admin_panel_settings), title: Text(role == 'admin' ? 'Quitar administrador' : 'Hacer administrador'),
              onTap: () => Navigator.pop(context, role == 'admin' ? 'demote' : 'promote')),
          if (_isAdmin && role != 'owner' && (!_isOwner && role != 'admin' || _isOwner))
            ListTile(leading: const Icon(Icons.volume_off), title: Text(person['muted'] == true ? 'Quitar silencio' : 'Silenciar micrófono'),
              onTap: () => Navigator.pop(context, 'mute')),
          if (_isAdmin && role != 'owner' && (_isOwner || role != 'admin'))
            ListTile(leading: const Icon(Icons.person_remove), title: const Text('Expulsar'),
              onTap: () => Navigator.pop(context, 'remove')),
          if (_isOwner && role != 'owner')
            ListTile(leading: const Icon(Icons.swap_horiz), title: const Text('Transferir propiedad'),
              onTap: () => Navigator.pop(context, 'transfer')),
        ]),
      ),
    );
    if (action == null) return;
    try {
      switch (action) {
        case 'promote':
          await widget.service.setRole(widget.callId, email, 'admin');
          break;
        case 'demote':
          await widget.service.setRole(widget.callId, email, 'participant');
          break;
        case 'mute':
          await widget.service.mute(widget.callId, email, person['muted'] != true);
          break;
        case 'remove':
          await widget.service.remove(widget.callId, email);
          break;
        case 'transfer':
          await widget.service.transfer(widget.callId, email);
          break;
      }
      await _refreshRoom();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _leave() async {
    if (_leaving) {
      return;
    }
    if (!_joinedRoom) {
      await _closeAndPop();
      return;
    }
    await _refreshRoom();
    if (!mounted) {
      return;
    }
    try {
      if (_isOwner) {
        final choice = await showDialog<String>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Salir de la llamada'),
            content: const Text(
              'Eres el propietario. Debes transferir la propiedad o finalizar la llamada para todos.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, 'cancel'),
                child: const Text('Quedarme'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, 'transfer'),
                child: const Text('Transferir'),
              ),
              FilledButton.tonal(
                onPressed: () => Navigator.pop(context, 'end'),
                child: const Text('Finalizar para todos'),
              ),
            ],
          ),
        );
        if (!mounted || choice == null || choice == 'cancel') {
          return;
        }
        if (choice == 'transfer') {
          final participants = _room['participants'];
          if (participants is! Map) {
            return;
          }
          final eligible = participants.entries
              .where((entry) =>
                  entry.key.toString().toLowerCase() != widget.email.toLowerCase() &&
                  entry.value is Map &&
                  (entry.value as Map)['uid'] is String &&
                  ((entry.value as Map)['uid'] as String).isNotEmpty)
              .toList();
          if (eligible.isEmpty) {
            return;
          }
          final selected = await showDialog<String>(
            context: context,
            builder: (context) => SimpleDialog(
              title: const Text('Nuevo propietario'),
              children: [
                for (final entry in eligible)
                  SimpleDialogOption(
                    onPressed: () =>
                        Navigator.pop(context, entry.key.toString()),
                    child: Text(entry.key.toString()),
                  ),
              ],
            ),
          );
          if (!mounted || selected == null) {
            return;
          }
          await widget.service.transfer(widget.callId, selected);
          await widget.service.leave(widget.callId);
        } else {
          await widget.service.end(widget.callId);
        }
      } else {
        await widget.service.leave(widget.callId);
      }
      await _closeAndPop();
    } catch (error) {
      _leaving = false;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$error')),
        );
      }
    }
  }

  Future<void> _closeAndPop() async {
    if (_leaving) return;
    _leaving = true;
    _roomPollTimer?.cancel();
    final peer = _peer;
    _peer = null;
    if (peer != null) await peer.close();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    for (final view in _remote.values) {
      await view.dispose();
    }
    _remote.clear();
    for (final track in _localStream?.getTracks() ?? <MediaStreamTrack>[]) {
      await track.stop();
    }
    await _localStream?.dispose();
    _localStream = null;
    _localRenderer.srcObject = null;
    if (mounted) {
      setState(() => _allowPop = true);
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  void dispose() {
    _roomPollTimer?.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_localRenderer.dispose());
    for (final view in _remote.values) {
      unawaited(view.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final participants = _room['participants'];
    final participantMap = participants is Map ? participants : const <dynamic, dynamic>{};
    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_leave());
      },
      child: Scaffold(
      appBar: AppBar(
        title: Text(_isVideo ? 'Videollamada' : 'Llamada de voz'),
        actions: [
          if (_isAdmin) IconButton(tooltip: 'Invitar', onPressed: _invite, icon: const Icon(Icons.person_add_alt_1)),
          IconButton(tooltip: 'Participantes', onPressed: _refreshRoom, icon: const Icon(Icons.people_alt_outlined)),
        ],
      ),
      body: Column(children: [
        if (widget.protectIp)
          const MaterialBanner(
            content: Text('Protección IP activa · conexión solo por relay TURN de Metered'),
            leading: Icon(Icons.shield),
            actions: [SizedBox.shrink()],
          ),
        if (_connecting) const LinearProgressIndicator(),
        if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: const TextStyle(color: Colors.red))),
        Expanded(
          child: _isVideo
              ? GridView.count(
                  crossAxisCount: 2,
                  children: [
                    if (_localStream != null) RTCVideoView(_localRenderer, mirror: true, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
                    for (final view in _remote.values)
                      RTCVideoView(view.renderer, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
                  ],
                )
              : Center(child: Text('En llamada · ${participantMap.length} participante(s)', style: Theme.of(context).textTheme.titleLarge)),
        ),
        if (participantMap.isNotEmpty)
          SizedBox(
            height: 92,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final entry in participantMap.entries)
                  ActionChip(
                    avatar: Icon(entry.value is Map && entry.value['role'] == 'owner' ? Icons.star : Icons.person),
                    label: Text(entry.key.toString(), overflow: TextOverflow.ellipsis),
                    onPressed: _isAdmin && entry.key.toString().toLowerCase() != widget.email.toLowerCase()
                        ? () => _participantActions(entry.key.toString(), Map<String, dynamic>.from(entry.value as Map))
                        : null,
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(18),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            IconButton.filledTonal(onPressed: _toggleMute, icon: Icon(_muted ? Icons.mic_off : Icons.mic)),
            if (_isVideo) IconButton.filledTonal(onPressed: _toggleCamera, icon: Icon(_cameraOff ? Icons.videocam_off : Icons.videocam)),
            IconButton.filled(onPressed: _leave, style: IconButton.styleFrom(backgroundColor: Colors.red), icon: const Icon(Icons.call_end)),
          ]),
        ),
      ]),
      ),
    );
  }
}

class _RemoteVideo {
  final RTCVideoRenderer renderer = RTCVideoRenderer();
  StreamSubscription<dynamic>? subscription;

  Future<void> dispose() async {
    await subscription?.cancel();
    renderer.srcObject = null;
    await renderer.dispose();
  }
}
