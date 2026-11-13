import 'dart:async';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

import 'sara_video_analysis_screen.dart';
import 'sara_image_analysis_screen.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

/// Sara tasks execute in Cloudflare, independently of this mobile process.
/// Reopening the screen reloads the signed-in user's server-side task history.
class SaraTasksScreen extends StatefulWidget {
  const SaraTasksScreen({
    super.key,
    this.baseUri,
    this.client,
    this.tokenProvider,
    this.enablePushNotifications = true,
    this.initialExecutionMode = 'guide',
  });

  /// Optional API override for tests and explicitly configured Staging builds.
  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;
  final bool enablePushNotifications;
  final String initialExecutionMode;

  @override
  State<SaraTasksScreen> createState() => _SaraTasksScreenState();
}

class _SaraTasksScreenState extends State<SaraTasksScreen> with WidgetsBindingObserver {
  static const String _configuredBaseUrl = String.fromEnvironment(
    'SARA_API_BASE_URL',
    defaultValue: 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  );
  late final Uri _baseUri = widget.baseUri ?? Uri.parse(_configuredBaseUrl);
  final _promptController = TextEditingController();
  final _targetUrlController = TextEditingController();
  final Map<String, TextEditingController> _continuationControllers = {};
  late String _executionMode = widget.initialExecutionMode == 'do_it_for_me'
      ? 'do_it_for_me'
      : 'guide';
  late final http.Client _client = widget.client ?? http.Client();
  final Map<String, Future<Map<String, dynamic>>> _stepRequests = {};
  bool _ownsClient = false;
  bool _tasksRequestInFlight = false;
  Timer? _refreshTimer;
  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<RemoteMessage>? _messageSubscription;
  List<Map<String, dynamic>> _tasks = [];
  bool _loading = true;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsClient = widget.client == null;
    _loadTasks();
    if (widget.enablePushNotifications) {
      _registerPushNotifications();
      _tokenRefreshSubscription = FirebaseMessaging.instance.onTokenRefresh.listen(_registerDeviceToken);
      _messageSubscription = FirebaseMessaging.onMessage.listen((message) {
        if (!mounted) return;
        final title = message.notification?.title ?? 'Actualización de Sara';
        final body = message.notification?.body ?? 'Una tarea cambió de estado.';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$title: $body')));
        _loadTasks(silent: true);
      });
    }
    // Poll only while there are tasks whose state can still change.
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted &&
          _hasActiveTasks &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        _loadTasks(silent: true);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && (_hasActiveTasks || _tasks.isEmpty)) {
      _loadTasks(silent: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refreshTimer?.cancel();
    _tokenRefreshSubscription?.cancel();
    _messageSubscription?.cancel();
    _promptController.dispose();
    _targetUrlController.dispose();
    for (final controller in _continuationControllers.values) {
      controller.dispose();
    }
    if (_ownsClient) _client.close();
    super.dispose();
  }

  bool get _hasActiveTasks => _tasks.any((task) {
    final status = task['status']?.toString();
    return status == 'queued' || status == 'running';
  });

  Future<String> _token() async {
    if (widget.tokenProvider != null) {
      final token = await widget.tokenProvider!();
      if (token.isEmpty) throw StateError('No se pudo validar tu sesión.');
      return token;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Inicia sesión para usar Sara.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) throw StateError('No se pudo validar tu sesión.');
    return token;
  }

  Future<Map<String, dynamic>> _request(String path, {String method = 'GET', Map<String, dynamic>? body}) async {
    const allowedHosts = {
      'ai-agent-ultimate.gonzalez24029.workers.dev',
      'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
    };
    if (_baseUri.scheme != 'https' ||
        !allowedHosts.contains(_baseUri.host) ||
        _baseUri.port != 443 ||
        _baseUri.userInfo.isNotEmpty ||
        _baseUri.query.isNotEmpty ||
        _baseUri.fragment.isNotEmpty) {
      throw StateError('La dirección de Sara no está permitida. Usa el Worker HTTPS oficial de Staging o Producción.');
    }
    final token = await _token();
    final uri = _baseUri.resolve(path);
    final headers = <String, String>{
      'accept': 'application/json',
      'authorization': 'Bearer $token',
      if (body != null) 'content-type': 'application/json',
    };
    final response = switch (method) {
      'POST' => await _client.post(uri, headers: headers, body: jsonEncode(body)),
      'DELETE' => await _client.delete(uri, headers: headers, body: jsonEncode(body)),
      _ => await _client.get(uri, headers: headers),
    };
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) throw StateError('Respuesta inválida del servidor.');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String ? decoded['error'] as String : 'request_failed';
      throw StateError('Sara respondió: $code (${response.statusCode}).');
    }
    return decoded;
  }

  Future<void> _registerPushNotifications() async {
    try {
      await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
        alert: true, badge: true, sound: true,
      );
      final settings = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) await _registerDeviceToken(token);
    } catch (_) {
      // Push setup is optional until Firebase/APNs credentials are configured.
    }
  }

  Future<void> _registerDeviceToken(String token) async {
    try {
      await _request('/v1/devices/register', method: 'POST', body: {
        'token': token,
        'platform': Theme.of(context).platform == TargetPlatform.iOS ? 'ios' : 'android',
      });
    } catch (_) {
      // The next app launch/token refresh retries registration.
    }
  }

  Future<void> _loadTasks({bool silent = false}) async {
    if (_tasksRequestInFlight) return;
    _tasksRequestInFlight = true;
    if (!silent && mounted) { setState(() { _loading = true; _error = null; }); }
    try {
      final data = await _request('/v1/tasks');
      final raw = data['tasks'];
      final tasks = raw is List
          ? raw.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList()
          : <Map<String, dynamic>>[];
      // Running tasks need fresh step data on the next rebuild. Completed task
      // steps remain cached, preventing one request per Flutter rebuild.
      for (final task in tasks) {
        final id = task['id']?.toString();
        final status = task['status']?.toString();
        if (id != null && (status == 'queued' || status == 'running')) {
          _stepRequests.remove(id);
        }
      }
      if (mounted) { setState(() { _tasks = tasks; _loading = false; _error = null; }); }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          if (!silent || _tasks.isEmpty) {
            _error = error.toString().replaceFirst('Bad state: ', '');
          }
        });
      }
    } finally {
      _tasksRequestInFlight = false;
    }
  }

  Future<Map<String, dynamic>> _stepsFor(String taskId) {
    return _stepRequests.putIfAbsent(taskId, () => _request('/v1/tasks/$taskId/steps'));
  }

  Future<void> _createTask() async {
    final prompt = _promptController.text.trim();
    final targetUrl = _targetUrlController.text.trim();
    if (prompt.isEmpty || _submitting) return;
    if (_executionMode == 'do_it_for_me' && targetUrl.isEmpty) {
      setState(() => _error = 'Indica el sitio HTTPS donde Sara debe trabajar.');
      return;
    }
    setState(() { _submitting = true; _error = null; });
    try {
      await _request('/v1/tasks', method: 'POST', body: {
        'prompt': prompt,
        'execution_mode': _executionMode,
        if (_executionMode == 'do_it_for_me') 'target_url': targetUrl,
      });
      _promptController.clear();
      await _loadTasks(silent: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Sara recibió la tarea. Seguirá ejecutándose en la nube.')),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _decide(Map<String, dynamic> task, String decision) async {
    final prompt = task['prompt']?.toString().trim() ?? '';
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(decision == 'approve' ? 'Autorizar ejecución de Sara' : 'Rechazar tarea'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Solicitud completa:', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              SelectableText(prompt.isEmpty ? 'No hay descripción disponible.' : prompt),
              const SizedBox(height: 12),
              const Text(
                'Esta decisión autoriza o rechaza la tarea completa. Revisa que la solicitud '
                'coincida exactamente con lo que quieres que Sara haga. El servidor no proporciona '
                'todavía un desglose estructurado del recurso o destino afectado.',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Volver'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(decision == 'approve' ? 'Confirmar autorización' : 'Confirmar rechazo'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    final taskId = task['id']?.toString() ?? '';
    if (taskId.isEmpty) return;
    try {
      await _request('/v1/tasks/$taskId/decision', method: 'POST', body: {'decision': decision});
      await _loadTasks(silent: true);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    }
  }

  Future<void> _continueTask(Map<String, dynamic> task, {bool confirmComplete = false}) async {
    final taskId = task['id']?.toString() ?? '';
    if (taskId.isEmpty) return;
    final controller = _continuationControllers.putIfAbsent(taskId, TextEditingController.new);
    final message = controller.text.trim();
    if (!confirmComplete && message.isEmpty) return;
    try {
      await _request('/v1/tasks/$taskId/continue', method: 'POST', body: {
        if (!confirmComplete) 'message': message,
        if (confirmComplete) 'confirm_complete': true,
      });
      controller.clear();
      await _loadTasks(silent: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(confirmComplete
              ? 'Sara recibió tu confirmación.'
              : 'Sara continuará con la tarea.')),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    }
  }


  Future<void> _enterBrowserOtp(Map<String, dynamic> task) async {
    final result = task['result'];
    final sessionId = result is Map ? result['browser_session_id']?.toString() : null;
    if (sessionId == null || sessionId.isEmpty) return;

    final controller = TextEditingController();
    try {
      final code = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Código de verificación'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Introduce el código recibido por SMS, correo o aplicación autenticadora.'),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('sara-private-otp-input'),
                controller: controller,
                autofocus: true,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 10,
                enableSuggestions: false,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Código de 4 a 10 dígitos',
                  border: OutlineInputBorder(),
                ),
              ),
              const Text(
                'Sara lo enviará una sola vez al campo de verificación detectado. No se guarda en el historial.',
                style: TextStyle(fontSize: 11, color: Colors.white70),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              key: const ValueKey('sara-submit-private-otp'),
              onPressed: () => Navigator.of(dialogContext).pop(controller.text.trim()),
              child: const Text('Enviar una vez'),
            ),
          ],
        ),
      );
      if (code == null) return;
      if (!RegExp(r'^\\d{4,10}
    final result = task['result'];
    final sessionId = result is Map ? result['browser_session_id']?.toString() : null;
    if (sessionId == null || sessionId.isEmpty) return;
    try {
      final data = await _request('/v1/browser/sessions/$sessionId');
      final rawUrl = data['live_view_url'];
      final uri = rawUrl is String ? Uri.tryParse(rawUrl) : null;
      if (uri == null || uri.scheme != 'https' || uri.host != 'live.browser.run') {
        throw StateError('La vista segura del navegador no está disponible.');
      }
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw StateError('No se pudo abrir el navegador seguro.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    }
  }

  Color _statusColor(String status) => switch (status) {
    'completed' => Colors.greenAccent,
    'failed' || 'cancelled' => Colors.redAccent,
    'running' => Colors.lightBlueAccent,
    'waiting_approval' => Colors.orangeAccent,
    _ => Colors.white70,
  };

  String _statusLabel(String status) => switch (status) {
    'queued' => 'En cola',
    'running' => 'En ejecución',
    'waiting_approval' => 'Necesita aprobación',
    'completed' => 'Completada',
    'failed' => 'Falló',
    'cancelled' => 'Cancelada',
    _ => status,
  };

  @override
  Widget build(BuildContext context) => SafeArea(child: Column(children: [
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Row(children: [
        const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Sara · Tareas autónomas', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          SizedBox(height: 4),
          Text('Las tareas aceptadas continúan en Cloudflare aunque cierres la aplicación.',
              style: TextStyle(color: Colors.white70, fontSize: 12)),
        ])),
        IconButton(
          tooltip: 'Analizar imagen',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => SaraImageAnalysisScreen()),
          ),
          icon: const Icon(Icons.image_outlined),
        ),
        IconButton(
          tooltip: 'Analizar vídeo',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => SaraVideoAnalysisScreen()),
          ),
          icon: const Icon(Icons.video_library_outlined),
        ),
        IconButton(tooltip: 'Actualizar tareas', onPressed: () => _loadTasks(), icon: const Icon(Icons.refresh)),
      ]),
    ),
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DropdownButtonFormField<String>(
          key: const ValueKey('sara-task-mode'),
          value: _executionMode,
          decoration: const InputDecoration(
            labelText: 'Modo de trabajo',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: 'guide', child: Text('Guíame')),
            DropdownMenuItem(value: 'do_it_for_me', child: Text('Sara, hazlo por mí')),
          ],
          onChanged: _submitting ? null : (value) {
            if (value != null) setState(() { _executionMode = value; });
          },
        ),
        if (_executionMode == 'do_it_for_me') ...[
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('sara-task-target-url'),
            controller: _targetUrlController,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Sitio web HTTPS',
              hintText: 'https://gmail.com',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Sara trabaja en segundo plano. Si necesita una contraseña, MFA o una acción sensible, te pedirá intervenir.',
            style: TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('sara-task-prompt'),
          controller: _promptController,
          minLines: 2,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            hintText: 'Ejemplo: Revisa este sitio y completa los pasos que puedas.',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          key: const ValueKey('sara-submit-task'),
          onPressed: _submitting ? null : _createTask,
          icon: _submitting
              ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.play_arrow),
          label: Text(_submitting ? 'Enviando…' : 'Enviar tarea a Sara'),
        ),
      ]),
    ),
    if (_error != null) Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
    ),
    const Divider(height: 1),
    Expanded(child: _loading
      ? const Center(child: CircularProgressIndicator())
      : _tasks.isEmpty
        ? const Center(child: Text('Todavía no tienes tareas.'))
        : RefreshIndicator(
            onRefresh: _loadTasks,
            child: ListView.separated(
              key: const ValueKey('sara-task-list'),
              padding: const EdgeInsets.all(12),
              itemCount: _tasks.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final task = _tasks[index];
                final id = task['id']?.toString() ?? '';
                final status = task['status']?.toString() ?? 'unknown';
                final prompt = task['prompt']?.toString() ?? 'Tarea de Sara';
                final result = task['result'];
                final taskResult = result is Map ? Map<String, dynamic>.from(result) : <String, dynamic>{};
                final answer = taskResult['answer']?.toString();
                final awaitingUserInput = taskResult['awaiting_user_input'] == true;
                final browserSessionId = taskResult['browser_session_id']?.toString();
                final continuationController = _continuationControllers.putIfAbsent(id, TextEditingController.new);
                return Card(child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(child: Text(prompt, maxLines: 3, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600))),
                      const SizedBox(width: 8),
                      Text(_statusLabel(status), style: TextStyle(color: _statusColor(status), fontSize: 12)),
                    ]),
                    FutureBuilder<Map<String, dynamic>>(
                      future: id.isEmpty ? null : _stepsFor(id),
                      builder: (context, snapshot) {
                        final rawSteps = snapshot.data?['steps'];
                        if (rawSteps is! List || rawSteps.isEmpty) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Progreso del proceso', style: TextStyle(fontWeight: FontWeight.w600)),
                              const SizedBox(height: 6),
                              ...rawSteps.whereType<Map>().map((step) {
                                final name = step['agent_name']?.toString() ?? 'Paso';
                                final stepStatus = step['status']?.toString() ?? 'pending';
                                final label = switch (stepStatus) {
                                  'running' => 'En ejecución',
                                  'completed' => 'Completado',
                                  'failed' => 'Falló',
                                  'waiting_approval' => 'Esperando confirmación',
                                  'skipped' => 'Omitido',
                                  _ => 'Pendiente',
                                };
                                final color = switch (stepStatus) {
                                  'completed' => Colors.greenAccent,
                                  'failed' => Colors.redAccent,
                                  'running' => Colors.lightBlueAccent,
                                  'waiting_approval' => Colors.orangeAccent,
                                  _ => Colors.white60,
                                };
                                return Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 3),
                                  child: Row(children: [
                                    Icon(
                                      stepStatus == 'completed' ? Icons.check_circle
                                          : stepStatus == 'failed' ? Icons.error
                                          : stepStatus == 'running' ? Icons.sync
                                          : Icons.radio_button_unchecked,
                                      size: 16,
                                      color: color,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(child: Text(name, style: const TextStyle(fontSize: 12))),
                                    Text(label, style: TextStyle(fontSize: 11, color: color)),
                                  ]),
                                );
                              }),
                            ],
                          ),
                        );
                      },
                    ),
                    if (answer != null && answer.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(answer, maxLines: 8, overflow: TextOverflow.ellipsis),
                    ],
                    if (browserSessionId != null && browserSessionId.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: ValueKey('sara-open-browser-$id'),
                        onPressed: () => _openBrowser(task),
                        icon: const Icon(Icons.open_in_browser),
                        label: const Text('Abrir navegador seguro de Sara'),
                      ),
                      const SizedBox(height: 6),
                      OutlinedButton.icon(
                        key: ValueKey('sara-enter-otp-$id'),
                        onPressed: () => _enterBrowserOtp(task),
                        icon: const Icon(Icons.password),
                        label: const Text('Introducir código de verificación'),
                      ),
                    ],
                    if (awaitingUserInput) ...[
                      const SizedBox(height: 10),
                      Text(
                        taskResult['question']?.toString() ?? 'Sara necesita tu ayuda para continuar.',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        key: ValueKey('sara-task-continuation-$id'),
                        controller: continuationController,
                        maxLength: 120,
                        decoration: const InputDecoration(
                          hintText: 'Indica cómo debe continuar Sara (sin contraseñas ni códigos)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const Text(
                        'No escribas contraseñas, códigos MFA/OTP ni datos de pago aquí. Introdúcelos directamente en el sitio web.',
                        style: TextStyle(color: Colors.orangeAccent, fontSize: 11),
                      ),
                      const SizedBox(height: 6),
                      Row(children: [
                        Expanded(child: FilledButton(
                          onPressed: () => _continueTask(task),
                          child: const Text('Continuar tarea'),
                        )),
                        const SizedBox(width: 8),
                        Expanded(child: OutlinedButton(
                          onPressed: () => _continueTask(task, confirmComplete: true),
                          child: const Text('Confirmar finalización'),
                        )),
                      ]),
                    ],
                    if (status == 'waiting_approval') ...[
                      const SizedBox(height: 10),
                      Row(children: [
                        Expanded(child: OutlinedButton(
                          onPressed: id.isEmpty ? null : () => _decide(task, 'reject'),
                          child: const Text('Rechazar'),
                        )),
                        const SizedBox(width: 8),
                        Expanded(child: FilledButton(
                          onPressed: id.isEmpty ? null : () => _decide(task, 'approve'),
                          child: const Text('Aprobar'),
                        )),
                      ]),
                    ],
                    if (task['error_code'] is String && (task['error_code'] as String).isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text('Código: ${task['error_code']}',
                            style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
                      ),
                  ]),
                ));
              },
            ),
          ),
    ),
  ]));
}
).hasMatch(code)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('El código debe contener entre 4 y 10 dígitos.')),
          );
        }
        return;
      }
      await _request('/v1/browser/sessions/$sessionId/otp', method: 'POST', body: {
        'code': code,
        'confirmed': true,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Código introducido. Revisa la página y confirma el acceso allí.')),
        );
      }
      await _loadTasks(silent: true);
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
      }
    } finally {
      controller.clear();
      controller.dispose();
    }
  }

  Future<void> _openBrowser(Map<String, dynamic> task) async {
    final result = task['result'];
    final sessionId = result is Map ? result['browser_session_id']?.toString() : null;
    if (sessionId == null || sessionId.isEmpty) return;
    try {
      final data = await _request('/v1/browser/sessions/$sessionId');
      final rawUrl = data['live_view_url'];
      final uri = rawUrl is String ? Uri.tryParse(rawUrl) : null;
      if (uri == null || uri.scheme != 'https' || uri.host != 'live.browser.run') {
        throw StateError('La vista segura del navegador no está disponible.');
      }
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw StateError('No se pudo abrir el navegador seguro.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    }
  }

  Color _statusColor(String status) => switch (status) {
    'completed' => Colors.greenAccent,
    'failed' || 'cancelled' => Colors.redAccent,
    'running' => Colors.lightBlueAccent,
    'waiting_approval' => Colors.orangeAccent,
    _ => Colors.white70,
  };

  String _statusLabel(String status) => switch (status) {
    'queued' => 'En cola',
    'running' => 'En ejecución',
    'waiting_approval' => 'Necesita aprobación',
    'completed' => 'Completada',
    'failed' => 'Falló',
    'cancelled' => 'Cancelada',
    _ => status,
  };

  @override
  Widget build(BuildContext context) => SafeArea(child: Column(children: [
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Row(children: [
        const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Sara · Tareas autónomas', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          SizedBox(height: 4),
          Text('Las tareas aceptadas continúan en Cloudflare aunque cierres la aplicación.',
              style: TextStyle(color: Colors.white70, fontSize: 12)),
        ])),
        IconButton(
          tooltip: 'Analizar imagen',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => SaraImageAnalysisScreen()),
          ),
          icon: const Icon(Icons.image_outlined),
        ),
        IconButton(
          tooltip: 'Analizar vídeo',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => SaraVideoAnalysisScreen()),
          ),
          icon: const Icon(Icons.video_library_outlined),
        ),
        IconButton(tooltip: 'Actualizar tareas', onPressed: () => _loadTasks(), icon: const Icon(Icons.refresh)),
      ]),
    ),
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DropdownButtonFormField<String>(
          key: const ValueKey('sara-task-mode'),
          value: _executionMode,
          decoration: const InputDecoration(
            labelText: 'Modo de trabajo',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: 'guide', child: Text('Guíame')),
            DropdownMenuItem(value: 'do_it_for_me', child: Text('Sara, hazlo por mí')),
          ],
          onChanged: _submitting ? null : (value) {
            if (value != null) setState(() { _executionMode = value; });
          },
        ),
        if (_executionMode == 'do_it_for_me') ...[
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('sara-task-target-url'),
            controller: _targetUrlController,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Sitio web HTTPS',
              hintText: 'https://gmail.com',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Sara trabaja en segundo plano. Si necesita una contraseña, MFA o una acción sensible, te pedirá intervenir.',
            style: TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('sara-task-prompt'),
          controller: _promptController,
          minLines: 2,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            hintText: 'Ejemplo: Revisa este sitio y completa los pasos que puedas.',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          key: const ValueKey('sara-submit-task'),
          onPressed: _submitting ? null : _createTask,
          icon: _submitting
              ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.play_arrow),
          label: Text(_submitting ? 'Enviando…' : 'Enviar tarea a Sara'),
        ),
      ]),
    ),
    if (_error != null) Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
    ),
    const Divider(height: 1),
    Expanded(child: _loading
      ? const Center(child: CircularProgressIndicator())
      : _tasks.isEmpty
        ? const Center(child: Text('Todavía no tienes tareas.'))
        : RefreshIndicator(
            onRefresh: _loadTasks,
            child: ListView.separated(
              key: const ValueKey('sara-task-list'),
              padding: const EdgeInsets.all(12),
              itemCount: _tasks.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final task = _tasks[index];
                final id = task['id']?.toString() ?? '';
                final status = task['status']?.toString() ?? 'unknown';
                final prompt = task['prompt']?.toString() ?? 'Tarea de Sara';
                final result = task['result'];
                final taskResult = result is Map ? Map<String, dynamic>.from(result) : <String, dynamic>{};
                final answer = taskResult['answer']?.toString();
                final awaitingUserInput = taskResult['awaiting_user_input'] == true;
                final browserSessionId = taskResult['browser_session_id']?.toString();
                final continuationController = _continuationControllers.putIfAbsent(id, TextEditingController.new);
                return Card(child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(child: Text(prompt, maxLines: 3, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600))),
                      const SizedBox(width: 8),
                      Text(_statusLabel(status), style: TextStyle(color: _statusColor(status), fontSize: 12)),
                    ]),
                    FutureBuilder<Map<String, dynamic>>(
                      future: id.isEmpty ? null : _stepsFor(id),
                      builder: (context, snapshot) {
                        final rawSteps = snapshot.data?['steps'];
                        if (rawSteps is! List || rawSteps.isEmpty) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Progreso del proceso', style: TextStyle(fontWeight: FontWeight.w600)),
                              const SizedBox(height: 6),
                              ...rawSteps.whereType<Map>().map((step) {
                                final name = step['agent_name']?.toString() ?? 'Paso';
                                final stepStatus = step['status']?.toString() ?? 'pending';
                                final label = switch (stepStatus) {
                                  'running' => 'En ejecución',
                                  'completed' => 'Completado',
                                  'failed' => 'Falló',
                                  'waiting_approval' => 'Esperando confirmación',
                                  'skipped' => 'Omitido',
                                  _ => 'Pendiente',
                                };
                                final color = switch (stepStatus) {
                                  'completed' => Colors.greenAccent,
                                  'failed' => Colors.redAccent,
                                  'running' => Colors.lightBlueAccent,
                                  'waiting_approval' => Colors.orangeAccent,
                                  _ => Colors.white60,
                                };
                                return Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 3),
                                  child: Row(children: [
                                    Icon(
                                      stepStatus == 'completed' ? Icons.check_circle
                                          : stepStatus == 'failed' ? Icons.error
                                          : stepStatus == 'running' ? Icons.sync
                                          : Icons.radio_button_unchecked,
                                      size: 16,
                                      color: color,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(child: Text(name, style: const TextStyle(fontSize: 12))),
                                    Text(label, style: TextStyle(fontSize: 11, color: color)),
                                  ]),
                                );
                              }),
                            ],
                          ),
                        );
                      },
                    ),
                    if (answer != null && answer.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(answer, maxLines: 8, overflow: TextOverflow.ellipsis),
                    ],
                    if (browserSessionId != null && browserSessionId.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: ValueKey('sara-open-browser-$id'),
                        onPressed: () => _openBrowser(task),
                        icon: const Icon(Icons.open_in_browser),
                        label: const Text('Abrir navegador seguro de Sara'),
                      ),
                    ],
                    if (awaitingUserInput) ...[
                      const SizedBox(height: 10),
                      Text(
                        taskResult['question']?.toString() ?? 'Sara necesita tu ayuda para continuar.',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        key: ValueKey('sara-task-continuation-$id'),
                        controller: continuationController,
                        maxLength: 120,
                        decoration: const InputDecoration(
                          hintText: 'Indica cómo debe continuar Sara (sin contraseñas ni códigos)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const Text(
                        'No escribas contraseñas, códigos MFA/OTP ni datos de pago aquí. Introdúcelos directamente en el sitio web.',
                        style: TextStyle(color: Colors.orangeAccent, fontSize: 11),
                      ),
                      const SizedBox(height: 6),
                      Row(children: [
                        Expanded(child: FilledButton(
                          onPressed: () => _continueTask(task),
                          child: const Text('Continuar tarea'),
                        )),
                        const SizedBox(width: 8),
                        Expanded(child: OutlinedButton(
                          onPressed: () => _continueTask(task, confirmComplete: true),
                          child: const Text('Confirmar finalización'),
                        )),
                      ]),
                    ],
                    if (status == 'waiting_approval') ...[
                      const SizedBox(height: 10),
                      Row(children: [
                        Expanded(child: OutlinedButton(
                          onPressed: id.isEmpty ? null : () => _decide(task, 'reject'),
                          child: const Text('Rechazar'),
                        )),
                        const SizedBox(width: 8),
                        Expanded(child: FilledButton(
                          onPressed: id.isEmpty ? null : () => _decide(task, 'approve'),
                          child: const Text('Aprobar'),
                        )),
                      ]),
                    ],
                    if (task['error_code'] is String && (task['error_code'] as String).isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text('Código: ${task['error_code']}',
                            style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
                      ),
                  ]),
                ));
              },
            ),
          ),
    ),
  ]));
}
