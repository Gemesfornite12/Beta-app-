import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Direct, read-only E2B Chromium page inspection for Sara Staging.
/// This screen is shared by Android and iOS.
class SaraBrowserScreen extends StatefulWidget {
  const SaraBrowserScreen({
    super.key,
    required this.uid,
    this.baseUri,
    this.client,
    this.tokenProvider,
    this.initialUrl,
    this.autoVisit = false,
  });

  final String uid;
  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;
  final String? initialUrl;
  final bool autoVisit;

  static const String stagingApiBaseUrl =
      'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';

  @override
  State<SaraBrowserScreen> createState() => _SaraBrowserScreenState();
}

class _SaraBrowserScreenState extends State<SaraBrowserScreen> {
  late final Uri _baseUri =
      widget.baseUri ?? Uri.parse(SaraBrowserScreen.stagingApiBaseUrl);
  late final http.Client _client = widget.client ?? http.Client();
  final _urlController = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _title;
  String? _finalUrl;
  String? _pageText;
  String? _taskId;
  int? _httpStatus;

  @override
  void initState() {
    super.initState();
    _urlController.text = widget.initialUrl ?? '';
    if (widget.autoVisit && widget.initialUrl != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _visit();
      });
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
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
      throw StateError('Inicia sesión para usar la navegación de Sara.');
    }
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) {
      throw StateError('No se pudo validar tu sesión.');
    }
    return value;
  }

  Future<Map<String, dynamic>> _visitRequest(String targetUrl) async {
    final stagingHost = Uri.parse(SaraBrowserScreen.stagingApiBaseUrl).host;
    if (_baseUri.scheme != 'https' ||
        _baseUri.host != stagingHost ||
        _baseUri.userInfo.isNotEmpty ||
        _baseUri.hasQuery ||
        _baseUri.hasFragment) {
      throw StateError('La navegación está limitada al servidor Sara Staging.');
    }
    final target = Uri.tryParse(targetUrl);
    if (target == null ||
        target.scheme != 'https' ||
        target.host.isEmpty ||
        target.userInfo.isNotEmpty ||
        target.hasFragment) {
      throw StateError('Escribe una dirección HTTPS válida sin credenciales ni fragmentos.');
    }
    final token = await _token();
    final response = await _client
        .post(
          _baseUri.resolve('/v1/browser/visit'),
          headers: {
            'accept': 'application/json',
            'content-type': 'application/json',
            'authorization': 'Bearer $token',
          },
          body: jsonEncode({'url': target.toString()}),
        )
        .timeout(const Duration(seconds: 60));
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Sara devolvió una respuesta inválida.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String
          ? decoded['error'] as String
          : 'browser_visit_failed';
      throw StateError('Sara respondió: $code (${response.statusCode}).');
    }
    if (decoded['ok'] != true ||
        decoded['e2b_verified'] != true ||
        decoded['provider'] != 'e2b' ||
        decoded['browser'] != 'chromium' ||
        decoded['mode'] != 'read_only' ||
        decoded['title'] is! String ||
        decoded['text'] is! String ||
        decoded['final_url'] is! String ||
        decoded['status'] is! int) {
      throw StateError('La respuesta no confirmó una visita E2B Chromium de solo lectura.');
    }
    return decoded;
  }

  Future<void> _visit() async {
    if (_busy) return;
    final targetUrl = _urlController.text.trim();
    final target = Uri.tryParse(targetUrl);
    if (target == null ||
        target.scheme != 'https' ||
        target.host.isEmpty ||
        target.userInfo.isNotEmpty ||
        target.hasFragment) {
      setState(() => _error = 'Escribe una dirección HTTPS válida.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _title = null;
      _finalUrl = null;
      _pageText = null;
      _taskId = null;
      _httpStatus = null;
    });
    try {
      final result = await _visitRequest(targetUrl);
      if (!mounted) return;
      setState(() {
        _title = result['title'] as String;
        _finalUrl = result['final_url'] as String;
        _pageText = result['text'] as String;
        _taskId = result['task_id'] as String?;
        _httpStatus = result['status'] as int;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sara · Navegación web')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Inspección web directa con E2B Chromium',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              'Sara visita páginas HTTPS en modo de solo lectura. No pulsa botones, no envía formularios, no inicia sesión ni realiza compras o cambios.',
              style: TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 18),
            TextField(
              key: const ValueKey('sara-browser-url'),
              controller: _urlController,
              enabled: !_busy,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Dirección del sitio web',
                hintText: 'https://example.com',
                prefixIcon: Icon(Icons.language),
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => _visit(),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey('sara-browser-visit'),
              onPressed: _busy ? null : _visit,
              icon: _busy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.travel_explore),
              label: Text(_busy ? 'Visitando con Chromium…' : 'Visitar página'),
            ),
            if (_busy) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                key: const ValueKey('sara-browser-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (_title != null) ...[
              const SizedBox(height: 18),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.verified_outlined),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text('Resultado verificado · E2B Chromium',
                                style: TextStyle(fontWeight: FontWeight.w700)),
                          ),
                          Chip(label: Text('HTTP $_httpStatus')),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(_title!, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      if (_finalUrl != null) ...[
                        const SizedBox(height: 6),
                        SelectableText(_finalUrl!, style: const TextStyle(fontSize: 12, color: Colors.white70)),
                      ],
                      if (_taskId != null) ...[
                        const SizedBox(height: 6),
                        SelectableText('ID: $_taskId', style: const TextStyle(fontSize: 11, color: Colors.white54)),
                      ],
                      const Divider(height: 24),
                      SelectableText(_pageText ?? ''),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
