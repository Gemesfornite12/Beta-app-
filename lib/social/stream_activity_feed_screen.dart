import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:stream_feeds/stream_feeds.dart';

import 'stream_activity_feed_bridge.dart';
import 'social_repository.dart';
import 'stream_livestream_screen.dart';
import '../chat/chat_video_player.dart';

const int maxStreamActivityMediaBytes = 100 * 1024 * 1024;

bool isStreamActivityMediaSizeAllowed(int sizeBytes) =>
    sizeBytes > 0 && sizeBytes <= maxStreamActivityMediaBytes;

class StreamActivityFeedScreen extends StatefulWidget {
  const StreamActivityFeedScreen({
    super.key,
    required this.uid,
    required this.displayName,
  });

  final String uid;
  final String displayName;

  @override
  State<StreamActivityFeedScreen> createState() => _StreamActivityFeedScreenState();
}

class _StreamActivityFeedScreenState extends State<StreamActivityFeedScreen> {
  late Future<StreamFeedsClient> _clientFuture;
  late Future<List<FollowData>> _following;
  Feed? _timeline;
  Feed? _userFeed;
  Feed? _notifications;
  final TextEditingController _post = TextEditingController();
  XFile? _selectedMedia;
  bool _selectedMediaIsVideo = false;
  bool _busy = false;
  bool _showNotifications = false;
  final Set<String> _followingUserIds = <String>{};
  String? _error;

  @override
  void initState() {
    super.initState();
    _clientFuture = _initialize();
    _following = _loadFollowing();
  }

  Future<List<FollowData>> _loadFollowing() async {
    final client = await _clientFuture;
    final followList = client.followList(FollowsQuery(
      filter: Filter.equal(FollowsFilterField.sourceFeed, 'timeline:${widget.uid}'),
      limit: 100,
    ));
    try {
      final result = await followList.get();
      switch (result) {
        case Success(data: final follows): return follows;
        case Failure(error: final error): throw StateError('No se pudieron cargar los follows: $error');
      }
    } finally { followList.dispose(); }
  }

  Future<StreamFeedsClient> _initialize() async {
    final client = await StreamActivityFeedBridge.instance.connect(
      uid: widget.uid,
      displayName: widget.displayName,
    );
    final timeline = client.feed(group: 'timeline', id: widget.uid);
    final userFeed = client.feed(group: 'user', id: widget.uid);
    final notifications = client.feed(group: 'notification', id: widget.uid);
    final timelineResult = await timeline.getOrCreate();
    switch (timelineResult) {
      case Success():
        break;
      case Failure(error: final error):
        timeline.dispose();
        userFeed.dispose();
        notifications.dispose();
        throw StateError('No se pudo abrir el timeline de Stream: $error');
    }
    final userFeedResult = await userFeed.getOrCreate();
    switch (userFeedResult) {
      case Success():
        break;
      case Failure(error: final error):
        timeline.dispose();
        userFeed.dispose();
        notifications.dispose();
        throw StateError('No se pudo abrir el feed personal de Stream: $error');
    }
    final notificationResult = await notifications.getOrCreate();
    switch (notificationResult) {
      case Success():
        break;
      case Failure(error: final error):
        timeline.dispose();
        userFeed.dispose();
        notifications.dispose();
        throw StateError('No se pudo abrir las notificaciones de Stream: $error');
    }
    if (!mounted) {
      timeline.dispose();
      userFeed.dispose();
      notifications.dispose();
      throw StateError('Se cerró el feed antes de completar la conexión.');
    }
    _timeline = timeline;
    _userFeed = userFeed;
    _notifications = notifications;
    return client;
  }

