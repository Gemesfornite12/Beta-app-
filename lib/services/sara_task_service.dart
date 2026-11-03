import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/auth_gateway.dart';

class SaraTask {
  const SaraTask({
    required this.id,
    required this.status,
    this.result,
    this.errorCode,
    this.approvalId,
    this.workflowId,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String status;
  final Object? result;
  final String? errorCode;
  final String? approvalId;
  final String? workflowId;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get needsApproval => status == 'waiting_approval';
  bool get isFinished => const {'completed', 'failed', 'cancelled'}.contains(status);

  factory SaraTask.fromJson(Map<String, dynamic> json) {
    final id = json['id'] ?? json['task_id'];
    final status = json['status'];
    if (id is! String || id.isEmpty || status is! String || status.isEmpty) {
      throw const FormatException('Respuesta de tarea no válida.');
    }
    return SaraTask(
      id: id,
      status: status,
      result: json['result'],
      errorCode: json['error_code'] is String ? json['error_code'] as String : null,
      approvalId: json['approval_id'] is String ? json['approval_id'] as String : null,
      workflowId: json['workflow_id'] is String ? json['workflow_id'] as String : null,
      createdAt: _parseDate(json['created_at']),
      updatedAt: _parseDate(json['updated_at']),
    );
  }
}

class SaraTaskStep {
  const SaraTaskStep({
    required this.id,
    required this.stepNumber,
    required this.agentName,
    required this.status,
    this.input,
    this.output,
  });

  final String id;
  final int stepNumber;
  final String agentName;
  final String status;
  final String? input;
  final String? output;

  factory SaraTaskStep.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final number = json['step_number'];
    final agent = json['agent_name'];
    final status = json['status'];
    if (id is! String || number is! num || agent is! String || status is! String) {
      throw const FormatException('Paso de tarea no válido.');
    }
    return SaraTaskStep(
      id: id,
      stepNumber: number.toInt(),
      agentName: agent,
      status: status,
      input: _displayTaskValue(json['input']),
      output: _displayTaskValue(json['output']),
    );
  }
}

DateTime? _parseDate(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

// The API may return step input/output as strings, objects, lists, or numbers.
String? _displayTaskValue(Object? value) {
  if (value == null) return null;
  if (value is String) return value;
  return const JsonEncoder.withIndent('  ').convert(value);
}

class SaraTaskService {
  SaraTaskService({
    required AuthGateway authGateway,
    http.Client? client,
    String? baseUrl,
  })  : _authGateway = authGateway,
        _client = client ?? http.Client(),
        _ownsClient = client == null,
        _baseUrl = (baseUrl ?? defaultBaseUrl).replaceFirst(RegExp(r'/+$'), '');

  static const String defaultBaseUrl =
      'https://ai-agent-ultimate.gonzalez24029.workers.dev';

  final AuthGateway _authGateway;
  final http.Client _client;
  final bool _ownsClient;
  final String _baseUrl;

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    final identity = _authGateway.currentUser;
    if (identity == null || identity.uid.isEmpty) {
      throw StateError('Inicia sesión para usar las tareas de Sara.');
    }
    final token = await _authGateway.getIdToken();
    if (token == null || token.isEmpty) {
      throw StateError('No se pudo validar tu sesión. Vuelve a iniciar sesión.');
    }

    final uri = Uri.parse('$_baseUrl$path');
    final headers = <String, String>{
      'Authorization': 'Bearer $token',
      'Accept': 'application/json',
      if (body != null) 'Content-Type': 'application/json',
    };
    late final http.Response response;
    if (method == 'GET') {
      response = await _client.get(uri, headers: headers)
          .timeout(const Duration(seconds: 30));
    } else if (method == 'POST') {
      response = await _client.post(uri, headers: headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 30));
    } else {
      throw ArgumentError.value(method, 'method');
    }

    Map<String, dynamic> data = {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) data = decoded;
    } on FormatException {
      // Do not expose raw server response bodies.
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = data['error'] is String ? data['error'] as String : 'request_failed';
      throw SaraTaskServiceException(
        'No se pudo completar la solicitud de tarea (${response.statusCode}: $code).',
        response.statusCode,
        code,
      );
    }
    return data;
  }

  Future<SaraTask> createTask(String prompt) async {
    final normalized = prompt.trim();
    if (normalized.isEmpty || normalized.length > 20000) {
      throw ArgumentError('La tarea debe contener entre 1 y 20 000 caracteres.');
    }
    return SaraTask.fromJson(
      await _request('POST', '/v1/tasks', body: {'prompt': normalized}),
    );
  }

  Future<SaraTask> getTask(String taskId) async {
    _validateTaskId(taskId);
    return SaraTask.fromJson(await _request('GET', '/v1/tasks/$taskId'));
  }

  Future<List<SaraTaskStep>> getSteps(String taskId) async {
    _validateTaskId(taskId);
    final data = await _request('GET', '/v1/tasks/$taskId/steps');
    final raw = data['steps'];
    if (raw is! List) throw const FormatException('Lista de pasos no válida.');
    return raw
        .whereType<Map>()
        .map((item) => SaraTaskStep.fromJson(Map<String, dynamic>.from(item)))
        .toList(growable: false);
  }

  Future<SaraTask> decide(String taskId, {required bool approve}) async {
    _validateTaskId(taskId);
    return SaraTask.fromJson(await _request(
      'POST',
      '/v1/tasks/$taskId/decision',
      body: {'decision': approve ? 'approve' : 'reject'},
    ));
  }

  void _validateTaskId(String taskId) {
    if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(taskId)) {
      throw ArgumentError.value(taskId, 'taskId', 'Identificador no válido.');
    }
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}

class SaraTaskServiceException implements Exception {
  const SaraTaskServiceException(this.message, this.statusCode, this.code);

  final String message;
  final int statusCode;
  final String code;

  @override
  String toString() => message;
}
