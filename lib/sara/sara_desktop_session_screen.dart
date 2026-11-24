import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

/// Supervised E2B desktop session for Sara Staging.
/// The Worker owns the sandbox; this screen never creates a replacement session.
class SaraDesktopSessionScreen extends StatefulWidget {
  const SaraDesktopSessionScreen({
    super.key,
    required this.uid,
    required this.sessionId,
    required this.targetUrl,
    this.baseUri,
    this.client,
    this.tokenProvider,
  });

  final String uid;
  final String sessionId;
  final String targetUrl;
  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;

  static const String stagingApiBaseUrl =
      'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';

  @override
  State<SaraDesktopSessionScreen> createState() =>
      _SaraDesktopSessionScreenState();
}

class _SaraDesktopSessionScreenState extends State<SaraDesktopSessionScreen> {
  late final Uri _baseUri =
      widget.baseUri ?? Uri.parse(SaraDesktopSessionScreen.stagingApiBaseUrl);
  late final http.Client _client = widget.client ?? http.Client();
  String? _streamUrl;
  String? _status;
  String? _error;
  bool _loading = false;
  bool _resuming = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startLiveView());
  }

  @override
  void dispose() {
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
      throw StateError('Inicia sesión para controlar la sesión de Sara.');
    }
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) {
      throw StateError('No se pudo validar tu sesión.');
    }
    return value;
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    Map<String, dynamic> body = const {},
  }) async {
    final stagingHost =
        Uri.parse(SaraDesktopSessionScreen.stagingApiBaseUrl).host;
    if (_baseUri.scheme != 'https' ||
        _baseUri.host != stagingHost ||
        _baseUri.userInfo.isNotEmpty ||
        _baseUri.hasQuery ||
        _baseUri.hasFragment) {
      throw StateError('Esta función solo está habilitada en Sara Staging.');
    }
    final token = await _token();
    final response = await _client
        .post(
          _baseUri.resolve(path),
          headers: {
            'accept': 'application/json',
            'content-type': 'application/json',
            'authorization': 'Bearer $token',
          },
          body: jsonEncode({'session_id': widget.sessionId, ...body}),
        )
        .timeout(const Duration(seconds: 30));
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Sara devolvió una respuesta inválida.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300 ||
        decoded['ok'] != true) {
      final code = decoded['error'] is String
          ? decoded['error'] as String
          : 'desktop_session_request_failed';
      throw StateError('Sara respondió: $code (${response.statusCode}).');
    }
    return decoded;
  }

  Future<void> _startLiveView() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _request(
        '/v1/browser/e2b/session/desktop-stream',
        body: {'url': widget.targetUrl},
      );
      final rawUrl = result['stream_url'];
      final uri = rawUrl is String ? Uri.tryParse(rawUrl) : null;
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          result['session_id'] != widget.sessionId ||
          result['view_only'] != false) {
        throw StateError(
          'Sara no confirmó un Live View HTTPS de solo lectura para esta sesión.',
        );
      }
      if (!mounted) return;
      setState(() {
        _streamUrl = uri.toString();
        _status = 'Escritorio conectado · control humano';
      });
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (error) {
      if (mounted) {
        setState(() => _error =
            error.toString().replaceFirst('Bad state: ', ''));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _continueWithSara() async {
    if (_resuming) return;
    setState(() {
      _resuming = true;
      _error = null;
      _status = 'Sara está comprobando la misma página…';
    });
    try {
      final result = await _request(
        '/v1/browser/e2b/session/resume',
        body: {'url': widget.targetUrl},
      );
      if (result['session_id'] != widget.sessionId ||
          result['same_sandbox'] != true ||
          result['same_page'] != true) {
        throw StateError(
          'Sara no confirmó que puede continuar en la misma sesión y página.',
        );
      }
      if (result['captcha_clear'] != true || result['resumed'] != true) {
        if (!mounted) return;
        setState(() {
          _status =
              'La verificación humana sigue pendiente. Sara permanece pausada.';
        });
        return;
      }
      if (mounted) {
        setState(() {
          _status = 'Verificación despejada. Sara puede continuar en esta sesión.';
          _streamUrl = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _status = 'Sara sigue pausada.';
          _error = error.toString().replaceFirst('Bad state: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _resuming = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sara · Escritorio en vivo')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.desktop_windows_outlined),
              title: Text('Sesión E2B supervisada'),
              subtitle: Text(
                'El control humano usa el mismo navegador y la misma sesión de Sara.',
              ),
            ),
            SelectableText('Sesión: ${widget.sessionId}'),
            const SizedBox(height: 12),
            if (_status != null)
              Text(_status!, key: const ValueKey('sara-desktop-status')),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                key: const ValueKey('sara-desktop-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 16),
            OutlinedButton.icon(
              key: const ValueKey('sara-desktop-reopen-live-view'),
              onPressed: _loading ? null : _startLiveView,
              icon: const Icon(Icons.open_in_browser),
              label: Text(_loading ? 'Conectando…' : 'Abrir / reconectar Live View'),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey('sara-continue-with-sara'),
              onPressed: _resuming ? null : _continueWithSara,
              icon: _resuming
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.play_arrow),
              label: Text(_resuming ? 'Comprobando…' : 'Continuar con Sara'),
            ),
            const SizedBox(height: 12),
            const Text(
              'Si aparece CAPTCHA o una verificación, resuélvela tú. Sara permanece pausada; al pulsar “Continuar con Sara”, el servidor debe revisar esa misma página y solo reanudar si la verificación ya desapareció.',
            ),
          ],
        ),
      ),
    );
  }
}
