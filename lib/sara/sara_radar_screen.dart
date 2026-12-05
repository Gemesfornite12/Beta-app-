import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Owner-scoped activity inbox backed by Sara's authenticated Cloudflare API.
class SaraRadarScreen extends StatefulWidget {
  const SaraRadarScreen({super.key, this.baseUri, this.client, this.tokenProvider});

  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;

  @override
  State<SaraRadarScreen> createState() => _SaraRadarScreenState();
}

class _SaraRadarScreenState extends State<SaraRadarScreen> {
  static const _configuredBaseUrl = String.fromEnvironment(
    'SARA_API_BASE_URL',
    defaultValue: 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  );

  late final Uri _baseUri = widget.baseUri ?? Uri.parse(_configuredBaseUrl);
  late final http.Client _client = widget.client ?? http.Client();
  final List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  bool _ownsClient = false;
  String? _error;
  StreamSubscription<RemoteMessage>? _pushSubscription;

  @override
  void initState() {
    super.initState();
    _ownsClient = widget.client == null;
    unawaited(_load());
    _pushSubscription = FirebaseMessaging.onMessage.listen((_) {
      if (mounted) unawaited(_load());
    });
  }

  @override
  void dispose() {
    _pushSubscription?.cancel();
    if (_ownsClient) _client.close();
    super.dispose();
  }

  Future<String> _token() async {
    if (widget.tokenProvider != null) return widget.tokenProvider!();
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Inicia sesión para consultar Sara Radar.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) throw StateError('No se pudo validar tu sesión.');
    return token;
  }

  Future<Map<String, dynamic>> _request(String path, {String method = 'GET', Map<String, dynamic>? body}) async {
    if (_baseUri.scheme != 'https' || _baseUri.host != 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev' || _baseUri.port != 443) {
      throw StateError('La dirección de Sara no está permitida.');
    }
    final token = await _token();
    final uri = _baseUri.replace(path: path, query: null, fragment: null);
    final request = http.Request(method, uri)
      ..headers.addAll({
        'authorization': 'Bearer $token',
        'content-type': 'application/json',
        'accept': 'application/json',
      })
      ..body = body == null ? '' : jsonEncode(body);
    final response = await _client.send(request).timeout(const Duration(seconds: 25));
    final responseText = await response.stream.bytesToString();
    final decoded = responseText.isEmpty ? <String, dynamic>{} : jsonDecode(responseText);
    if (decoded is! Map<String, dynamic>) throw StateError('Respuesta inválida de Sara.');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error']?.toString();
      if (code == 'unauthorized') throw StateError('Tu sesión venció. Vuelve a iniciar sesión.');
      throw StateError('No se pudo completar la solicitud (' + response.statusCode.toString() + ').');
    }
    return decoded;
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final data = await _request('/v1/radar');
      final raw = data['items'];
      final items = raw is List
          ? raw.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList()
          : <Map<String, dynamic>>[];
      if (mounted) setState(() { _items..clear()..addAll(items); _loading = false; });
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = error is StateError ? error.message.toString() : 'No se pudo cargar Sara Radar.'; });
    }
  }

  Future<void> _act(String id, String action) async {
    try {
      await _request('/v1/radar/' + id, method: 'PATCH', body: {'action': action});
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error is StateError ? error.message.toString() : 'No se pudo actualizar el aviso.')),
      );
    }
  }

  String _dateLabel(dynamic raw) {
    final date = DateTime.tryParse(raw?.toString() ?? '')?.toLocal();
    if (date == null) return '';
    final localNow = DateTime.now();
    final sameDay = date.year == localNow.year && date.month == localNow.month && date.day == localNow.day;
    final time = date.hour.toString().padLeft(2, '0') + ':' + date.minute.toString().padLeft(2, '0');
    return sameDay ? 'Hoy · ' + time : date.day.toString().padLeft(2, '0') + '/' + date.month.toString().padLeft(2, '0') + ' · ' + time;
  }

  IconData _icon(Map<String, dynamic> item) => switch (item['severity']) {
    'action' => Icons.pending_actions_outlined,
    'warning' => Icons.warning_amber_rounded,
    _ => Icons.check_circle_outline,
  };

  Color _color(BuildContext context, Map<String, dynamic> item) => switch (item['severity']) {
    'action' => Theme.of(context).colorScheme.tertiary,
    'warning' => Theme.of(context).colorScheme.error,
    _ => Theme.of(context).colorScheme.primary,
  };

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      key: const ValueKey('sara-radar-list'),
      padding: const EdgeInsets.all(16),
      children: [
        Row(children: [
          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Tu actividad importante', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            SizedBox(height: 4),
            Text('Aprobaciones y resultados de tus tareas de Sara.', style: TextStyle(color: Colors.white70)),
          ])),
          IconButton(
            key: const ValueKey('sara-radar-refresh'),
            tooltip: 'Actualizar',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ]),
        const SizedBox(height: 12),
        if (_loading && _items.isEmpty)
          const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
        else if (_error != null && _items.isEmpty)
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
            const Icon(Icons.cloud_off_outlined, size: 36),
            const SizedBox(height: 8),
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Reintentar')),
          ])))
        else if (_items.isEmpty)
          Card(child: Padding(padding: const EdgeInsets.all(24), child: Column(children: const [
            Icon(Icons.notifications_none, size: 42, color: Colors.white70),
            SizedBox(height: 10),
            Text('Todo al día', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            SizedBox(height: 6),
            Text('Cuando Sara complete una tarea o necesite tu aprobación, aparecerá aquí.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
          ])))
        else ..._items.map((item) {
          final id = item['id']?.toString() ?? '';
          final isUnread = item['status']?.toString() == 'unread';
          return Card(
            key: ValueKey('sara-radar-item-' + id),
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(_icon(item), color: _color(context, item)),
                  const SizedBox(width: 10),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(item['title']?.toString() ?? 'Aviso de Sara', style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(item['summary']?.toString() ?? '', style: const TextStyle(color: Colors.white70)),
                    const SizedBox(height: 6),
                    Text(_dateLabel(item['created_at']), style: const TextStyle(fontSize: 12, color: Colors.white54)),
                  ])),
                  if (isUnread) const Padding(padding: EdgeInsets.only(left: 8), child: CircleAvatar(radius: 4, backgroundColor: Colors.deepPurpleAccent)),
                ]),
                const SizedBox(height: 8),
                Wrap(spacing: 4, children: [
                  if (isUnread) TextButton(onPressed: id.isEmpty ? null : () => _act(id, 'read'), child: const Text('Marcar leído')),
                  TextButton(onPressed: id.isEmpty ? null : () => _act(id, 'snooze'), child: const Text('Posponer 24 h')),
                  TextButton(onPressed: id.isEmpty ? null : () => _act(id, 'dismiss'), child: const Text('Descartar')),
                ]),
              ]),
            ),
          );
        }),
        if (_error != null && _items.isNotEmpty)
          Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      ],
    ),
  );
}
