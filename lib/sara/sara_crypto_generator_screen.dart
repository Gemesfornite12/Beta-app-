import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class SaraCryptoGeneratorScreen extends StatefulWidget {
  const SaraCryptoGeneratorScreen({
    super.key,
    this.baseUri,
    this.client,
    this.tokenProvider,
  });

  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;

  static const String apiBaseUrl = String.fromEnvironment(
    'SARA_API_BASE_URL',
    defaultValue: 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  );

  @override
  State<SaraCryptoGeneratorScreen> createState() => _SaraCryptoGeneratorScreenState();
}

class _SaraCryptoGeneratorScreenState extends State<SaraCryptoGeneratorScreen> {
  late final Uri _baseUri = widget.baseUri ?? Uri.parse(SaraCryptoGeneratorScreen.apiBaseUrl);
  late final http.Client _client = widget.client ?? http.Client();
  bool _busy = false;
  bool _uppercase = true;
  bool _lowercase = true;
  bool _numbers = true;
  bool _symbols = true;
  int _rsaBits = 3072;
  String? _status;
  String? _error;

  @override
  void dispose() {
    if (widget.client == null) _client.close();
    super.dispose();
  }

  Future<String> _token() async {
    if (widget.tokenProvider != null) {
      final token = await widget.tokenProvider!();
      if (token.isEmpty) throw StateError('No se pudo validar la sesión.');
      return token;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Inicia sesión para usar Sara.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) throw StateError('No se pudo validar la sesión.');
    return token;
  }

