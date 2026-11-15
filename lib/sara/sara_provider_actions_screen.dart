import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Explicit UI for the four OAuth provider write workflows.
/// Every write is previewed, separately confirmed, then executed with the same payload.
class SaraProviderActionsScreen extends StatefulWidget {
  const SaraProviderActionsScreen({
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

  @override
  State<SaraProviderActionsScreen> createState() => _SaraProviderActionsScreenState();
}

class _SaraProviderActionsScreenState extends State<SaraProviderActionsScreen> {
  late final Uri _baseUri = widget.baseUri ??
      Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev');
  late final http.Client _client = widget.client ?? http.Client();

  final _title = TextEditingController();
  final _start = TextEditingController();
  final _end = TextEditingController();
  final _description = TextEditingController();
  final _parentId = TextEditingController();
  final _guildId = TextEditingController();
  final _channelId = TextEditingController();
  final _threadTs = TextEditingController();
  final _message = TextEditingController();

  String _provider = 'google';
  String _notionAction = 'create';
  String _discordAction = 'send';
  String _slackAction = 'read';
  bool _busy = false;
  String? _error;
  String? _result;

  @override
  void dispose() {
    _title.dispose();
    _start.dispose();
    _end.dispose();
    _description.dispose();
    _parentId.dispose();
    _guildId.dispose();
    _channelId.dispose();
    _threadTs.dispose();
    _message.dispose();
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
      throw StateError('Inicia sesión para ejecutar acciones.');
    }
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) throw StateError('No se pudo validar tu sesión.');
    return value;
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String method = 'POST',
    Map<String, dynamic>? body,
    Map<String, String>? extraHeaders,
  }) async {
    const hosts = {
      'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
    };
    if (_baseUri.scheme != 'https' || !hosts.contains(_baseUri.host) ||
        _baseUri.userInfo.isNotEmpty || _baseUri.hasQuery || _baseUri.hasFragment) {
      throw StateError('Solo se permiten los Workers oficiales de Sara.');
    }
    final headers = {
      'accept': 'application/json',
      'authorization': 'Bearer ${await _token()}',
      'content-type': 'application/json',
      ...?extraHeaders,
    };
    final uri = _baseUri.resolve(path);
    final response = await (method == 'GET'
        ? _client.get(uri, headers: headers)
        : method == 'PATCH'
            ? _client.patch(uri, headers: headers, body: jsonEncode(body))
            : _client.post(uri, headers: headers, body: jsonEncode(body)))
        .timeout(const Duration(seconds: 30));
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) throw StateError('Respuesta inválida del servidor.');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String ? decoded['error'] as String : 'request_failed';
      throw StateError('$code (${response.statusCode})');
    }
    return decoded;
  }

  String _microsoftLocalDateTime(String value) {
    final match = RegExp(
      r'^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})?$',
    ).firstMatch(value.trim());
    if (match == null) {
      throw StateError('Usa fecha y hora ISO 8601, por ejemplo 2026-11-16T10:00:00-06:00.');
    }
    // Microsoft Graph expects a wall-clock time paired with an IANA time zone,
    // not an offset-bearing timestamp plus a separate timeZone field.
    return match.group(1)!;
  }

  Map<String, dynamic> _payload() {
    if (_provider == 'google' || _provider == 'microsoft') {
      if (_title.text.trim().isEmpty || _start.text.trim().isEmpty || _end.text.trim().isEmpty) {
        throw StateError('Completa el título, inicio y fin del evento.');
      }
      final start = DateTime.tryParse(_start.text.trim());
      final end = DateTime.tryParse(_end.text.trim());
      if (start == null || end == null || !end.isAfter(start)) {
        throw StateError('Usa fechas ISO 8601 válidas y un final posterior al inicio.');
      }
      if (_provider == 'google') {
        return {
          'summary': _title.text.trim(),
          if (_description.text.trim().isNotEmpty) 'description': _description.text.trim(),
          'start': {'dateTime': _start.text.trim()},
          'end': {'dateTime': _end.text.trim()},
        };
      }
      return {
        'subject': _title.text.trim(),
        if (_description.text.trim().isNotEmpty)
          'body': {'contentType': 'text', 'content': _description.text.trim()},
        'start': {'dateTime': _microsoftLocalDateTime(_start.text), 'timeZone': 'Central America Standard Time'},
        'end': {'dateTime': _microsoftLocalDateTime(_end.text), 'timeZone': 'Central America Standard Time'},
      };
    }
    if (_provider == 'notion') {
      if (_parentId.text.trim().isEmpty || _title.text.trim().isEmpty) {
        throw StateError(_notionAction == 'create'
            ? 'Indica el ID de la página padre y el título.'
            : 'Indica el ID de la página y el nuevo título.');
      }
      if (_notionAction == 'update' &&
          !RegExp(r'^[0-9a-f-]{32,36}$', caseSensitive: false).hasMatch(_parentId.text.trim())) {
        throw StateError('El ID de la página de Notion no tiene un formato válido.');
      }
      final properties = {
        'title': {
          'title': [{'text': {'content': _title.text.trim()}}],
        },
      };
      return _notionAction == 'create'
          ? {'parent': {'page_id': _parentId.text.trim()}, 'properties': properties}
          : {'page_id': _parentId.text.trim(), 'properties': properties};
    }
    if (_provider == 'slack') {
      if (_channelId.text.trim().isEmpty) {
        throw StateError('Indica el ID del canal de Slack.');
      }
      if (_slackAction == 'read') return {'channel_id': _channelId.text.trim()};
      if (!RegExp(r'^\\d{1,20}\\.\\d{1,10}
    if (_guildId.text.trim().isEmpty || _channelId.text.trim().isEmpty) {
      throw StateError('Completa el ID del servidor y del canal.');
    }
    if (_discordAction == 'read') {
      return {'guild_id': _guildId.text.trim(), 'channel_id': _channelId.text.trim()};
    }
    if (_message.text.trim().isEmpty || _message.text.length > 2000) {
      throw StateError('Escribe un mensaje de hasta 2000 caracteres.');
    }
    return {
      'guild_id': _guildId.text.trim(),
      'channel_id': _channelId.text.trim(),
      'content': _message.text,
    };
  }

  String _approvalPath() => switch (_provider) {
    'google' => '/v1/integrations/google/calendar/events/approvals',
    'microsoft' => '/v1/integrations/microsoft/calendar/events/approvals',
    'notion' => _notionAction == 'create'
        ? '/v1/integrations/notion/pages/approvals/create'
        : '/v1/integrations/notion/pages/approvals/update',
    'slack' => '/v1/integrations/slack/actions/approvals',
    _ => '/v1/integrations/discord/messages/approvals',
  };

  String _confirmPath(String id) => switch (_provider) {
    'google' => '/v1/integrations/google/calendar/events/approvals/$id/confirm',
    'microsoft' => '/v1/integrations/microsoft/calendar/events/approvals/$id/confirm',
    'notion' => '/v1/integrations/notion/pages/approvals/$id/confirm',
    'slack' => '',
    _ => '/v1/integrations/discord/messages/approvals/$id/confirm',
  };

  String _executePath(Map<String, dynamic> payload) => switch (_provider) {
    'google' => '/v1/integrations/google/calendar/events',
    'microsoft' => '/v1/integrations/microsoft/calendar/events',
    'notion' => _notionAction == 'create'
        ? '/v1/integrations/notion/pages'
        : '/v1/integrations/notion/pages/${payload['page_id']}',
    'slack' => '/v1/integrations/slack/actions/execute',
    _ => '/v1/integrations/discord/messages',
  };

  String _actionLabel() => switch (_provider) {
    'google' => 'Crear evento en Google Calendar',
    'microsoft' => 'Crear evento en Microsoft 365',
    'notion' => _notionAction == 'create' ? 'Crear página en Notion' : 'Actualizar página en Notion',
    'slack' => 'Responder en hilo de Slack',
    _ => _discordAction == 'read' ? 'Leer mensajes de Discord' : 'Enviar mensaje de Discord',
  };

  Future<void> _run() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; _result = null; });
    try {
      final payload = _payload();
      if (_provider == 'slack' && _slackAction == 'read') {
        final query = Uri(
          path: '/v1/integrations/slack/channels/${payload['channel_id']}/messages',
          queryParameters: {'limit': '50'},
        ).toString();
        final result = await _request(query, method: 'GET');
        if (mounted) {
          setState(() {
            _result = const JsonEncoder.withIndent('  ').convert(result['messages'] ?? []);
          });
        }
        return;
      }
      if (_provider == 'discord' && _discordAction == 'read') {
        final query = Uri(
          path: '/v1/integrations/discord/channels/${payload['channel_id']}/messages',
          queryParameters: {
            'guild_id': payload['guild_id'] as String,
            'limit': '50',
          },
        ).toString();
        final result = await _request(query, method: 'GET');
        if (mounted) {
          setState(() {
            _result = const JsonEncoder.withIndent('  ').convert(result['messages'] ?? []);
          });
        }
        return;
      }
      final approval = await _request(_approvalPath(), body: payload);
      final id = approval['approval_id'];
      if (id is! String || id.isEmpty) throw StateError('No se recibió una aprobación válida.');
      if (!mounted) return;
      final preview = approval['event_preview'] ?? approval['page_preview'] ??
          approval['message_preview'] ?? approval['details'] ?? payload;
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: Text('Confirmar: ${_actionLabel()}'),
          content: SingleChildScrollView(
            child: Text(const JsonEncoder.withIndent('  ').convert(preview)),
          ),
          actions: [
            TextButton(
              key: const ValueKey('sara-provider-action-cancel'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              key: const ValueKey('sara-provider-action-confirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Sí, autorizo'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) {
        setState(() => _result = 'Cancelado. No se ejecutó ninguna escritura.');
        return;
      }
      if (_provider != 'slack') {
        await _request(_confirmPath(id), body: const {});
      }
      final notionUpdate = _provider == 'notion' && _notionAction == 'update';
      final slackIdempotency = 'sara-slack-${DateTime.now().microsecondsSinceEpoch}';
      final result = await _request(
        _executePath(payload),
        method: notionUpdate ? 'PATCH' : 'POST',
        body: notionUpdate
            ? {'properties': payload['properties'], 'approval_id': id}
            : {...payload, 'approval_id': id},
        extraHeaders: _provider == 'slack'
            ? {'Idempotency-Key': slackIdempotency}
            : null,
      );
      if (mounted) {
        setState(() {
          _result = result['created'] == true ||
                  result['sent'] == true ||
                  result['updated'] == true
              ? 'Acción completada y confirmada por el proveedor.'
              : 'El proveedor respondió, pero no confirmó la operación.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(TextEditingController controller, String label, {String? hint, int maxLines = 1}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          maxLines: maxLines,
          decoration: InputDecoration(labelText: label, hintText: hint, border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final calendar = _provider == 'google' || _provider == 'microsoft';
    return Scaffold(
      appBar: AppBar(title: const Text('Sara · Acciones de proveedores')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Las escrituras requieren una vista previa y tu confirmación individual.'),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            key: const ValueKey('sara-provider-action-provider'),
            value: _provider,
            decoration: const InputDecoration(labelText: 'Proveedor', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 'google', child: Text('Google Calendar')),
              DropdownMenuItem(value: 'microsoft', child: Text('Microsoft 365 Calendar')),
              DropdownMenuItem(value: 'notion', child: Text('Notion · Páginas')),
              DropdownMenuItem(value: 'slack', child: Text('Slack · Leer mensajes')),
              DropdownMenuItem(value: 'discord', child: Text('Discord · Servidor')),
            ],
            onChanged: _busy ? null : (value) => setState(() { _provider = value ?? 'google'; _error = null; _result = null; }),
          ),
          const SizedBox(height: 16),
          if (calendar) ...[
            _field(_title, 'Título del evento'),
            _field(_start, 'Inicio (ISO 8601)', hint: '2026-11-16T10:00:00-06:00'),
            _field(_end, 'Fin (ISO 8601)', hint: '2026-11-16T11:00:00-06:00'),
            _field(_description, 'Descripción (opcional)', maxLines: 3),
          ] else if (_provider == 'notion') ...[
            DropdownButtonFormField<String>(
              key: const ValueKey('sara-notion-action'),
              value: _notionAction,
              decoration: const InputDecoration(labelText: 'Acción', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'create', child: Text('Crear página')),
                DropdownMenuItem(value: 'update', child: Text('Actualizar título de página')),
              ],
              onChanged: _busy ? null : (value) => setState(() { _notionAction = value ?? 'create'; _error = null; _result = null; }),
            ),
            const SizedBox(height: 12),
            _field(_parentId, _notionAction == 'create' ? 'ID de la página padre' : 'ID de la página que actualizarás'),
            _field(_title, _notionAction == 'create' ? 'Título de la página' : 'Nuevo título de la página'),
            const Text('La integración de Notion debe tener acceso a la página padre o página objetivo.'),
          ] else if (_provider == 'slack') ...[
            DropdownButtonFormField<String>(
              key: const ValueKey('sara-slack-action'),
              value: _slackAction,
              decoration: const InputDecoration(labelText: 'Acción', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'read', child: Text('Leer mensajes del canal')),
                DropdownMenuItem(value: 'reply', child: Text('Responder en un hilo')),
              ],
              onChanged: _busy ? null : (value) => setState(() { _slackAction = value ?? 'read'; _error = null; _result = null; }),
            ),
            const SizedBox(height: 12),
            _field(_channelId, 'ID del canal de Slack'),
            if (_slackAction == 'reply') ...[
              _field(_threadTs, 'Timestamp del hilo (thread_ts)'),
              _field(_message, 'Respuesta', maxLines: 4),
              const Text('La respuesta se mostrará para confirmación antes de enviarse.'),
            ] else
              const Text('La conexión OAuth necesita permiso para leer el historial del canal.'),
          ] else ...[
            DropdownButtonFormField<String>(
              key: const ValueKey('sara-discord-action'),
              value: _discordAction,
              decoration: const InputDecoration(labelText: 'Acción', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'read', child: Text('Leer mensajes del canal')),
                DropdownMenuItem(value: 'send', child: Text('Enviar mensaje')),
              ],
              onChanged: _busy ? null : (value) => setState(() { _discordAction = value ?? 'send'; _error = null; _result = null; }),
            ),
            const SizedBox(height: 12),
            _field(_guildId, 'ID del servidor (guild)'),
            _field(_channelId, 'ID del canal'),
            if (_discordAction == 'send') _field(_message, 'Mensaje', maxLines: 4),
            Text(_discordAction == 'read'
                ? 'El bot necesita permiso para ver el canal y leer el historial.'
                : 'El bot debe estar invitado al servidor y tener permiso para enviar mensajes.'),
          ],
          if (_error != null)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_error!, style: const TextStyle(color: Colors.redAccent))),
          if (_result != null)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_result!, style: const TextStyle(color: Colors.greenAccent))),
          FilledButton.icon(
            key: const ValueKey('sara-provider-action-run'),
            onPressed: _busy ? null : _run,
            icon: _busy ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.verified_user_outlined),
            label: Text(_busy
                ? 'Procesando…'
                : _provider == 'discord' && _discordAction == 'read'
                    ? 'Leer mensajes'
                    : _provider == 'slack' && _slackAction == 'read'
                        ? 'Consultar mensajes de Slack'
                        : 'Revisar y confirmar acción'),
          ),
        ],
      ),
    );
  }
}
).hasMatch(_threadTs.text.trim()) ||
          _message.text.trim().isEmpty || _message.text.length > 40000) {
        throw StateError('Indica el timestamp del hilo y una respuesta de hasta 40 000 caracteres.');
      }
      return {
        'action': 'thread_reply',
        'channel': _channelId.text.trim(),
        'thread_ts': _threadTs.text.trim(),
        'text': _message.text.trim(),
      };
    }
    if (_guildId.text.trim().isEmpty || _channelId.text.trim().isEmpty) {
      throw StateError('Completa el ID del servidor y del canal.');
    }
    if (_discordAction == 'read') {
      return {'guild_id': _guildId.text.trim(), 'channel_id': _channelId.text.trim()};
    }
    if (_message.text.trim().isEmpty || _message.text.length > 2000) {
      throw StateError('Escribe un mensaje de hasta 2000 caracteres.');
    }
    return {
      'guild_id': _guildId.text.trim(),
      'channel_id': _channelId.text.trim(),
      'content': _message.text,
    };
  }

  String _approvalPath() => switch (_provider) {
    'google' => '/v1/integrations/google/calendar/events/approvals',
    'microsoft' => '/v1/integrations/microsoft/calendar/events/approvals',
    'notion' => _notionAction == 'create'
        ? '/v1/integrations/notion/pages/approvals/create'
        : '/v1/integrations/notion/pages/approvals/update',
    _ => '/v1/integrations/discord/messages/approvals',
  };

  String _confirmPath(String id) => switch (_provider) {
    'google' => '/v1/integrations/google/calendar/events/approvals/$id/confirm',
    'microsoft' => '/v1/integrations/microsoft/calendar/events/approvals/$id/confirm',
    'notion' => '/v1/integrations/notion/pages/approvals/$id/confirm',
    _ => '/v1/integrations/discord/messages/approvals/$id/confirm',
  };

  String _executePath(Map<String, dynamic> payload) => switch (_provider) {
    'google' => '/v1/integrations/google/calendar/events',
    'microsoft' => '/v1/integrations/microsoft/calendar/events',
    'notion' => _notionAction == 'create'
        ? '/v1/integrations/notion/pages'
        : '/v1/integrations/notion/pages/${payload['page_id']}',
    _ => '/v1/integrations/discord/messages',
  };

  String _actionLabel() => switch (_provider) {
    'google' => 'Crear evento en Google Calendar',
    'microsoft' => 'Crear evento en Microsoft 365',
    'notion' => _notionAction == 'create' ? 'Crear página en Notion' : 'Actualizar página en Notion',
    _ => _discordAction == 'read' ? 'Leer mensajes de Discord' : 'Enviar mensaje de Discord',
  };

  Future<void> _run() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; _result = null; });
    try {
      final payload = _payload();
      if (_provider == 'slack') {
        final query = Uri(
          path: '/v1/integrations/slack/channels/${payload['channel_id']}/messages',
          queryParameters: {'limit': '50'},
        ).toString();
        final result = await _request(query, method: 'GET');
        if (mounted) {
          setState(() {
            _result = const JsonEncoder.withIndent('  ').convert(result['messages'] ?? []);
          });
        }
        return;
      }
      if (_provider == 'discord' && _discordAction == 'read') {
        final query = Uri(
          path: '/v1/integrations/discord/channels/${payload['channel_id']}/messages',
          queryParameters: {
            'guild_id': payload['guild_id'] as String,
            'limit': '50',
          },
        ).toString();
        final result = await _request(query, method: 'GET');
        if (mounted) {
          setState(() {
            _result = const JsonEncoder.withIndent('  ').convert(result['messages'] ?? []);
          });
        }
        return;
      }
      final approval = await _request(_approvalPath(), body: payload);
      final id = approval['approval_id'];
      if (id is! String || id.isEmpty) throw StateError('No se recibió una aprobación válida.');
      if (!mounted) return;
      final preview = approval['event_preview'] ?? approval['page_preview'] ??
          approval['message_preview'] ?? payload;
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: Text('Confirmar: ${_actionLabel()}'),
          content: SingleChildScrollView(
            child: Text(const JsonEncoder.withIndent('  ').convert(preview)),
          ),
          actions: [
            TextButton(
              key: const ValueKey('sara-provider-action-cancel'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              key: const ValueKey('sara-provider-action-confirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Sí, autorizo'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) {
        setState(() => _result = 'Cancelado. No se ejecutó ninguna escritura.');
        return;
      }
      await _request(_confirmPath(id), body: const {});
      final notionUpdate = _provider == 'notion' && _notionAction == 'update';
      final result = await _request(
        _executePath(payload),
        method: notionUpdate ? 'PATCH' : 'POST',
        body: notionUpdate
            ? {'properties': payload['properties'], 'approval_id': id}
            : {...payload, 'approval_id': id},
      );
      if (mounted) {
        setState(() {
          _result = result['created'] == true ||
                  result['sent'] == true ||
                  result['updated'] == true
              ? 'Acción completada y confirmada por el proveedor.'
              : 'El proveedor respondió, pero no confirmó la operación.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(TextEditingController controller, String label, {String? hint, int maxLines = 1}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          maxLines: maxLines,
          decoration: InputDecoration(labelText: label, hintText: hint, border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final calendar = _provider == 'google' || _provider == 'microsoft';
    return Scaffold(
      appBar: AppBar(title: const Text('Sara · Acciones de proveedores')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Las escrituras requieren una vista previa y tu confirmación individual.'),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            key: const ValueKey('sara-provider-action-provider'),
            value: _provider,
            decoration: const InputDecoration(labelText: 'Proveedor', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 'google', child: Text('Google Calendar')),
              DropdownMenuItem(value: 'microsoft', child: Text('Microsoft 365 Calendar')),
              DropdownMenuItem(value: 'notion', child: Text('Notion · Páginas')),
              DropdownMenuItem(value: 'slack', child: Text('Slack · Leer mensajes')),
              DropdownMenuItem(value: 'discord', child: Text('Discord · Servidor')),
            ],
            onChanged: _busy ? null : (value) => setState(() { _provider = value ?? 'google'; _error = null; _result = null; }),
          ),
          const SizedBox(height: 16),
          if (calendar) ...[
            _field(_title, 'Título del evento'),
            _field(_start, 'Inicio (ISO 8601)', hint: '2026-11-16T10:00:00-06:00'),
            _field(_end, 'Fin (ISO 8601)', hint: '2026-11-16T11:00:00-06:00'),
            _field(_description, 'Descripción (opcional)', maxLines: 3),
          ] else if (_provider == 'notion') ...[
            DropdownButtonFormField<String>(
              key: const ValueKey('sara-notion-action'),
              value: _notionAction,
              decoration: const InputDecoration(labelText: 'Acción', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'create', child: Text('Crear página')),
                DropdownMenuItem(value: 'update', child: Text('Actualizar título de página')),
              ],
              onChanged: _busy ? null : (value) => setState(() { _notionAction = value ?? 'create'; _error = null; _result = null; }),
            ),
            const SizedBox(height: 12),
            _field(_parentId, _notionAction == 'create' ? 'ID de la página padre' : 'ID de la página que actualizarás'),
            _field(_title, _notionAction == 'create' ? 'Título de la página' : 'Nuevo título de la página'),
            const Text('La integración de Notion debe tener acceso a la página padre o página objetivo.'),
          ] else if (_provider == 'slack') ...[
            _field(_channelId, 'ID del canal de Slack'),
            const Text('La conexión OAuth de Slack necesita el permiso de historial del canal.'),
          ] else ...[
            DropdownButtonFormField<String>(
              key: const ValueKey('sara-discord-action'),
              value: _discordAction,
              decoration: const InputDecoration(labelText: 'Acción', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'read', child: Text('Leer mensajes del canal')),
                DropdownMenuItem(value: 'send', child: Text('Enviar mensaje')),
              ],
              onChanged: _busy ? null : (value) => setState(() { _discordAction = value ?? 'send'; _error = null; _result = null; }),
            ),
            const SizedBox(height: 12),
            _field(_guildId, 'ID del servidor (guild)'),
            _field(_channelId, 'ID del canal'),
            if (_discordAction == 'send') _field(_message, 'Mensaje', maxLines: 4),
            Text(_discordAction == 'read'
                ? 'El bot necesita permiso para ver el canal y leer el historial.'
                : 'El bot debe estar invitado al servidor y tener permiso para enviar mensajes.'),
          ],
          if (_error != null)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_error!, style: const TextStyle(color: Colors.redAccent))),
          if (_result != null)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_result!, style: const TextStyle(color: Colors.greenAccent))),
          FilledButton.icon(
            key: const ValueKey('sara-provider-action-run'),
            onPressed: _busy ? null : _run,
            icon: _busy ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.verified_user_outlined),
            label: Text(_busy
                ? 'Procesando…'
                : _provider == 'discord' && _discordAction == 'read'
                    ? 'Leer mensajes'
                    : _provider == 'slack'
                        ? 'Consultar mensajes de Slack'
                        : 'Revisar y confirmar acción'),
          ),
        ],
      ),
    );
  }
}
