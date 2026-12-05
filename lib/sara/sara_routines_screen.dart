import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class SaraRoutinesScreen extends StatefulWidget {
  const SaraRoutinesScreen({super.key, this.baseUri, this.client, this.tokenProvider});

  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;

  @override
  State<SaraRoutinesScreen> createState() => _SaraRoutinesScreenState();
}

class _SaraRoutinesScreenState extends State<SaraRoutinesScreen> {
  static const _stagingUrl = 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';
  late final Uri _baseUri = widget.baseUri ?? Uri.parse(_stagingUrl);
  late final http.Client _client = widget.client ?? http.Client();
  final _prompt = TextEditingController();
  final _time = TextEditingController(text: '09:00');
  final _date = TextEditingController();
  final Set<int> _weekdays = {1, 2, 3, 4, 5};
  List<Map<String, dynamic>> _routines = [];
  bool _loading = true;
  bool _saving = false;
  bool _approvalRequired = true;
  String? _error;
  String _scheduleType = 'daily';
  bool _ownsClient = false;

  @override
  void initState() {
    super.initState();
    _ownsClient = widget.client == null;
    unawaited(_load());
  }

  @override
  void dispose() {
    _prompt.dispose();
    _time.dispose();
    _date.dispose();
    if (_ownsClient) _client.close();
    super.dispose();
  }

