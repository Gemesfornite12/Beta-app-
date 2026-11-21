import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'sara_browser_screen.dart';
import 'sara_crypto_generator_screen.dart';
import 'sara_connection_diagnostics_screen.dart';
import 'sara_image_analysis_screen.dart';
import 'sara_tasks_screen.dart';
import 'sara_video_analysis_screen.dart';
import 'sara_web_credentials_screen.dart';
import 'sara_vault_screen.dart';

/// Conversational Sara interface for Android and iOS.
/// Conversations are persisted by the authenticated Cloudflare Worker.
class SaraChatScreen extends StatefulWidget {
  const SaraChatScreen({
    super.key,
    required this.uid,
    this.baseUri,
    this.client,
    this.tokenProvider,
    this.onOpenModule,
  });

  final String uid;
  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;
  final ValueChanged<String>? onOpenModule;

  static const String apiBaseUrl = String.fromEnvironment(
    'SARA_API_BASE_URL',
    defaultValue: 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  );

  static String get environmentLabel {
    final host = Uri.parse(apiBaseUrl).host;
    return host == 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'
        ? 'Staging'
        : 'ProducciÃ³n';
  }

  @override
  State<SaraChatScreen> createState() => _SaraChatScreenState();
}

class _SaraChatMessage {
  const _SaraChatMessage({required this.text, required this.fromSara});
  final String text;
  final bool fromSara;
}

class _SaraConversation {
  const _SaraConversation({required this.id, required this.title, required this.createdAt});
  final String id;
  final String title;
  final String createdAt;
}

class _SaraChatScreenState extends State<SaraChatScreen> {
  late final Uri _baseUri = widget.baseUri ?? Uri.parse(SaraChatScreen.apiBaseUrl);
  late final http.Client _client = widget.client ?? http.Client();
  final TextEditingController _composer = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_SaraChatMessage> _messages = [];
  String? _conversationId;
  String _conversationTitle = 'Sara';
  String? _error;
  bool _sending = false;
  bool _webSearch = false;

  @override
  void dispose() {
    _composer.dispose();
    _scroll.dispose();
    if (widget.client == null) _client.close();
    super.dispose();
  }

