import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'sara_universal_connectors_screen.dart';
import 'sara_provider_pending_action.dart';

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
    Map<String, String>? extraHeaders,
    bool allowApprovalResponse = false,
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
      ...?extraHeaders,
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
    if ((response.statusCode < 200 || response.statusCode >= 300) &&
        !(allowApprovalResponse && response.statusCode == 202)) {
      final code = decoded['error'] is String
          ? decoded['error'] as String
          : 'request_failed';
      throw StateError('Sara respondió: $code (${response.statusCode}).');
    }
    return decoded;
  }

  String _safeError(Object error) =>
      error.toString().replaceFirst('Bad state: ', '');

  Map<String, dynamic>? _quickReminderPayload(String prompt) {
    final patterns = [
      RegExp(
        r'(?:recu[eé]rdame|recordarme|av[ií]same|que me recuerde)\s+(.+?)\s+(?:en|dentro de)\s+(\d+)\s+(minutos?|horas?|d[ií]as?)',
        caseSensitive: false,
      ),
      RegExp(
        r'(?:para\s+)?dentro de\s+(\d+)\s+(minutos?|horas?|d[ií]as?)\s+(?:que me recuerde|para)\s+(.+)',
        caseSensitive: false,
      ),
    ];
    String? reminder;
    int? amount;
    String? unit;
    final first = patterns[0].firstMatch(prompt);
    final second = patterns[1].firstMatch(prompt);
    if (first != null) {
      reminder = first.group(1)?.trim();
      amount = int.tryParse(first.group(2) ?? '');
      unit = first.group(3)?.toLowerCase();
    } else if (second != null) {
      amount = int.tryParse(second.group(1) ?? '');
      unit = second.group(2)?.toLowerCase();
      reminder = second.group(3)?.trim();
    }
    if (reminder == null || reminder.isEmpty || amount == null || amount < 1) return null;
    final multiplier = unit!.startsWith('min') ? 1 : unit.startsWith('hora') ? 60 : 1440;
    final minutes = amount * multiplier;
    if (minutes > 30 * 24 * 60) return null;
    final runAt = DateTime.now().add(Duration(minutes: minutes));
    final clock = '${runAt.hour.toString().padLeft(2, '0')}:${runAt.minute.toString().padLeft(2, '0')}';
    return {
      'prompt': 'Recordatorio: $reminder',
      'schedule_type': 'once',
      'timezone': 'America/Costa_Rica',
      'local_time': clock,
      'weekdays': <int>[],
      'run_at': runAt.toUtc().toIso8601String(),
    };
  }

  Future<bool> _sendQuickReminder(String prompt) async {
    final payload = _quickReminderPayload(prompt);
    if (payload == null) return false;
    setState(() {
      _sending = true;
      _error = null;
      _messages = [..._messages, {'role': 'user', 'content': prompt}];
    });
    _prompt.clear();
    _scrollToEnd();
    try {
      final data = await _request('/v1/schedules', method: 'POST', body: payload);
      final schedule = data['schedule'];
      if (schedule is! Map) throw StateError('El servidor no confirmó la programación.');
      final runAt = DateTime.parse(schedule['run_at'] as String).toLocal();
      final when = '${runAt.day.toString().padLeft(2, '0')}/${runAt.month.toString().padLeft(2, '0')}/${runAt.year} a las ${runAt.hour.toString().padLeft(2, '0')}:${runAt.minute.toString().padLeft(2, '0')}';
      if (mounted) {
        setState(() {
          _messages = [..._messages, {
            'role': 'assistant',
            'content': 'Listo. El recordatorio quedó programado para $when (hora de Costa Rica). Se ejecutará desde la nube aunque cierres OmniStudio.',
          }];
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = _safeError(error);
          _messages = [..._messages, {
            'role': 'assistant',
            'content': 'No pude crear el recordatorio. El servidor no confirmó la programación.',
          }];
        });
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
    _scrollToEnd();
    return true;
  }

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

    if (await _sendQuickReminder(prompt)) return;

    final connectMatch = RegExp(
      r'\b(?:quiero\s+(?:dar\s+(?:acceso|api)|agregar|agrega|añadir|añade|conectar|integrar)|necesito\s+(?:conectar|integrar|dar\s+acceso)|(?:conecta|conectar|integrar|integra|configura|agrega|añade|vincula|autoriza))\s+(?:(?:la|el|una|un)\s+)?(?:(?:api|plataforma|servicio|integracion|integración)\s+(?:de|del|para)\s+|(?:api|plataforma|servicio)\s+|(?:con|a)\s+)?(.+)',
      caseSensitive: false,
    ).firstMatch(prompt);

    if (connectMatch != null) {
      final provider = connectMatch.group(1)!
          .replaceAll(RegExp(r'[.!?]+$'), '')
          .trim();
      if (provider.isNotEmpty && provider.length <= 100) {
        setState(() {
          _messages = [
            ..._messages,
            {'role': 'user', 'content': prompt},
            {
              'role': 'assistant',
              'content': 'Completa este formulario para solicitar la conexión con $provider. Usa una credencial específica de API; no introduzcas tu contraseña personal. Los servicios OAuth deben autorizarse mediante el flujo oficial del proveedor.',
              'connect_provider': provider,
            },
          ];
        });
        _prompt.clear();
        _scrollToEnd();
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
      }, allowApprovalResponse: true);
      if (data['status'] == 'needs_details') {
        final clarification = data['answer'];
        if (mounted) {
          setState(() {
            _messages = [..._messages, {
              'role': 'assistant',
              'content': clarification is String && clarification.trim().isNotEmpty
                  ? clarification
                  : 'Necesito algunos detalles más para preparar la operación de forma segura.',
            }];
          });
        }
      } else if (data['status'] == 'approval_required') {
        final conversationId = data['conversation_id'];
        if (conversationId is String) _conversationId = conversationId;
        final pendingAction = data['pending_action'];
        if (pendingAction is Map) {
          if (mounted) {
            setState(() {
              _messages = [..._messages, {
                'role': 'assistant',
                'content': data['answer'] is String
                    ? data['answer'] as String
                    : 'Revisa los detalles de la acción y confirma si deseas ejecutarla.',
                'chat_pending_action': Map<String, dynamic>.from(pendingAction),
                'chat_pending_action_status': 'pending',
              }];
            });
          }
        } else {
        final providerAction = data['provider_action'];
        if (providerAction is Map) {
          if (mounted) {
            setState(() {
              _messages = [..._messages, {
                'role': 'assistant',
                'content': 'Sara preparó una acción de GitHub. Revisa los detalles y confirma si deseas ejecutarla. No se realizará ningún cambio hasta que pulses Aprobar.',
                'provider_action': Map<String, dynamic>.from(providerAction),
                'provider_action_status': 'pending',
              }];
            });
          }
        } else {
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
        }
        }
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
              _conversationTitle = prompt.length > 48
                  ? '${prompt.substring(0, 48)}…'
                  : prompt;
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

  Future<void> _approveChatProviderAction(Map<String, dynamic> message) async {
    final raw = message['chat_pending_action'];
    if (raw is! Map || _sending) return;
    final pending = SaraProviderPendingAction.fromJson(
      Map<String, dynamic>.from(raw),
    );
    if (!pending.isSupported ||
        pending.approvalId.isEmpty ||
        pending.idempotencyKey.isEmpty ||
        pending.details.isEmpty) {
      setState(() {
        message['chat_pending_action_status'] = 'failed';
        message['content'] = 'La solicitud de aprobación está incompleta. Vuelve a pedirle la acción a Sara.';
      });
      return;
    }
    setState(() => message['chat_pending_action_status'] = 'processing');
    try {
      late final Map<String, dynamic> response;
      if (pending.provider == 'custom_api') {
        final connectorId = pending.details['connector_id']?.toString() ?? '';
        if (connectorId.isEmpty) {
          throw StateError('Falta el identificador de la API conectada.');
        }
        await _request(
          '/v1/integrations/api/' + connectorId + '/approvals/' + pending.approvalId + '/confirm',
          method: 'POST',
          body: const <String, dynamic>{},
        );
        final operation = Map<String, dynamic>.from(pending.details)
          ..remove('connector_id')
          ..['approval_id'] = pending.approvalId;
        response = await _request(
          '/v1/integrations/api/' + connectorId + '/execute',
          method: 'POST',
          body: operation,
          extraHeaders: {'Idempotency-Key': pending.idempotencyKey},
        );
      } else {
        response = await _request(
          '/v1/chat/actions/execute',
          method: 'POST',
          body: pending.toExecuteJson(),
        );
      }
      final result = response['result'];
      if (result is! Map) throw StateError('El servidor no confirmó el resultado.');
      if (result['ok'] == false) {
        throw StateError('La API respondió con error HTTP ${result['status'] ?? 'desconocido'}.');
      }
      final htmlUrl = result['html_url']?.toString();
      final sent = result['sent'] == true || result['ok'] == true;
      final successText = pending.provider == 'github' &&
              htmlUrl != null &&
              htmlUrl.startsWith('https://')
          ? 'Repositorio creado correctamente: $htmlUrl'
          : pending.provider == 'slack' && sent
              ? 'Acción completada correctamente en Slack.'
              : 'La acción fue ejecutada y confirmada por el proveedor.';
      if (!mounted) return;
      setState(() {
        message['chat_pending_action_status'] = 'completed';
        message['content'] = successText;
        message['chat_pending_action'] = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        message['chat_pending_action_status'] = 'failed';
        message['content'] = 'No se pudo completar la acción. La aprobación pudo vencer o el proveedor pudo rechazarla. ${_safeError(error)}';
        message['chat_pending_action'] = null;
      });
    }
  }

  void _cancelChatProviderAction(Map<String, dynamic> message) {
    if (message['chat_pending_action'] is! Map) return;
    setState(() {
      message['chat_pending_action_status'] = 'cancelled';
      message['chat_pending_action'] = null;
      message['content'] = 'Acción cancelada. OmniStudio no la ejecutó. La aprobación pendiente caducará automáticamente en el servidor.';
    });
  }

  Widget _chatProviderApprovalCard(Map<String, dynamic> message) {
    final raw = message['chat_pending_action'];
    if (raw is! Map) return const SizedBox.shrink();
    final action = SaraProviderPendingAction.fromJson(
      Map<String, dynamic>.from(raw),
    );
    final details = action.details;
    final expires = DateTime.tryParse(action.expiresAt)?.toLocal();
    final status = message['chat_pending_action_status']?.toString() ?? 'pending';
    final statusText = switch (status) {
      'processing' => 'Ejecutando…',
      'completed' => 'Completada',
      'cancelled' => 'Cancelada',
      'failed' => 'No completada',
      _ => 'Pendiente de tu confirmación',
    };
    final providerLabel = switch (action.provider) {
      'github' => 'GitHub',
      'slack' => 'Slack',
      'custom_api' => 'API conectada',
      _ => action.provider.isEmpty ? 'Proveedor' : action.provider,
    };
    final actionLabel = switch (action.action) {
      'create_repository' => 'Crear repositorio',
      'create_branch' => 'Crear rama',
      'create_issue' => 'Crear issue',
      'create_pull_request' => 'Crear pull request',
      'write_file' => 'Escribir archivo',
      'comment_issue' => 'Comentar issue',
      'update_issue' => 'Actualizar issue',
      'update_pull_request' => 'Actualizar pull request',
      'merge_pull_request' => 'Fusionar pull request',
      'create_release' => 'Crear release',
      'workflow_dispatch' => 'Ejecutar workflow',
      'create_review' => 'Enviar revisión',
      'api_request' => 'Solicitud API',
      'send_message' => 'Enviar mensaje',
      'thread_reply' => 'Responder en hilo',
      'reaction_add' => 'Añadir reacción',
      'reaction_remove' => 'Quitar reacción',
      'pin_message' => 'Fijar mensaje',
      'unpin_message' => 'Desfijar mensaje',
      _ => action.action,
    };
    final sensitiveKey = RegExp(
      r'(token|secret|password|passwd|api.?key|authorization|credential|private.?key|refresh.?token)',
      caseSensitive: false,
    );
    Object? redactSensitive(Object? value, [String? key]) {
      if (key != null && sensitiveKey.hasMatch(key)) return '•••••••• (dato oculto)';
      if (value is Map) {
        return value.map((entryKey, entryValue) => MapEntry(
          entryKey.toString(),
          redactSensitive(entryValue, entryKey.toString()),
        ));
      }
      if (value is List) return value.map((item) => redactSensitive(item)).toList();
      if (value is String && value.length > 3000) return '${value.substring(0, 3000)}…';
      return value;
    }
    String safeValue(Object? value) {
      if (value == null) return '—';
      final safe = redactSensitive(value);
      if (safe is Map || safe is List) return const JsonEncoder.withIndent('  ').convert(safe);
      return safe.toString();
    }
    final visibleDetails = details.entries
        .where((entry) => !{'action', 'approval_id', 'idempotency_key', 'expires_at'}.contains(entry.key))
        .toList();
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFF7566C8)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.verified_user_outlined, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text('Aprobación: $providerLabel',
                style: const TextStyle(fontWeight: FontWeight.w700))),
          ]),
          const SizedBox(height: 4),
          Text('Acción: $actionLabel'),
          const SizedBox(height: 8),
          ...visibleDetails.map((entry) {
            final isSensitive = sensitiveKey.hasMatch(entry.key);
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entry.key.replaceAll('_', ' '),
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  SelectableText(isSensitive ? '•••••••• (dato oculto)' : safeValue(entry.value)),
                ],
              ),
            );
          }),
          if (expires != null) Text('Esta aprobación vence: ${expires.toString()}'),
          const SizedBox(height: 8),
          Text(statusText, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (status == 'pending' && action.isSupported) Row(children: [
            Expanded(child: OutlinedButton(
              onPressed: () => _cancelChatProviderAction(message),
              child: const Text('Cancelar'),
            )),
            const SizedBox(width: 8),
            Expanded(child: FilledButton(
              onPressed: _sending ? null : () => _approveChatProviderAction(message),
              child: const Text('Confirmar y ejecutar'),
            )),
          ]),
          if (status == 'pending' && !action.isSupported)
            const Text('Esta acción todavía no está habilitada para ejecución desde el chat. No se ejecutará.'),
          if (status == 'processing') const LinearProgressIndicator(),
        ],
      ),
    );
  }

  Future<void> _approveGithubAction(Map<String, dynamic> message) async {
    final action = message['provider_action'];
    if (action is! Map) return;
    final proposal = Map<String, dynamic>.from(action);
    final approvalId = proposal['approval_id']?.toString() ?? '';
    final details = proposal['details'];
    if (approvalId.isEmpty || details is! Map) return;
    final payload = Map<String, dynamic>.from(details)..['approval_id'] = approvalId;
    setState(() => message['provider_action_status'] = 'processing');
    try {
      final result = await _request(
        '/v1/integrations/github/repository-actions',
        method: 'POST',
        body: payload,
        extraHeaders: {'idempotency-key': 'sara-$approvalId'},
      );
      if (!mounted) return;
      setState(() {
        message['provider_action_status'] = 'completed';
        message['content'] = 'Acción completada en GitHub: ${result['html_url']?.toString() ?? result['repository']?.toString() ?? 'operación confirmada'}';
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('GitHub confirmó la operación.')));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        message['provider_action_status'] = 'failed';
        message['content'] = 'No se pudo completar la acción: ${_safeError(error)}';
      });
    }
  }

  Future<void> _rejectGithubAction(Map<String, dynamic> message) async {
    final action = message['provider_action'];
    if (action is! Map) return;
    final approvalId = action['approval_id']?.toString() ?? '';
    if (approvalId.isEmpty) return;
    setState(() => message['provider_action_status'] = 'processing');
    try {
      await _request('/v1/integrations/github/repository-approvals/$approvalId', method: 'DELETE');
      if (!mounted) return;
      setState(() {
        message['provider_action_status'] = 'rejected';
        message['content'] = 'Acción rechazada. Sara no realizó cambios en GitHub.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        message['provider_action_status'] = 'failed';
        message['content'] = 'No se pudo registrar el rechazo: ${_safeError(error)}';
      });
    }
  }

  Widget _githubApprovalCard(Map<String, dynamic> message) {
    final action = message['provider_action'];
    if (action is! Map) return const SizedBox.shrink();
    final details = action['details'];
    final data = details is Map ? Map<String, dynamic>.from(details) : <String, dynamic>{};
    final kind = data['action']?.toString() ?? 'acción';
    final repo = data['owner'] != null && data['repo'] != null
        ? '${data['owner']}/${data['repo']}'
        : (data['name']?.toString() ?? 'Nuevo repositorio');
    final title = data['title']?.toString();
    final branch = data['branch']?.toString();
    final base = data['base_branch']?.toString();
    final head = data['head']?.toString();
    final targetBase = data['base']?.toString();
    final description = data['description']?.toString();
    final body = data['body']?.toString();
    final isPrivate = data['private'] == true;
    final baseSha = data['base_sha']?.toString();
    final status = message['provider_action_status']?.toString() ?? 'pending';
    final statusText = switch (status) {
      'processing' => 'Procesando…',
      'completed' => 'Completada',
      'rejected' => 'Rechazada',
      'failed' => 'No completada',
      _ => 'Pendiente de tu aprobación',
    };
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFF7566C8)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [
          Icon(Icons.verified_user_outlined, size: 18),
          SizedBox(width: 8),
          Text('Confirmación de GitHub', style: TextStyle(fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 8),
        Text('Operación: $kind'),
        Text('Destino: $repo'),
        if (title != null) Text('Título: $title'),
        if (branch != null) Text('Rama nueva: $branch'),
        if (base != null) Text('Rama base: $base'),
        if (head != null) Text('Origen del pull request: $head'),
        if (targetBase != null) Text('Destino del pull request: $targetBase'),
        if (kind == 'create_repository') Text('Visibilidad: ${isPrivate ? 'Privado' : 'Público'}'),
        if (description != null && description.isNotEmpty) Text('Descripción: $description'),
        if (body != null && body.isNotEmpty) Text('Contenido: $body'),
        if (baseSha != null) Text('Commit base: ${baseSha.substring(0, baseSha.length > 12 ? 12 : baseSha.length)}'),
        const SizedBox(height: 8),
        Text(statusText, style: const TextStyle(fontWeight: FontWeight.w600)),
        if (status == 'pending') Row(children: [
          Expanded(child: OutlinedButton(
            onPressed: () => _rejectGithubAction(message),
            child: const Text('Rechazar'),
          )),
          const SizedBox(width: 8),
          Expanded(child: FilledButton(
            onPressed: () => _approveGithubAction(message),
            child: const Text('Aprobar y ejecutar'),
          )),
        ]),
        if (status == 'processing') const LinearProgressIndicator(),
      ]),
    );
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
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [SelectableText(message['content'] as String? ?? ''), if (!isUser && message['connect_provider'] is String) ...[const SizedBox(height: 10), SaraUniversalConnectorsScreen(inlineMode: true, initialProvider: message['connect_provider'] as String)], if (!isUser && message['provider_action'] is Map) _githubApprovalCard(message), if (!isUser && message['chat_pending_action'] is Map) _chatProviderApprovalCard(message)]),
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
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [SelectableText(message['content'] as String? ?? ''), if (!isUser && message['connect_provider'] is String) ...[const SizedBox(height: 10), SaraUniversalConnectorsScreen(inlineMode: true, initialProvider: message['connect_provider'] as String)], if (!isUser && message['provider_action'] is Map) _githubApprovalCard(message), if (!isUser && message['chat_pending_action'] is Map) _chatProviderApprovalCard(message)]),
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