  Future<String> _token() async {
    if (widget.tokenProvider != null) return widget.tokenProvider!();
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Inicia sesión para administrar tus rutinas.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) throw StateError('No se pudo validar tu sesión.');
    return token;
  }

  Future<Map<String, dynamic>> _request(String path, {String method = 'GET', Map<String, dynamic>? body}) async {
    if (_baseUri.scheme != 'https' || _baseUri.host != Uri.parse(_stagingUrl).host || _baseUri.port != 443) {
      throw StateError('La dirección de Sara no está permitida.');
    }
    final request = http.Request(method, _baseUri.replace(path: path))
      ..headers.addAll({
        'authorization': 'Bearer ${await _token()}',
        'content-type': 'application/json',
        'accept': 'application/json',
      })
      ..body = body == null ? '' : jsonEncode(body);
    final streamed = await _client.send(request).timeout(const Duration(seconds: 25));
    final text = await streamed.stream.bytesToString();
    final decoded = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
    if (decoded is! Map<String, dynamic>) throw StateError('Respuesta inválida de Sara.');
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      if (decoded['error'] == 'unauthorized') throw StateError('Tu sesión venció. Inicia sesión otra vez.');
      throw StateError('Sara no pudo completar la solicitud (' + streamed.statusCode.toString() + ').');
    }
    return decoded;
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final data = await _request('/v1/routines');
      final raw = data['routines'];
      final items = raw is List ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];
      if (mounted) setState(() { _routines = items; _loading = false; });
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = error is StateError ? error.message.toString() : 'No se pudieron cargar las rutinas.'; });
    }
  }

  Future<void> _create() async {
    final prompt = _prompt.text.trim();
    final time = _time.text.trim();
    if (prompt.isEmpty || prompt.length > 20000) {
      _message('Escribe qué debe hacer Sara (máximo 20 000 caracteres).');
      return;
    }
    if (!RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(time)) {
      _message('Usa una hora válida en formato HH:MM.');
      return;
    }
    if (_scheduleType == 'weekly' && _weekdays.isEmpty) {
      _message('Selecciona al menos un día.');
      return;
    }
    DateTime? runAt;
    if (_scheduleType == 'once') {
      final date = DateTime.tryParse(_date.text.trim());
      if (date == null) { _message('Selecciona la fecha de ejecución.'); return; }
      final parts = time.split(':').map(int.parse).toList();
      runAt = DateTime(date.year, date.month, date.day, parts[0], parts[1]);
      if (!runAt.isAfter(DateTime.now())) { _message('La fecha y hora deben estar en el futuro.'); return; }
    }

    setState(() => _saving = true);
    try {
      await _request('/v1/routines', method: 'POST', body: {
        'prompt': prompt,
        'schedule_type': _scheduleType,
        'timezone': 'America/Costa_Rica',
        'local_time': time,
        'weekdays': _scheduleType == 'weekly' ? (_weekdays.toList()..sort()) : <int>[],
        if (runAt != null) 'run_at': runAt.toUtc().toIso8601String(),
        'approval_required': _approvalRequired,
      });
      _prompt.clear();
      if (mounted) Navigator.of(context).pop();
      await _load();
      _message('Rutina creada.');
    } catch (error) {
      _message(error is StateError ? error.message.toString() : 'No se pudo crear la rutina.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> _action(String id, String action) async {
    try {
      await _request('/v1/routines/' + id, method: 'PATCH', body: {'action': action});
      await _load();
      _message(action == 'pause' ? 'Rutina pausada.' : 'Rutina reanudada.');
    } catch (error) {
      _message(error is StateError ? error.message.toString() : 'No se pudo actualizar la rutina.');
    }
  }

  Future<void> _delete(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminar rutina'),
        content: const Text('Esta acción elimina la programación. ¿Continuar?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Eliminar')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _request('/v1/routines/' + id, method: 'DELETE');
      await _load();
      _message('Rutina eliminada.');
    } catch (error) {
      _message(error is StateError ? error.message.toString() : 'No se pudo eliminar la rutina.');
    }
  }

  Future<void> _showRuns(Map<String, dynamic> routine) async {
    final id = routine['id']?.toString() ?? '';
    if (id.isEmpty) return;
    showModalBottomSheet<void>(
      context: context, isScrollControlled: true, showDragHandle: true,
      builder: (context) => FutureBuilder<Map<String, dynamic>>(
        future: _request('/v1/routines/' + id + '/runs'),
        builder: (context, snapshot) {
          final runs = snapshot.data?['runs'];
          return SafeArea(child: SizedBox(
            height: MediaQuery.of(context).size.height * .55,
            child: Padding(padding: const EdgeInsets.all(16), child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Historial · ${routine['prompt'] ?? 'Rutina'}', maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                if (snapshot.connectionState == ConnectionState.waiting) const Center(child: CircularProgressIndicator())
                else if (snapshot.hasError) const Text('No se pudo cargar el historial.')
                else if (runs is! List || runs.isEmpty) const Text('Todavía no hay ejecuciones.')
                else Expanded(child: ListView(children: runs.whereType<Map>().map((run) => ListTile(
                  leading: const Icon(Icons.history),
                  title: Text(run['status']?.toString() ?? 'Estado desconocido'),
                  subtitle: Text(run['scheduled_for']?.toString() ?? ''),
                )).toList())),
              ],
            )),
          ));
        },
      ),
    );
  }

  String _scheduleLabel(Map<String, dynamic> item) {
    final type = item['schedule_type'];
    if (type == 'once') return 'Una vez · ${item['run_at'] ?? item['next_run_at'] ?? ''}';
    if (type == 'weekly') {\n      const names = {1: 'Lun', 2: 'Mar', 3: 'Mié', 4: 'Jue', 5: 'Vie', 6: 'Sáb', 7: 'Dom'};\n      final days = (item['weekdays'] as List? ?? []).map((day) => names[day is int ? day : int.tryParse(day.toString())] ?? '?').join(', ');\n      return 'Semanal · $days · ${item['local_time'] ?? ''}';\n    }
    return 'Diaria · ${item['local_time'] ?? ''}';
  }

  Future<void> _openCreate() async {
    _scheduleType = 'daily';
    _approvalRequired = true;
    _weekdays
      ..clear()
      ..addAll({1, 2, 3, 4, 5});
    _date.clear();
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: EdgeInsets.only(left: 20, right: 20, top: 12, bottom: MediaQuery.of(context).viewInsets.bottom + 20),
          child: SingleChildScrollView(child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Nueva rutina', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              TextField(controller: _prompt, minLines: 2, maxLines: 5,
                decoration: const InputDecoration(labelText: '¿Qué debe hacer Sara?', hintText: 'Ej. Revisa mis tareas pendientes y prepara un resumen.', border: OutlineInputBorder())),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: _scheduleType,
                decoration: const InputDecoration(labelText: 'Frecuencia', border: OutlineInputBorder()),
                items: const [
                  DropdownMenuItem(value: 'once', child: Text('Una vez')),
                  DropdownMenuItem(value: 'daily', child: Text('Cada día')),
                  DropdownMenuItem(value: 'weekly', child: Text('Cada semana')),
                ],
                onChanged: (value) => setSheetState(() => _scheduleType = value ?? 'daily'),
              ),
              if (_scheduleType == 'once') ...[
                const SizedBox(height: 10),
                TextField(controller: _date, readOnly: true, decoration: const InputDecoration(labelText: 'Fecha', border: OutlineInputBorder(), suffixIcon: Icon(Icons.calendar_today)),
                  onTap: () async {
                    final picked = await showDatePicker(context: context, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 365 * 3)), initialDate: DateTime.now().add(const Duration(days: 1)));
                    if (picked != null) {
                      _date.text = '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
                      setSheetState(() {});
                    }
                  }),
              ],
              if (_scheduleType == 'weekly') ...[
                const SizedBox(height: 8),
                const Text('Días de la semana'),
                Wrap(spacing: 4, children: [
                  for (final entry in const [(7, 'D'), (1, 'L'), (2, 'M'), (3, 'X'), (4, 'J'), (5, 'V'), (6, 'S')])
                    FilterChip(label: Text(entry.$2), selected: _weekdays.contains(entry.$1),
                      onSelected: (selected) => setSheetState(() {
                        if (selected) { _weekdays.add(entry.$1); } else { _weekdays.remove(entry.$1); }
                      })),
                ]),
              ],
              const SizedBox(height: 10),
              TextField(controller: _time, decoration: const InputDecoration(labelText: 'Hora (Costa Rica)', hintText: '09:00', border: OutlineInputBorder())),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Pedir aprobación antes de ejecutar'),
                subtitle: const Text('Recomendado para acciones que modifican datos o envían mensajes.'),
                value: _approvalRequired,
                onChanged: (value) => setSheetState(() => _approvalRequired = value),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _saving ? null : _create,
                icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.add_alarm),
                label: Text(_saving ? 'Guardando…' : 'Crear rutina'),
              ),
            ],
          )),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(children: [
          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Rutinas de Sara', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            SizedBox(height: 4),
            Text('Programa tareas automáticas en tu hora de Costa Rica.', style: TextStyle(color: Colors.white70)),
          ])),
          IconButton(tooltip: 'Actualizar', onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
        ]),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: _saving ? null : _openCreate, icon: const Icon(Icons.add), label: const Text('Nueva rutina')),
        const SizedBox(height: 12),
        if (_loading && _routines.isEmpty) const Center(child: Padding(padding: EdgeInsets.all(30), child: CircularProgressIndicator()))
        else if (_error != null && _routines.isEmpty) Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
          Text(_error!, textAlign: TextAlign.center),
          TextButton(onPressed: _load, child: const Text('Reintentar')),
        ])))
        else if (_routines.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(24), child: Column(children: [
          Icon(Icons.event_repeat, size: 42),
          SizedBox(height: 8),
          Text('Todavía no tienes rutinas', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 17)),
          SizedBox(height: 6),
          Text('Crea una rutina para que Sara ejecute una tarea según tu horario.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
        ])))
        else ..._routines.map((routine) {
          final id = routine['id']?.toString() ?? '';
          final status = routine['status']?.toString() ?? 'paused';\n          final active = status == 'active';\n          final canToggle = active || status == 'paused';\n          final statusLabel = active ? 'Activa' : status == 'completed' ? 'Finalizada' : status == 'paused' ? 'Pausada' : status;
          return Card(
            key: ValueKey('sara-routine-' + id),
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(active ? Icons.schedule : Icons.pause_circle_outline, color: active ? Theme.of(context).colorScheme.primary : Colors.white54),
                const SizedBox(width: 8),
                Expanded(child: Text(routine['prompt']?.toString() ?? 'Rutina de Sara', style: const TextStyle(fontWeight: FontWeight.w700))),
                Chip(label: Text(statusLabel)),
              ]),
              const SizedBox(height: 4),
              Text(_scheduleLabel(routine), style: const TextStyle(color: Colors.white70)),
              Text(routine['approval_required'] == true ? 'Requiere aprobación' : 'Ejecución automática', style: const TextStyle(fontSize: 12, color: Colors.white60)),
              const SizedBox(height: 8),
              Wrap(spacing: 4, children: [
                TextButton(onPressed: () => _showRuns(routine), child: const Text('Historial')),
                if (canToggle) TextButton(onPressed: id.isEmpty ? null : () => _action(id, active ? 'pause' : 'resume'), child: Text(active ? 'Pausar' : 'Reanudar')),
                TextButton(onPressed: id.isEmpty ? null : () => _delete(id), child: const Text('Eliminar')),
              ]),
            ])),
          );
        }),
        if (_error != null && _routines.isNotEmpty) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ],
    ),
  );
}
