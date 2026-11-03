import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/auth_gateway.dart';

class AiAgentChatResponse {
  const AiAgentChatResponse({
    required this.answer,
    this.conversationId,
    this.webSearchStatus,
    this.webSources = const [],
    this.provider,
    this.webSearch = 'not_requested',
  });

  final String answer;
  final String? conversationId;
  final String? webSearchStatus;
  final List<AiAgentWebSource> webSources;
  final String? provider;
  /// Worker-reported status when present; `not_requested` is only the client
  /// fallback for a missing/non-string field and does not prove no search ran.
  final String webSearch;

  bool get usedWebSearch => webSearch == 'searched';
}

/// Safe, structured failure returned by the AI Agent Worker. Optional fields
/// remain null until the Worker includes them in its diagnostic response.
class AiAgentServiceException implements Exception {
  const AiAgentServiceException({
    required this.message,
    required this.statusCode,
    this.errorCode,
    this.stage,
    this.requestId,
  });

  final String message;
  final int statusCode;
  final String? errorCode;
  final String? stage;
  final String? requestId;

  @override
  String toString() => message;
}

String? _safeDiagnostic(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  if (trimmed.isEmpty || trimmed.length > 128 ||
      !RegExp(r'^[A-Za-z0-9_.:-]+$').hasMatch(trimmed)) return null;
  return trimmed;
}

class AiAgentWebSource {
  const AiAgentWebSource({required this.url, this.title, this.description});

  final String url;
  final String? title;
  final String? description;

  static AiAgentWebSource? fromJson(Object? value) {
    if (value is! Map) return null;
    final rawUrl = value['url'];
    if (rawUrl is! String) return null;
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || !uri.hasAuthority || uri.host.isEmpty ||
        !const {'http', 'https'}.contains(uri.scheme.toLowerCase())) return null;
    final title = value['title'];
    final description = value['description'];
    return AiAgentWebSource(
      url: uri.toString(),
      title: title is String && title.trim().isNotEmpty ? title.trim() : null,
      description: description is String && description.trim().isNotEmpty
          ? description.trim()
          : null,
    );
  }
}

/// Client for the authenticated production Worker. ID tokens are only held
/// for the duration of the request; conversation IDs are scoped by Firebase UID.
class AiAgentUltimateService {
  AiAgentUltimateService({
    required AuthGateway authGateway,
    http.Client? client,
    Future<SharedPreferences> Function()? preferencesProvider,
    String? endpoint,
    String? conversationKeyPrefix,
  })  : _authGateway = authGateway,
        _client = client ?? http.Client(),
        _ownsClient = client == null,
        _preferencesProvider = preferencesProvider ?? SharedPreferences.getInstance,
        _endpoint = endpoint ?? AiAgentUltimateService.endpoint,
        _conversationKeyPrefix = conversationKeyPrefix ?? _defaultConversationKeyPrefix;

  static const String endpoint =
      'https://ai-agent-ultimate.gonzalez24029.workers.dev/v1/chat';
  static const String _defaultConversationKeyPrefix = 'ai_agent_ultimate_conversation_';

  final String _endpoint;
  final String _conversationKeyPrefix;

  final AuthGateway _authGateway;
  final http.Client _client;
  final bool _ownsClient;
  final Future<SharedPreferences> Function() _preferencesProvider;
  String? _activeUid;
  String? _conversationId;
  String? _activeStorageKey;
  bool _webSearchEnabled = false;

  bool get webSearchEnabled => _webSearchEnabled;
  static const bool supportsWebSearch = true;
  static const bool supportsConversations = true;

  String _conversationStorageKey(String uid, String? conversationStorageId) {
    final scope = conversationStorageId?.trim();
    return '$_conversationKeyPrefix$uid${scope == null || scope.isEmpty ? '' : '_$scope'}';
  }

  Future<String?> _loadConversationId(
    String uid, {
    String? conversationStorageId,
  }) async {
    final storageKey = _conversationStorageKey(uid, conversationStorageId);
    if (_activeUid == uid && _activeStorageKey == storageKey) {
      return _conversationId;
    }
    final preferences = await _preferencesProvider();
    _activeUid = uid;
    _activeStorageKey = storageKey;
    _conversationId = preferences.getString(storageKey);
    return _conversationId;
  }

