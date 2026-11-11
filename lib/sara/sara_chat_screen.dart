import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'sara_image_analysis_screen.dart';
import 'sara_tasks_screen.dart';
import 'sara_video_analysis_screen.dart';

/// Conversational Sara interface for Android and iOS.
/// Conversations are persisted by the authenticated Cloudflare Worker.
class SaraChatScreen extends StatefulWidget {
  const SaraChatScreen({
    super.key,
    required this.uid,
    this.baseUri,
    this.client,
    this.tokenProvider,
  });

  final String uid;
  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;

  static const String stagingUrl =
      'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';

  @override
  State<SaraChatScreen> createState() => _SaraChatScreenState();
}

class _SaraChatMessage {
  const _SaraChatMessage({required this.text, required this.fromSara});
  final String text;
  final bool fromSara;
}

class _SaraChatScreenState extends State<SaraChatScreen> {
  late final Uri _baseUri = widget.baseUri ?? Uri.parse(SaraChatScreen.stagingUrl);
  late final http.Client _client = widget.client ?? http.Client();
  final TextEditingController _composer = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_SaraChatMessage> _messages = [];
  String? _conversationId;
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
      if (value.isEmpty) throw StateError('No se pudo validar tu sesión.');
      return value;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != widget.uid) {
      throw StateError('Inicia sesión para conversar con Sara.');
    }
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) throw StateError('No se pudo validar tu sesión.');
    return value;
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    if (_baseUri.scheme != 'https' ||
        _baseUri.host != 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev' ||
        _baseUri.userInfo.isNotEmpty) {
      throw StateError('Sara está configurada para el entorno staging.');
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
        : await _client.get(uri, headers: headers).timeout(const Duration(seconds: 30));
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Sara devolvió una respuesta inválida.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String ? decoded['error'] as String : 'request_failed';
      throw StateError('Sara respondió: $code (${response.statusCode}).');
    }
    return decoded;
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
      final payload = <String, dynamic>{
        'prompt': prompt,
        'web_search': _webSearch,
        if (_conversationId != null) 'conversation_id': _conversationId,
      };
      final result = await _request('/v1/chat', method: 'POST', body: payload);
      if (result['status'] == 'approval_required') {
        if (mounted) {
          setState(() => _messages.add(const _SaraChatMessage(
            text: 'Esta solicitud requiere autorización adicional. No he ejecutado ninguna acción.',
            fromSara: true,
          )));
        }
      } else {
        final answer = result['answer'];
        final conversationId = result['conversation_id'];
        if (answer is! String || answer.trim().isEmpty) {
          throw StateError('Sara no devolvió una respuesta.');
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
      _messages.clear();
      _error = null;
      _composer.clear();
    });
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
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Sara', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                      Text('Asistente de OmniStudio · Staging',
                          style: TextStyle(fontSize: 11, color: Colors.white60)),
                    ],
                  ),
                ),
                IconButton(
                  key: const ValueKey('sara-new-chat'),
                  tooltip: 'Nueva conversación',
                  onPressed: _sending ? null : _newConversation,
                  icon: const Icon(Icons.add_comment_outlined),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Herramientas de Sara',
                  onSelected: (value) {
                    switch (value) {
                      case 'image':
                        _open(SaraImageAnalysisScreen());
                        break;
                      case 'video':
                        _open(SaraVideoAnalysisScreen());
                        break;
                      case 'tasks':
                        _open(const Scaffold(
                          appBar: null,
                          body: SaraTasksScreen(),
                        ));
                        break;
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'image', child: ListTile(
                      leading: Icon(Icons.image_outlined), title: Text('Analizar imagen'), dense: true)),
                    PopupMenuItem(value: 'video', child: ListTile(
                      leading: Icon(Icons.video_library_outlined), title: Text('Analizar vídeo'), dense: true)),
                    PopupMenuItem(value: 'tasks', child: ListTile(
                      leading: Icon(Icons.checklist_outlined), title: Text('Tareas autónomas'), dense: true)),
                  ],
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
                      tooltip: 'Analizar vídeo',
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
                          hintText: 'Escribe a Sara…',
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
              const Text('¿En qué te ayudo hoy?',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              const Text('Habla con Sara, analiza contenido y consulta información.',
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 22),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.lightbulb_outline, size: 17),
                    label: const Text('Explícame algo'),
                    onPressed: () => onSuggestion('Explícame cómo funciona la inteligencia artificial.'),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.code, size: 17),
                    label: const Text('Ayúdame con código'),
                    onPressed: () => onSuggestion('Ayúdame a revisar y mejorar este código.'),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.search, size: 17),
                    label: const Text('Investiga un tema'),
                    onPressed: () => onSuggestion('Investiga las novedades de tecnología más importantes.'),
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
                    label: const Text('Vídeo'),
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
