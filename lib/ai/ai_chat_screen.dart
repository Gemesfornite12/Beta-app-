import 'package:flutter/material.dart';

import '../auth/auth_gateway.dart';
import '../services/ai_agent_ultimate_service.dart';
import '../services/sara_conversation_repository.dart';
import '../services/sara_task_service.dart';

class AiChatScreen extends StatefulWidget {
  const AiChatScreen({super.key, required this.authGateway, this.agent, this.historyStore, this.taskService,
    this.assistantName = 'Sara IA',
    this.connectionDescription = 'Cada mensaje se envía a AI Agent Ultimate con tu sesión Firebase.',
    this.useConversationScopedWorkerFallback = false});

  final AuthGateway authGateway;
  final AiAgentUltimateService? agent;
  final SaraConversationStore? historyStore;
  final SaraTaskService? taskService;
  final String assistantName;
  final String connectionDescription;
  final bool useConversationScopedWorkerFallback;

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen> {
  late final AiAgentUltimateService _agent;
  late final SaraConversationStore _history;
  late final SaraTaskService _tasks;
  SaraTask? _activeTask;
  List<SaraTaskStep> _taskSteps = const [];
  bool _taskBusy = false;
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<_ChatMessage> _messages = [];
  String? _activeConversationId;
  bool _historyReady = false;
  bool _hasSentFirstMessage = false;
  bool _sending = false;
  bool _webSearchEnabled = false;
  String? _historyError;

  @override
  void initState() {
    super.initState();
    _agent = widget.agent ?? AiAgentUltimateService(authGateway: widget.authGateway);
    _tasks = widget.taskService ?? SaraTaskService(authGateway: widget.authGateway);
    final uid = widget.authGateway.currentUser?.uid;
    if (widget.historyStore != null) {
      _history = widget.historyStore!;
      _initializeHistory();
    } else if (uid == null || uid.isEmpty) {
      _historyError = 'Inicia sesión para usar el historial.';
      _historyReady = false;
    } else {
      _history = SaraConversationRepository(uid: uid);
      _initializeHistory();
    }
    _messages.add(_ChatMessage(
      text: 'Hola, soy ${widget.assistantName}. ¿En qué puedo ayudarte?',
      fromUser: false,
    ));
  }

  Future<void> _initializeHistory() async {
    try {
      final id = await _history.createConversation();
      if (!mounted) return;
      setState(() {
        _activeConversationId = id;
        _historyReady = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _historyReady = true;
        _historyError = 'No se pudo conectar con el historial de Firebase.';
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    if (widget.agent == null) _agent.close();
    if (widget.taskService == null) _tasks.close();
    super.dispose();
  }

  Future<void> _send() async {
    final prompt = _controller.text.trim();
    final conversationId = _activeConversationId;
    if (prompt.isEmpty || _sending || !_historyReady || conversationId == null) return;

    setState(() {
      _messages.add(_ChatMessage(text: prompt, fromUser: true));
      _controller.clear();
      _sending = true;
      _historyError = null;
    });
    _scrollToBottom();

    try {
      await _history.addMessage(
        conversationId: conversationId,
        role: 'user',
        text: prompt,
      );
      if (!_hasSentFirstMessage) {
        await _history.renameConversation(
          conversationId,
          _conversationTitleFromPrompt(prompt),
        );
        _hasSentFirstMessage = true;
      }
      final workerId = await _history.getWorkerConversationId(conversationId);
      final reply = await _agent.sendMessage(
        prompt,
        conversationId: workerId,
        useStoredConversation: widget.useConversationScopedWorkerFallback,
        conversationStorageId: widget.useConversationScopedWorkerFallback
            ? conversationId
            : null,
      );
      if (reply.conversationId != null && reply.conversationId!.isNotEmpty) {
        await _history.setWorkerConversationId(conversationId, reply.conversationId!);
      }
      await _history.addMessage(
        conversationId: conversationId,
        role: 'assistant',
        text: reply.answer,
        sources: [
          for (final source in reply.webSources)
            {'title': source.title ?? '', 'url': source.url},
        ],
      );
      if (!mounted) return;
      setState(() => _messages.add(_ChatMessage(
        text: reply.answer,
        fromUser: false,
        sources: reply.webSources,
      )));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _historyError = error is AiAgentServiceException
            ? error.message
            : 'No se pudo completar o guardar el mensaje. Comprueba tu conexión e inténtalo de nuevo.';
        _messages.add(_ChatMessage(
          text: _historyError!,
          fromUser: false,
          isError: true,
        ));
      });
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        _scrollToBottom();
      }
    }
  }


  Future<void> _createSaraTask() async {
    var taskPrompt = '';
    final prompt = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Crear tarea con Sara'),
        content: TextField(
          autofocus: true, minLines: 2, maxLines: 5,
          onChanged: (value) => taskPrompt = value,
          maxLength: 20000,
          decoration: const InputDecoration(
            hintText: 'Describe lo que Sara debe investigar o analizar…',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, taskPrompt.trim()),
            child: const Text('Crear tarea'),
          ),
        ],
      ),
    );
    if (prompt == null || prompt.trim().isEmpty || !mounted) return;
    setState(() { _taskBusy = true; _historyError = null; });
    try {
      final task = await _tasks.createTask(prompt);
      if (!mounted) return;
      setState(() { _activeTask = task; _taskSteps = const []; });
    } catch (error) {
      if (mounted) {
        setState(() => _historyError = error is SaraTaskServiceException
            ? error.message : 'No se pudo crear la tarea. Comprueba tu sesión y conexión.');
      }
    } finally {
      if (mounted) setState(() => _taskBusy = false);
    }
  }

  Future<void> _refreshSaraTask() async {
    final task = _activeTask;
    if (task == null || _taskBusy) return;
    setState(() => _taskBusy = true);
    try {
      final updated = await _tasks.getTask(task.id);
      final steps = await _tasks.getSteps(task.id);
      if (!mounted) return;
      setState(() { _activeTask = updated; _taskSteps = steps; });
    } catch (error) {
      if (mounted) {
        setState(() => _historyError = error is SaraTaskServiceException
            ? error.message : 'No se pudo actualizar el progreso de la tarea.');
      }
    } finally {
      if (mounted) setState(() => _taskBusy = false);
    }
  }

  Future<void> _decideSaraTask(bool approve) async {
    final task = _activeTask;
    if (task == null || !task.needsApproval || _taskBusy) return;
    setState(() => _taskBusy = true);
    try {
      final updated = await _tasks.decide(task.id, approve: approve);
      if (!mounted) return;
      setState(() { _activeTask = updated; _historyError = null; });
    } catch (error) {
      if (mounted) {
        setState(() => _historyError = error is SaraTaskServiceException
            ? error.message : 'No se pudo registrar la decisión.');
      }
    } finally {
      if (mounted) setState(() => _taskBusy = false);
    }
  }

  Widget _buildTaskPanel() {
    final task = _activeTask;
    if (task == null) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.assignment_outlined),
            const SizedBox(width: 8),
            const Expanded(child: Text('Tarea de Sara', style: TextStyle(fontWeight: FontWeight.bold))),
            IconButton(
              tooltip: 'Actualizar progreso',
              onPressed: _taskBusy ? null : _refreshSaraTask,
              icon: const Icon(Icons.refresh),
            ),
            IconButton(
              tooltip: 'Ocultar tarea',
              onPressed: _taskBusy ? null : () => setState(() {
                _activeTask = null; _taskSteps = const [];
              }),
              icon: const Icon(Icons.close),
            ),
          ]),
          Text('Estado: ${task.status}'),
          if (task.needsApproval) ...[
            const SizedBox(height: 6),
            const Text('Esta tarea requiere tu autorización antes de continuar.'),
            Wrap(spacing: 8, children: [
              OutlinedButton(
                onPressed: _taskBusy ? null : () => _decideSaraTask(false),
                child: const Text('Rechazar'),
              ),
              FilledButton(
                onPressed: _taskBusy ? null : () => _decideSaraTask(true),
                child: const Text('Aprobar'),
              ),
            ]),
          ],
          if (_taskBusy) const LinearProgressIndicator(),
          if (_taskSteps.isNotEmpty) ...[
            const Divider(),
            const Text('Progreso', style: TextStyle(fontWeight: FontWeight.w600)),
            for (final step in _taskSteps)
              ListTile(
                dense: true, contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.circle_outlined, size: 18),
                title: Text('${step.stepNumber}. ${step.agentName}'),
                subtitle: Text(step.status),
              ),
          ],
          if (task.result != null) SelectableText('Resultado: ${task.result}'),
          if (task.errorCode != null) Text('Código de error: ${task.errorCode}'),
        ]),
      ),
    );
  }

  Future<void> _setWebSearch(bool enabled) async {
    await _agent.setWebSearchEnabled(enabled);
    if (mounted) setState(() => _webSearchEnabled = enabled);
  }

  Future<void> _startNewConversation() async {
    if (_sending) return;
    try {
      final id = await _history.createConversation();
      if (!mounted) return;
      setState(() {
        _activeConversationId = id;
        _hasSentFirstMessage = false;
        _messages
          ..clear()
          ..add(_ChatMessage(
            text: 'Hola, soy ${widget.assistantName}. ¿En qué puedo ayudarte?',
            fromUser: false,
          ));
        _historyError = null;
      });
    } catch (_) {
      if (mounted) setState(() => _historyError = 'No se pudo crear una conversación en Firebase.');
    }
  }

  Future<void> _openHistory() async {
    if (!_historyReady || !mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(sheetContext).size.height * .72,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text('Historial de Sara', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    ),
                    IconButton(
                      tooltip: 'Cerrar',
                      onPressed: () => Navigator.pop(sheetContext),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: StreamBuilder<List<SaraConversation>>(
                  stream: _history.watchConversations(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return const Center(child: Text('No se pudo cargar el historial de Firebase.'));
                    }
                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final conversations = snapshot.data!;
                    if (conversations.isEmpty) {
                      return const Center(child: Text('Todavía no hay conversaciones guardadas.'));
                    }
                    return ListView.builder(
                      itemCount: conversations.length,
                      itemBuilder: (context, index) {
                        final conversation = conversations[index];
                        return ListTile(
                          leading: const CircleAvatar(child: Icon(Icons.chat_bubble_outline)),
                          title: Text(conversation.title),
                          subtitle: Text(
                            conversation.preview.isEmpty ? 'Conversación' : conversation.preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Renombrar conversación',
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: () => _renameConversation(conversation),
                              ),
                              IconButton(
                                tooltip: 'Eliminar conversación',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () => _deleteConversation(conversation),
                              ),
                            ],
                          ),
                          onTap: () async {
                            Navigator.pop(sheetContext);
                            await _loadConversation(conversation);
                          },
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

  Future<void> _renameConversation(SaraConversation conversation) async {
    final title = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _RenameConversationDialog(
        initialTitle: conversation.title,
      ),
    );
    if (title == null || title.isEmpty || title == conversation.title) return;
    try {
      await _history.renameConversation(conversation.id, title);
      if (mounted) setState(() => _historyError = null);
    } catch (_) {
      if (mounted) {
        setState(() => _historyError = 'No se pudo renombrar la conversación.');
      }
    }
  }

  Future<void> _deleteConversation(SaraConversation conversation) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar conversación'),
        content: Text(
          '¿Quieres eliminar "${conversation.title}" y todos sus mensajes? Esta acción no se puede deshacer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await _history.deleteConversation(conversation.id);
      if (!mounted) return;
      if (_activeConversationId == conversation.id) {
        final newId = await _history.createConversation();
        if (!mounted) return;
        setState(() {
          _activeConversationId = newId;
          _hasSentFirstMessage = false;
          _messages
            ..clear()
            ..add(_ChatMessage(
              text: 'Hola, soy ${widget.assistantName}. ¿En qué puedo ayudarte?',
              fromUser: false,
            ));
          _historyError = null;
        });
      } else {
        setState(() => _historyError = null);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _historyError = 'No se pudo eliminar la conversación.');
      }
    }
  }

  Future<void> _loadConversation(SaraConversation conversation) async {
    try {
      final rows = await _history.watchMessages(conversation.id).first;
      if (!mounted) return;
      setState(() {
        _activeConversationId = conversation.id;
        _hasSentFirstMessage = rows.any((row) => row['role'] == 'user');
        _messages
          ..clear()
          ..add(_ChatMessage(
            text: 'Hola, soy ${widget.assistantName}. ¿En qué puedo ayudarte?',
            fromUser: false,
          ));
        for (final row in rows) {
          final rawSources = row['sources'];
          final sources = rawSources is List
              ? rawSources.map((item) {
                  if (item is! Map) return null;
                  final url = item['url'];
                  if (url is! String) return null;
                  return AiAgentWebSource(
                    url: url,
                    title: item['title'] is String ? item['title'] as String : null,
                  );
                }).whereType<AiAgentWebSource>().toList()
              : <AiAgentWebSource>[];
          _messages.add(_ChatMessage(
            text: row['text'] as String? ?? '',
            fromUser: row['role'] == 'user',
            sources: sources,
          ));
        }
        _historyError = null;
      });
      _scrollToBottom();
    } catch (_) {
      if (mounted) setState(() => _historyError = 'No se pudo abrir esta conversación.');
    }
  }

  String _conversationTitleFromPrompt(String prompt) {
    final normalized = prompt.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (normalized.isEmpty) return 'Nueva conversación';
    if (normalized.length <= 42) return normalized;
    return '${normalized.substring(0, 39).trimRight()}…';
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: Color(0xFF5B4BDB),
                  child: Icon(Icons.auto_awesome, color: Colors.white),
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.assistantName, style: TextStyle(fontWeight: FontWeight.w700)),
                      Text('Cloudflare Workers AI · sesión protegida',
                          style: TextStyle(fontSize: 12, color: Colors.white60)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const AiModeSelector(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                TextButton.icon(
                  key: const ValueKey('sara-create-task'),
                  onPressed: _taskBusy || !_historyReady ? null : _createSaraTask,
                  icon: const Icon(Icons.assignment_outlined, size: 18),
                  label: const Text('Crear tarea'),
                ),
                TextButton.icon(
                  key: const ValueKey('sara-history'),
                  onPressed: _historyReady ? _openHistory : null,
                  icon: const Icon(Icons.history, size: 18),
                  label: const Text('Historial'),
                ),
                TextButton.icon(
                  key: const ValueKey('sara-new-conversation'),
                  onPressed: _sending || !_historyReady ? null : _startNewConversation,
                  icon: const Icon(Icons.add_comment_outlined, size: 18),
                  label: const Text('Nueva conversación'),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Búsqueda web'),
                    Switch(
                      key: const ValueKey('sara-web-search'),
                      value: _webSearchEnabled,
                      onChanged: _sending ? null : _setWebSearch,
                    ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              widget.connectionDescription,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: Colors.white60),
            ),
          ),
          if (_historyError != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Text(_historyError!, style: const TextStyle(color: Colors.orangeAccent, fontSize: 11)),
            ),
          _buildTaskPanel(),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.all(16),
              itemCount: _messages.length + (_sending ? 1 : 0),
              itemBuilder: (context, index) {
                if (_sending && index == _messages.length) {
                  return const Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  );
                }
                final message = _messages[index];
                return Align(
                  alignment: message.fromUser ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 320),
                    margin: const EdgeInsets.symmetric(vertical: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    decoration: BoxDecoration(
                      color: message.fromUser
                          ? const Color(0xFF5142B8)
                          : const Color(0xFF211F2C),
                      borderRadius: BorderRadius.circular(16),
                      border: message.isError
                          ? Border.all(color: Colors.orangeAccent.withOpacity(.7))
                          : null,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(message.text),
                        if (message.sources.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          const Text('Fuentes', style: TextStyle(fontWeight: FontWeight.w700)),
                          for (final source in message.sources)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: SelectableText(
                                '${source.title ?? source.url}\n${source.url}',
                                style: const TextStyle(
                                  color: Colors.lightBlueAccent,
                                  decoration: TextDecoration.underline,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('sara-prompt'),
                      controller: _controller,
                      minLines: 1,
                      maxLines: 5,
                      enabled: !_sending && _historyReady && _activeConversationId != null,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: 'Escribe a ${widget.assistantName}…',
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    key: const ValueKey('sara-send'),
                    onPressed: _sending || !_historyReady || _activeConversationId == null ? null : _send,
                    icon: const Icon(Icons.send),
                    tooltip: 'Enviar mensaje',
                  ),
                ],
              ),
            ),
          ),
        ],
      );
}

class _RenameConversationDialog extends StatefulWidget {
  const _RenameConversationDialog({required this.initialTitle});

  final String initialTitle;

  @override
  State<_RenameConversationDialog> createState() =>
      _RenameConversationDialogState();
}

class _RenameConversationDialogState extends State<_RenameConversationDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialTitle);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Renombrar conversación'),
        content: TextField(
          controller: _controller,
          autofocus: true,
          maxLength: 80,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Nombre de la conversación',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (value) => Navigator.pop(context, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, _controller.text.trim()),
            child: const Text('Guardar'),
          ),
        ],
      );
}

/// El chat Sara usa el Worker AI Agent Ultimate ya conectado.
class AiModeSelector extends StatelessWidget {
  const AiModeSelector({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Center(
          child: ChoiceChip(
            key: ValueKey('ai-mode-ultimate'),
            label: Text('AI Agent Ultimate'),
            selected: true,
            onSelected: null,
          ),
        ),
      );
}

class _ChatMessage {
  _ChatMessage({
    required this.text,
    required this.fromUser,
    this.isError = false,
    this.sources = const [],
  });

  final String text;
  final bool fromUser;
  final bool isError;
  final List<AiAgentWebSource> sources;
}
