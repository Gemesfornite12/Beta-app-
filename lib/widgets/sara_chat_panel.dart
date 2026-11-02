import 'package:flutter/material.dart';

import '../auth/auth_gateway.dart';
import '../services/ai_agent_ultimate_service.dart';
import '../services/google_workspace_read_only.dart';
import '../services/sara_conversation_repository.dart';

class SaraChatPanel extends StatefulWidget {
  const SaraChatPanel({
    super.key,
    required this.authGateway,
    required this.workspace,
  });

  final AuthGateway authGateway;
  final GoogleWorkspaceReadOnlyService workspace;

  @override
  State<SaraChatPanel> createState() => _SaraChatPanelState();
}

class _SaraChatPanelState extends State<SaraChatPanel> {
  final _input = TextEditingController();
  late final AiAgentUltimateService _agent;
  SaraConversationRepository? _repository;
  String? _conversationId;
  bool _busy = false;
  bool _webSearch = false;
  bool _workspaceContext = false;

  @override
  void initState() {
    super.initState();
    _agent = AiAgentUltimateService(authGateway: widget.authGateway);
    final uid = widget.authGateway.currentUser?.uid;
    if (uid != null && uid.isNotEmpty) {
      _repository = SaraConversationRepository(uid: uid);
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _agent.close();
    super.dispose();
  }

  Future<void> _newConversation() async {
    if (_busy || _repository == null) {
      return;
    }
    setState(() {
      _conversationId = null;
      _webSearch = false;
    });
  }

  Future<void> _ensureConversation(String firstMessage) async {
    if (_conversationId != null) return;
    final repository = _repository;
    if (repository == null) throw StateError('Inicia sesión para guardar tus conversaciones.');
    final title = firstMessage.trim().replaceAll(RegExp(r'\s+'), ' ');
    final id = await repository.createConversation(
      title: title.length > 48 ? title.substring(0, 48) : title,
    );
    if (mounted) setState(() => _conversationId = id);
  }

  Future<void> _send() async {
    final prompt = _input.text.trim();
    final repository = _repository;
    if (prompt.isEmpty || _busy || repository == null) return;
    if (_workspaceContext && !widget.workspace.isConnected) {
      _showMessage('Conecta Google Workspace primero o desactiva ese contexto.');
      return;
    }

    setState(() {
      _busy = true;
      _input.clear();
    });

    try {
      await _ensureConversation(prompt);
      final id = _conversationId!;
      await repository.addMessage(conversationId: id, role: 'user', text: prompt);

      if (_workspaceContext) {
        final answer = await widget.workspace.askSara(prompt);
        await repository.addMessage(conversationId: id, role: 'assistant', text: answer);
      } else {
        final workerId = await repository.getWorkerConversationId(id);
        final response = await _agent.sendMessage(
          prompt,
          webSearch: _webSearch,
          conversationId: workerId,
          useStoredConversation: false,
        );
        if (response.conversationId != null) {
          await repository.setWorkerConversationId(id, response.conversationId!);
        }
        await repository.addMessage(
          conversationId: id,
          role: 'assistant',
          text: response.answer,
          sources: response.webSources
              .map((source) => {'title': source.title ?? source.url, 'url': source.url})
              .toList(),
        );
      }
    } catch (error) {
      if (mounted) {
        _showMessage(error.toString().contains('Inicia sesión')
            ? 'Inicia sesión en OmniStudio para usar el historial de Sara.'
            : 'No se pudo completar el mensaje. Comprueba tu conexión e inténtalo de nuevo.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _rename(SaraConversation conversation) async {
    final controller = TextEditingController(text: conversation.title);
    final title = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cambiar título'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 80,
          decoration: const InputDecoration(hintText: 'Nombre de la conversación'),
          onSubmitted: (value) => Navigator.pop(dialogContext, value.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('Guardar')),
        ],
      ),
    );
    controller.dispose();
    if (title == null || title.trim().isEmpty || _repository == null) return;
    await _repository!.renameConversation(conversation.id, title);
  }

  Future<void> _delete(SaraConversation conversation) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar conversación'),
        content: Text('¿Quieres eliminar «${conversation.title}» y todos sus mensajes? Esta acción no se puede deshacer.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancelar')),
          FilledButton.tonal(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Eliminar')),
        ],
      ),
    );
    if (confirmed != true || _repository == null) return;
    await _repository!.deleteConversation(conversation.id);
    if (_conversationId == conversation.id && mounted) {
      setState(() => _conversationId = null);
    }
  }

  Future<void> _showHistory() async {
    final repository = _repository;
    if (repository == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(sheetContext).size.height * 0.72,
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Row(children: [
                  Icon(Icons.forum_outlined),
                  SizedBox(width: 10),
                  Text('Historial de Sara', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                ]),
              ),
              Expanded(
                child: StreamBuilder<List<SaraConversation>>(
                  stream: repository.watchConversations(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) return const Center(child: Text('No se pudo cargar el historial.'));
                    if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                    final conversations = snapshot.data!;
                    if (conversations.isEmpty) return const Center(child: Text('Todavía no tienes conversaciones.'));
                    return ListView.separated(
                      itemCount: conversations.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final item = conversations[index];
                        return ListTile(
                          leading: const CircleAvatar(child: Icon(Icons.chat_bubble_outline)),
                          title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(item.preview.isEmpty ? 'Sin mensajes' : item.preview,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          selected: item.id == _conversationId,
                          onTap: () {
                            setState(() => _conversationId = item.id);
                            Navigator.pop(sheetContext);
                          },
                          trailing: PopupMenuButton<String>(
                            tooltip: 'Opciones de conversación',
                            onSelected: (value) {
                              if (value == 'rename') _rename(item);
                              if (value == 'delete') _delete(item);
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'rename', child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Cambiar título'))),
                              PopupMenuItem(value: 'delete', child: ListTile(leading: Icon(Icons.delete_outline), title: Text('Eliminar chat'))),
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
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repository = _repository;
    if (repository == null) {
      return const Card(child: Padding(
        padding: EdgeInsets.all(18),
        child: Text('Inicia sesión en OmniStudio para guardar y sincronizar tus conversaciones de Sara.'),
      ));
    }

    return Card(
      key: const Key('sara-chat'),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              const CircleAvatar(child: Icon(Icons.auto_awesome)),
              const SizedBox(width: 10),
              const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Sara', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                Text('Tu asistente de IA', style: TextStyle(fontSize: 12)),
              ])),
              TextButton.icon(onPressed: _busy ? null : _showHistory, icon: const Icon(Icons.history), label: const Text('Historial')),
              IconButton(tooltip: 'Nueva conversación', onPressed: _busy ? null : _newConversation, icon: const Icon(Icons.add_comment_outlined)),
            ]),
            const SizedBox(height: 10),
            if (_conversationId != null)
              StreamBuilder<List<SaraConversation>>(
                stream: repository.watchConversations(),
                builder: (context, snapshot) {
                  final conversations = snapshot.data ?? const <SaraConversation>[];
                  SaraConversation? active;
                  for (final item in conversations) {
                    if (item.id == _conversationId) active = item;
                  }
                  if (active == null) return const SizedBox.shrink();
                  return Row(children: [
                    Expanded(child: Text(active.title, style: Theme.of(context).textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    PopupMenuButton<String>(
                      tooltip: 'Opciones',
                      onSelected: (value) {
                        if (value == 'rename') _rename(active!);
                        if (value == 'delete') _delete(active!);
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'rename', child: Text('Cambiar título')),
                        PopupMenuItem(value: 'delete', child: Text('Eliminar chat')),
                      ],
                    ),
                  ]);
                },
              ),
            Container(
              height: 330,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(14),
              ),
              child: _conversationId == null
                  ? const Center(child: Text('Empieza una conversación con Sara. Tus chats se guardarán en tu cuenta.'))
                  : StreamBuilder<List<Map<String, dynamic>>>(
                      stream: repository.watchMessages(_conversationId!),
                      builder: (context, snapshot) {
                        if (snapshot.hasError) return const Center(child: Text('No se pudieron cargar los mensajes.'));
                        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                        final messages = snapshot.data!;
                        if (messages.isEmpty) return const Center(child: Text('Escribe tu primer mensaje.'));
                        return ListView.builder(
                          reverse: false,
                          itemCount: messages.length,
                          itemBuilder: (context, index) {
                            final message = messages[index];
                            final isUser = message['role'] == 'user';
                            final sources = message['sources'] as List? ?? const [];
                            return Align(
                              alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                              child: Container(
                                constraints: const BoxConstraints(maxWidth: 420),
                                margin: const EdgeInsets.symmetric(vertical: 5),
                                padding: const EdgeInsets.all(11),
                                decoration: BoxDecoration(
                                  color: isUser
                                      ? Theme.of(context).colorScheme.primaryContainer
                                      : Theme.of(context).colorScheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  SelectableText(message['text'] as String? ?? ''),
                                  if (sources.isNotEmpty) ...[
                                    const Divider(),
                                    const Text('Fuentes web', style: TextStyle(fontWeight: FontWeight.w700)),
                                    for (final source in sources)
                                      if (source is Map && source['url'] is String)
                                        Padding(
                                          padding: const EdgeInsets.only(top: 5),
                                          child: SelectableText(
                                            '${source['title'] ?? 'Fuente'}\n${source['url']}',
                                            style: TextStyle(color: Theme.of(context).colorScheme.primary, fontSize: 12),
                                          ),
                                        ),
                                  ],
                                ]),
                              ),
                            );
                          },
                        );
                      },
                    ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Buscar en Internet'),
              subtitle: const Text('Brave Search · fuentes web'),
              value: _webSearch,
              onChanged: _busy || _workspaceContext ? null : (value) => setState(() => _webSearch = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Usar contexto de Google Workspace'),
              subtitle: const Text('Solo lectura · requiere conectar Google'),
              value: _workspaceContext,
              onChanged: _busy ? null : (value) => setState(() {
                _workspaceContext = value;
                if (value) _webSearch = false;
              }),
            ),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: const InputDecoration(
                    hintText: 'Escribe un mensaje para Sara…',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: 'Enviar mensaje',
                onPressed: _busy ? null : _send,
                icon: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.send),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
