import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Secure, user-controlled handoff for credentials after a browser workflow
/// has independently verified that the account was created.
///
/// The password is entered here, sent directly to the authenticated Worker,
/// and never passed through Sara's chat/model context or local persistence.
Future<bool?> showSaraVerifiedSignupSaveDialog(
  BuildContext context, {
  required String uid,
  required String completionId,
  required String label,
  required String origin,
  String initialUsername = '',
  http.Client? client,
  Future<String> Function()? tokenProvider,
}) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => _VerifiedSignupSaveDialog(
      uid: uid,
      completionId: completionId,
      label: label,
      origin: origin,
      initialUsername: initialUsername,
      client: client,
      tokenProvider: tokenProvider,
    ),
  );
}

class _VerifiedSignupSaveDialog extends StatefulWidget {
  const _VerifiedSignupSaveDialog({
    required this.uid,
    required this.completionId,
    required this.label,
    required this.origin,
    required this.initialUsername,
    this.client,
    this.tokenProvider,
  });

  final String uid;
  final String completionId;
  final String label;
  final String origin;
  final String initialUsername;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;

  @override
  State<_VerifiedSignupSaveDialog> createState() =>
      _VerifiedSignupSaveDialogState();
}

class _VerifiedSignupSaveDialogState extends State<_VerifiedSignupSaveDialog> {
  static final Uri _endpoint = Uri.parse(
    'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev/v1/credentials/verified-signup',
  );

  late final http.Client _client = widget.client ?? http.Client();
  late final TextEditingController _username =
      TextEditingController(text: widget.initialUsername);
  final TextEditingController _password = TextEditingController();

  bool _approved = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    if (widget.client == null) _client.close();
    super.dispose();
  }

  Future<String> _token() async {
    if (widget.tokenProvider != null) {
      final token = await widget.tokenProvider!();
      if (token.isEmpty) throw StateError('No se pudo validar tu sesión.');
      return token;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != widget.uid) {
      throw StateError('Inicia sesión para guardar estas credenciales.');
    }
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw StateError('No se pudo validar tu sesión.');
    }
    return token;
  }

  Future<void> _save() async {
    if (_saving || !_approved) return;
    final username = _username.text.trim();
    final password = _password.text;
    if (username.isEmpty || password.isEmpty) {
      setState(() => _error = 'Completa el usuario y la contraseña.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final token = await _token();
      final response = await _client
          .post(
            _endpoint,
            headers: {
              'accept': 'application/json',
              'content-type': 'application/json',
              'authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'completion_id': widget.completionId,
              'label': widget.label,
              'username': username,
              'password': password,
              'save_approved': true,
            }),
          )
          .timeout(const Duration(seconds: 20));

      Map<String, dynamic> result;
      try {
        final decoded = jsonDecode(response.body);
        result = decoded is Map<String, dynamic>
            ? decoded
            : <String, dynamic>{};
      } on FormatException {
        result = <String, dynamic>{};
      }

      if (response.statusCode != 201 ||
          result['encrypted'] != true ||
          result['saved_after_verified_signup'] != true) {
        final code = result['error'] is String
            ? result['error'] as String
            : 'No se pudieron guardar las credenciales.';
        throw StateError(code);
      }

      _password.clear();
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error
              .toString()
              .replaceFirst('Bad state: ', '')
              .replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Guardar credenciales'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'La creación de la cuenta fue verificada. Si lo autorizas, Sara '
                'guardará el acceso en tu bóveda cifrada.',
              ),
              const SizedBox(height: 12),
              Text('Sitio: ${widget.label}'),
              SelectableText(widget.origin),
              const SizedBox(height: 14),
              TextField(
                controller: _username,
                enabled: !_saving,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.username],
                decoration: const InputDecoration(
                  labelText: 'Correo o nombre de usuario',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _password,
                enabled: !_saving,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                autofillHints: const [AutofillHints.newPassword],
                decoration: const InputDecoration(
                  labelText: 'Contraseña',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _approved,
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _approved = value == true),
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  'Autorizo guardar estas credenciales en mi bóveda cifrada.',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(false),
            child: const Text('Ahora no'),
          ),
          FilledButton.icon(
            onPressed: _saving || !_approved ? null : _save,
            icon: _saving
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.lock_outline),
            label: const Text('Confirmar y guardar'),
          ),
        ],
      );
}