  Future<void> setWebSearchEnabled(bool enabled) async {
    _webSearchEnabled = enabled;
  }

  /// Clears only this user's locally remembered ID. The next message starts
  /// a new server conversation without sending the old conversation ID.
  Future<void> startNewConversation({String? conversationStorageId}) async {
    final uid = _authGateway.currentUser?.uid;
    if (uid == null || uid.isEmpty) {
      _activeUid = null;
      _conversationId = null;
      _activeStorageKey = null;
      return;
    }
    final storageKey = _conversationStorageKey(uid, conversationStorageId);
    final preferences = await _preferencesProvider();
    await preferences.remove(storageKey);
    if (_activeUid == uid && _activeStorageKey == storageKey) {
      _conversationId = null;
    }
  }

  Future<AiAgentChatResponse> sendMessage(
    String prompt, {
    bool? webSearch,
    String? conversationId,
    bool useStoredConversation = true,
    String? conversationStorageId,
  }) async {
    final normalizedPrompt = prompt.trim();
    if (normalizedPrompt.isEmpty) {
      throw ArgumentError.value(prompt, 'prompt', 'El mensaje está vacío.');
    }

    final identity = _authGateway.currentUser;
    final uid = identity?.uid;
    if (uid == null || uid.isEmpty) {
      throw StateError('Inicia sesión en OmniStudio para conversar.');
    }
    final idToken = await _authGateway.getIdToken();
    if (idToken == null || idToken.isEmpty) {
      throw StateError('Inicia sesión en OmniStudio para conversar.');
    }
    final activeConversationId = conversationId?.trim().isNotEmpty == true
        ? conversationId!.trim()
        : useStoredConversation
            ? await _loadConversationId(
                uid,
                conversationStorageId: conversationStorageId,
              )
            : null;
    final body = <String, Object>{'prompt': normalizedPrompt};
    if (activeConversationId != null && activeConversationId.isNotEmpty) {
      body['conversation_id'] = activeConversationId;
    }
    if (webSearch ?? _webSearchEnabled) body['web_search'] = true;

    final response = await _client
        .post(
          Uri.parse(_endpoint),
          headers: {
            'Authorization': 'Bearer $idToken',
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 45));

    Map<String, dynamic> data = {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) data = decoded;
    } on FormatException {
      // Never expose provider response details or credentials.
    }

    if (response.statusCode == 202) {
      return const AiAgentChatResponse(
        answer: 'Esta solicitud requiere autorización. No se ejecutó ninguna acción.',
      );
    }
    if (response.statusCode != 200) {
      final errorCode = _safeDiagnostic(data['error']);
      final stage = _safeDiagnostic(data['stage']);
      final requestId = _safeDiagnostic(data['request_id']) ??
          _safeDiagnostic(response.headers['cf-ray']);
      throw AiAgentServiceException(
        message: 'Error HTTP ${response.statusCode}: ${errorCode ?? 'Error desconocido'}',
        statusCode: response.statusCode,
        errorCode: errorCode,
        stage: stage,
        requestId: requestId,
      );
    }

    final answer = data['answer'];
    if (answer is! String || answer.trim().isEmpty) {
      throw StateError('AI Agent Ultimate no devolvió una respuesta válida.');
    }
    final rawId = data['conversation_id'];
    final returnedId = rawId is String && rawId.trim().isNotEmpty ? rawId.trim() : null;
    if (returnedId != null && useStoredConversation) {
      final storageKey = _conversationStorageKey(uid, conversationStorageId);
      final preferences = await _preferencesProvider();
      await preferences.setString(storageKey, returnedId);
      _activeUid = uid;
      _activeStorageKey = storageKey;
      _conversationId = returnedId;
    }
    final rawSources = data['web_sources'];
    final sources = rawSources is List
        ? rawSources.map(AiAgentWebSource.fromJson).whereType<AiAgentWebSource>().toList()
        : <AiAgentWebSource>[];
    final status = data['web_search'];
    final provider = data['provider'];
    final normalizedStatus = status is String ? status : 'not_requested';
    return AiAgentChatResponse(
      answer: answer.trim(),
      conversationId: returnedId,
      webSearchStatus: normalizedStatus,
      webSearch: normalizedStatus,
      provider: provider is String && provider.trim().isNotEmpty
          ? provider.trim()
          : null,
      webSources: sources,
    );
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}