  Future<String> _token() async {
    if (widget.tokenProvider != null) {
      final value = await widget.tokenProvider!();
      if (value.isEmpty) throw StateError('No se pudo validar tu sesiÃ³n.');
      return value;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != widget.uid) {
      throw StateError('Inicia sesiÃ³n para conversar con Sara.');
    }
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) throw StateError('No se pudo validar tu sesiÃ³n.');
    return value;
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    const allowedHosts = {
      'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
      '',
    };
    if (_baseUri.scheme != 'https' ||
        !allowedHosts.contains(_baseUri.host) ||
        _baseUri.userInfo.isNotEmpty ||
        _baseUri.hasQuery ||
        _baseUri.hasFragment) {
      throw StateError('La direcciÃ³n del servidor de Sara no es vÃ¡lida.');
    }
    final token = await _token();
    final uri = _baseUri.resolve(path);
    final headers = <String, String>{
      'accept': 'application/json',
      'authorization': 'Bearer $token',
      if (body != null) 'content-type': 'application/json',
    };
    final response = method == 'POST'
        ? await _client.post(uri, headers: headers, body: jsonEncode(body))
            .timeout(const Duration(seconds: 120))
        : method == 'PATCH'
            ? await _client.patch(uri, headers: headers, body: jsonEncode(body))
                .timeout(const Duration(seconds: 30))
            : await _client.get(uri, headers: headers).timeout(const Duration(seconds: 30));
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Sara devolviÃ³ una respuesta invÃ¡lida.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String ? decoded['error'] as String : 'request_failed';
      throw StateError('Sara respondiÃ³: $code (${response.statusCode}).');
    }
    return decoded;
  }

  bool _isDirectTaskRequest(String prompt) {
    final value = prompt.trim().toLowerCase();
    const action = r'(?:crear|crea|haz|hacer|realiza|abre|abrir|entra|navega|visita|revisa|comprueba|registra|configura|descarga|sube|env[ií]a|reserva|compra|publica|elimina|actualiza|modifica|completa|rellena|busca|inicia|instala|conecta|inicia sesi[oó]n)';
    if (RegExp('^(?:sara[, ]+)?$action\\b').hasMatch(value)) return true;
    if (RegExp('^(?:sara[, ]+)?(?:puedes|podr[ií]as|quiero que|necesito que|ay[uú]dame a|me ayudas a|por favor)\\b.*\\b$action\\b').hasMatch(value)) return true;
    return RegExp('^haz que sara\\b.*\\b$action\\b').hasMatch(value);
  }

  // Known GitLab project operations use the official provider API, not browser navigation.
  bool _isGitLabApiTask(String prompt) {
    final value = prompt.toLowerCase();
    final mentionsGitLab = RegExp(r'\bgitlab\b').hasMatch(value);
    final createsResource = RegExp(r'\b(?:crear|crea|creame|créame|haz|hacer|nuevo|nueva)\b').hasMatch(value);
    final projectResource = RegExp(r'\b(?:repostarios?|repositorios?|repo|proyectos?|proyecto|project)\b').hasMatch(value);
    return mentionsGitLab && createsResource && projectResource;
  }

  String? _explicitTaskTargetUrl(String prompt) {
    final match = RegExp(r'''https://[^\s<>"']+''', caseSensitive: false).firstMatch(prompt);
    if (match == null) return null;
    final raw = match.group(0)!.replaceFirst(RegExp(r'[),.]+$'), '');
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) return null;
    return uri.toString();
  }

  bool _isGoogleAccountCreation(String prompt) {
    final value = prompt.toLowerCase();
    return (value.contains('google') || value.contains('gmail')) &&
        RegExp(r'\b(?:crear|crea|registra|abrir|abre)\b').hasMatch(value) &&
        RegExp(r'\b(?:cuenta|account|gmail)\b').hasMatch(value);
  }

  Future<void> _send() async {
    final prompt = _composer.text.trim();
    if (prompt.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
      _messages.add(_SaraChatMessage(text: prompt, fromSara: false));
      _composer.clear();
    });
    _jumpToBottom();
    try {
      final appAction = await _request(
        '/v1/app/actions/resolve',
        method: 'POST',
        body: {'prompt': prompt},
      );
      final action = appAction['action'];
      if (action is Map<String, dynamic> &&
          action['type'] == 'open_module' &&
          action['module'] is String) {
        final module = action['module'] as String;
        if (module == 'navigation_web') {
          if (mounted) {
            setState(() => _messages.add(const _SaraChatMessage(
              text: 'Abriendo Navegación Web mediante la API de Sara.',
              fromSara: true,
            )));
            _open(SaraBrowserScreen(uid: widget.uid, baseUri: _baseUri));
          }
        } else if (widget.onOpenModule != null &&
            const {'inicio', 'social', 'chat', 'mapas', 'documentos',
              'musica', 'descargas_ajustes', 'sara'}.contains(module)) {
          if (mounted) {
            setState(() => _messages.add(_SaraChatMessage(
              text: 'Abriendo el módulo $module mediante la API de Sara.',
              fromSara: true,
            )));
            widget.onOpenModule!(module);
          }
        } else {
          throw StateError('El módulo solicitado no está disponible.');
        }
        if (mounted) setState(() => _sending = false);
        _jumpToBottom();
        return;
      }
    } catch (_) {
      // The app-action API is additive: if it is unavailable, keep normal chat
      // and task routing available instead of blocking the conversation.
    }
    if (_isDirectTaskRequest(prompt)) {
      final googleSignup = _isGoogleAccountCreation(prompt);
      final gitLabApiTask = _isGitLabApiTask(prompt);
      final targetUrl = googleSignup
          ? 'https://accounts.google.com/signup'
          : _explicitTaskTargetUrl(prompt);
      final canStartInBrowser = targetUrl != null && !gitLabApiTask;
      final canStartAutomatically = canStartInBrowser || gitLabApiTask;
      final initialMode = gitLabApiTask
          ? 'auto'
          : canStartInBrowser ? 'do_it_for_me' : 'guide';
      if (mounted) {
        setState(() => _messages.add(_SaraChatMessage(
          text: gitLabApiTask
              ? 'He reconocido una operación de GitLab. La enviaré mediante la API oficial, sin pedirte una URL. Sara solicitará tu autorización antes de crear el repositorio.'
              : canStartInBrowser
                  ? 'He reconocido una tarea para el navegador. La enviaré a Tareas autónomas; Sara te pedirá intervenir si aparece una verificación o una acción sensible.'
                  : 'He reconocido una tarea. Para que Sara pueda navegar automáticamente, indica el enlace HTTPS del sitio. Mientras tanto puedes prepararla en Tareas de Sara.',
          fromSara: true,
        )));
        _open(Scaffold(
          appBar: AppBar(title: const Text('Sara · Ejecutar tarea')),
          body: SaraTasksScreen(
            baseUri: _baseUri,
            initialExecutionMode: initialMode,
            initialPrompt: prompt,
            initialTargetUrl: gitLabApiTask ? null : targetUrl,
            autoStartTask: canStartAutomatically,
          ),
        ));
      }
      if (mounted) setState(() => _sending = false);
      _jumpToBottom();
      return;
    }
    try {
      final payload = <String, dynamic>{
        'prompt': prompt,
        'web_search': _webSearch,
        if (_conversationId != null) 'conversation_id': _conversationId,
      };
      final result = await _request('/v1/chat', method: 'POST', body: payload);
      if (result['status'] == 'approval_required') {
        if (mounted) {
          setState(() => _messages.add(const _SaraChatMessage(
            text: 'Esta solicitud requiere autorizaciÃ³n adicional. No he ejecutado ninguna acciÃ³n.',
            fromSara: true,
          )));
        }
      } else {
        final answer = result['answer'];
        final conversationId = result['conversation_id'];
        if (answer is! String || answer.trim().isEmpty) {
          throw StateError('Sara no devolviÃ³ una respuesta.');
        }
        if (conversationId is String && conversationId.isNotEmpty) {
          _conversationId = conversationId;
        }
        if (mounted) setState(() => _messages.add(_SaraChatMessage(text: answer, fromSara: true)));
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().replaceFirst('Bad state: ', '');
          _messages.removeLast();
          _composer.text = prompt;
        });
      }
    } finally {
      if (mounted) setState(() => _sending = false);
      _jumpToBottom();
    }
  }

  void _newConversation() {
    setState(() {
      _conversationId = null;
      _conversationTitle = 'Sara';
      _messages.clear();
      _error = null;
      _composer.clear();
    });
  }

  Future<void> _showHistory() async {
    try {
      final result = await _request('/v1/conversations');
      final rawItems = result['conversations'];
      if (rawItems is! List) throw StateError('La lista de conversaciones no es vÃ¡lida.');
      final conversations = rawItems.whereType<Map<String, dynamic>>().map((item) {
        return _SaraConversation(
          id: item['id'] as String,
          title: (item['title'] as String?)?.trim().isNotEmpty == true
              ? (item['title'] as String).trim()
              : 'ConversaciÃ³n sin tÃ­tulo',
          createdAt: item['created_at'] as String? ?? '',
        );
      }).toList();

      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * 0.72,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: Text('Historial de chats',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                ),
                Expanded(
                  child: conversations.isEmpty
                      ? const Center(child: Text('TodavÃ­a no tienes conversaciones guardadas.'))
                      : ListView.separated(
                          itemCount: conversations.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final item = conversations[index];
                            final selected = item.id == _conversationId;
                            return ListTile(
                              leading: Icon(selected ? Icons.chat : Icons.chat_bubble_outline),
                              title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text(item.createdAt.isEmpty ? 'ConversaciÃ³n guardada' : item.createdAt),
                              trailing: selected ? const Icon(Icons.check_circle_outline) : null,
                              onTap: () {
                                Navigator.of(sheetContext).pop();
                                _openConversation(item.id);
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
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    }
  }

  Future<void> _openConversation(String id) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final result = await _request('/v1/conversations/$id');
      final conversation = result['conversation'];
      final rawMessages = result['messages'];
      if (conversation is! Map<String, dynamic> || rawMessages is! List) {
        throw StateError('No se pudo recuperar esta conversaciÃ³n.');
      }
      final restored = <_SaraChatMessage>[];
      for (final item in rawMessages.whereType<Map<String, dynamic>>()) {
        final role = item['role'];
        final content = item['content'];
        if ((role == 'user' || role == 'assistant') && content is String) {
          restored.add(_SaraChatMessage(text: content, fromSara: role == 'assistant'));
        }
      }
      if (!mounted) return;
      setState(() {
        _conversationId = id;
        _conversationTitle = (conversation['title'] as String?)?.trim().isNotEmpty == true
            ? (conversation['title'] as String).trim()
            : 'Sara';
        _messages
          ..clear()
          ..addAll(restored);
        _composer.clear();
      });
      _jumpToBottom();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _renameConversation() async {
    final id = _conversationId;
    if (id == null || _sending) {
      setState(() => _error = 'Primero abre o inicia una conversaciÃ³n para cambiar su nombre.');
      return;
    }
    final controller = TextEditingController(text: _conversationTitle == 'Sara' ? '' : _conversationTitle);
    final title = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cambiar nombre del chat'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 120,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Nombre de la conversaciÃ³n'),
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (title == null || title.trim().isEmpty || !mounted) return;
    try {
      final result = await _request('/v1/conversations/$id', method: 'PATCH', body: {'title': title.trim()});
      final conversation = result['conversation'];
      if (conversation is! Map<String, dynamic>) throw StateError('No se pudo guardar el nombre.');
      if (mounted) setState(() => _conversationTitle = conversation['title'] as String? ?? title.trim());
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    }
  }

  void _jumpToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  void _open(Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(Icons.auto_awesome, color: colorScheme.onPrimaryContainer),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Sara', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                      Text(
                        'Asistente de OmniStudio Â· ${_baseUri.host == 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev' ? 'Staging' : 'No permitido'}',
                        style: const TextStyle(fontSize: 11, color: Colors.white60),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const ValueKey('sara-new-chat'),
                  tooltip: 'Nueva conversaciÃ³n',
                  onPressed: _sending ? null : _newConversation,
                  icon: const Icon(Icons.add_comment_outlined),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Herramientas de Sara',
                  onSelected: (value) {
                    switch (value) {
                      case 'diagnostics':
                        _open(SaraConnectionDiagnosticsScreen(uid: widget.uid, baseUri: _baseUri, client: widget.client, tokenProvider: widget.tokenProvider));
                        break;
                      case 'browser':
                        _open(SaraBrowserScreen(uid: widget.uid, baseUri: _baseUri));
                        break;
                      case 'image':
                        _open(SaraImageAnalysisScreen());
                        break;
                      case 'video':
                        _open(SaraVideoAnalysisScreen());
                        break;
                      case 'web':
                        _open(SaraWebCredentialsScreen(uid: widget.uid, baseUri: _baseUri, client: widget.client, tokenProvider: widget.tokenProvider));
                        break;
                      case 'vault':
                        _open(const SaraVaultScreen());
                        break;
                      case 'crypto':
                        _open(SaraCryptoGeneratorScreen(baseUri: _baseUri, client: widget.client, tokenProvider: widget.tokenProvider));
                        break;
                      case 'history':
                        _showHistory();
                        break;
                      case 'rename':
                        _renameConversation();
                        break;
                      case 'tasks':
                      case 'guide':
                      case 'do_it_for_me':
                        _open(Scaffold(
                          appBar: AppBar(
                            title: Text(value == 'do_it_for_me'
                                ? 'Sara Â· Hazlo por mÃ­'
                                : value == 'guide' ? 'Sara Â· GuÃ­ame' : 'Tareas autÃ³nomas'),
                          ),
                          body: SaraTasksScreen(
                            baseUri: _baseUri,
                            initialExecutionMode: value == 'do_it_for_me'
                                ? 'do_it_for_me'
                                : 'guide',
                          ),
                        ));
                        break;
                    }
                  },
                  itemBuilder: (_) {
                    final isStaging = _baseUri.host == 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';
                    return [
                      if (isStaging) const PopupMenuItem(value: 'diagnostics', child: ListTile(
                        leading: Icon(Icons.health_and_safety_outlined), title: Text('Diagnóstico de conexión'), dense: true)),
                      if (isStaging) const PopupMenuItem(value: 'browser', child: ListTile(
                        leading: Icon(Icons.travel_explore), title: Text('Navegación web de Sara'), dense: true)),
                      const PopupMenuItem(value: 'web', child: ListTile(
                        leading: Icon(Icons.vpn_key_outlined), title: Text('API web y credenciales'), dense: true)),
                      if (isStaging) const PopupMenuItem(value: 'vault', child: ListTile(
                        leading: Icon(Icons.lock_outline), title: Text('Bóveda segura de Sara'), dense: true)),
                      const PopupMenuItem(value: 'crypto', child: ListTile(
                        leading: Icon(Icons.key), title: Text('Generador RSA y contraseñas'), dense: true)),
                    const PopupMenuItem(value: 'history', child: ListTile(
                      leading: Icon(Icons.history), title: Text('Ver historial'), dense: true)),
                    const PopupMenuItem(value: 'rename', child: ListTile(
                      leading: Icon(Icons.drive_file_rename_outline), title: Text('Cambiar nombre'), dense: true)),
                    const PopupMenuItem(value: 'image', child: ListTile(
                      leading: Icon(Icons.image_outlined), title: Text('Analizar imagen'), dense: true)),
                    const PopupMenuItem(value: 'video', child: ListTile(
                      leading: Icon(Icons.video_library_outlined), title: Text('Analizar vÃ­deo'), dense: true)),
                    const PopupMenuItem(value: 'guide', child: ListTile(
                      leading: Icon(Icons.assistant_outlined), title: Text('Guiarme paso a paso'), dense: true)),
                    const PopupMenuItem(value: 'do_it_for_me', child: ListTile(
                      leading: Icon(Icons.auto_awesome), title: Text('Hacerlo por mÃ­'), dense: true)),
                    const PopupMenuItem(value: 'tasks', child: ListTile(
                      leading: Icon(Icons.checklist_outlined), title: Text('Tareas autÃ³nomas'), dense: true)),
                    ];
                  },
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _messages.isEmpty
                ? _WelcomePanel(
                    onSuggestion: (text) {
                      _composer.text = text;
                      _send();
                    },
                    onImage: () => _open(SaraImageAnalysisScreen()),
                    onVideo: () => _open(SaraVideoAnalysisScreen()),
                  )
                : ListView.builder(
                    key: const ValueKey('sara-chat-messages'),
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(14, 18, 14, 18),
                    itemCount: _messages.length + (_sending ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == _messages.length) {
                        return const Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        );
                      }
                      final message = _messages[index];
                      return _MessageBubble(message: message);
                    },
                  ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Analizar imagen',
                      onPressed: _sending ? null : () => _open(SaraImageAnalysisScreen()),
                      icon: const Icon(Icons.image_outlined),
                    ),
                    IconButton(
                      tooltip: 'Analizar vÃ­deo',
                      onPressed: _sending ? null : () => _open(SaraVideoAnalysisScreen()),
                      icon: const Icon(Icons.video_library_outlined),
                    ),
                    const Spacer(),
                    FilterChip(
                      key: const ValueKey('sara-web-search-toggle'),
                      selected: _webSearch,
                      avatar: const Icon(Icons.travel_explore, size: 17),
                      label: const Text('Buscar en web'),
                      onSelected: _sending ? null : (value) => setState(() => _webSearch = value),
                    ),
                  ],
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('sara-chat-composer'),
                        controller: _composer,
                        minLines: 1,
                        maxLines: 5,
                        textCapitalization: TextCapitalization.sentences,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        decoration: InputDecoration(
                          hintText: 'Escribe a Saraâ¦',
                          filled: true,
                          fillColor: const Color(0xFF242132),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                        ),
                        onSubmitted: (_) => _send(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      key: const ValueKey('sara-chat-send'),
                      tooltip: 'Enviar mensaje',
                      onPressed: _sending ? null : _send,
                      icon: _sending
                          ? const SizedBox.square(dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.arrow_upward),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WelcomePanel extends StatelessWidget {
  const _WelcomePanel({
    required this.onSuggestion,
    required this.onImage,
    required this.onVideo,
  });

  final ValueChanged<String> onSuggestion;
  final VoidCallback onImage;
  final VoidCallback onVideo;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  color: const Color(0xFF5B4BDB).withOpacity(0.2),
                  borderRadius: BorderRadius.circular(26),
                ),
                child: const Icon(Icons.auto_awesome, size: 38, color: Color(0xFFB6A9FF)),
              ),
              const SizedBox(height: 18),
              const Text('Â¿En quÃ© te ayudo hoy?',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              const Text('Habla con Sara, analiza contenido y consulta informaciÃ³n.',
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 22),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.lightbulb_outline, size: 17),
                    label: const Text('ExplÃ­came algo'),
                    onPressed: () => onSuggestion('ExplÃ­came cÃ³mo funciona la inteligencia artificial.'),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.code, size: 17),
                    label: const Text('AyÃºdame con cÃ³digo'),
                    onPressed: () => onSuggestion('AyÃºdame a revisar y mejorar este cÃ³digo.'),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.search, size: 17),
                    label: const Text('Investiga un tema'),
                    onPressed: () => onSuggestion('Investiga las novedades de tecnologÃ­a mÃ¡s importantes.'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: onImage,
                    icon: const Icon(Icons.image_outlined),
                    label: const Text('Imagen'),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: onVideo,
                    icon: const Icon(Icons.video_library_outlined),
                    label: const Text('VÃ­deo'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});
  final _SaraChatMessage message;

  @override
  Widget build(BuildContext context) {
    final isSara = message.fromSara;
    return Align(
      alignment: isSara ? Alignment.centerLeft : Alignment.centerRight,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.84,
        ),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
        decoration: BoxDecoration(
          color: isSara ? const Color(0xFF242132) : const Color(0xFF5142B8),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isSara ? 5 : 18),
            bottomRight: Radius.circular(isSara ? 18 : 5),
          ),
        ),
        child: SelectableText(message.text, style: const TextStyle(height: 1.4)),
      ),
    );
  }
}
), '');
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) return null;
    return uri.toString();
  }

  bool _isGoogleAccountCreation(String prompt) {
    final value = prompt.toLowerCase();
    return (value.contains('google') || value.contains('gmail')) &&
        RegExp(r'\b(?:crear|crea|registra|abrir|abre)\b').hasMatch(value) &&
        RegExp(r'\b(?:cuenta|account|gmail)\b').hasMatch(value);
  }

  Future<void> _send() async {
    final prompt = _composer.text.trim();
    if (prompt.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
      _messages.add(_SaraChatMessage(text: prompt, fromSara: false));
      _composer.clear();
    });
    _jumpToBottom();
    try {
      final appAction = await _request(
        '/v1/app/actions/resolve',
        method: 'POST',
        body: {'prompt': prompt},
      );
      final action = appAction['action'];
      if (action is Map<String, dynamic> &&
          action['type'] == 'open_module' &&
          action['module'] is String) {
        final module = action['module'] as String;
        if (module == 'navigation_web') {
          if (mounted) {
            setState(() => _messages.add(const _SaraChatMessage(
              text: 'Abriendo Navegación Web mediante la API de Sara.',
              fromSara: true,
            )));
            _open(SaraBrowserScreen(uid: widget.uid, baseUri: _baseUri));
          }
        } else if (widget.onOpenModule != null &&
            const {'inicio', 'social', 'chat', 'mapas', 'documentos',
              'musica', 'descargas_ajustes', 'sara'}.contains(module)) {
          if (mounted) {
            setState(() => _messages.add(_SaraChatMessage(
              text: 'Abriendo el módulo $module mediante la API de Sara.',
              fromSara: true,
            )));
            widget.onOpenModule!(module);
          }
        } else {
          throw StateError('El módulo solicitado no está disponible.');
        }
        if (mounted) setState(() => _sending = false);
        _jumpToBottom();
        return;
      }
    } catch (_) {
      // The app-action API is additive: if it is unavailable, keep normal chat
      // and task routing available instead of blocking the conversation.
    }
    if (_isDirectTaskRequest(prompt)) {
      final googleSignup = _isGoogleAccountCreation(prompt);
      final gitLabApiTask = _isGitLabApiTask(prompt);
      final targetUrl = googleSignup
          ? 'https://accounts.google.com/signup'
          : _explicitTaskTargetUrl(prompt);
      final canStartInBrowser = targetUrl != null && !gitLabApiTask;
      final canStartAutomatically = canStartInBrowser || gitLabApiTask;
      final initialMode = gitLabApiTask
          ? 'auto'
          : canStartInBrowser ? 'do_it_for_me' : 'guide';
      if (mounted) {
        setState(() => _messages.add(_SaraChatMessage(
          text: gitLabApiTask
              ? 'He reconocido una operación de GitLab. La enviaré mediante la API oficial, sin pedirte una URL. Sara solicitará tu autorización antes de crear el repositorio.'
              : canStartInBrowser
                  ? 'He reconocido una tarea para el navegador. La enviaré a Tareas autónomas; Sara te pedirá intervenir si aparece una verificación o una acción sensible.'
                  : 'He reconocido una tarea. Para que Sara pueda navegar automáticamente, indica el enlace HTTPS del sitio. Mientras tanto puedes prepararla en Tareas de Sara.',
          fromSara: true,
        )));
        _open(Scaffold(
          appBar: AppBar(title: const Text('Sara · Ejecutar tarea')),
          body: SaraTasksScreen(
            baseUri: _baseUri,
            initialExecutionMode: initialMode,
            initialPrompt: prompt,
            initialTargetUrl: gitLabApiTask ? null : targetUrl,
            autoStartTask: canStartAutomatically,
          ),
        ));
      }
      if (mounted) setState(() => _sending = false);
      _jumpToBottom();
      return;
    }
    try {
      final payload = <String, dynamic>{
        'prompt': prompt,
        'web_search': _webSearch,
        if (_conversationId != null) 'conversation_id': _conversationId,
      };
      final result = await _request('/v1/chat', method: 'POST', body: payload);
      if (result['status'] == 'approval_required') {
        if (mounted) {
          setState(() => _messages.add(const _SaraChatMessage(
            text: 'Esta solicitud requiere autorizaciÃ³n adicional. No he ejecutado ninguna acciÃ³n.',
            fromSara: true,
          )));
        }
      } else {
        final answer = result['answer'];
        final conversationId = result['conversation_id'];
        if (answer is! String || answer.trim().isEmpty) {
          throw StateError('Sara no devolviÃ³ una respuesta.');
        }
        if (conversationId is String && conversationId.isNotEmpty) {
          _conversationId = conversationId;
        }
        if (mounted) setState(() => _messages.add(_SaraChatMessage(text: answer, fromSara: true)));
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().replaceFirst('Bad state: ', '');
          _messages.removeLast();
          _composer.text = prompt;
        });
      }
    } finally {
      if (mounted) setState(() => _sending = false);
      _jumpToBottom();
    }
  }

  void _newConversation() {
    setState(() {
      _conversationId = null;
      _conversationTitle = 'Sara';
      _messages.clear();
      _error = null;
      _composer.clear();
    });
  }

  Future<void> _showHistory() async {
    try {
      final result = await _request('/v1/conversations');
      final rawItems = result['conversations'];
      if (rawItems is! List) throw StateError('La lista de conversaciones no es vÃ¡lida.');
      final conversations = rawItems.whereType<Map<String, dynamic>>().map((item) {
        return _SaraConversation(
          id: item['id'] as String,
          title: (item['title'] as String?)?.trim().isNotEmpty == true
              ? (item['title'] as String).trim()
              : 'ConversaciÃ³n sin tÃ­tulo',
          createdAt: item['created_at'] as String? ?? '',
        );
      }).toList();

      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * 0.72,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: Text('Historial de chats',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                ),
                Expanded(
                  child: conversations.isEmpty
                      ? const Center(child: Text('TodavÃ­a no tienes conversaciones guardadas.'))
                      : ListView.separated(
                          itemCount: conversations.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final item = conversations[index];
                            final selected = item.id == _conversationId;
                            return ListTile(
                              leading: Icon(selected ? Icons.chat : Icons.chat_bubble_outline),
                              title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text(item.createdAt.isEmpty ? 'ConversaciÃ³n guardada' : item.createdAt),
                              trailing: selected ? const Icon(Icons.check_circle_outline) : null,
                              onTap: () {
                                Navigator.of(sheetContext).pop();
                                _openConversation(item.id);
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
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    }
  }

  Future<void> _openConversation(String id) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final result = await _request('/v1/conversations/$id');
      final conversation = result['conversation'];
      final rawMessages = result['messages'];
      if (conversation is! Map<String, dynamic> || rawMessages is! List) {
        throw StateError('No se pudo recuperar esta conversaciÃ³n.');
      }
      final restored = <_SaraChatMessage>[];
      for (final item in rawMessages.whereType<Map<String, dynamic>>()) {
        final role = item['role'];
        final content = item['content'];
        if ((role == 'user' || role == 'assistant') && content is String) {
          restored.add(_SaraChatMessage(text: content, fromSara: role == 'assistant'));
        }
      }
      if (!mounted) return;
      setState(() {
        _conversationId = id;
        _conversationTitle = (conversation['title'] as String?)?.trim().isNotEmpty == true
            ? (conversation['title'] as String).trim()
            : 'Sara';
        _messages
          ..clear()
          ..addAll(restored);
        _composer.clear();
      });
      _jumpToBottom();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _renameConversation() async {
    final id = _conversationId;
    if (id == null || _sending) {
      setState(() => _error = 'Primero abre o inicia una conversaciÃ³n para cambiar su nombre.');
      return;
    }
    final controller = TextEditingController(text: _conversationTitle == 'Sara' ? '' : _conversationTitle);
    final title = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cambiar nombre del chat'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 120,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Nombre de la conversaciÃ³n'),
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (title == null || title.trim().isEmpty || !mounted) return;
    try {
      final result = await _request('/v1/conversations/$id', method: 'PATCH', body: {'title': title.trim()});
      final conversation = result['conversation'];
      if (conversation is! Map<String, dynamic>) throw StateError('No se pudo guardar el nombre.');
      if (mounted) setState(() => _conversationTitle = conversation['title'] as String? ?? title.trim());
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    }
  }

  void _jumpToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  void _open(Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(Icons.auto_awesome, color: colorScheme.onPrimaryContainer),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Sara', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                      Text(
                        'Asistente de OmniStudio Â· ${_baseUri.host == 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev' ? 'Staging' : 'No permitido'}',
                        style: const TextStyle(fontSize: 11, color: Colors.white60),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const ValueKey('sara-new-chat'),
                  tooltip: 'Nueva conversaciÃ³n',
                  onPressed: _sending ? null : _newConversation,
                  icon: const Icon(Icons.add_comment_outlined),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Herramientas de Sara',
                  onSelected: (value) {
                    switch (value) {
                      case 'diagnostics':
                        _open(SaraConnectionDiagnosticsScreen(uid: widget.uid, baseUri: _baseUri, client: widget.client, tokenProvider: widget.tokenProvider));
                        break;
                      case 'browser':
                        _open(SaraBrowserScreen(uid: widget.uid, baseUri: _baseUri));
                        break;
                      case 'image':
                        _open(SaraImageAnalysisScreen());
                        break;
                      case 'video':
                        _open(SaraVideoAnalysisScreen());
                        break;
                      case 'web':
                        _open(SaraWebCredentialsScreen(uid: widget.uid, baseUri: _baseUri, client: widget.client, tokenProvider: widget.tokenProvider));
                        break;
                      case 'vault':
                        _open(const SaraVaultScreen());
                        break;
                      case 'crypto':
                        _open(SaraCryptoGeneratorScreen(baseUri: _baseUri, client: widget.client, tokenProvider: widget.tokenProvider));
                        break;
                      case 'history':
                        _showHistory();
                        break;
                      case 'rename':
                        _renameConversation();
                        break;
                      case 'tasks':
                      case 'guide':
                      case 'do_it_for_me':
                        _open(Scaffold(
                          appBar: AppBar(
                            title: Text(value == 'do_it_for_me'
                                ? 'Sara Â· Hazlo por mÃ­'
                                : value == 'guide' ? 'Sara Â· GuÃ­ame' : 'Tareas autÃ³nomas'),
                          ),
                          body: SaraTasksScreen(
                            baseUri: _baseUri,
                            initialExecutionMode: value == 'do_it_for_me'
                                ? 'do_it_for_me'
                                : 'guide',
                          ),
                        ));
                        break;
                    }
                  },
                  itemBuilder: (_) {
                    final isStaging = _baseUri.host == 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';
                    return [
                      if (isStaging) const PopupMenuItem(value: 'diagnostics', child: ListTile(
                        leading: Icon(Icons.health_and_safety_outlined), title: Text('Diagnóstico de conexión'), dense: true)),
                      if (isStaging) const PopupMenuItem(value: 'browser', child: ListTile(
                        leading: Icon(Icons.travel_explore), title: Text('Navegación web de Sara'), dense: true)),
                      const PopupMenuItem(value: 'web', child: ListTile(
                        leading: Icon(Icons.vpn_key_outlined), title: Text('API web y credenciales'), dense: true)),
                      if (isStaging) const PopupMenuItem(value: 'vault', child: ListTile(
                        leading: Icon(Icons.lock_outline), title: Text('Bóveda segura de Sara'), dense: true)),
                      const PopupMenuItem(value: 'crypto', child: ListTile(
                        leading: Icon(Icons.key), title: Text('Generador RSA y contraseñas'), dense: true)),
                    const PopupMenuItem(value: 'history', child: ListTile(
                      leading: Icon(Icons.history), title: Text('Ver historial'), dense: true)),
                    const PopupMenuItem(value: 'rename', child: ListTile(
                      leading: Icon(Icons.drive_file_rename_outline), title: Text('Cambiar nombre'), dense: true)),
                    const PopupMenuItem(value: 'image', child: ListTile(
                      leading: Icon(Icons.image_outlined), title: Text('Analizar imagen'), dense: true)),
                    const PopupMenuItem(value: 'video', child: ListTile(
                      leading: Icon(Icons.video_library_outlined), title: Text('Analizar vÃ­deo'), dense: true)),
                    const PopupMenuItem(value: 'guide', child: ListTile(
                      leading: Icon(Icons.assistant_outlined), title: Text('Guiarme paso a paso'), dense: true)),
                    const PopupMenuItem(value: 'do_it_for_me', child: ListTile(
                      leading: Icon(Icons.auto_awesome), title: Text('Hacerlo por mÃ­'), dense: true)),
                    const PopupMenuItem(value: 'tasks', child: ListTile(
                      leading: Icon(Icons.checklist_outlined), title: Text('Tareas autÃ³nomas'), dense: true)),
                    ];
                  },
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _messages.isEmpty
                ? _WelcomePanel(
                    onSuggestion: (text) {
                      _composer.text = text;
                      _send();
                    },
                    onImage: () => _open(SaraImageAnalysisScreen()),
                    onVideo: () => _open(SaraVideoAnalysisScreen()),
                  )
                : ListView.builder(
                    key: const ValueKey('sara-chat-messages'),
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(14, 18, 14, 18),
                    itemCount: _messages.length + (_sending ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == _messages.length) {
                        return const Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        );
                      }
                      final message = _messages[index];
                      return _MessageBubble(message: message);
                    },
                  ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Analizar imagen',
                      onPressed: _sending ? null : () => _open(SaraImageAnalysisScreen()),
                      icon: const Icon(Icons.image_outlined),
                    ),
                    IconButton(
                      tooltip: 'Analizar vÃ­deo',
                      onPressed: _sending ? null : () => _open(SaraVideoAnalysisScreen()),
                      icon: const Icon(Icons.video_library_outlined),
                    ),
                    const Spacer(),
                    FilterChip(
                      key: const ValueKey('sara-web-search-toggle'),
                      selected: _webSearch,
                      avatar: const Icon(Icons.travel_explore, size: 17),
                      label: const Text('Buscar en web'),
                      onSelected: _sending ? null : (value) => setState(() => _webSearch = value),
                    ),
                  ],
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('sara-chat-composer'),
                        controller: _composer,
                        minLines: 1,
                        maxLines: 5,
                        textCapitalization: TextCapitalization.sentences,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        decoration: InputDecoration(
                          hintText: 'Escribe a Saraâ¦',
                          filled: true,
                          fillColor: const Color(0xFF242132),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                        ),
                        onSubmitted: (_) => _send(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      key: const ValueKey('sara-chat-send'),
                      tooltip: 'Enviar mensaje',
                      onPressed: _sending ? null : _send,
                      icon: _sending
                          ? const SizedBox.square(dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.arrow_upward),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WelcomePanel extends StatelessWidget {
  const _WelcomePanel({
    required this.onSuggestion,
    required this.onImage,
    required this.onVideo,
  });

  final ValueChanged<String> onSuggestion;
  final VoidCallback onImage;
  final VoidCallback onVideo;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  color: const Color(0xFF5B4BDB).withOpacity(0.2),
                  borderRadius: BorderRadius.circular(26),
                ),
                child: const Icon(Icons.auto_awesome, size: 38, color: Color(0xFFB6A9FF)),
              ),
              const SizedBox(height: 18),
              const Text('Â¿En quÃ© te ayudo hoy?',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              const Text('Habla con Sara, analiza contenido y consulta informaciÃ³n.',
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 22),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.lightbulb_outline, size: 17),
                    label: const Text('ExplÃ­came algo'),
                    onPressed: () => onSuggestion('ExplÃ­came cÃ³mo funciona la inteligencia artificial.'),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.code, size: 17),
                    label: const Text('AyÃºdame con cÃ³digo'),
                    onPressed: () => onSuggestion('AyÃºdame a revisar y mejorar este cÃ³digo.'),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.search, size: 17),
                    label: const Text('Investiga un tema'),
                    onPressed: () => onSuggestion('Investiga las novedades de tecnologÃ­a mÃ¡s importantes.'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: onImage,
                    icon: const Icon(Icons.image_outlined),
                    label: const Text('Imagen'),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: onVideo,
                    icon: const Icon(Icons.video_library_outlined),
                    label: const Text('VÃ­deo'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});
  final _SaraChatMessage message;

  @override
  Widget build(BuildContext context) {
    final isSara = message.fromSara;
    return Align(
      alignment: isSara ? Alignment.centerLeft : Alignment.centerRight,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.84,
        ),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
        decoration: BoxDecoration(
          color: isSara ? const Color(0xFF242132) : const Color(0xFF5142B8),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isSara ? 5 : 18),
            bottomRight: Radius.circular(isSara ? 18 : 5),
          ),
        ),
        child: SelectableText(message.text, style: const TextStyle(height: 1.4)),
      ),
    );
  }
}
