import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

/// Staging-only manual Live View for the existing InstaBox machine.
/// The signed desktop URL is kept in memory only and opened externally.
class SaraInstaBoxDesktopScreen extends StatefulWidget {
  const SaraInstaBoxDesktopScreen({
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
  State<SaraInstaBoxDesktopScreen> createState() =>
      _SaraInstaBoxDesktopScreenState();
}

class _SaraInstaBoxDesktopScreenState extends State<SaraInstaBoxDesktopScreen> {
  late final Uri _baseUri =
      widget.baseUri ?? Uri.parse(SaraInstaBoxDesktopScreen.stagingApiBaseUrl);
  late final http.Client _client = widget.client ?? http.Client();
  String? _sessionId;
  String _state = 'closed';
  String? _status;
  String? _error;
  bool _busy = false;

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
      throw StateError('Inicia sesión para abrir el escritorio de Sara.');
    }
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) {
      throw StateError('No se pudo validar tu sesión.');
    }
    return value;
  }

  void _validateStaging() {
    final expected = Uri.parse(SaraInstaBoxDesktopScreen.stagingApiBaseUrl);
    if (_baseUri.scheme != 'https' ||
        _baseUri.host != expected.host ||
        _baseUri.port != 443 ||
        _baseUri.userInfo.isNotEmpty ||
        _baseUri.hasQuery ||
        _baseUri.hasFragment) {
      throw StateError('InstaBox Live View solo está habilitado en Staging.');
    }
  }

  Future<Map<String, dynamic>> _request(
    String action, {
    String? sessionId,
    String? url,
  }) async {
    _validateStaging();
    final token = await _token();
    final response = await _client
        .post(
          _baseUri.resolve('/v1/browser/instabox/desktop'),
          headers: {
            'accept': 'application/json',
            'content-type': 'application/json',
            'authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'action': action,
            if (sessionId != null) 'session_id': sessionId,
            if (url != null) 'url': url,
          }),
        )
        .timeout(const Duration(seconds: 90));
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Sara devolvió una respuesta inválida.');
    }
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        decoded['error'] is String) {
      final code = decoded['error'] is String
          ? decoded['error'] as String
          : 'instabox_liveview_failed';
      throw StateError('Sara respondió: $code (' + response.statusCode.toString() + ').');
    }
    if (action != 'create' && decoded['session_id'] != sessionId) {
      throw StateError('Sara no confirmó la misma máquina.');
    }
    return decoded;
  }

  Future<void> _openLink(Map<String, dynamic> result) async {
    final raw = result['stream_url'];
    if (raw is! String || raw.isEmpty) {
      throw StateError('InstaBox no devolvió un enlace VNC válido.');
    }
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        uri.host.isEmpty) {
      throw StateError('El enlace VNC no superó la validación HTTPS.');
    }
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened) throw StateError('No se pudo abrir el escritorio en el navegador.');
    if (mounted) {
      setState(() => _status = 'Escritorio abierto · enlace temporal de 10 minutos.');
    }
  }

  Future<void> _create() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; _status = 'Conectando con InstaBox…'; });
    try {
      final created = await _request('create');
      final id = created['session_id'];
      if (id is! String || created['provider'] != 'instabox' ||
          created['browser'] != 'firefox' || created['state'] != 'ai') {
        throw StateError('Sara no confirmó el escritorio Firefox de InstaBox.');
      }
      _sessionId = id;
      _state = 'ai';
      await _request('navigate', sessionId: id, url: 'https://example.com/');
      await _openLink(created);
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _renewLink() async {
    final id = _sessionId;
    if (_busy || id == null) return;
    setState(() { _busy = true; _error = null; });
    try {
      final result = await _request('stream_url', sessionId: id);
      await _openLink(result);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changeControl(bool human) async {
    final id = _sessionId;
    if (_busy || id == null) return;
    setState(() { _busy = true; _error = null; });
    try {
      final result = await _request(
        human ? 'manual_start' : 'manual_resume',
        sessionId: id,
      );
      if (result['state'] != (human ? 'human' : 'ai') ||
          result['same_machine'] != true) {
        throw StateError('No se confirmó el cambio de control en la misma máquina.');
      }
      _state = human ? 'human' : 'ai';
      await _openLink(result);
      if (mounted) setState(() => _status = human
          ? 'Control humano activo · Sara está pausada.'
          : 'Sara puede retomar el control de esta misma máquina.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _close() async {
    final id = _sessionId;
    if (_busy || id == null) return;
    setState(() { _busy = true; _error = null; });
    try {
      await _request('close', sessionId: id);
      if (mounted) setState(() {
        _sessionId = null;
        _state = 'closed';
        _status = 'Enlace VNC revocado y sesión cerrada.';
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _sessionId != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Sara · InstaBox Firefox')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(children: [
                    Icon(Icons.desktop_windows_outlined),
                    SizedBox(width: 8),
                    Text('Live View oficial de InstaBox',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                  ]),
                  const SizedBox(height: 8),
                  Text('Estado: $_state'),
                  const SizedBox(height: 8),
                  const Text(
                    'El escritorio se abre en el navegador externo mediante un enlace VNC temporal. '
                    'No se guarda el enlace en el chat ni en el dispositivo.',
                  ),
                  if (_status != null) ...[
                    const SizedBox(height: 10),
                    Text(_status!, style: const TextStyle(color: Colors.white70)),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (!active)
            FilledButton.icon(
              onPressed: _busy ? null : _create,
              icon: _busy
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.play_arrow),
              label: Text(_busy ? 'Conectando…' : 'Conectar al escritorio Firefox'),
            )
          else ...[
            OutlinedButton.icon(
              onPressed: _busy ? null : _renewLink,
              icon: const Icon(Icons.open_in_browser),
              label: const Text('Abrir / renovar enlace VNC'),
            ),
            if (_state == 'ai')
              FilledButton.icon(
                onPressed: _busy ? null : () => _changeControl(true),
                icon: const Icon(Icons.pan_tool_alt_outlined),
                label: const Text('Tomar control manual'),
              ),
            if (_state == 'human')
              FilledButton.icon(
                onPressed: _busy ? null : () => _changeControl(false),
                icon: const Icon(Icons.smart_toy_outlined),
                label: const Text('Listo, Sara puede retomar'),
              ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _close,
              icon: const Icon(Icons.link_off),
              label: const Text('Cerrar y revocar enlace'),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          if (_busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
          ],
        ],
      ),
    );
  }
}