  @override
  void dispose() {
    _post.dispose();
    _timeline?.dispose();
    _userFeed?.dispose();
    _notifications?.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try { await action(); }
    catch (error) { if (mounted) setState(() => _error = error.toString()); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _pickMedia({required bool video}) async {
    try {
      final picker = ImagePicker();
      final file = video
          ? await picker.pickVideo(source: ImageSource.gallery)
          : await picker.pickImage(source: ImageSource.gallery);
      if (!mounted || file == null) return;
      final size = await file.length();
      if (!isStreamActivityMediaSizeAllowed(size)) {
        setState(() => _error = 'Stream admite archivos de hasta 100 MB. Este archivo no se adjuntó.');
        return;
      }
      setState(() {
        _selectedMedia = file;
        _selectedMediaIsVideo = video;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = 'No se pudo seleccionar el archivo: $error');
    }
  }

  Future<void> _publish() async {
    final text = _post.text.trim();
    final media = _selectedMedia;
    final isVideo = _selectedMediaIsVideo;
    final timeline = _timeline;
    final userFeed = _userFeed;
    if ((text.isEmpty && media == null) || timeline == null || userFeed == null) return;
    await _run(() async {
      final uploads = media == null
          ? null
          : <StreamAttachment>[
              StreamAttachment(
                type: isVideo ? AttachmentType.video : AttachmentType.image,
                file: AttachmentFile.fromXFile(media),
                custom: {'source': 'social_activity_composer'},
              ),
            ];
      final result = await timeline.addActivity(
        request: FeedAddActivityRequest(
          type: 'post',
          text: text.isEmpty ? null : text,
          feeds: [userFeed.fid.rawValue, timeline.fid.rawValue],
          attachmentUploads: uploads,
        ),
      );
      switch (result) {
        case Success():
          _post.clear();
          if (mounted) setState(() => _selectedMedia = null);
        case Failure(error: final error): throw StateError('Publicación fallida: $error');
      }
    });
  }

  Uri? _httpsUri(String? raw) {
    final uri = raw == null ? null : Uri.tryParse(raw);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty ? uri : null;
  }

  Widget _buildAttachment(BuildContext context, Attachment attachment) {
    final type = attachment.type ?? '';
    final imageUri = _httpsUri(type == 'video'
        ? (attachment.thumbUrl ?? attachment.imageUrl)
        : (attachment.imageUrl ?? attachment.thumbUrl ?? attachment.assetUrl));
    final assetUri = _httpsUri(type == 'video'
        ? (attachment.assetUrl ?? attachment.imageUrl)
        : (attachment.assetUrl ?? attachment.imageUrl));
    if (type == 'image' && imageUri != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.network(
          imageUri.toString(),
          fit: BoxFit.contain,
          errorBuilder: (context, error, stack) => const ListTile(
            leading: Icon(Icons.broken_image_outlined),
            title: Text('No se pudo mostrar la imagen de Stream.'),
          ),
        ),
      );
    }
    if (type == 'video' && assetUri != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: 220,
          child: Stack(fit: StackFit.expand, alignment: Alignment.center, children: [
            if (imageUri != null)
              Image.network(imageUri.toString(), fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => const ColoredBox(color: Colors.black54)),
            if (imageUri == null) const ColoredBox(color: Colors.black54),
            Center(
              child: IconButton.filledTonal(
                tooltip: 'Reproducir video',
                iconSize: 42,
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (context) => Dialog(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: ChatVideoPlayer(source: assetUri, thumbnailUrl: imageUri?.toString()),
                    ),
                  ),
                ),
                icon: const Icon(Icons.play_arrow),
              ),
            ),
          ]),
        ),
      );
    }
    if (assetUri != null) {
      return ListTile(
        leading: const Icon(Icons.attach_file),
        title: Text(attachment.title ?? 'Archivo adjunto en Stream'),
        subtitle: const Text('Archivo disponible desde Stream'),
      );
    }
    return const ListTile(
      leading: Icon(Icons.broken_image_outlined),
      title: Text('Stream no devolvió un enlace válido para este adjunto.'),
    );
  }

  Future<void> _toggleReaction(ActivityData item) async {
    final timeline = _timeline;
    if (timeline == null) return;
    await _run(() async {
      final own = item.ownReactions.any((r) => r.type == 'like');
      final result = own
          ? await timeline.deleteActivityReaction(activityId: item.id, type: 'like')
          : await timeline.addActivityReaction(
              activityId: item.id,
              request: const AddReactionRequest(
                type: 'like', enforceUnique: true, createNotificationActivity: true,
              ),
            );
      if (result case Failure(error: final error)) throw StateError('Reacción fallida: $error');
    });
  }

  Future<void> _comment(ActivityData item) async {
    final timeline = _timeline;
    final client = StreamActivityFeedBridge.instance.client;
    if (timeline == null || client == null) return;
    final activity = client.activity(activityId: item.id, fid: timeline.fid, initialData: item);
    final controller = TextEditingController();
    try {
      final loaded = await activity.get(includeComments: true);
      if (loaded case Failure(error: final error)) throw StateError('No se pudieron cargar comentarios: $error');
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text('Comentarios (${activity.state.activity?.commentCount ?? item.commentCount})'),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: activity.state.comments.isEmpty
                    ? const Padding(padding: EdgeInsets.all(12), child: Text('Sé el primero en comentar.'))
                    : ListView(shrinkWrap: true, children: [
                        for (final comment in activity.state.comments)
                          ListTile(title: Text(comment.user.name ?? comment.user.id), subtitle: Text(comment.text ?? '')),
                      ])),
                TextField(controller: controller, maxLength: 2000, onChanged: (_) => setDialogState(() {}), decoration: const InputDecoration(hintText: 'Escribe un comentario')),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cerrar')),
              FilledButton(
                onPressed: _busy || controller.text.trim().isEmpty ? null : () async {
                  final text = controller.text.trim();
                  setDialogState(() {});
                  try {
                    final result = await activity.addComment(request: ActivityAddCommentRequest(
                      activityId: item.id, comment: text, createNotificationActivity: true,
                    ));
                    switch (result) {
                      case Success():
                        controller.clear();
                        await activity.queryComments();
                        if (mounted) setState(() {});
                        setDialogState(() {});
                      case Failure(error: final error): throw StateError('Comentario fallido: $error');
                    }
                  } catch (error) {
                    if (mounted) setState(() => _error = error.toString());
                    setDialogState(() {});
                  }
                },
                child: const Text('Comentar'),
              ),
            ],
          ),
        ),
      );
    } finally {
      controller.dispose();
      activity.dispose();
    }
  }

  Future<void> _toggleBookmark(ActivityData item) async {
    final timeline = _timeline;
    if (timeline == null) return;
    await _run(() async {
      final saved = item.ownBookmarks.isNotEmpty;
      final result = saved
          ? await timeline.deleteBookmark(activityId: item.id)
          : await timeline.addBookmark(activityId: item.id);
      if (result case Failure(error: final error)) throw StateError('Guardado fallido: $error');
    });
  }

  Future<void> _createPoll() async {
    final timeline = _timeline;
    if (timeline == null) return;
    final question = TextEditingController();
    final options = [TextEditingController(), TextEditingController()];
    final values = await showDialog<(String, String, String)?>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Nueva encuesta'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: question, decoration: const InputDecoration(labelText: 'Pregunta')),
          TextField(controller: options[0], decoration: const InputDecoration(labelText: 'Opción 1')),
          TextField(controller: options[1], decoration: const InputDecoration(labelText: 'Opción 2')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, (question.text.trim(), options[0].text.trim(), options[1].text.trim())), child: const Text('Crear')),
        ],
      ),
    );
    question.dispose();
    for (final option in options) { option.dispose(); }
    if (values == null || values.$1.isEmpty || values.$2.isEmpty || values.$3.isEmpty) return;
    await _run(() async {
      final result = await timeline.createPoll(
        request: CreatePollRequest(
          name: values.$1,
          options: [PollOptionInput(text: values.$2), PollOptionInput(text: values.$3)],
          enforceUniqueVote: true,
        ),
        activityType: 'poll',
      );
      if (result case Failure(error: final error)) throw StateError('Encuesta fallida: $error');
    });
  }

  Future<void> _toggleFollow(String targetUserId, String displayName, bool isFollowing) async {
    final client = StreamActivityFeedBridge.instance.client;
    if (client == null) return;
    final handle = newSocialHandleCandidate(displayName, targetUserId);
    await _run(() async {
      final result = isFollowing
          ? await client.getOrCreateUnfollows(UnfollowBatchRequest(follows: [
              UnfollowPair(source: 'timeline:${widget.uid}', target: 'user:$handle'),
            ]))
          : await client.getOrCreateFollows(FollowBatchRequest(follows: [
              FollowRequest(
                source: 'timeline:${widget.uid}',
                target: 'user:$handle',
                createNotificationActivity: true,
                activityCopyLimit: 0,
              ),
            ]));
      if (result case Failure(error: final error)) throw StateError('No se pudo actualizar el seguimiento: $error');
      if (mounted) {
        setState(() {
          if (isFollowing) {
            _followingUserIds.remove(handle);
          } else {
            _followingUserIds.add(handle);
          }
          _following = _loadFollowing();
        });
      }
    });
  }

  Future<void> _vote(ActivityData item, PollOptionData option) async {
    final client = StreamActivityFeedBridge.instance.client;
    final timeline = _timeline;
    if (client == null || timeline == null || item.poll == null) return;
    await _run(() async {
      final activity = client.activity(activityId: item.id, fid: timeline.fid, initialData: item);
      try {
        final result = await activity.castPollVote(CastPollVoteRequest(
          vote: VoteData(optionId: option.id),
        ));
        if (result case Failure(error: final error)) throw StateError('Voto fallido: $error');
      } finally { activity.dispose(); }
    });
  }

  Future<void> _markNotificationsRead() async {
    final notifications = _notifications;
    if (notifications == null) return;
    await _run(() async {
      final result = await notifications.markActivity(request: const MarkActivityRequest(markAllRead: true));
      if (result case Failure(error: final error)) throw StateError('No se pudieron marcar: $error');
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<StreamFeedsClient>(
    future: _clientFuture,
    builder: (context, snapshot) {
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(20), child: Text('Stream Feed no disponible: ${snapshot.error}')));
      if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
      final timeline = _timeline!;
      final notifications = _notifications!;
      return Column(children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Column(children: [
            Row(children: [
              Expanded(child: TextField(
                key: const ValueKey('stream-activity-post'),
                controller: _post,
                maxLength: 2200,
                decoration: const InputDecoration(hintText: 'Comparte con tu comunidad'),
              )),
              IconButton(tooltip: 'Encuesta', onPressed: _busy ? null : _createPoll, icon: const Icon(Icons.poll_outlined)),
              IconButton(tooltip: 'Publicar', onPressed: _busy ? null : _publish, icon: const Icon(Icons.send)),
            ]),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const ValueKey('stream-livestream-open'),
                onPressed: _busy
                    ? null
                    : () => Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (_) => StreamLivestreamScreen(
                              uid: widget.uid,
                              displayName: widget.displayName,
                            ),
                          ),
                        ),
                icon: const Icon(Icons.live_tv_outlined),
                label: const Text('Transmitir en vivo'),
              ),
            ),
            Row(children: [
              IconButton(tooltip: 'Adjuntar imagen', onPressed: _busy ? null : () => _pickMedia(video: false), icon: const Icon(Icons.image_outlined)),
              IconButton(tooltip: 'Adjuntar video', onPressed: _busy ? null : () => _pickMedia(video: true), icon: const Icon(Icons.video_library_outlined)),
              if (_selectedMedia != null)
                Expanded(child: ListTile(
                  dense: true,
                  leading: Icon(_selectedMediaIsVideo ? Icons.videocam_outlined : Icons.image_outlined),
                  title: Text(_selectedMedia!.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: const Text('Se subirá a Stream al publicar · máximo 100 MB'),
                  trailing: IconButton(
                    tooltip: 'Quitar adjunto',
                    onPressed: _busy ? null : () => setState(() => _selectedMedia = null),
                    icon: const Icon(Icons.close),
                  ),
                )),
            ]),
          ]),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        ListTile(
          title: const Text('Notificaciones de actividad'),
          subtitle: Text('${notifications.state.activities.length} recientes · ${notifications.state.notificationStatus?.unread ?? 0} sin leer'),
          onTap: () => setState(() => _showNotifications = !_showNotifications),
          trailing: TextButton(onPressed: _busy ? null : _markNotificationsRead, child: const Text('Marcar leídas')),
        ),
        if (_showNotifications)
          SizedBox(
            height: 180,
            child: ListView(children: [
              for (final note in notifications.state.activities)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.notifications_none),
                  title: Text(note.text ?? note.type),
                  subtitle: Text(note.createdAt.toLocal().toString()),
                ),
              if (notifications.state.activities.isEmpty)
                const ListTile(title: Text('Todavía no hay notificaciones.')),
            ]),
          ),
        Expanded(child: StreamBuilder<FeedState>(
          initialData: timeline.state,
          stream: timeline.stream,
          builder: (context, state) {
            final activities = state.data?.activities ?? timeline.state.activities;
            if (activities.isEmpty) return const Center(child: Text('Todavía no hay actividad en tu timeline.'));
            return RefreshIndicator(onRefresh: () async {
              final result = await timeline.getOrCreate();
              if (result case Failure(error: final error)) throw StateError('$error');
            }, child: ListView.builder(
              key: const ValueKey('stream-activity-feed-list'),
              itemCount: activities.length + (timeline.state.canLoadMoreActivities ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == activities.length) {
                  return TextButton(onPressed: () => unawaited(_run(() async {
                    final result = await timeline.queryMoreActivities();
                    if (result case Failure(error: final error)) throw StateError('$error');
                  })), child: const Text('Cargar más'));
                }
                final item = activities[index];
                final liked = item.ownReactions.any((r) => r.type == 'like');
                final saved = item.ownBookmarks.isNotEmpty;
                return Card(key: ValueKey('stream-activity-${item.id}'), margin: const EdgeInsets.all(8), child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  FutureBuilder<List<FollowData>>(
                    future: _following,
                    builder: (context, followsSnapshot) {
                      final isFollowing = _followingUserIds.contains(newSocialHandleCandidate(item.user.name ?? item.user.id, item.user.id));
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(child: Text(item.user.name?.isNotEmpty == true ? item.user.name![0].toUpperCase() : 'U')),
                        title: Text(item.user.name ?? item.user.id),
                        subtitle: Text(item.createdAt.toLocal().toString()),
                        trailing: item.user.id == widget.uid ? null : TextButton(
                          onPressed: _busy || followsSnapshot.hasError || followsSnapshot.connectionState == ConnectionState.waiting
                              ? null
                              : () => _toggleFollow(
                                    item.user.id,
                                    item.user.name ?? item.user.id,
                                    isFollowing,
                                  ),
                          child: Text(isFollowing ? 'Siguiendo' : 'Seguir'),
                        ),
                      );
                    },
                  ),
                  if ((item.text ?? '').isNotEmpty) Text(item.text!),
                  for (final attachment in item.attachments) ...[
                    const SizedBox(height: 10),
                    _buildAttachment(context, attachment),
                  ],
                  if (item.poll != null) ...[
                    Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(item.poll!.name, style: Theme.of(context).textTheme.titleMedium)),
                    for (final option in item.poll!.options) OutlinedButton(onPressed: _busy || item.poll!.isClosed ? null : () => _vote(item, option), child: Text('${option.text} · ${item.poll!.voteCountsByOption[option.id] ?? 0}')),
                  ],
                  Wrap(spacing: 4, children: [
                    TextButton.icon(onPressed: _busy ? null : () => _toggleReaction(item), icon: Icon(liked ? Icons.favorite : Icons.favorite_border), label: Text('${item.reactionCount}')),
                    TextButton.icon(onPressed: _busy ? null : () => _comment(item), icon: const Icon(Icons.mode_comment_outlined), label: Text('${item.commentCount}')),
                    TextButton.icon(onPressed: _busy ? null : () => _toggleBookmark(item), icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border), label: const Text('Guardar')),
                  ]),
                ])));
              },
            ));
          },
        )),
      ]);
    },
  );
}

