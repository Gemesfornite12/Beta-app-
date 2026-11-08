// ignore_for_file: prefer_interpolation_to_compose_strings

import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Schedules are stored and executed by Cloudflare, not by the mobile app.
class SaraSchedulesScreen extends StatefulWidget {
  const SaraSchedulesScreen({super.key});
  @override
  State<SaraSchedulesScreen> createState() => _SaraSchedulesScreenState();
}

class _SaraSchedulesScreenState extends State<SaraSchedulesScreen> {
  static final Uri _base = Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev');
  final http.Client _client = http.Client();
  final _timezone = TextEditingController(text: 'America/Costa_Rica');
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() { super.initState(); _load(); }

  @override
  void dispose() { _client.close(); _timezone.dispose(); super.dispose(); }

  Future<Map<String, dynamic>> _request(String path, {String method = 'GET', Map<String, dynamic>? body}) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Inicia sesión para usar Sara.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) throw StateError('No se pudo validar la sesión de Firebase.');
    final headers = <String, String>{
      'accept': 'application/json',
      'authorization': 'Bearer ' + token,
      if (body != null) 'content-type': 'application/json',
    };
    final uri = _base.resolve(path);
    final encoded = body == null ? null : jsonEncode(body);
    final response = method == 'POST'
        ? await _client.post(uri, headers: headers, body: encoded)
        : method == 'PATCH'
            ? await _client.patch(uri, headers: headers, body: encoded)
            : await _client.get(uri, headers: headers);
    dynamic decoded;
    try { decoded = jsonDecode(response.body); } catch (_) {
      throw StateError('Respuesta no válida del servidor (' + response.statusCode.toString() + ').');
    }
    if (decoded is! Map<String, dynamic>) throw StateError('Respuesta no válida del servidor.');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('Sara respondió: ' + (decoded['error']?.toString() ?? 'request_failed') + ' (' + response.statusCode.toString() + ').');
    }
    return decoded;
  }

  String _message(Object e) => e.toString().replaceFirst('Bad state: ', '');

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final data = await _request('/v1/schedules');
      final raw = data['schedules'];
      final rows = raw is List ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];
      if (mounted) setState(() { _items = rows; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = _message(e); });
    }
  }

  Future<void> _create() async {
    final prompt = TextEditingController();
    final zone = TextEditingController(text: _timezone.text);
    String type = 'once';
    DateTime date = DateTime.now().add(const Duration(days: 1));
    TimeOfDay time = TimeOfDay.fromDateTime(DateTime.now().add(const Duration(minutes: 10)));
    final days = <int>{};
    String? error;
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, refresh) {
        final clock = time.hour.toString().padLeft(2, '0') + ':' + time.minute.toString().padLeft(2, '0');
        return AlertDialog(
          title: const Text('Programar tarea de Sara'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(controller: prompt, minLines: 2, maxLines: 5, maxLength: 20000, decoration: const InputDecoration(labelText: 'Instrucción para Sara', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: type,
              decoration: const InputDecoration(labelText: 'Frecuencia', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'once', child: Text('Una sola vez')),
                DropdownMenuItem(value: 'daily', child: Text('Todos los días')),
                DropdownMenuItem(value: 'weekly', child: Text('Semanal')),
              ],
              onChanged: (v) { if (v != null) refresh(() => type = v); },
            ),
            if (type == 'weekly') ...[
              const SizedBox(height: 10),
              const Text('Días de la semana'),
              Wrap(spacing: 4, children: [
                for (final entry in const [(1, 'Lun'), (2, 'Mar'), (3, 'Mié'), (4, 'Jue'), (5, 'Vie'), (6, 'Sáb'), (7, 'Dom')])
                  FilterChip(label: Text(entry.$2), selected: days.contains(entry.$1), onSelected: (v) => refresh(() { if (v) { days.add(entry.$1); } else { days.remove(entry.$1); } })),
              ]),
            ],
            if (type == 'once') OutlinedButton.icon(
              icon: const Icon(Icons.calendar_today),
              label: Text(date.day.toString().padLeft(2, '0') + '/' + date.month.toString().padLeft(2, '0') + '/' + date.year.toString()),
              onPressed: () async {
                final picked = await showDatePicker(context: ctx, initialDate: date, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 3650)));
                if (picked != null) refresh(() => date = picked);
              },
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.schedule),
              label: Text('Hora local: ' + clock),
              onPressed: () async { final picked = await showTimePicker(context: ctx, initialTime: time); if (picked != null) refresh(() => time = picked); },
            ),
            TextField(controller: zone, decoration: const InputDecoration(labelText: 'Zona horaria IANA', helperText: 'Ejemplo: America/Costa_Rica', border: OutlineInputBorder())),
            if (error != null) Text(error!, style: const TextStyle(color: Colors.red)),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(onPressed: () {
              if (prompt.text.trim().isEmpty) { refresh(() => error = 'Escribe una instrucción.'); return; }
              if (zone.text.trim().isEmpty) { refresh(() => error = 'Indica la zona horaria.'); return; }
              if (type == 'weekly' && days.isEmpty) { refresh(() => error = 'Selecciona al menos un día.'); return; }
              final local = DateTime(date.year, date.month, date.day, time.hour, time.minute);
              if (type == 'once' && !local.isAfter(DateTime.now())) { refresh(() => error = 'Selecciona una fecha y hora futuras.'); return; }
              Navigator.pop(ctx, <String, dynamic>{
                'prompt': prompt.text.trim(),
                'schedule_type': type,
                'timezone': zone.text.trim(),
                'local_time': clock,
                'weekdays': type == 'weekly' ? (days.toList()..sort()) : <int>[],
                if (type == 'once') 'run_at': local.toUtc().toIso8601String(),
              });
            }, child: const Text('Guardar programación')),
          ],
        );
      }),
    );
    prompt.dispose();
    zone.dispose();
    if (payload == null) return;
    try {
      await _request('/v1/schedules', method: 'POST', body: payload);
      _timezone.text = payload['timezone'] as String;
      await _load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Tarea programada en Cloudflare.')));
    } catch (e) { if (mounted) setState(() => _error = _message(e)); }
  }

  Future<void> _setStatus(String id, String status) async {
    try { await _request('/v1/schedules/' + id, method: 'PATCH', body: {'status': status}); await _load(); }
    catch (e) { if (mounted) setState(() => _error = _message(e)); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Tareas programadas'), actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh), tooltip: 'Actualizar')]),
    floatingActionButton: FloatingActionButton.extended(onPressed: _create, icon: const Icon(Icons.add_alarm), label: const Text('Programar tarea')),
    body: _loading ? const Center(child: CircularProgressIndicator()) : RefreshIndicator(
      onRefresh: _load,
      child: _items.isEmpty
        ? ListView(physics: const AlwaysScrollableScrollPhysics(), children: [
            const SizedBox(height: 100),
            const Icon(Icons.event_available, size: 54),
            const SizedBox(height: 12),
            const Center(child: Text('Todavía no tienes tareas programadas.')),
            if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: const TextStyle(color: Colors.red))),
          ])
        : ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
            itemCount: _items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (ctx, i) {
              final item = _items[i];
              final id = item['id']?.toString() ?? '';
              final status = item['status']?.toString() ?? 'unknown';
              final type = item['schedule_type'] == 'daily' ? 'Diaria' : item['schedule_type'] == 'weekly' ? 'Semanal' : 'Una sola vez';
              final weekdays = item['weekdays'];
              return Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(item['prompt']?.toString() ?? 'Tarea de Sara', style: Theme.of(ctx).textTheme.titleMedium),
                const SizedBox(height: 6),
                Text(type + (weekdays is List && weekdays.isNotEmpty ? ' · Días: ' + weekdays.join(', ') : '') + ' · ' + (item['local_time']?.toString() ?? '')),
                Text('Zona horaria: ' + (item['timezone']?.toString() ?? '')),
                if (item['next_run_at'] != null) Text('Próxima ejecución: ' + item['next_run_at'].toString()),
                Text('Estado: ' + status),
                if (item['approval_required'] == true) const Text('Requiere aprobación antes de ejecutarse.'),
                Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                  if (status == 'active') OutlinedButton(onPressed: () => _setStatus(id, 'paused'), child: const Text('Pausar')),
                  if (status == 'paused') FilledButton(onPressed: () => _setStatus(id, 'active'), child: const Text('Reanudar')),
                  if (status == 'active' || status == 'paused') TextButton(onPressed: () => _setStatus(id, 'cancelled'), child: const Text('Cancelar')),
                ]),
              ])));
            },
          ),
    ),
  );
}
