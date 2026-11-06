import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Persistent Sara AI chat history backed by the authenticated Cloudflare API.
class SaraConversationsScreen extends StatefulWidget {
  const SaraConversationsScreen({super.key, this.onConnectProvider});

  final ValueChanged<String>? onConnectProvider;

  @override
  State<SaraConversationsScreen> createState() => SaraConversationsScreenState();
}

class SaraConversationsScreenState extends State<SaraConversationsScreen> {
  static final Uri _baseUri = Uri.parse(
    'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  );
  final _client = http.Client();
  final _prompt = TextEditingController();
  final _scroll = ScrollController();
  List<Map<String, dynamic>> _conversations = [];
  List<Map<String, dynamic>> _messages = [];
  String? _conversationId;
  String _conversationTitle = 'Nueva conversación';
  bool _loading = true;
  bool _sending = false;
  String? _error;

  /// Opens the saved conversation history from the parent Sara workspace.
  void openHistory() => _showHistorySheet();

  @override
  void initState() {
    super.initState();
    _loadConversations();
  }

  @override
  void dispose() {
    _client.close();
    _prompt.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Inicia sesión para usar Sara.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw StateError('No se pudo validar tu sesión.');
    }
    final headers = <String, String>{
      'accept': 'application/json',
      'authorization': 'Bearer $token',
      if (body != null) 'content-type': 'application/json',
    };
    final uri = _baseUri.resolve(path);
    final encoded = body == null ? null : jsonEncode(body);
    final response = switch (method) {
      'POST' => await _client.post(uri, headers: headers, body: encoded),
      'PATCH' => await _client.patch(uri, headers: headers, body: encoded),
      'DELETE' => await _client.delete(uri, headers: headers),
      _ => await _client.get(uri, headers: headers),
    };
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Respuesta inválida del servidor.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String
          ? decoded['error'] as String
          : 'request_failed';
      throw StateError('Sara respondió: $code (${response.statusCode}).');
    }
    return decoded;
  }

  String _safeError(Object error) =>
      error.toString().replaceFirst('Bad state: ', '');

  Future<void> _loadConversations({bool keepSelection = true}) async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final data = await _request('/v1/conversations');
      final raw = data['conversations'];
      final rows = raw is List
          ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _conversations = rows;
        _loading = false;
      });
      if (!keepSelection || _conversationId == null) return;
      final exists = rows.any((row) => row['id'] == _conversationId);
      if (!exists) {
        setState(() {
          _conversationId = null;
          _conversationTitle = 'Nueva conversación';
          _messages = [];
        });
      }
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = _safeError(error); });
    }
  }

  Future<void> _openConversation(Map<String, dynamic> conversation) async {
    final id = conversation['id'] as String?;
    if (id == null || id.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
      _conversationId = id;
      _conversationTitle = (conversation['title'] as String?)?.trim().isNotEmpty == true
          ? conversation['title'] as String
          : 'Conversación';
    });
    try {
      final data = await _request('/v1/conversations/$id');
      final raw = data['messages'];
      final messages = raw is List
          ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      if (mounted) {
        setState(() { _messages = messages; _loading = false; });
        _scrollToEnd();
      }
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = _safeError(error); });
    }
  }

  void _newConversation() {
    setState(() {
      _conversationId = null;
      _conversationTitle = 'Nueva conversación';
      _messages = [];
      _error = null;
    });
  }

  Future<void> _send() async {
    final prompt = _prompt.text.trim();
    if (prompt.isEmpty || _sending) return;
    final connectMatch = RegExp(
      r'\b(?:conecta|conectar|integrar|integra|configura)\s+(?:a\s+)?(.+)$',
      caseSensitive: false,
    ).firstMatch(prompt);
    if (connectMatch != null) {
      final provider = connectMatch.group(1)!.replaceAll(RegExp(r'[.!?]+$'), '').trim();
      if (provider.isNotEmpty && provider.length <= 100) {
        setState(() {
          _messages = [..._messages,
            {'role': 'user', 'content': prompt},
            {'role': 'assistant', 'content': 'Puedo ayudarte a conectar $provider. Abre el catálogo, revisa el proveedor y configura su endpoint y método de autenticación. La conexión solo se guardará cuando confirmes.', 'connect_provider': provider},
          ];
        });
        _prompt.clear();
        _scrollToEnd();
        widget.onConnectProvider?.call(provider);
        return;
      }
    }
    setState(() {
            _messages = [..._messages, {
              'role': 'assistant',
              'content': 'La solicitud requiere tu aprobación. Ya está en Tareas para que puedas aprobarla o rechazarla.',
            }];
          });
        }
        await _loadConversations();
      } else {
        final answer = data['answer'];
        final id = data['conversation_id'];
        if (answer is! String || id is! String) {
          throw StateError('Sara devolvió una respuesta incompleta.');
        }
        if (mounted) {
          setState(() {
            _conversationId = id;
            _messages = [..._messages, {'role': 'assistant', 'content': answer}];
            if (_conversationTitle == 'Nueva conversación') {
              _conversationTitle = prompt.length > 48 ? '${prompt.substring(0, 48)}…' : prompt;
            }
          });
        }
        await _loadConversations();
      }
      _scrollToEnd();
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = _safeError(error);
          _messages = [..._messages, {
            'role': 'assistant',
            'content': 'No se pudo enviar el mensaje. Inténtalo de nuevo.',
          }];
        });
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _renameConversation(Map<String, dynamic> conversation) async {
    final id = conversation['id'] as String?;
    if (id == null) return;
    final controller = TextEditingController(text: (conversation['title'] as String?) ?? '');
    final title = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cambiar nombre'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 120,
          decoration: const InputDecoration(labelText: 'Nombre de la conversación'),
          onSubmitted: (value) => Navigator.pop(context, value.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (title == null || title.trim().isEmpty) return;
    try {
      await _request('/v1/conversations/$id', method: 'PATCH', body: {'title': title.trim()});
      if (mounted && _conversationId == id) {
        setState(() => _conversationTitle = title.trim());
      }
      await _loadConversations();
    } catch (error) {
      if (mounted) setState(() => _error = _safeError(error));
    }
  }

  Future<void> _deleteConversation(Map<String, dynamic> conversation) async {
    final id = conversation['id'] as String?;
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminar conversación'),
        content: const Text('Se eliminarán los mensajes de esta conversación de Sara AI. Esta acción no se puede deshacer.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _request('/v1/conversations/$id', method: 'DELETE');
      if (mounted && _conversationId == id) _newConversation();
      await _loadConversations();
    } catch (error) {
      if (mounted) setState(() => _error = _safeError(error));
    }
  }

  Future<void> _showHistorySheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * 0.72,
          child: Column(children: [
            ListTile(
              title: const Text('Historial de Sara AI'),
              trailing: IconButton(icon: const Icon(Icons.add), onPressed: () { _newConversation(); Navigator.pop(sheetContext); }),
            ),
            const Divider(height: 1),
            Expanded(child: _conversations.isEmpty
              ? const Center(child: Text('Todavía no hay conversaciones guardadas.'))
              : ListView.builder(
                  itemCount: _conversations.length,
                  itemBuilder: (context, index) {
                    final item = _conversations[index];
                    return ListTile(
                      leading: const Icon(Icons.chat_bubble_outline),
                      title: Text((item['title'] as String?)?.trim().isNotEmpty == true ? item['title'] as String : 'Conversación'),
                      onTap: () { Navigator.pop(sheetContext); _openConversation(item); },
                      trailing: PopupMenuButton<String>(
                        onSelected: (value) {
                          Navigator.pop(sheetContext);
                          if (value == 'rename') _renameConversation(item);
                          if (value == 'delete') _deleteConversation(item);
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'rename', child: Text('Renombrar')),
                          PopupMenuItem(value: 'delete', child: Text('Eliminar')),
                        ],
                      ),
                    );
                  },
                )),
          ]),
        ),
      ),
    );
  }

  Widget _buildCompact() => Column(children: [
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(children: [
        OutlinedButton.icon(onPressed: _showHistorySheet, icon: const Icon(Icons.history), label: const Text('Historial')),
        const SizedBox(width: 8),
        Expanded(child: Text(_conversationTitle, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600))),
        IconButton(tooltip: 'Nueva conversación', onPressed: _newConversation, icon: const Icon(Icons.add)),
        IconButton(tooltip: 'Actualizar historial', onPressed: () => _loadConversations(), icon: const Icon(Icons.refresh)),
      ]),
    ),
    if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12))),
    Expanded(child: _loading
      ? const Center(child: CircularProgressIndicator())
      : _messages.isEmpty
        ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Hola, soy Sara AI. ¿En qué puedo ayudarte?', textAlign: TextAlign.center)))
        : ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.all(12),
            itemCount: _messages.length,
            itemBuilder: (context, index) {
              final message = _messages[index];
              final isUser = message['role'] == 'user';
              return Align(
                alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 520),
                  margin: const EdgeInsets.symmetric(vertical: 5),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: isUser ? const Color(0xFF5142A8) : const Color(0xFF242130), borderRadius: BorderRadius.circular(14)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SelectableText(message['content'] as String? ?? ''),
                    if (message['connect_provider'] is String) ...[
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () => widget.onConnectProvider?.call(message['connect_provider'] as String),
                        icon: const Icon(Icons.hub_outlined),
                        label: Text('Configurar ${message['connect_provider']}'),
                      ),
                    ],
                  ]),
                ),
              );
            },
          )),
    SafeArea(top: false, child: Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
      child: Row(children: [
        Expanded(child: TextField(
          controller: _prompt, minLines: 1, maxLines: 4,
          textInputAction: TextInputAction.send, onSubmitted: (_) => _send(),
          decoration: const InputDecoration(hintText: 'Escribe a Sara…', border: OutlineInputBorder(), isDense: true),
        )),
        const SizedBox(width: 8),
        IconButton.filled(onPressed: _sending ? null : _send, icon: _sending
          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.send)),
      ]),
    )),
  ]);

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.sizeOf(context).width < 600) return _buildCompact();
    return _buildWide();
  }

  Widget _buildWide() => Row(
    children: [
      SizedBox(
        width: 148,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _newConversation,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Nueva'),
                ),
              ),
            ),
            Expanded(
              child: _loading && _conversations.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : _conversations.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(10),
                          child: Text('Tus conversaciones aparecerán aquí.', textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12, color: Colors.white60)),
                        )
                      : ListView.builder(
                          itemCount: _conversations.length,
                          itemBuilder: (context, index) {
                            final item = _conversations[index];
                            final id = item['id'] as String? ?? '';
                            final title = (item['title'] as String?)?.trim();
                            return ListTile(
                              dense: true,
                              selected: id == _conversationId,
                              selectedTileColor: const Color(0xFF28243A),
                              title: Text(
                                title == null || title.isEmpty ? 'Conversación' : title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12),
                              ),
                              onTap: () => _openConversation(item),
                              trailing: PopupMenuButton<String>(
                                padding: EdgeInsets.zero,
                                iconSize: 18,
                                onSelected: (value) {
                                  if (value == 'rename') _renameConversation(item);
                                  if (value == 'delete') _deleteConversation(item);
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(value: 'rename', child: Text('Renombrar')),
                                  PopupMenuItem(value: 'delete', child: Text('Eliminar')),
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
      const VerticalDivider(width: 1),
      Expanded(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(children: [
                const Icon(Icons.auto_awesome, color: Color(0xFFB6A9FF), size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text(_conversationTitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600))),
                IconButton(
                  tooltip: 'Actualizar historial',
                  onPressed: () => _loadConversations(),
                  icon: const Icon(Icons.refresh, size: 18),
                ),
              ]),
            ),
            const Divider(height: 1),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
              ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _messages.isEmpty
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('Hola, soy Sara AI. ¿En qué puedo ayudarte?',
                                textAlign: TextAlign.center),
                          ),
                        )
                      : ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.all(12),
                          itemCount: _messages.length,
                          itemBuilder: (context, index) {
                            final message = _messages[index];
                            final isUser = message['role'] == 'user';
                            return Align(
                              alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                              child: Container(
                                constraints: const BoxConstraints(maxWidth: 520),
                                margin: const EdgeInsets.symmetric(vertical: 5),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: isUser ? const Color(0xFF5142A8) : const Color(0xFF242130),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  SelectableText(message['content'] as String? ?? ''),
                                  if (message['connect_provider'] is String) ...[
                                    const SizedBox(height: 10),
                                    OutlinedButton.icon(
                                      onPressed: () => widget.onConnectProvider?.call(message['connect_provider'] as String),
                                      icon: const Icon(Icons.hub_outlined),
                                      label: Text('Configurar ${message['connect_provider']}'),
                                    ),
                                  ],
                                ]),
                              ),
                            );
                          },
                        ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _prompt,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: 'Escribe a Sara…',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending ? null : _send,
                    icon: _sending
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.send),
                  ),
                ]),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
