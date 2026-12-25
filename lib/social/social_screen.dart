import 'package:flutter/material.dart';

import '../chat/private_chat_request.dart';
import '../chat/private_chat_request_repository.dart';
import 'social_repository.dart';
import 'stream_activity_feed_screen.dart';

class SocialScreen extends StatefulWidget {
  const SocialScreen({
    super.key,
    required this.uid,
    this.displayName = '',
    required this.repository,
    required this.cameraBuilder,
    this.privateChatRequestRepository,
  });

  final String uid;
  final String displayName;
  final SocialRepository repository;
  final WidgetBuilder cameraBuilder;
  final PrivateChatRequestRepository? privateChatRequestRepository;

  @override
  State<SocialScreen> createState() => _SocialScreenState();
}

class _SocialScreenState extends State<SocialScreen> {
  late Future<List<SocialPost>> _feed;
  final TextEditingController _composerController = TextEditingController();
  final TextEditingController _feedSearchController = TextEditingController();
  final TextEditingController _peopleSearchController = TextEditingController();
  Future<List<SocialUser>>? _peopleResults;
  int _socialMode = 0;
  final Map<String, bool> _likedByPost = {};
  final Map<String, bool> _likePending = {};
  final Map<String, String> _likeErrors = {};
  final Set<String> _likeReadFailed = {};
  bool _publishing = false;
  String? _publishError;
  late Future<bool> _myProfileIsPublic;
  bool _visibilityUpdating = false;
  String? _visibilityError;

  late Future<void> _profileSetup;

  @override
  void initState() {
    super.initState();
    _profileSetup = widget.repository.ensureMyProfile(widget.uid);
    _feed = _loadFeedAndLikes();
    _myProfileIsPublic = _loadProfileVisibility();
  }

  Future<bool> _loadProfileVisibility() async {
    await _profileSetup;
    return widget.repository.loadMyProfileIsPublic(widget.uid);
  }

  String _postKey(SocialPost post) => '${post.ownerUid}:${post.id}';

  Future<List<SocialPost>> _loadFeedAndLikes() async {
    await _profileSetup;
    final posts = await widget.repository.loadFeed(widget.uid);
    final states = await Future.wait(posts.map((post) async {
      final key = _postKey(post);
      try {
        return (
          key: key,
          liked: await widget.repository.isLiked(widget.uid, post),
          error: null as String?,
          readFailed: false,
        );
      } catch (error) {
        return (
          key: key,
          liked: false,
          error: error.toString(),
          readFailed: true,
        );
      }
    }));
    if (mounted) {
      setState(() {
        _likedByPost
          ..clear()
          ..addEntries(states.map((state) => MapEntry(state.key, state.liked)));
        _likeErrors
          ..clear()
          ..addEntries(states.where((state) => state.error != null).map(
            (state) => MapEntry(state.key, state.error!),
          ));
        _likeReadFailed
          ..clear()
          ..addAll(states.where((state) => state.readFailed).map((state) => state.key));
      });
    }
    return posts;
  }

  Future<void> _toggleLike(SocialPost post) async {
    final key = _postKey(post);
    if (_likePending[key] == true || _likeReadFailed.contains(key)) return;
    final next = _likedByPost[key] != true;
    setState(() {
      _likePending[key] = true;
      _likeErrors.remove(key);
    });
    try {
      await widget.repository.setLiked(widget.uid, post, next);
      if (!mounted) return;
      setState(() {
        _likedByPost[key] = next;
        _likePending.remove(key);
        _likeErrors.remove(key);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _likePending.remove(key);
        _likeErrors[key] = error.toString();
      });
    }
  }

  @override
  void dispose() {
    _composerController.dispose();
    _feedSearchController.dispose();
    _peopleSearchController.dispose();
    super.dispose();
  }

  void _refresh() => setState(() => _feed = _loadFeedAndLikes());

  Future<void> _changeProfileVisibility(bool makePublic) async {
    if (_visibilityUpdating) return;
    if (makePublic) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('¿Hacer público tu perfil?'),
          content: const Text(
            'Tu perfil podrá aparecer en búsquedas y tus publicaciones existentes '
            'podrán verse públicamente. Puedes volver a ponerlo privado después.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              key: const ValueKey('social-confirm-public-profile'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Hacer público'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() {
      _visibilityUpdating = true;
      _visibilityError = null;
    });
    try {
      await widget.repository.setMyProfileVisibility(
        widget.uid,
        isPublic: makePublic,
      );
      if (!mounted) return;
      setState(() {
        _visibilityUpdating = false;
        _myProfileIsPublic = Future<bool>.value(makePublic);
        _feed = _loadFeedAndLikes();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(makePublic
            ? 'Tu perfil ahora es público.'
            : 'Tu perfil ahora es privado.')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _visibilityUpdating = false;
        _visibilityError = error.toString();
        _myProfileIsPublic = _loadProfileVisibility();
      });
    }
  }

