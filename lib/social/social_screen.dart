import 'package:flutter/material.dart';

import 'social_repository.dart';

class SocialScreen extends StatefulWidget {
  const SocialScreen({
    super.key,
    required this.uid,
    required this.repository,
    required this.cameraBuilder,
  });

  final String uid;
  final SocialRepository repository;
  final WidgetBuilder cameraBuilder;

  @override
  State<SocialScreen> createState() => _SocialScreenState();
}

class _SocialScreenState extends State<SocialScreen> {
  late Future<List<SocialPost>> _feed;
  final TextEditingController _composerController = TextEditingController();
  bool _showCamera = false;
  bool _publishing = false;
  String? _publishError;

  @override
  void initState() {
    super.initState();
    _feed = widget.repository.loadFeed(widget.uid);
  }

  @override
  void dispose() {
    _composerController.dispose();
    super.dispose();
  }

  void _refresh() => setState(() => _feed = widget.repository.loadFeed(widget.uid));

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
            child: SegmentedButton<bool>(
              key: const ValueKey('social-mode-switch'),
              segments: const [
                ButtonSegment<bool>(
                  value: false,
                  icon: Icon(Icons.dynamic_feed_outlined),
                  label: Text('Publicaciones'),
                ),
                ButtonSegment<bool>(
                  value: true,
                  icon: Icon(Icons.camera_alt_outlined),
                  label: Text('Cámara'),
                ),
              ],
              selected: {_showCamera},
              onSelectionChanged: (selection) =>
                  setState(() => _showCamera = selection.first),
            ),
          ),
          Expanded(
            child: _showCamera ? widget.cameraBuilder(context) : _buildFeed(),
          ),
        ],
      );

  Widget _buildFeed() => Column(
        children: [
          _buildComposer(),
          const _SocialNotice(
            text: 'Feed de social_test y publicaciones de texto. El perfil y la '
                'privacidad se leen del perfil Beta existente; no se crea ninguna '
                'identidad. La cámara local sigue disponible; publicar fotos/videos, '
                'historias, reacciones, comentarios, seguimiento y gestionar el '
                'perfil siguen pendientes.',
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
                final posts = snapshot.data ?? const <SocialPost>[];
                if (posts.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(28),
                      child: Text(
                        'No hay publicaciones que esta cuenta pueda ver.',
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
                    itemBuilder: (context, index) => _PostCard(post: posts[index]),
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

class _PostCard extends StatelessWidget {
  const _PostCard({required this.post});
  final SocialPost post;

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
            const CircleAvatar(child: Icon(Icons.person_outline)),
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
                    ? 'Video · vista previa privada pendiente'
                    : 'Imagen · vista previa privada pendiente'),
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