,
      caseSensitive: false,
    ).firstMatch(prompt);
    if (connectMatch != null) {
      final provider = connectMatch.group(1)!.replaceAll(RegExp(r'[.!?]+
      _sending = true;
      _error = null;
      _messages = [..._messages, {'role': 'user', 'content': prompt}];
    });
    _prompt.clear();
    _scrollToEnd();
    try {
      final data = await _request('/v1/chat', method: 'POST', body: {
        'prompt': prompt,
        if (_conversationId != null) 'conversation_id': _conversationId,
      });
      if (data['status'] == 'approval_required') {
        final conversationId = data['conversation_id'];
        if (conversationId is String) _conversationId = conversationId;
        await _request('/v1/tasks', method: 'POST', body: {'prompt': prompt});
        if (mounted) {
          setState(() {
            _messages = [..._messages, {
              'role': 'assistant',
              'content': 'La solicitud requiere tu aprobación. Ya está en Tareas para que puedas aprobarla o rechazarla.',
            }];
          });
        }
        await _loadConversations();
      } else {
        final answer = data['answer'];
        final id = data['conversation_id'];
        if (answer is! String || id is! String) {
          throw StateError('Sara devolvió una respuesta incompleta.');
        }
        if (mounted) {
          setState(() {
            _conversationId = id;
            _messages = [..._messages, {'role': 'assistant', 'content': answer}];
            if (_conversationTitle == 'Nueva conversación') {
              _conversationTitle = prompt.length > 48 ? '${prompt.substring(0, 48)}…' : prompt;
            }
          });
        }
        await _loadConversations();
      }
      _scrollToEnd();
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = _safeError(error);
          _messages = [..._messages, {
            'role': 'assistant',
            'content': 'No se pudo enviar el mensaje. Inténtalo de nuevo.',
          }];
        });
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _renameConversation(Map<String, dynamic> conversation) async {
    final id = conversation['id'] as String?;
    if (id == null) return;
    final controller = TextEditingController(text: (conversation['title'] as String?) ?? '');
    final title = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cambiar nombre'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 120,
          decoration: const InputDecoration(labelText: 'Nombre de la conversación'),
          onSubmitted: (value) => Navigator.pop(context, value.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (title == null || title.trim().isEmpty) return;
    try {
      await _request('/v1/conversations/$id', method: 'PATCH', body: {'title': title.trim()});
      if (mounted && _conversationId == id) {
        setState(() => _conversationTitle = title.trim());
      }
      await _loadConversations();
    } catch (error) {
      if (mounted) setState(() => _error = _safeError(error));
    }
  }

  Future<void> _deleteConversation(Map<String, dynamic> conversation) async {
    final id = conversation['id'] as String?;
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminar conversación'),
        content: const Text('Se eliminarán los mensajes de esta conversación de Sara AI. Esta acción no se puede deshacer.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _request('/v1/conversations/$id', method: 'DELETE');
      if (mounted && _conversationId == id) _newConversation();
      await _loadConversations();
    } catch (error) {
      if (mounted) setState(() => _error = _safeError(error));
    }
  }

  Future<void> _showHistorySheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * 0.72,
          child: Column(children: [
            ListTile(
              title: const Text('Historial de Sara AI'),
              trailing: IconButton(icon: const Icon(Icons.add), onPressed: () { _newConversation(); Navigator.pop(sheetContext); }),
            ),
            const Divider(height: 1),
            Expanded(child: _conversations.isEmpty
              ? const Center(child: Text('Todavía no hay conversaciones guardadas.'))
              : ListView.builder(
                  itemCount: _conversations.length,
                  itemBuilder: (context, index) {
                    final item = _conversations[index];
                    return ListTile(
                      leading: const Icon(Icons.chat_bubble_outline),
                      title: Text((item['title'] as String?)?.trim().isNotEmpty == true ? item['title'] as String : 'Conversación'),
                      onTap: () { Navigator.pop(sheetContext); _openConversation(item); },
                      trailing: PopupMenuButton<String>(
                        onSelected: (value) {
                          Navigator.pop(sheetContext);
                          if (value == 'rename') _renameConversation(item);
                          if (value == 'delete') _deleteConversation(item);
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'rename', child: Text('Renombrar')),
                          PopupMenuItem(value: 'delete', child: Text('Eliminar')),
                        ],
                      ),
                    );
                  },
                )),
          ]),
        ),
      ),
    );
  }

  Widget _buildCompact() => Column(children: [
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(children: [
        OutlinedButton.icon(onPressed: _showHistorySheet, icon: const Icon(Icons.history), label: const Text('Historial')),
        const SizedBox(width: 8),
        Expanded(child: Text(_conversationTitle, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600))),
        IconButton(tooltip: 'Nueva conversación', onPressed: _newConversation, icon: const Icon(Icons.add)),
        IconButton(tooltip: 'Actualizar historial', onPressed: () => _loadConversations(), icon: const Icon(Icons.refresh)),
      ]),
    ),
    if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12))),
    Expanded(child: _loading
      ? const Center(child: CircularProgressIndicator())
      : _messages.isEmpty
        ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Hola, soy Sara AI. ¿En qué puedo ayudarte?', textAlign: TextAlign.center)))
        : ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.all(12),
            itemCount: _messages.length,
            itemBuilder: (context, index) {
              final message = _messages[index];
              final isUser = message['role'] == 'user';
              return Align(
                alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 520),
                  margin: const EdgeInsets.symmetric(vertical: 5),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: isUser ? const Color(0xFF5142A8) : const Color(0xFF242130), borderRadius: BorderRadius.circular(14)),
                  child: SelectableText(message['content'] as String? ?? ''),
                ),
              );
            },
          )),
    SafeArea(top: false, child: Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
      child: Row(children: [
        Expanded(child: TextField(
          controller: _prompt, minLines: 1, maxLines: 4,
          textInputAction: TextInputAction.send, onSubmitted: (_) => _send(),
          decoration: const InputDecoration(hintText: 'Escribe a Sara…', border: OutlineInputBorder(), isDense: true),
        )),
        const SizedBox(width: 8),
        IconButton.filled(onPressed: _sending ? null : _send, icon: _sending
          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.send)),
      ]),
    )),
  ]);

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.sizeOf(context).width < 600) return _buildCompact();
    return _buildWide();
  }

  Widget _buildWide() => Row(
    children: [
      SizedBox(
        width: 148,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _newConversation,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Nueva'),
                ),
              ),
            ),
            Expanded(
              child: _loading && _conversations.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : _conversations.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(10),
                          child: Text('Tus conversaciones aparecerán aquí.', textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12, color: Colors.white60)),
                        )
                      : ListView.builder(
                          itemCount: _conversations.length,
                          itemBuilder: (context, index) {
                            final item = _conversations[index];
                            final id = item['id'] as String? ?? '';
                            final title = (item['title'] as String?)?.trim();
                            return ListTile(
                              dense: true,
                              selected: id == _conversationId,
                              selectedTileColor: const Color(0xFF28243A),
                              title: Text(
                                title == null || title.isEmpty ? 'Conversación' : title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12),
                              ),
                              onTap: () => _openConversation(item),
                              trailing: PopupMenuButton<String>(
                                padding: EdgeInsets.zero,
                                iconSize: 18,
                                onSelected: (value) {
                                  if (value == 'rename') _renameConversation(item);
                                  if (value == 'delete') _deleteConversation(item);
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(value: 'rename', child: Text('Renombrar')),
                                  PopupMenuItem(value: 'delete', child: Text('Eliminar')),
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
      const VerticalDivider(width: 1),
      Expanded(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(children: [
                const Icon(Icons.auto_awesome, color: Color(0xFFB6A9FF), size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text(_conversationTitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600))),
                IconButton(
                  tooltip: 'Actualizar historial',
                  onPressed: () => _loadConversations(),
                  icon: const Icon(Icons.refresh, size: 18),
                ),
              ]),
            ),
            const Divider(height: 1),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
              ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _messages.isEmpty
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('Hola, soy Sara AI. ¿En qué puedo ayudarte?',
                                textAlign: TextAlign.center),
                          ),
                        )
                      : ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.all(12),
                          itemCount: _messages.length,
                          itemBuilder: (context, index) {
                            final message = _messages[index];
                            final isUser = message['role'] == 'user';
                            return Align(
                              alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                              child: Container(
                                constraints: const BoxConstraints(maxWidth: 520),
                                margin: const EdgeInsets.symmetric(vertical: 5),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: isUser ? const Color(0xFF5142A8) : const Color(0xFF242130),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: SelectableText(message['content'] as String? ?? ''),
                              ),
                            );
                          },
                        ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _prompt,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: 'Escribe a Sara…',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending ? null : _send,
                    icon: _sending
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.send),
                  ),
                ]),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
), '').trim();
      if (provider.isNotEmpty && provider.length <= 100) {
        setState(() {
          _messages = [..._messages,
            {'role': 'user', 'content': prompt},
            {'role': 'assistant', 'content': 'Puedo ayudarte a conectar $provider. Abre el catálogo, revisa el proveedor y configura su endpoint y método de autenticación. La conexión solo se guardará cuando confirmes.', 'connect_provider': provider},
          ];
        });
        _prompt.clear();
        _scrollToEnd();
        widget.onConnectProvider?.call(provider);
        return;
      }
    }
    setState(() {
      _sending = true;
      _error = null;
      _messages = [..._messages, {'role': 'user', 'content': prompt}];
    });
    _prompt.clear();
    _scrollToEnd();
    try {
      final data = await _request('/v1/chat', method: 'POST', body: {
        'prompt': prompt,
        if (_conversationId != null) 'conversation_id': _conversationId,
      });
      if (data['status'] == 'approval_required') {
        final conversationId = data['conversation_id'];
        if (conversationId is String) _conversationId = conversationId;
        await _request('/v1/tasks', method: 'POST', body: {'prompt': prompt});
        if (mounted) {
          setState(() {
            _messages = [..._messages, {
              'role': 'assistant',
              'content': 'La solicitud requiere tu aprobación. Ya está en Tareas para que puedas aprobarla o rechazarla.',
            }];
          });
        }
        await _loadConversations();
      } else {
        final answer = data['answer'];
        final id = data['conversation_id'];
        if (answer is! String || id is! String) {
          throw StateError('Sara devolvió una respuesta incompleta.');
        }
        if (mounted) {
          setState(() {
            _conversationId = id;
            _messages = [..._messages, {'role': 'assistant', 'content': answer}];
            if (_conversationTitle == 'Nueva conversación') {
              _conversationTitle = prompt.length > 48 ? '${prompt.substring(0, 48)}…' : prompt;
            }
          });
        }
        await _loadConversations();
      }
      _scrollToEnd();
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = _safeError(error);
          _messages = [..._messages, {
            'role': 'assistant',
            'content': 'No se pudo enviar el mensaje. Inténtalo de nuevo.',
          }];
        });
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _renameConversation(Map<String, dynamic> conversation) async {
    final id = conversation['id'] as String?;
    if (id == null) return;
    final controller = TextEditingController(text: (conversation['title'] as String?) ?? '');
    final title = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cambiar nombre'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 120,
          decoration: const InputDecoration(labelText: 'Nombre de la conversación'),
          onSubmitted: (value) => Navigator.pop(context, value.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (title == null || title.trim().isEmpty) return;
    try {
      await _request('/v1/conversations/$id', method: 'PATCH', body: {'title': title.trim()});
      if (mounted && _conversationId == id) {
        setState(() => _conversationTitle = title.trim());
      }
      await _loadConversations();
    } catch (error) {
      if (mounted) setState(() => _error = _safeError(error));
    }
  }

  Future<void> _deleteConversation(Map<String, dynamic> conversation) async {
    final id = conversation['id'] as String?;
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminar conversación'),
        content: const Text('Se eliminarán los mensajes de esta conversación de Sara AI. Esta acción no se puede deshacer.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _request('/v1/conversations/$id', method: 'DELETE');
      if (mounted && _conversationId == id) _newConversation();
      await _loadConversations();
    } catch (error) {
      if (mounted) setState(() => _error = _safeError(error));
    }
  }

  Future<void> _showHistorySheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * 0.72,
          child: Column(children: [
            ListTile(
              title: const Text('Historial de Sara AI'),
              trailing: IconButton(icon: const Icon(Icons.add), onPressed: () { _newConversation(); Navigator.pop(sheetContext); }),
            ),
            const Divider(height: 1),
            Expanded(child: _conversations.isEmpty
              ? const Center(child: Text('Todavía no hay conversaciones guardadas.'))
              : ListView.builder(
                  itemCount: _conversations.length,
                  itemBuilder: (context, index) {
                    final item = _conversations[index];
                    return ListTile(
                      leading: const Icon(Icons.chat_bubble_outline),
                      title: Text((item['title'] as String?)?.trim().isNotEmpty == true ? item['title'] as String : 'Conversación'),
                      onTap: () { Navigator.pop(sheetContext); _openConversation(item); },
                      trailing: PopupMenuButton<String>(
                        onSelected: (value) {
                          Navigator.pop(sheetContext);
                          if (value == 'rename') _renameConversation(item);
                          if (value == 'delete') _deleteConversation(item);
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'rename', child: Text('Renombrar')),
                          PopupMenuItem(value: 'delete', child: Text('Eliminar')),
                        ],
                      ),
                    );
                  },
                )),
          ]),
        ),
      ),
    );
  }

  Widget _buildCompact() => Column(children: [
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(children: [
        OutlinedButton.icon(onPressed: _showHistorySheet, icon: const Icon(Icons.history), label: const Text('Historial')),
        const SizedBox(width: 8),
        Expanded(child: Text(_conversationTitle, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600))),
        IconButton(tooltip: 'Nueva conversación', onPressed: _newConversation, icon: const Icon(Icons.add)),
        IconButton(tooltip: 'Actualizar historial', onPressed: () => _loadConversations(), icon: const Icon(Icons.refresh)),
      ]),
    ),
    if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12))),
    Expanded(child: _loading
      ? const Center(child: CircularProgressIndicator())
      : _messages.isEmpty
        ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Hola, soy Sara AI. ¿En qué puedo ayudarte?', textAlign: TextAlign.center)))
        : ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.all(12),
            itemCount: _messages.length,
            itemBuilder: (context, index) {
              final message = _messages[index];
              final isUser = message['role'] == 'user';
              return Align(
                alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 520),
                  margin: const EdgeInsets.symmetric(vertical: 5),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: isUser ? const Color(0xFF5142A8) : const Color(0xFF242130), borderRadius: BorderRadius.circular(14)),
                  child: SelectableText(message['content'] as String? ?? ''),
                ),
              );
            },
          )),
    SafeArea(top: false, child: Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
      child: Row(children: [
        Expanded(child: TextField(
          controller: _prompt, minLines: 1, maxLines: 4,
          textInputAction: TextInputAction.send, onSubmitted: (_) => _send(),
          decoration: const InputDecoration(hintText: 'Escribe a Sara…', border: OutlineInputBorder(), isDense: true),
        )),
        const SizedBox(width: 8),
        IconButton.filled(onPressed: _sending ? null : _send, icon: _sending
          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.send)),
      ]),
    )),
  ]);

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.sizeOf(context).width < 600) return _buildCompact();
    return _buildWide();
  }

  Widget _buildWide() => Row(
    children: [
      SizedBox(
        width: 148,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _newConversation,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Nueva'),
                ),
              ),
            ),
            Expanded(
              child: _loading && _conversations.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : _conversations.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(10),
                          child: Text('Tus conversaciones aparecerán aquí.', textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12, color: Colors.white60)),
                        )
                      : ListView.builder(
                          itemCount: _conversations.length,
                          itemBuilder: (context, index) {
                            final item = _conversations[index];
                            final id = item['id'] as String? ?? '';
                            final title = (item['title'] as String?)?.trim();
                            return ListTile(
                              dense: true,
                              selected: id == _conversationId,
                              selectedTileColor: const Color(0xFF28243A),
                              title: Text(
                                title == null || title.isEmpty ? 'Conversación' : title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12),
                              ),
                              onTap: () => _openConversation(item),
                              trailing: PopupMenuButton<String>(
                                padding: EdgeInsets.zero,
                                iconSize: 18,
                                onSelected: (value) {
                                  if (value == 'rename') _renameConversation(item);
                                  if (value == 'delete') _deleteConversation(item);
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(value: 'rename', child: Text('Renombrar')),
                                  PopupMenuItem(value: 'delete', child: Text('Eliminar')),
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
      const VerticalDivider(width: 1),
      Expanded(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(children: [
                const Icon(Icons.auto_awesome, color: Color(0xFFB6A9FF), size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text(_conversationTitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600))),
                IconButton(
                  tooltip: 'Actualizar historial',
                  onPressed: () => _loadConversations(),
                  icon: const Icon(Icons.refresh, size: 18),
                ),
              ]),
            ),
            const Divider(height: 1),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
              ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _messages.isEmpty
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('Hola, soy Sara AI. ¿En qué puedo ayudarte?',
                                textAlign: TextAlign.center),
                          ),
                        )
                      : ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.all(12),
                          itemCount: _messages.length,
                          itemBuilder: (context, index) {
                            final message = _messages[index];
                            final isUser = message['role'] == 'user';
                            return Align(
                              alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                              child: Container(
                                constraints: const BoxConstraints(maxWidth: 520),
                                margin: const EdgeInsets.symmetric(vertical: 5),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: isUser ? const Color(0xFF5142A8) : const Color(0xFF242130),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: SelectableText(message['content'] as String? ?? ''),
                              ),
                            );
                          },
                        ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _prompt,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: 'Escribe a Sara…',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending ? null : _send,
                    icon: _sending
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.send),
                  ),
                ]),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