  void _retryProfileSetup() {
    setState(() {
      _profileSetup = widget.repository.ensureMyProfile(widget.uid);
      _myProfileIsPublic = _loadProfileVisibility();
      _feed = _loadFeedAndLikes();
    });
  }

  Widget _buildProfileVisibility() => FutureBuilder<bool>(
        future: _myProfileIsPublic,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const ListTile(
              leading: Icon(Icons.lock_outline),
              title: Text('Visibilidad del perfil'),
              subtitle: Text('Cargando ajuste…'),
            );
          }
          if (snapshot.hasError) {
            return ListTile(
              leading: const Icon(Icons.lock_outline),
              title: const Text('Visibilidad del perfil'),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('No se pudo preparar el perfil: ${snapshot.error}'),
                  TextButton(
                    key: const ValueKey('social-profile-setup-retry'),
                    onPressed: _retryProfileSetup,
                    child: const Text('Reintentar'),
                  ),
                ],
              ),
            );
          }
          final isPublic = snapshot.data == true;
          return Column(
            children: [
              SwitchListTile(
                key: const ValueKey('social-profile-visibility-switch'),
                secondary: Icon(isPublic ? Icons.public : Icons.lock_outline),
                title: const Text('Perfil público'),
                subtitle: Text(isPublic
                    ? 'Tu perfil y publicaciones pueden aparecer para otras personas.'
                    : 'Solo tú y tus seguidores aceptados pueden ver tus publicaciones privadas.'),
                value: isPublic,
                onChanged: _visibilityUpdating
                    ? null
                    : _changeProfileVisibility,
              ),
              if (_visibilityError != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    'No se pudo cambiar la visibilidad: $_visibilityError',
                    key: const ValueKey('social-profile-visibility-error'),
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
            ],
          );
        },
      );

  Future<void> _publishText() async {
    final caption = _composerController.text.trim();
    if (_publishing || caption.isEmpty) return;
    setState(() {
      _publishing = true;
      _publishError = null;
    });
    try {
      // The repository resolves only after Firebase confirms its write.
      final published = await widget.repository.publishText(widget.uid, caption);
      if (!mounted) return;
      final previousFeed = _feed;
      setState(() {
        _composerController.clear();
        _publishing = false;
        _likedByPost[_postKey(published)] = false;
        _likeErrors.remove(_postKey(published));
        _feed = previousFeed.then(
          (posts) => [
            published,
            ...posts.where((post) =>
                post.ownerUid != published.ownerUid || post.id != published.id),
          ],
          onError: (Object _) => <SocialPost>[published],
        );
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _publishing = false;
        // Keep the underlying Firebase/repository error visible for diagnosis.
        _publishError = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: SegmentedButton<int>(
              key: const ValueKey('social-mode-switch'),
              segments: const [
                ButtonSegment<int>(
                  value: 0,
                  icon: Icon(Icons.dynamic_feed_outlined),
                  label: Text('Publicaciones'),
                ),
                ButtonSegment<int>(
                  value: 1,
                  icon: Icon(Icons.person_search_outlined),
                  label: Text('Personas'),
                ),
                ButtonSegment<int>(
                  value: 2,
                  icon: Icon(Icons.camera_alt_outlined),
                  label: Text('Cámara'),
                ),
                ButtonSegment<int>(
                  value: 3,
                  icon: Icon(Icons.groups_2_outlined),
                  label: Text('Actividad'),
                ),
              ],
              selected: {_socialMode},
              onSelectionChanged: (selection) =>
                  setState(() => _socialMode = selection.first),
            ),
          ),
          Expanded(
            child: _socialMode == 3
                ? StreamActivityFeedScreen(uid: widget.uid, displayName: widget.displayName.trim().isEmpty ? widget.uid : widget.displayName)
                : _socialMode == 2
                    ? widget.cameraBuilder(context)
                    : _socialMode == 1
                        ? _buildPeopleSearch()
                        : _buildFeed(),
          ),
        ],
      );

  Future<void> _sendPrivateChatRequest(SocialUser user) async {
    final requests = widget.privateChatRequestRepository;
    if (requests == null) return;
    try {
      await requests.sendRequest(requesterUid: widget.uid, targetUid: user.uid);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Solicitud de chat enviada.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo enviar la solicitud: $error')),
        );
      }
    }
  }

  void _searchPeople() {
    final query = _peopleSearchController.text.trim();
    if (query.isEmpty) return;
    setState(() {
      _peopleResults = widget.repository.searchUsers(widget.uid, query);
    });
  }

  Widget _buildPeopleSearch() => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Row(children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('social-people-search'),
                  controller: _peopleSearchController,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _searchPeople(),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Buscar por usuario o nombre',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const ValueKey('social-people-search-button'),
                onPressed: _peopleSearchController.text.trim().isEmpty
                    ? null
                    : _searchPeople,
                child: const Text('Buscar'),
              ),
            ]),
          ),
          const _SocialNotice(
            text: 'La búsqueda muestra únicamente perfiles públicos del directorio. '
                'Los perfiles privados no se muestran.',
          ),
          Expanded(
            child: _peopleResults == null
                ? const Center(child: Text('Escribe un nombre o usuario para buscar.'))
                : FutureBuilder<List<SocialUser>>(
                    future: _peopleResults,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (snapshot.hasError) {
                        return Center(
                          child: Text('No se pudo buscar: ${snapshot.error}'),
                        );
                      }
                      final users = snapshot.data ?? const <SocialUser>[];
                      if (users.isEmpty) {
                        return const Center(child: Text('No se encontraron perfiles públicos.'));
                      }
                      return ListView.builder(
                        key: const ValueKey('social-people-results'),
                        itemCount: users.length,
                        itemBuilder: (context, index) {
                          final user = users[index];
                          return ListTile(
                            leading: CircleAvatar(
                              backgroundImage: _validAvatarUrl(user.avatarUrl)
                                  ? NetworkImage(user.avatarUrl)
                                  : null,
                              child: !_validAvatarUrl(user.avatarUrl)
                                  ? const Icon(Icons.person_outline)
                                  : null,
                            ),
                            title: Text(user.displayName),
                            subtitle: Text('@${user.username}'),
                            trailing: widget.privateChatRequestRepository == null
                                ? const Chip(label: Text('Chat no disponible'))
                                : SizedBox(
                                    width: 132,
                                    child: StreamBuilder<PrivateChatRequest?>(
                                      stream: widget.privateChatRequestRepository!
                                          .watchRequest(
                                        targetUid: user.uid,
                                        requesterUid: widget.uid,
                                      ),
                                      builder: (context, requestSnapshot) {
                                        if (requestSnapshot.hasError) {
                                          return const Chip(label: Text('No disponible'));
                                        }
                                        if (requestSnapshot.connectionState ==
                                                ConnectionState.waiting &&
                                            !requestSnapshot.hasData) {
                                          return const SizedBox(
                                            width: 20,
                                            height: 20,
                                            child: CircularProgressIndicator(strokeWidth: 2),
                                          );
                                        }
                                        final request = requestSnapshot.data;
                                        if (request?.status ==
                                            PrivateChatRequestStatus.accepted) {
                                          return const Text('Solicitud aceptada · abre Chat');
                                        }
                                        if (request?.status ==
                                            PrivateChatRequestStatus.pending) {
                                          return const Chip(label: Text('Pendiente'));
                                        }
                                        if (request?.status ==
                                            PrivateChatRequestStatus.rejected) {
                                          return const Chip(label: Text('Rechazada'));
                                        }
                                        return FilledButton.tonal(
                                          onPressed: () => _sendPrivateChatRequest(user),
                                          child: const Text('Solicitar'),
                                        );
                                      },
                                    ),
                                  ),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      );

  Widget _buildFeed() => Column(
        children: [
          _buildProfileVisibility(),
          _buildComposer(),
          const _SocialNotice(
            text: 'Disponible: feed social_test, publicaciones de texto y Me gusta/'
                'quitar Me gusta con la cuenta autenticada; cámara y filtros locales. '
                'Pendiente: subir o abrir fotos/videos privados, comentarios, seguir '
                'perfiles e historias.',
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: TextField(
              key: const ValueKey('social-feed-search'),
              controller: _feedSearchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: 'Buscar publicaciones, personas o temas',
                suffixIcon: _feedSearchController.text.isEmpty ? null : IconButton(
                  tooltip: 'Limpiar búsqueda',
                  onPressed: () { _feedSearchController.clear(); setState(() {}); },
                  icon: const Icon(Icons.close),
                ),
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<SocialPost>>(
              future: _feed,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Text('No se pudo cargar el feed.'),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _refresh,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Reintentar'),
                      ),
                    ]),
                  );
                }
                final allPosts = snapshot.data ?? const <SocialPost>[];
                final query = _feedSearchController.text.trim().toLowerCase();
                final posts = query.isEmpty ? allPosts : allPosts.where((post) {
                  final searchable = [
                    post.caption,
                    post.username,
                    post.displayName,
                    ...post.topics,
                  ].join(' ').toLowerCase();
                  return searchable.contains(query);
                }).toList();
                if (posts.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Text(
                        query.isEmpty
                            ? 'No hay publicaciones que esta cuenta pueda ver.'
                            : 'No hay publicaciones que coincidan con la búsqueda.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async => _refresh(),
                  child: ListView.builder(
                    key: const ValueKey('social-feed-list'),
                    padding: const EdgeInsets.all(14),
                    itemCount: posts.length,
                    itemBuilder: (context, index) {
                      final post = posts[index];
                      final key = _postKey(post);
                      return _PostCard(
                        post: post,
                        liked: _likedByPost[key] == true,
                        likePending: _likePending[key] == true,
                        likeAvailable: !_likeReadFailed.contains(key),
                        likeError: _likeErrors[key],
                        onLike: () => _toggleLike(post),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      );

  Widget _buildComposer() => Card(
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const ValueKey('social-text-composer'),
                controller: _composerController,
                minLines: 2,
                maxLines: 5,
                maxLength: 2200,
                onChanged: (_) => setState(() => _publishError = null),
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: 'Publicación de texto',
                  hintText: '¿Qué quieres compartir?',
                  alignLabelWithHint: true,
                ),
              ),
              if (_publishError != null) ...[
                const SizedBox(height: 4),
                Text(
                  'No se pudo publicar: $_publishError',
                  key: const ValueKey('social-publish-error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                const SizedBox(height: 8),
              ],
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  key: const ValueKey('social-publish-button'),
                  onPressed: _publishing || _composerController.text.trim().isEmpty
                      ? null
                      : _publishText,
                  icon: _publishing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_outlined),
                  label: Text(_publishing ? 'Publicando…' : 'Publicar'),
                ),
              ),
            ],
          ),
        ),
      );
}

bool _validAvatarUrl(String value) {
  final uri = Uri.tryParse(value.trim());
  return uri != null && uri.host.isNotEmpty &&
      (uri.scheme == 'https' || uri.scheme == 'http');
}

class _PostCard extends StatelessWidget {
  const _PostCard({
    required this.post,
    required this.liked,
    required this.likePending,
    required this.likeAvailable,
    required this.likeError,
    required this.onLike,
  });

  final SocialPost post;
  final bool liked;
  final bool likePending;
  final bool likeAvailable;
  final String? likeError;
  final VoidCallback onLike;

  Widget _buildAuthorAvatar() {
    final url = post.avatarUrl.trim();
    if (url.isEmpty) {
      return const CircleAvatar(child: Icon(Icons.person_outline));
    }
    final uri = Uri.tryParse(url);
    if (uri == null || !{'http', 'https'}.contains(uri.scheme) || uri.host.isEmpty) {
      return const CircleAvatar(child: Icon(Icons.person_outline));
    }
    return CircleAvatar(
      backgroundColor: const Color(0xFF292638),
      child: ClipOval(
        child: Image.network(
          url,
          width: 40,
          height: 40,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) =>
              const Icon(Icons.person_outline),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final author = post.displayName.isNotEmpty ? post.displayName : post.username;
    final hasMedia = post.mediaType != 'text' || post.mediaPath.isNotEmpty;
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            _buildAuthorAvatar(),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(author, style: const TextStyle(fontWeight: FontWeight.w700)),
                if (post.username.isNotEmpty)
                  Text('@${post.username}',
                      style: const TextStyle(color: Colors.white60, fontSize: 12)),
              ]),
            ),
          ]),
          if (post.caption.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(post.caption),
          ],
          if (hasMedia) ...[
            const SizedBox(height: 12),
            Container(
              height: 150,
              width: double.infinity,
              decoration: BoxDecoration(
                color: const Color(0xFF191724),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(post.mediaType == 'video'
                    ? Icons.videocam_outlined
                    : Icons.image_outlined),
                const SizedBox(height: 8),
                Text(post.mediaType == 'video'
                    ? 'Video de publicación clásica · usa Actividad para subirlo a Stream'
                    : 'Imagen de publicación clásica · usa Actividad para subirla a Stream'),
              ]),
            ),
          ],
          if (post.topics.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              children: post.topics.map((topic) => Chip(label: Text(topic))).toList(),
            ),
          ],
          Row(children: [
            IconButton(
              key: ValueKey('social-like-${post.id}'),
              tooltip: liked ? 'Quitar Me gusta' : 'Me gusta',
              onPressed: likePending || !likeAvailable ? null : onLike,
              icon: likePending
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(liked ? Icons.favorite : Icons.favorite_border),
              color: liked ? const Color(0xFFE1306C) : null,
            ),
            Text(likePending ? 'Guardando…' : liked ? 'Te gusta' : 'Me gusta'),
          ]),
          if (likeError != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'No se pudo guardar la reacción: $likeError',
                key: ValueKey('social-like-error-${post.id}'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ]),
      ),
    );
  }
}

class _SocialNotice extends StatelessWidget {
  const _SocialNotice({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF201D30),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(text,
            style: const TextStyle(color: Colors.white70, fontSize: 12)),
      );
}




