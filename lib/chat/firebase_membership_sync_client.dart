import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

typedef MembershipOperationPost = Future<http.Response> Function(
  Uri uri, {
  Map<String, String>? headers,
  Object? body,
});

class _PendingMembershipOperation {
  const _PendingMembershipOperation(this.id, this.occurredAt);
  final String id;
  final String occurredAt;
}

/// Calls the authenticated Sara Staging Worker membership endpoint.
///
/// The Worker replays the caller's Firebase ID token against the existing
/// Realtime Database Rules, then records the operation in Supabase. No
/// service-role or Firebase service-account credential is present in Flutter.
class FirebaseMembershipSyncClient {
  FirebaseMembershipSyncClient({
    required this.currentUidProvider,
    required this.tokenProvider,
    Uri? baseUri,
    MembershipOperationPost? post,
    String Function()? operationIdGenerator,
    DateTime Function()? clock,
  })  : _baseUri = baseUri ?? Uri.parse(_configuredBaseUrl),
        _post = post ?? _defaultPost,
        _operationIdGenerator = operationIdGenerator ?? _newUuid,
        _clock = clock ?? DateTime.now;

  static const String _configuredBaseUrl = String.fromEnvironment(
    'SARA_API_BASE_URL',
    defaultValue:
        'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  );
  static const String _stagingHost =
      'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';
  static final RegExp _safeId = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
  static final RegExp _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  final String? Function() currentUidProvider;
  final Future<String?> Function() tokenProvider;
  final Uri _baseUri;
  final MembershipOperationPost _post;
  final String Function() _operationIdGenerator;
  final DateTime Function() _clock;
  final Map<String, _PendingMembershipOperation> _pending = {};

  static Future<http.Response> _defaultPost(
    Uri uri, {
    Map<String, String>? headers,
    Object? body,
  }) {
    return http
        .post(uri, headers: headers, body: body)
        .timeout(const Duration(seconds: 20));
  }

  static String _newUuid() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  void _validateConfiguration() {
    if (_baseUri.scheme != 'https' ||
        _baseUri.host != _stagingHost ||
        _baseUri.port != 443 ||
        (_baseUri.path.isNotEmpty && _baseUri.path != '/') ||
        _baseUri.userInfo.isNotEmpty ||
        _baseUri.query.isNotEmpty ||
        _baseUri.fragment.isNotEmpty) {
      throw StateError('La sincronización de membresía solo permite Sara Staging.');
    }
  }

  Future<int> apply({
    required String uid,
    required String groupId,
    required String memberUid,
    required String eventType,
  }) async {
    final actorUid = uid.trim();
    final group = groupId.trim();
    final member = memberUid.trim();
    if (!_safeId.hasMatch(actorUid) ||
        !_safeId.hasMatch(group) ||
        !_safeId.hasMatch(member) ||
        !{'membership_added', 'membership_removed'}.contains(eventType)) {
      throw ArgumentError('Operación de membresía no válida.');
    }
    if (currentUidProvider() != actorUid) {
      throw StateError('La sesión Firebase cambió; vuelve a abrir el grupo.');
    }
    if (eventType == 'membership_added' && member != actorUid) {
      throw ArgumentError('Solo puedes aceptar tu propia invitación.');
    }
    if (eventType == 'membership_removed' && member == actorUid) {
      throw ArgumentError('No puedes quitarte desde este control.');
    }
    _validateConfiguration();

    final pendingKey = '$actorUid:$eventType:$group:$member';
    final operation = _pending.putIfAbsent(
      pendingKey,
      () {
        final id = _operationIdGenerator();
        if (!_uuid.hasMatch(id)) {
          throw StateError('No se pudo generar el identificador de operación.');
        }
        return _PendingMembershipOperation(
          id,
          _clock().toUtc().toIso8601String(),
        );
      },
    );

    final token = await tokenProvider();
    if (token == null || token.trim().isEmpty) {
      throw StateError('No se pudo validar la sesión Firebase.');
    }

    final uri = _baseUri.resolve('/v1/stream-sync/membership-operation');
    final response = await _post(
      uri,
      headers: {
        'accept': 'application/json',
        'content-type': 'application/json',
        'authorization': 'Bearer $token',
        'cache-control': 'no-store',
      },
      body: jsonEncode({
        'operation_id': operation.id,
        'group_id': group,
        'member_uid': member,
        'event_type': eventType,
        'occurred_at': operation.occurredAt,
      }),
    ).timeout(const Duration(seconds: 20));

    Map<String, dynamic> payload;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) throw const FormatException();
      payload = decoded;
    } on FormatException {
      throw StateError('Sara devolvió una respuesta de membresía no válida.');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = payload['error'] is String
          ? payload['error'] as String
          : 'membership_operation_failed';
      throw StateError('Sara respondió: $code (${response.statusCode}).');
    }

    final revision = payload['revision'];
    if (payload['ok'] != true ||
        payload['operation_id'] != operation.id ||
        revision is! int ||
        revision < 1) {
      throw StateError('Sara no confirmó la revisión de membresía.');
    }

    _pending.remove(pendingKey);
    return revision;
  }
}
