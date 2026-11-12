import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import 'gmail_sync_cursor_store.dart';

/// Google Workspace API client for Sara's isolated Staging Worker.
///
/// Google OAuth refresh/access tokens stay on the Worker. The app sends only
/// the signed-in Firebase user's ID token and never stores Google credentials.
class GoogleWorkspaceStagingService {
  GoogleWorkspaceStagingService({http.Client? client, GmailSyncCursorStore? cursorStore})
      : _client = client ?? http.Client(),
        _cursorStore = cursorStore ?? GmailSyncCursorStore();

  static final Uri _baseUri = Uri.parse(
    'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  );

  final http.Client _client;
  final GmailSyncCursorStore _cursorStore;

  Future<String> _firebaseToken() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Inicia sesión en OmniStudio primero.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw StateError('No se pudo validar la sesión de Firebase.');
    }
    return token;
  }

  Future<http.Response> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 45),
  }) async {
    final token = await _firebaseToken();
    final uri = _baseUri.resolve(path).replace(
      queryParameters: query == null || query.isEmpty ? null : query,
    );
    final request = http.Request(method, uri)
      ..headers.addAll({
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
        ...headers,
      });
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final streamed = await _client.send(request).timeout(timeout);
    return http.Response.fromStream(streamed);
  }

  Map<String, dynamic> _decode(http.Response response) {
    dynamic value;
    try {
      value = jsonDecode(response.body);
    } on FormatException {
      throw StateError(
        'Respuesta no válida del servidor (${response.statusCode}).',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = value is Map ? value['error']?.toString() : null;
      throw StateError(_friendlyError(code, response.statusCode));
    }
    if (value is! Map) {
      throw const FormatException('Respuesta JSON inesperada de Sara.');
    }
    return Map<String, dynamic>.from(value);
  }

  String _friendlyError(String? code, int status) {
    switch (code) {
      case 'google_not_connected':
        return 'Conecta Google Workspace para continuar.';
      case 'google_reauthorization_required':
      case 'google_token_refresh_failed':
        return 'La autorización de Google venció. Vuelve a conectar la cuenta.';
      case 'google_action_approval_required':
      case 'valid_one_time_google_approval_required':
      case 'google_approval_missing_expired_or_already_confirmed':
        return 'La aprobación venció o ya se utilizó. Prepara la acción de nuevo.';
      case 'google_write_outcome_unknown':
      case 'google_write_outcome_unknown_no_retry':
        return 'Google no confirmó el resultado. No repitas la acción automáticamente para evitar duplicados.';
      case 'drive_upload_file_invalid_or_too_large':
        return 'El archivo debe pesar entre 1 byte y 10 MB.';
      case 'drive_file_export_format_unsupported':
        return 'Este formato de Google Drive todavía no se puede exportar.';
      case 'unauthorized':
        return 'Tu sesión venció. Inicia sesión de nuevo.';
      default:
        return 'Google Workspace no pudo completar la solicitud ($status${code == null ? '' : ': $code'}).';
    }
  }

  List<Map<String, dynamic>> _rows(dynamic value) {
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> connectionStatus() async {
    final response = await _request('GET', '/v1/integrations/google');
    return _decode(response);
  }

  Future<List<Map<String, dynamic>>> searchEmails(
    String query, {
    int maxResults = 20,
  }) async {
    final response = await _request(
      'GET',
      '/v1/integrations/google/gmail/messages',
      query: {
        'q': query.trim().isEmpty ? 'newer_than:30d' : query.trim(),
        'maxResults': '$maxResults',
      },
    );
    return _rows(_decode(response)['messages']);
  }

  Future<Map<String, dynamic>> readEmail(String messageId) async {
    final response = await _request(
      'GET',
      '/v1/integrations/google/gmail/messages/${Uri.encodeComponent(messageId)}',
    );
    return _decode(response);
  }

  Future<List<Map<String, dynamic>>> gmailLabels() async {
    final response = await _request(
      'GET',
      '/v1/integrations/google/gmail/labels',
    );
    return _rows(_decode(response)['labels']);
  }

  Future<Map<String, dynamic>> gmailProfile() async {
    final response = await _request(
      'GET',
      '/v1/integrations/google/gmail/profile',
    );
    return _decode(response);
  }

  Future<Map<String, dynamic>> gmailReport({
    String query = 'newer_than:30d',
  }) async {
    final response = await _request(
      'GET',
      '/v1/integrations/google/gmail/reports',
      query: {'q': query},
    );
    return _decode(response);
  }

  Future<http.Response> exportGmail({
    String query = 'in:anywhere',
    String? pageToken,
  }) async {
    final response = await _request(
      'GET',
      '/v1/integrations/google/gmail/export',
      query: {
        'q': query,
        'maxResults': '100',
        if (pageToken != null && pageToken.isNotEmpty) 'pageToken': pageToken,
      },
    );
    if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    return response;
  }

  Future<Map<String, dynamic>> exportAllGmail({
    String query = 'in:anywhere',
    void Function(int page, int exportedCount)? onProgress,
    int maxPages = 10000,
  }) async {
    final messages = <dynamic>[];
    String? pageToken;
    final seenPageTokens = <String>{};
    var page = 0;
    do {
      if (page >= maxPages) {
        throw StateError('La exportación superó el límite de páginas y quedó incompleta.');
      }
      final response = await exportGmail(query: query, pageToken: pageToken);
      dynamic decoded;
      try { decoded = jsonDecode(response.body); }
      on FormatException {
        throw const FormatException('El servidor devolvió una página de exportación no válida.');
      }
      List<dynamic> pageMessages;
      String? nextToken;
      if (decoded is List) {
        pageMessages = decoded;
      } else if (decoded is Map) {
        final rawMessages = decoded['messages'] ?? decoded['data'] ?? decoded['items'];
        if (rawMessages is! List) throw const FormatException('La página de Gmail no contiene una lista de mensajes.');
        pageMessages = rawMessages;
        final rawToken = decoded['nextPageToken'] ??
            decoded['next_page_token'] ??
            decoded['pageTokenNext'];
        if (rawToken is String && rawToken.isNotEmpty) {
          if (!seenPageTokens.add(rawToken)) {
            throw StateError('Gmail repitió un token de página; la exportación se detuvo para evitar un bucle.');
          }
          nextToken = rawToken;
        }
      } else {
        throw const FormatException('Formato de exportación de Gmail inesperado.');
      }
      messages.addAll(pageMessages);
      page++;
      onProgress?.call(page, messages.length);
      pageToken = nextToken;
    } while (pageToken != null);
    return {
      'query': query,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'page_count': page,
      'message_count': messages.length,
      'complete': true,
      'messages': messages,
    };
  }

  Future<GmailSyncCursor?> loadGmailSyncCursor() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) throw StateError('Inicia sesión para consultar la sincronización de Gmail.');
    return _cursorStore.read(uid);
  }

  Future<void> saveGmailSyncCursor(String historyId) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) throw StateError('Inicia sesión para guardar la sincronización de Gmail.');
    await _cursorStore.write(uid, historyId: historyId, checkedAt: DateTime.now());
  }

  Future<Map<String, dynamic>> monitorGmail(String startHistoryId) async {
    final response = await _request(
      'GET',
      '/v1/integrations/google/gmail/monitor',
      query: {'startHistoryId': startHistoryId},
    );
    return _decode(response);
  }

  Future<List<Map<String, dynamic>>> searchDrive(
    String query, {
    int pageSize = 25,
    String? pageToken,
  }) async {
    final response = await _request(
      'GET',
      '/v1/integrations/google/drive/files',
      query: {
        'q': query.trim().isEmpty ? 'trashed = false' : query.trim(),
        'pageSize': '$pageSize',
        if (pageToken != null && pageToken.isNotEmpty) 'pageToken': pageToken,
      },
    );
    return _rows(_decode(response)['files']);
  }

  Future<Uint8List> downloadDriveFile(String fileId) async {
    final response = await _request(
      'GET',
      '/v1/integrations/google/drive/files/${Uri.encodeComponent(fileId)}/download',
      headers: const {'Accept': '*/*'},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      _decode(response);
    }
    return response.bodyBytes;
  }

  Future<List<Map<String, dynamic>>> calendars() async {
    final response = await _request(
      'GET',
      '/v1/integrations/google/calendar/calendars',
    );
    return _rows(_decode(response)['calendars']);
  }

  Future<List<Map<String, dynamic>>> upcomingEvents({
    bool allCalendars = true,
    String? calendarId,
    int maxResults = 50,
  }) async {
    final response = await _request(
      'GET',
      '/v1/integrations/google/calendar/events',
      query: {
        'all': allCalendars ? 'true' : 'false',
        'maxResults': '$maxResults',
        if (calendarId != null) 'calendarId': calendarId,
      },
    );
    return _rows(_decode(response)['events']);
  }

  /// Creates a short-lived, payload-bound approval. The app must display
  /// [GoogleWorkspaceApproval.preview] and ask the user before confirming it.
  Future<GoogleWorkspaceApproval> prepareAction(
    String action,
    Map<String, dynamic> payload,
  ) async {
    final response = await _request(
      'POST',
      '/v1/integrations/google/approvals',
      body: {'action': action, 'payload': payload},
    );
    final data = _decode(response);
    final id = data['approval_id'];
    final preview = data['preview'];
    if (id is! String || preview is! Map) {
      throw const FormatException('Google no devolvió una aprobación válida.');
    }
    return GoogleWorkspaceApproval(
      id: id,
      action: action,
      preview: Map<String, dynamic>.from(preview),
      expiresAt: DateTime.tryParse(data['expires_at']?.toString() ?? ''),
    );
  }

  /// Invoke only after the user reviews the preview and explicitly confirms.
  Future<void> confirmAction(GoogleWorkspaceApproval approval) async {
    final response = await _request(
      'POST',
      '/v1/integrations/google/approvals/${approval.id}/confirm',
      body: const {},
    );
    if (_decode(response)['status'] != 'approved') {
      throw StateError('El servidor no confirmó la aprobación.');
    }
  }

  Future<Map<String, dynamic>> sendEmail({
    required String to,
    required String subject,
    required String body,
    required String approvalId,
  }) async =>
      _approvedJson(
        '/v1/integrations/google/gmail/send',
        {'to': to, 'subject': subject, 'body': body},
        approvalId,
      );

  Future<Map<String, dynamic>> createDraft({
    required String to,
    required String subject,
    required String body,
    required String approvalId,
  }) async =>
      _approvedJson(
        '/v1/integrations/google/gmail/drafts',
        {'to': to, 'subject': subject, 'body': body},
        approvalId,
      );

  Future<Map<String, dynamic>> changeLabels({
    required String messageId,
    required List<String> addLabelIds,
    required List<String> removeLabelIds,
    required String approvalId,
  }) async =>
      _approvedJson(
        '/v1/integrations/google/gmail/messages/${Uri.encodeComponent(messageId)}/labels',
        {
          'addLabelIds': addLabelIds,
          'removeLabelIds': removeLabelIds,
        },
        approvalId,
      );

  Future<Map<String, dynamic>> createDriveFolder({
    required String name,
    required String approvalId,
  }) async =>
      _approvedJson(
        '/v1/integrations/google/drive/folders',
        {'name': name},
        approvalId,
      );

  Future<Map<String, dynamic>> _approvedJson(
    String path,
    Map<String, dynamic> body,
    String approvalId,
  ) async {
    final response = await _request(
      'POST',
      path,
      body: body,
      headers: {
        'X-Google-Approval-Id': approvalId,
        'Idempotency-Key': _idempotencyKey(),
      },
    );
    return _decode(response);
  }

  Future<Map<String, dynamic>> uploadDriveFile({
    required String name,
    required Uint8List bytes,
    required String approvalId,
  }) async {
    if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024) {
      throw StateError('El archivo debe pesar entre 1 byte y 10 MB.');
    }
    final token = await _firebaseToken();
    final request = http.MultipartRequest(
      'POST',
      _baseUri.resolve('/v1/integrations/google/drive/upload'),
    );
    request.headers.addAll({
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
      'X-Google-Approval-Id': approvalId,
      'Idempotency-Key': _idempotencyKey(),
    });
    request.fields['name'] = name;
    request.files.add(http.MultipartFile.fromBytes('file', bytes, filename: name));
    final streamed = await _client.send(request).timeout(
      const Duration(seconds: 90),
    );
    return _decode(await http.Response.fromStream(streamed));
  }

  Future<Uint8List> downloadGmailAttachment(
    String messageId,
    String attachmentId,
  ) async {
    final response = await _request(
      'GET',
      '/v1/integrations/google/gmail/messages/${Uri.encodeComponent(messageId)}/attachments/${Uri.encodeComponent(attachmentId)}',
      headers: const {'Accept': '*/*'},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      _decode(response);
    }
    return response.bodyBytes;
  }

  String _idempotencyKey() {
    final random = Random.secure();
    final suffix = List.generate(16, (_) => random.nextInt(16).toRadixString(16)).join();
    return 'sara-${DateTime.now().microsecondsSinceEpoch}-$suffix';
  }

  String sha256Hex(Uint8List bytes) => sha256.convert(bytes).toString();

  void close() => _client.close();
}

class GoogleWorkspaceApproval {
  const GoogleWorkspaceApproval({
    required this.id,
    required this.action,
    required this.preview,
    required this.expiresAt,
  });

  final String id;
  final String action;
  final Map<String, dynamic> preview;
  final DateTime? expiresAt;
}
