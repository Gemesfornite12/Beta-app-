import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'sara_vault_client.dart';

class SaraVaultScreen extends StatefulWidget {
  const SaraVaultScreen({super.key});

  @override
  State<SaraVaultScreen> createState() => _SaraVaultScreenState();
}

class _SaraVaultScreenState extends State<SaraVaultScreen> {
  late final SaraVaultClient _vault = SaraVaultClient();
  final _confirmController = TextEditingController();
  SaraVaultRecoverySetup? _setup;
  List<SaraVaultSecret> _secrets = const [];
  List<Map<String, dynamic>> _devices = const [];
  List<Map<String, dynamic>> _authorizations = const [];
  bool _unlocked = false;
  bool _busy = false;
  String? _error;

  String get _platform => Platform.isIOS ? 'ios' : 'android';

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _confirmController.dispose();
    _setup?.clear();
    _vault.close();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final unlocked = await _vault.hasLocalKey();
      final secrets = unlocked ? await _vault.listSecrets() : const <SaraVaultSecret>[];
      final devices = unlocked ? await _vault.listDevices() : const <Map<String, dynamic>>[];
      final authorizations = unlocked ? await _vault.listPendingAuthorizations() : const <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _unlocked = unlocked;
        _secrets = secrets;
        _devices = devices;
        _authorizations = authorizations;
        _busy = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _safeError(error);
        _busy = false;
      });
    }
  }

  String _safeError(Object error) =>
      error.toString().replaceFirst('Bad state: ', '').replaceFirst('Exception: ', '');

  Future<void> _prepare() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final setup = await _vault.prepareRecoverySetup(platform: _platform);
      if (!mounted) {
        setup.clear();
        return;
      }
      setState(() {
        _setup = setup;
        _confirmController.clear();
        _busy = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
        _error = _safeError(error);
        _busy = false;
        });
      }
    }
  }

  Future<void> _activate() async {
    final setup = _setup;
    if (setup == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _vault.activateRecoverySetup(
        setup,
        confirmation: _confirmController.text.trim(),
        platform: _platform,
      );
      setup.clear();
      if (!mounted) return;
      setState(() {
        _setup = null;
        _confirmController.clear();
      });
      await _refresh();
    } catch (error) {
      if (mounted) {
        setState(() {
        _error = _safeError(error);
        _busy = false;
        });
      }
    }
  }

  Future<void> _restore() async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Recuperar bóveda'),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 2,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Código de recuperación',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Recuperar'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (code == null || code.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _vault.restoreOnThisDevice(recoveryCode: code, platform: _platform);
      await _refresh();
    } catch (error) {
      if (mounted) {
        setState(() {
        _error = _safeError(error);
        _busy = false;
        });
      }
    }
  }

  Future<void> _addSecret() async {
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) {
        final formKey = GlobalKey<FormState>();
        final label = TextEditingController();
        final secret = TextEditingController();
        final username = TextEditingController();
        final origin = TextEditingController();
        final provider = TextEditingController();
        var kind = SaraVaultItemKind.webPassword;
        return StatefulBuilder(builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('Guardar credencial cifrada'),
            content: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<SaraVaultItemKind>(
                      value: kind,
                      decoration: const InputDecoration(labelText: 'Tipo'),
                      items: const [
                        DropdownMenuItem(
                          value: SaraVaultItemKind.webPassword,
                          child: Text('Contraseña de sitio web'),
                        ),
                        DropdownMenuItem(
                          value: SaraVaultItemKind.apiToken,
                          child: Text('Clave API o token'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value != null) setDialogState(() => kind = value);
                      },
                    ),
                    TextFormField(
                      controller: label,
                      decoration: const InputDecoration(labelText: 'Nombre'),
                      validator: (value) => value == null || value.trim().isEmpty ? 'Obligatorio' : null,
                    ),
                    if (kind == SaraVaultItemKind.webPassword) ...[
                      TextFormField(
                        controller: origin,
                        decoration: const InputDecoration(labelText: 'Origen HTTPS (ej. https://example.com)'),
                        keyboardType: TextInputType.url,
                        validator: (value) => value == null || !value.startsWith('https://') ? 'Usa un origen HTTPS' : null,
                      ),
                      TextFormField(
                        controller: username,
                        decoration: const InputDecoration(labelText: 'Usuario o correo (opcional)'),
                      ),
                    ] else
                      TextFormField(
                        controller: provider,
                        decoration: const InputDecoration(labelText: 'Proveedor API'),
                        validator: (value) => value == null || value.trim().isEmpty ? 'Obligatorio' : null,
                      ),
                    TextFormField(
                      controller: secret,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Contraseña o token'),
                      validator: (value) => value == null || value.isEmpty ? 'Obligatorio' : null,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () {
                  if (!formKey.currentState!.validate()) return;
                  Navigator.pop(context, {
                    'kind': kind.name,
                    'label': label.text.trim(),
                    'secret': secret.text,
                    'username': username.text,
                    'origin': origin.text,
                    'provider': provider.text,
                  });
                },
                child: const Text('Cifrar y guardar'),
              ),
            ],
          );
        });
      },
    );
    if (result == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final kind = result['kind'] == SaraVaultItemKind.apiToken.name
          ? SaraVaultItemKind.apiToken
          : SaraVaultItemKind.webPassword;
      await _vault.saveSecret(
        kind: kind,
        label: result['label']!,
        secret: result['secret']!,
        username: result['username'],
        origin: result['origin']!.isEmpty ? null : result['origin'],
        provider: result['provider']!.isEmpty ? null : result['provider'],
      );
      await _refresh();
    } catch (error) {
      if (mounted) {
        setState(() {
        _error = _safeError(error);
        _busy = false;
        });
      }
    }
  }

  Future<void> _deleteSecret(SaraVaultSecret secret) async {
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Preparación bloqueada por seguridad'),
        content: Text(
          'Credencial: ${credential.label}\n'
          'Sitio: $origin\n\n'
          'La implementación anterior descifraba la credencial en Flutter y la '
          'envolvía para una clave del ejecutor Northflank. Eso no cumple el requisito '
          'de descifrar exclusivamente dentro de E2B.\n\n'
          'No se abrirá el navegador ni se enviarán credenciales. Esta solicitud '
          'se rechazará hasta completar la entrega de clave efímera vinculada a E2B.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cerrar y rechazar'),
          ),
        ],
      ),
    );

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Dismissal and explicit close both fail closed: no preparation approval.
      if (accepted == true) {
        throw StateError('La preparación de credenciales sigue bloqueada.');
      }
      await _vault.decideAuthorization(authorizationId, approve: false);
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(
            'Solicitud rechazada por seguridad. No se abrió el navegador ni se descifraron credenciales.',
          )),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = _safeError(error));
    }
  }

  SaraVaultSecret? _authorizationSecret(Map<String, dynamic> authorization) {
    final id = authorization['item_id'];
    if (id is! String) return null;
    for (final secret in _secrets) {
      if (secret.id == id) return secret;
    }
    return null;
  }

  String _authorizationSecretLabel(Map<String, dynamic> authorization) =>
      _authorizationSecret(authorization)?.label ?? 'Credencial guardada';

  Future<void> _reviewAuthorization(Map<String, dynamic> authorization) async {
    if (authorization['action'] != 'login') {
      setState(() {
        _error = 'Esta solicitud usa una acción antigua o no permitida. Solo se admite iniciar sesión con autorización única.';
      });
      return;
    }

    final authorizationId = authorization['authorization_id'];
    final taskId = authorization['task_id'];
    final itemId = authorization['item_id'];
    final origin = authorization['origin'];
    final expiresAt = authorization['expires_at'];
    final uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$', caseSensitive: false);
    if (authorizationId is! String || !uuid.hasMatch(authorizationId) ||
        taskId is! String || !uuid.hasMatch(taskId) ||
        itemId is! String || !uuid.hasMatch(itemId) ||
        origin is! String || expiresAt is! num ||
        expiresAt.toInt() <= DateTime.now().millisecondsSinceEpoch ~/ 1000) {
      setState(() => _error = 'La solicitud de Sara está incompleta o caducó. Pide una autorización nueva.');
      return;
    }

    final credential = _authorizationSecret(authorization);
    if (credential == null ||
        credential.kind != SaraVaultItemKind.webPassword ||
        credential.origin != origin ||
        (credential.username ?? '').trim().isEmpty) {
      setState(() {
        _error = 'La credencial no coincide con el sitio o no tiene una cuenta de usuario guardada.';
      });
      return;
    }

    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Permitir preparación segura'),
        content: Text(
          'Credencial: ${credential.label}\n'
          'Cuenta: ${credential.username}\n'
          'Sitio: $origin\n\n'
          'Sara abrirá el sitio en un navegador aislado y mostrará una vista previa del formulario. '
          'Esta autorización solo permite preparar y revisar el formulario. No enviará el usuario ni la contraseña.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Rechazar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Preparar formulario')),
        ],
      ),
    );
    if (accepted == null) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!accepted) {
        await _vault.decideAuthorization(authorizationId, approve: false);
        await _refresh();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Solicitud rechazada. No se abrió el navegador.')),
          );
        }
        return;
      }

      await _vault.validateLoginCredential(itemId: itemId, origin: origin);
      await _vault.validateCredentialHandoffKey();
      await _vault.decideAuthorization(authorizationId, approve: true);
      final preview = await _vault.prepareLogin(
        authorizationId: authorizationId,
        taskId: taskId,
        itemId: itemId,
        origin: origin,
      );
      if (!mounted) return;

      final fields = preview.fields.map((field) {
        final label = (field['label'] as String? ?? '').trim();
        final name = (field['name'] as String? ?? '').trim();
        final type = (field['type'] as String? ?? '').trim();
        final sensitive = field['sensitive'] == true;
        final title = label.isNotEmpty ? label : (name.isNotEmpty ? name : 'Campo');
        return '• $title${type.isNotEmpty ? ' ($type)' : ''}${sensitive ? ' — sensible' : ''}';
      }).join('\n');
      final reviewed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Revisar formulario detectado'),
          content: SingleChildScrollView(
            child: Text(
              'Sitio: ${preview.origin}\n'
              'Destino exacto del formulario:\n${preview.formAction}\n\n'
              'Campos detectados:\n$fields\n\n'
              'No se han rellenado campos ni enviado credenciales. '
              'Marcar como revisado no autoriza el envío.',
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Dejar caducar')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Marcar como revisado')),
          ],
        ),
      );

      if (reviewed == true) {
        await _vault.reviewLoginPreview(preview);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Formulario revisado. El envío sigue bloqueado hasta la segunda autorización independiente.')),
          );
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('La sesión de preparación caducará automáticamente. No se enviaron credenciales.')),
        );
      }
      await _refresh();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _safeError(error);
        _busy = false;
      });
    }
  }

  Future<void> _revokeDevice(Map<String, dynamic> device) async {
    final id = device['device_id'] as String?;
    if (id == null) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Revocar dispositivo'),
        content: Text('¿Bloquear el acceso de "${device['label'] as String? ?? 'Dispositivo'}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Revocar')),
        ],
      ),
    );
    if (accepted != true) return;
    try {
      await _vault.revokeDevice(id);
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = _safeError(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final setup = _setup;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bóveda segura de Sara'),
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _busy ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _busy
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null)
                  Card(
                    color: Theme.of(context).colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(_error!),
                    ),
                  ),
                const Card(
                  child: ListTile(
                    leading: Icon(Icons.lock_outline),
                    title: Text('Cifrado de extremo a extremo'),
                    subtitle: Text('Las contraseñas y tokens se cifran en este dispositivo. El servidor solo guarda datos cifrados.'),
                  ),
                ),
                if (setup != null) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Guarda este código de recuperación', style: TextStyle(fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          SelectableText(setup.recoveryCode),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: () => Clipboard.setData(ClipboardData(text: setup.recoveryCode)),
                              icon: const Icon(Icons.copy),
                              label: const Text('Copiar código'),
                            ),
                          ),
                          const Text('Guárdalo fuera del teléfono. Sara no puede recuperarlo si lo pierdes.'),
                          TextField(
                            controller: _confirmController,
                            decoration: const InputDecoration(labelText: 'Vuelve a escribir el código para confirmar'),
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: _busy ? null : _activate,
                            child: const Text('Confirmar y activar bóveda'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ] else if (!_unlocked) ...[
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.info_outline),
                      title: Text('La bóveda todavía no está configurada en este dispositivo.'),
                      subtitle: Text('Crea una bóveda nueva o recupérala con tu código de seguridad.'),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _prepare,
                    icon: const Icon(Icons.add_moderator),
                    label: const Text('Crear bóveda segura'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _restore,
                    icon: const Icon(Icons.restore),
                    label: const Text('Recuperar bóveda existente'),
                  ),
                ] else ...[
                  Row(
                    children: [
                      const Expanded(
                        child: Text('Credenciales cifradas', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
                      ),
                      IconButton(
                        onPressed: _addSecret,
                        tooltip: 'Añadir credencial',
                        icon: const Icon(Icons.add_circle_outline),
                      ),
                    ],
                  ),
                  if (_secrets.isEmpty)
                    const ListTile(
                      leading: Icon(Icons.key_off),
                      title: Text('Todavía no hay credenciales guardadas.'),
                    ),
                  for (final secret in _secrets)
                    Card(
                      child: ListTile(
                        leading: Icon(secret.kind == SaraVaultItemKind.webPassword ? Icons.language : Icons.api),
                        title: Text(secret.label),
                        subtitle: Text(secret.kind == SaraVaultItemKind.webPassword ? 'Contraseña web cifrada' : 'Token API cifrado'),
                        trailing: IconButton(
                          tooltip: 'Eliminar',
                          onPressed: () => _deleteSecret(secret),
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  const Text('Solicitudes de Sara', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
                  if (_authorizations.isEmpty)
                    const ListTile(
                      leading: Icon(Icons.verified_user_outlined),
                      title: Text('No hay solicitudes pendientes.'),
                      subtitle: Text('Sara tendrá que pedir permiso antes de cada uso.'),
                    ),
                  for (final authorization in _authorizations)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.pending_actions),
                        title: Text(_authorizationSecretLabel(authorization)),
                        subtitle: Text(
                          '${authorization['origin'] as String? ?? 'Sitio desconocido'} · '
                          'Iniciar sesión',
                        ),
                        trailing: FilledButton(
                          onPressed: _busy ? null : () => _reviewAuthorization(authorization),
                          child: const Text('Revisar'),
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  const Text('Dispositivos autorizados', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
                  for (final device in _devices)
                    Card(
                      child: ListTile(
                        leading: Icon(device['platform'] == 'ios' ? Icons.phone_iphone : Icons.phone_android),
                        title: Text(device['label'] as String? ?? 'Dispositivo Sara'),
                        subtitle: Text('${device['status'] as String? ?? 'unknown'} · ${device['platform'] as String? ?? ''}'),
                        trailing: device['status'] == 'active'
                            ? IconButton(
                                tooltip: 'Revocar dispositivo',
                                onPressed: () => _revokeDevice(device),
                                icon: const Icon(Icons.phonelink_erase),
                              )
                            : const Icon(Icons.block),
                      ),
                    ),
                ],
              ],
            ),
    );
  }
}
