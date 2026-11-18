import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

/// Sends one resized image to Sara production for visual analysis.
/// The selected image is processed in memory and is not uploaded to storage.
class SaraImageAnalysisScreen extends StatefulWidget {
  SaraImageAnalysisScreen({
    super.key,
    this.baseUri,
    this.client,
    this.tokenProvider,
    ImagePicker? picker,
  }) : picker = picker ?? ImagePicker();

  static const String apiBaseUrl = String.fromEnvironment(
    'SARA_API_BASE_URL',
    defaultValue: 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  );

  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;
  final ImagePicker picker;

  @override
  State<SaraImageAnalysisScreen> createState() => _SaraImageAnalysisScreenState();
}

class _SaraImageAnalysisScreenState extends State<SaraImageAnalysisScreen> {
  late final Uri _baseUri = widget.baseUri ?? Uri.parse(SaraImageAnalysisScreen.apiBaseUrl);
  late final http.Client _client = widget.client ?? http.Client();
  final _instructions = TextEditingController(
    text: 'Describe lo que aparece en la imagen y destaca los detalles importantes.',
  );
  XFile? _image;
  String? _analysis;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _instructions.dispose();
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
    if (user == null) throw StateError('Inicia sesión para usar Sara.');
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) throw StateError('No se pudo validar tu sesión.');
    return value;
  }

  String _safeError(Object error) =>
      error.toString().replaceFirst('Bad state: ', '').replaceFirst('Exception: ', '');

  Future<void> _pickImage() async {
    try {
      final selected = await widget.picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 80,
      );
      if (selected == null || !mounted) return;
      setState(() {
        _image = selected;
        _analysis = null;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = _safeError(error));
    }
  }

  Future<void> _analyze() async {
    final selected = _image;
    if (selected == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _analysis = null;
    });
    try {
      if (_baseUri.scheme != 'https' ||
          !const {'ai-agent-ultimate.gonzalez24029.workers.dev', 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'}.contains(_baseUri.host) ||
          _baseUri.port != 443 ||
          _baseUri.userInfo.isNotEmpty ||
          _baseUri.hasQuery ||
          _baseUri.hasFragment) {
        throw StateError('El análisis de imágenes solo permite los Workers oficiales de Sara.');
      }
      final bytes = await selected.readAsBytes();
      if (bytes.isEmpty || bytes.length > 950000) {
        throw StateError('La imagen es demasiado grande. Elige otra imagen más pequeña.');
      }
      final token = await _token();
      final response = await _client.post(
        _baseUri.resolve('/v1/image/analyze'),
        headers: {
          'accept': 'application/json',
          'content-type': 'application/json',
          'authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'instructions': _instructions.text.trim(),
          'image_data_url': 'data:image/jpeg;base64,${base64Encode(bytes)}',
        }),
      ).timeout(const Duration(seconds: 120));
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw StateError('Sara devolvió una respuesta inválida.');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final code = decoded['error'] is String ? decoded['error'] as String : 'request_failed';
        throw StateError('Sara respondió: $code (${response.statusCode}).');
      }
      final answer = decoded['analysis'];
      if (answer is! String || answer.trim().isEmpty) {
        throw StateError('Sara no devolvió un análisis.');
      }
      if (mounted) setState(() => _analysis = answer);
    } catch (error) {
      if (mounted) setState(() => _error = _safeError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Sara · Analizar imagen')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Selecciona una fotografía. Sara analizará su contenido visual. '
                'La imagen se procesa para esta solicitud y no se guarda en el servidor.',
                style: TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                key: const ValueKey('sara-image-pick'),
                onPressed: _busy ? null : _pickImage,
                icon: const Icon(Icons.image_outlined),
                label: Text(_image == null ? 'Elegir imagen' : 'Cambiar imagen'),
              ),
              if (_image != null) ...[
                const SizedBox(height: 8),
                Text(_image!.name, key: const ValueKey('sara-image-selected')),
                const SizedBox(height: 16),
                TextField(
                  key: const ValueKey('sara-image-instructions'),
                  controller: _instructions,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: '¿Qué quieres que revise Sara?',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const ValueKey('sara-image-analyze'),
                  onPressed: _busy ? null : _analyze,
                  icon: _busy
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_awesome),
                  label: Text(_busy ? 'Analizando imagen…' : 'Analizar con Sara'),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(_error!, key: const ValueKey('sara-image-error'),
                    style: const TextStyle(color: Colors.redAccent)),
              ],
              if (_analysis != null) ...[
                const SizedBox(height: 20),
                const Text('Análisis de Sara',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                SelectableText(_analysis!, key: const ValueKey('sara-image-analysis')),
              ],
            ],
          ),
        ),
      );
}
