import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Operator-only, read-only Firebase inventory for the Sara Staging Worker.
class SaraStreamSyncInventoryScreen extends StatefulWidget {
  const SaraStreamSyncInventoryScreen({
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

  static const stagingApiBaseUrl =
      'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';

  @override
  State<SaraStreamSyncInventoryScreen> createState() =>
      _SaraStreamSyncInventoryScreenState();
}

class _SaraStreamSyncInventoryScreenState
    extends State<SaraStreamSyncInventoryScreen> {
  late final Uri _baseUri = widget.baseUri ??
      Uri.parse(SaraStreamSyncInventoryScreen.stagingApiBaseUrl);
  late final http.Client _client = widget.client ?? http.Client();

  bool _loading = false;
  Map<String, dynamic>? _authInventory;
  Map<String, dynamic>? _rtdbInventory;
  String? _authError;
  String? _rtdbError;

  @override
  void dispose() {
    if (widget.client == null) _client.close();
    super.dispose();
  }

  Future<String> _getToken() async {
    if (widget.tokenProvider != null) {
      final token = await widget.tokenProvider!();
      if (token.isEmpty) throw StateError('No se pudo validar la sesión.');
      return token;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != widget.uid) {
      throw StateError('Inicia sesión para consultar el inventario.');
    }
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw StateError('No se pudo validar la sesión.');
    }
    return token;
  }

  void _validateStagingHost() {
    final host = Uri.parse(
      SaraStreamSyncInventoryScreen.stagingApiBaseUrl,
    ).host;
    if (_baseUri.scheme != 'https' ||
        _baseUri.host != host ||
        _baseUri.port != 443 ||
        _baseUri.userInfo.isNotEmpty ||
        _baseUri.hasQuery ||
        _baseUri.hasFragment) {
      throw StateError('El inventario solo permite el Worker HTTPS de Staging.');
    }
  }

  Future<Map<String, dynamic>> _getInventory(
    String path,
    String token,
  ) async {
    final response = await _client.get(
      _baseUri.resolve(path),
      headers: {
        'accept': 'application/json',
        'authorization': 'Bearer $token',
        'cache-control': 'no-store',
      },
    ).timeout(const Duration(seconds: 45));

    Map<String, dynamic> payload;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) throw const FormatException();
      payload = decoded;
    } on FormatException {
      throw StateError('El Worker devolvió una respuesta no válida.');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = payload['error'] is String
          ? payload['error'] as String
          : 'inventory_request_failed';
      final message = response.statusCode == 403
          ? 'Acceso reservado al operador autorizado ($code).'
          : 'Inventario respondió $code (${response.statusCode}).';
      throw StateError(message);
    }
    if (payload['ok'] != true || payload['mode'] is! String) {
      throw StateError('El Worker no confirmó un inventario de solo lectura.');
    }
    return payload;
  }

  Future<void> _loadInventory() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _authInventory = null;
      _rtdbInventory = null;
      _authError = null;
      _rtdbError = null;
    });
    try {
      _validateStagingHost();
      final token = await _getToken();
      try {
        final result = await _getInventory(
          '/v1/stream-sync/auth-inventory',
          token,
        );
        if (mounted) setState(() => _authInventory = result);
      } catch (error) {
        if (mounted) {
          setState(() => _authError =
              error.toString().replaceFirst('Bad state: ', ''));
        }
      }
      try {
        final result = await _getInventory(
          '/v1/stream-sync/rtdb-inventory',
          token,
        );
        if (mounted) setState(() => _rtdbInventory = result);
      } catch (error) {
        if (mounted) {
          setState(() => _rtdbError =
              error.toString().replaceFirst('Bad state: ', ''));
        }
      }
    } catch (error) {
      final message = error.toString().replaceFirst('Bad state: ', '');
      if (mounted) {
        setState(() {
          _authError = message;
          _rtdbError = message;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _resultCard({
    required String title,
    required Map<String, dynamic>? data,
    required String? error,
    required List<Widget> details,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            if (data != null) ...[
              const Row(children: [
                Icon(Icons.verified, color: Colors.green),
                SizedBox(width: 8),
                Text('Consulta completada · solo lectura'),
              ]),
              const SizedBox(height: 8),
              ...details,
            ] else if (error != null) ...[
              Text(error, style: TextStyle(
                color: Theme.of(context).colorScheme.error,
              )),
            ] else
              const Text('Pendiente de consulta',
                  style: TextStyle(color: Colors.white60)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authCount = _authInventory?['user_count'];
    final authPages = _authInventory?['pages_read'];
    final counts = _rtdbInventory?['counts'];
    final rtdbCounts = counts is Map
        ? Map<String, dynamic>.from(counts)
        : <String, dynamic>{};
    final limitations = _rtdbInventory?['limitations'];
    final writesPerformed = limitations is Map
        ? limitations['writes_performed']
        : null;

    return Scaffold(
      appBar: AppBar(title: const Text('Sara · Inventario Firebase')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(children: [
                  Icon(Icons.shield_outlined),
                  SizedBox(width: 8),
                  Text('Staging · operador autorizado',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                ]),
                const SizedBox(height: 8),
                Text(_baseUri.host,
                    style: const TextStyle(color: Colors.white60, fontSize: 12)),
                const SizedBox(height: 8),
                const Text(
                  'Consulta únicamente cantidades y metadatos mínimos. No descarga mensajes, '
                  'identificadores de remitentes, enlaces multimedia ni archivos. No escribe '
                  'en Firebase, Stream o Supabase.',
                ),
              ],
            ),
          )),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const ValueKey('sara-load-stream-sync-inventory'),
            onPressed: _loading ? null : _loadInventory,
            icon: _loading
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_alt),
            label: Text(_loading
                ? 'Consultando inventarios…'
                : 'Consultar inventarios Firebase'),
          ),
          const SizedBox(height: 12),
          _resultCard(
            title: 'Firebase Authentication',
            data: _authInventory,
            error: _authError,
            details: [
              Text('Usuarios: ${authCount ?? '—'}'),
              Text('Páginas consultadas: ${authPages ?? '—'}'),
            ],
          ),
          _resultCard(
            title: 'Firebase Realtime Database',
            data: _rtdbInventory,
            error: _rtdbError,
            details: [
              Text('Usuarios RTDB: ${rtdbCounts['rtdb_users'] ?? '—'}'),
              Text('Chats: ${rtdbCounts['chat_channels'] ?? '—'}'),
              Text('Grupos: ${rtdbCounts['group_chat_channels'] ?? '—'}'),
              Text('Canales totales: ${rtdbCounts['total_channels'] ?? '—'}'),
              Text('Mensajes: ${rtdbCounts['messages'] ?? '—'}'),
              Text('Canales con mensajes: ${rtdbCounts['channels_with_messages'] ?? '—'}'),
              Text('Escrituras realizadas: ${writesPerformed ?? 'no confirmado'}'),
            ],
          ),
        ],
      ),
    );
  }
}
