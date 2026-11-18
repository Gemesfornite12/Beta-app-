import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'auth_gateway.dart';

String authErrorMessage(Object error, {bool google = false}) {
  if (error is FirebaseAuthException) {
    return switch (error.code) {
      'invalid-email' => 'El correo electrónico no tiene un formato válido.',
      'user-not-found' || 'wrong-password' || 'invalid-credential' => 'El correo o la contraseña no son correctos.',
      'email-already-in-use' => 'Ya existe una cuenta con ese correo. Inicia sesión o recupera tu contraseña.',
      'weak-password' => 'La contraseña es demasiado débil. Usa al menos 6 caracteres.',
      'operation-not-allowed' => 'Este método de acceso no está habilitado en Firebase Authentication.',
      'account-exists-with-different-credential' => 'Ese correo ya está registrado con otro método de acceso.',
      'network-request-failed' => 'No hay conexión estable. Comprueba Internet e inténtalo de nuevo.',
      'too-many-requests' => 'Hubo demasiados intentos. Espera un momento y vuelve a intentarlo.',
      'user-disabled' => 'Esta cuenta está deshabilitada. Contacta con soporte.',
      _ => 'Firebase no pudo completar el acceso (${_safeCode(error.code)}).',
    };
  }
  if (error is PlatformException) {
    final code = _safeCode(error.code);
    final details = '${error.message ?? ''} ${error.details?.toString() ?? ''}';
    if (google && RegExp(r'(ApiException|statusCode|code)[: =]+10\b', caseSensitive: false).hasMatch(details)) {
      return 'Google rechazó la configuración de esta aplicación (código 10). Verifica el identificador Android y las huellas SHA-1/SHA-256 en Firebase.';
    }
    if (google && code.contains('network')) {
      return 'No se pudo conectar con Google. Comprueba Internet.';
    }
    if (google && (code.contains('canceled') || code.contains('cancelled'))) return 'Se canceló el inicio de sesión con Google.';
    if (google) return 'Google no pudo completar el acceso ($code). Revisa el proveedor Google y OAuth de Firebase.';
    return 'No se pudo completar la operación ($code). Inténtalo de nuevo.';
  }
  if (error is AuthFlowException) {
    return 'Google no devolvió las credenciales necesarias (${_safeCode(error.code)}). Revisa el cliente OAuth web de Firebase.';
  }
  return google ? 'No se pudo iniciar sesión con Google. Revisa la configuración OAuth de Firebase.'
      : 'No se pudo completar la operación. Revisa tus datos e inténtalo de nuevo.';
}

String _safeCode(String value) => RegExp(r'^[A-Za-z0-9_.-]{1,64}$').hasMatch(value) ? value : 'auth_error';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.authGateway});
  final AuthGateway authGateway;
  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _register = false, _busy = false, _hidePassword = true;
  String? _error;
  @override
  void dispose() { _name.dispose(); _email.dispose(); _password.dispose(); super.dispose(); }

  bool get _validEmail => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(_email.text.trim());

  Future<void> _run(Future<void> Function() action, {bool google = false}) async {
    setState(() { _busy = true; _error = null; });
    try { await action(); }
    on SignInCancelled {
      // User dismissed Google picker.
    }
    catch (error) { if (mounted) setState(() => _error = authErrorMessage(error, google: google)); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _submit() async {
    if (!_validEmail || _password.text.isEmpty) return;
    if (_register && _name.text.trim().isEmpty) { setState(() => _error = 'Escribe tu nombre.'); return; }
    if (_register && _password.text.length < 6) { setState(() => _error = 'La contraseña debe tener al menos 6 caracteres.'); return; }
    await _run(() async {
      if (_register) {
        await widget.authGateway.createAccountWithEmail(displayName: _name.text.trim(), email: _email.text.trim(), password: _password.text);
      } else {
        await widget.authGateway.signInWithEmail(_email.text.trim(), _password.text);
      }
    });
  }

  Future<void> _resetPassword() async {
    if (!_validEmail) { setState(() => _error = 'Escribe primero tu correo electrónico.'); return; }
    await _run(() async {
      await widget.authGateway.sendPasswordResetEmail(_email.text.trim());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Si existe una cuenta con ese correo, recibirás instrucciones para recuperar el acceso.')),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Icon(Icons.auto_awesome, size: 52, color: Color(0xFFB6A9FF)),
          const SizedBox(height: 16),
          Text(_register ? 'Crear cuenta en OmniStudio' : 'Iniciar sesión en OmniStudio',
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(_register ? 'Regístrate con correo electrónico y contraseña.' : 'Accede con tu cuenta de OmniStudio.',
            textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 24),
          if (_register) ...[
            TextField(key: const ValueKey('auth-name'), controller: _name, textCapitalization: TextCapitalization.words,
              autofillHints: const [AutofillHints.name], decoration: const InputDecoration(labelText: 'Nombre')),
            const SizedBox(height: 12),
          ],
          TextField(key: const ValueKey('auth-email'), controller: _email,
            onChanged: (_) => setState(() => _error = null), keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.username, AutofillHints.email],
            decoration: const InputDecoration(labelText: 'Correo electrónico')),
          const SizedBox(height: 12),
          TextField(key: const ValueKey('auth-password'), controller: _password,
            onChanged: (_) => setState(() => _error = null), obscureText: _hidePassword,
            autofillHints: const [AutofillHints.password], onSubmitted: (_) => _submit(),
            decoration: InputDecoration(labelText: 'Contraseña',
              suffixIcon: IconButton(tooltip: _hidePassword ? 'Mostrar contraseña' : 'Ocultar contraseña',
                onPressed: () => setState(() => _hidePassword = !_hidePassword),
                icon: Icon(_hidePassword ? Icons.visibility : Icons.visibility_off)))),
          if (!_register) Align(alignment: Alignment.centerRight,
            child: TextButton(key: const ValueKey('auth-forgot-password'),
              onPressed: _busy ? null : _resetPassword, child: const Text('¿Olvidaste tu contraseña?'))),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, key: const ValueKey('auth-error'), textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.redAccent)),
          ],
          const SizedBox(height: 16),
          FilledButton(key: ValueKey(_register ? 'email-create-account' : 'email-sign-in'),
            onPressed: _busy || !_validEmail || _password.text.isEmpty ? null : _submit,
            child: _busy ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(_register ? 'Crear cuenta' : 'Iniciar sesión')),
          if (!_register) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(key: const ValueKey('google-sign-in'),
              onPressed: _busy ? null : () => _run(widget.authGateway.signInWithGoogle, google: true),
              icon: const Icon(Icons.account_circle_outlined), label: const Text('Continuar con Google')),
          ],
          const SizedBox(height: 12),
          TextButton(key: const ValueKey('auth-toggle-mode'), onPressed: _busy ? null : () => setState(() {
            _register = !_register; _error = null;
          }), child: Text(_register ? 'Ya tengo una cuenta · Iniciar sesión' : '¿No tienes cuenta? Crear cuenta')),
        ]),
      ),
    )),
  );
}