  Future<void> _generate(String operation) async {
    if (_busy) return;
    if (!_uppercase && !_lowercase && !_numbers && !_symbols) {
      setState(() => _error = 'Selecciona al menos un tipo de carácter.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _status = null;
    });
    final temporaryFiles = <File>[];
    try {
      const allowedHosts = {
        'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
        'ai-agent-ultimate.gonzalez24029.workers.dev',
      };
      if (_baseUri.scheme != 'https' || !allowedHosts.contains(_baseUri.host) ||
          _baseUri.userInfo.isNotEmpty || _baseUri.hasQuery || _baseUri.hasFragment) {
        throw StateError('La dirección de Sara no está permitida.');
      }
      final token = await _token();
      final response = await _client.post(
        _baseUri.resolve('/v1/tools/crypto/generate'),
        headers: {
          'accept': 'application/json',
          'content-type': 'application/json',
          'authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'operation': operation,
          if (operation == 'rsa') 'modulusLength': _rsaBits,
          'passwordOptions': {
            'length': 64,
            'uppercase': _uppercase,
            'lowercase': _lowercase,
            'numbers': _numbers,
            'symbols': _symbols,
          },
        }),
      ).timeout(const Duration(seconds: 90));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        var code = 'generator_failed';
        try {
          final parsed = jsonDecode(response.body);
          if (parsed is Map && parsed['error'] is String) code = parsed['error'] as String;
        } catch (_) {}
        throw StateError('Sara respondió HTTP ${response.statusCode}: $code');
      }
      final parsed = jsonDecode(response.body);
      if (parsed is! Map<String, dynamic> || parsed['operation'] != operation ||
          parsed['files'] is! List) {
        throw StateError('La respuesta del generador no es válida.');
      }
      final files = (parsed['files'] as List).whereType<Map>().toList();
      final expected = operation == 'rsa'
          ? const ['sara-rsa-public.pem', 'sara-rsa-private-encrypted.pem', 'sara-rsa-private-passphrase.txt']
          : const ['sara-password.txt'];
      if (files.length != expected.length) throw StateError('Faltan archivos de la generación.');
      final directory = await getTemporaryDirectory();
      final xFiles = <XFile>[];
      for (var i = 0; i < expected.length; i++) {
        final item = Map<String, dynamic>.from(files[i]);
        if (item['name'] != expected[i] || item['encoding'] != 'base64' ||
            item['content'] is! String) {
          throw StateError('El archivo generado no pasó la validación.');
        }
        final bytes = base64Decode(item['content'] as String);
        if (bytes.isEmpty || bytes.length > 12000) {
          bytes.fillRange(0, bytes.length, 0);
          throw StateError('El tamaño del archivo no es válido.');
        }
        final file = File('${directory.path}/${expected[i]}');
        await file.writeAsBytes(bytes, flush: true);
        bytes.fillRange(0, bytes.length, 0);
        temporaryFiles.add(file);
        xFiles.add(XFile(file.path, mimeType: item['content_type'] as String? ?? 'application/octet-stream'));
      }
      if (!mounted) return;
      await Share.shareXFiles(
        xFiles,
        subject: operation == 'rsa' ? 'Claves RSA de Sara' : 'Contraseña generada por Sara',
        text: operation == 'rsa'
            ? 'Guarda los tres archivos. La clave privada está cifrada. Mantén la frase de paso separada y no compartas ambos archivos juntos.'
            : 'Contraseña aleatoria de 64 caracteres. Guárdala en un lugar seguro.',
      );
      if (mounted) {
        setState(() => _status = operation == 'rsa'
            ? 'Par RSA generado. Comparte o guarda los tres archivos de forma segura.'
            : 'Contraseña de 64 caracteres generada.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      for (final file in temporaryFiles) {
        try { if (await file.exists()) await file.delete(); } catch (_) {}
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _characterSwitch(String label, bool value, ValueChanged<bool> onChanged) =>
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        value: value,
        onChanged: _busy ? null : onChanged,
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sara · Code Generator')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.security, size: 32),
                  SizedBox(height: 8),
                  Text('Generación aislada en E2B', style: TextStyle(fontWeight: FontWeight.bold)),
                  SizedBox(height: 6),
                  Text('Cada solicitud usa una máquina temporal sin acceso a internet. Sara no guarda las claves generadas en el Vault, historial ni base de datos.'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text('Par de claves RSA', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            value: _rsaBits,
            decoration: const InputDecoration(labelText: 'Tamaño de clave'),
            items: const [
              DropdownMenuItem(value: 3072, child: Text('RSA 3072 bits · recomendado')),
              DropdownMenuItem(value: 4096, child: Text('RSA 4096 bits · más grande')),
            ],
            onChanged: _busy ? null : (value) { if (value != null) setState(() => _rsaBits = value); },
          ),
          const SizedBox(height: 8),
          const Text('Descarga la clave pública PEM, la clave privada cifrada PKCS#8 y su frase de paso de 64 caracteres. Compatible con OpenSSL.'),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : () => _generate('rsa'),
            icon: const Icon(Icons.key),
            label: const Text('Generar par RSA y descargar archivos'),
          ),
          const Divider(height: 36),
          Text('Contraseña aleatoria', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          const Text('Longitud fija: 64 caracteres. Elige qué tipos de caracteres incluir.'),
          _characterSwitch('Mayúsculas (A–Z)', _uppercase, (v) => setState(() => _uppercase = v)),
          _characterSwitch('Minúsculas (a–z)', _lowercase, (v) => setState(() => _lowercase = v)),
          _characterSwitch('Números (0–9)', _numbers, (v) => setState(() => _numbers = v)),
          _characterSwitch('Símbolos', _symbols, (v) => setState(() => _symbols = v)),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _generate('password'),
            icon: const Icon(Icons.password),
            label: const Text('Crear contraseña de 64 caracteres'),
          ),
          if (_busy) ...[
            const SizedBox(height: 20),
            const Center(child: CircularProgressIndicator()),
            const Center(child: Text('Generando en un entorno aislado…')),
          ],
          if (_status != null) ...[
            const SizedBox(height: 16),
            Text(_status!, style: const TextStyle(color: Colors.greenAccent)),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(_error!, style: const TextStyle(color: Colors.redAccent)),
          ],
          const SizedBox(height: 20),
          const Text(
            'Seguridad: nunca subas la clave privada ni su frase de paso a GitHub, GitLab, chats o repositorios. Conserva copias seguras y separadas.',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }
}
