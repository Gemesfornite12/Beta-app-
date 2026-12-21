import 'package:flutter/material.dart';

import '../social/social_repository.dart';
import 'private_chat_request.dart';
import 'private_chat_request_repository.dart';

class PrivateChatUserSearchScreen extends StatefulWidget {
  const PrivateChatUserSearchScreen({
    super.key,
    required this.uid,
    required this.socialRepository,
    required this.requestRepository,
  });

  final String uid;
  final SocialRepository socialRepository;
  final PrivateChatRequestRepository requestRepository;

  @override
  State<PrivateChatUserSearchScreen> createState() =>
      _PrivateChatUserSearchScreenState();
}

class _PrivateChatUserSearchScreenState
    extends State<PrivateChatUserSearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  Future<List<SocialUser>>? _results;
  final Set<String> _sending = {};
  final Map<String, String> _errors = {};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _search() {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;
    setState(() => _results = widget.socialRepository.searchUsers(widget.uid, query));
  }

  Future<void> _sendRequest(SocialUser user) async {
    if (_sending.contains(user.uid)) return;
    setState(() {
      _sending.add(user.uid);
      _errors.remove(user.uid);
    });
    try {
      await widget.requestRepository.sendRequest(
        requesterUid: widget.uid,
        targetUid: user.uid,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _errors[user.uid] = error.toString());
    } finally {
      if (mounted) setState(() => _sending.remove(user.uid));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Nuevo chat privado')),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                key: const ValueKey('private-chat-user-search'),
                controller: _searchController,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Buscar por nombre o usuario',
                  suffixIcon: IconButton(
                    key: const ValueKey('private-chat-user-search-submit'),
                    onPressed: _search,
                    icon: const Icon(Icons.arrow_forward),
                  ),
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                'Solo aparecen perfiles públicos. La otra persona debe aceptar tu solicitud para iniciar el chat.',
                textAlign: TextAlign.center,
              ),
            ),
            Expanded(
              child: _results == null
                  ? const Center(child: Text('Busca un nombre o usuario.'))
                  : FutureBuilder<List<SocialUser>>(
                      future: _results,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState == ConnectionState.waiting) {
                          return const Center(child: CircularProgressIndicator());
                        }
                        if (snapshot.hasError) {
                          return Center(child: Text('No se pudo buscar: ${snapshot.error}'));
                        }
                        final users = snapshot.data ?? const <SocialUser>[];
                        if (users.isEmpty) {
                          return const Center(child: Text('No se encontraron perfiles públicos.'));
                        }
                        return ListView.builder(
                          itemCount: users.length,
                          itemBuilder: (context, index) {
                            final user = users[index];
                            return ListTile(
                              leading: CircleAvatar(
                                child: Text(user.displayName.isEmpty
                                    ? '?'
                                    : user.displayName.characters.first.toUpperCase()),
                              ),
                              title: Text(user.displayName),
                              trailing: StreamBuilder<PrivateChatRequest?>(
                                stream: widget.requestRepository.watchRequest(
                                  targetUid: user.uid,
                                  requesterUid: widget.uid,
                                ),
                                builder: (context, requestSnapshot) {
                                  if (requestSnapshot.hasError) {
                                    return const Chip(label: Text('No disponible'));
                                  }
                                  final request = requestSnapshot.data;
                                  if (request?.status == PrivateChatRequestStatus.accepted) {
                                    return const Chip(label: Text('Aceptada'));
                                  }
                                  if (request?.status == PrivateChatRequestStatus.pending) {
                                    return const Chip(label: Text('Pendiente'));
                                  }
                                  if (request?.status == PrivateChatRequestStatus.rejected) {
                                    return const Chip(label: Text('Rechazada'));
                                  }
                                  return TextButton(
                                    onPressed: _sending.contains(user.uid)
                                        ? null
                                        : () => _sendRequest(user),
                                    child: Text(_sending.contains(user.uid)
                                        ? 'Enviando…'
                                        : 'Solicitar'),
                                  );
                                },
                              ),
                              isThreeLine: _errors.containsKey(user.uid),
                              dense: _errors.containsKey(user.uid),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('@${user.username}'),
                                  if (_errors[user.uid] != null)
                                    Text(
                                      'No se pudo enviar: ${_errors[user.uid]}',
                                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                                    ),
                                ],
                              ),
                            );
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      );
}
