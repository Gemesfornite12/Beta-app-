import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'google_workspace_staging_service.dart';

/// User-facing Gmail, Drive and Calendar tools backed by Sara Staging.
class GoogleWorkspaceScreen extends StatefulWidget {
  const GoogleWorkspaceScreen({super.key});

  @override
  State<GoogleWorkspaceScreen> createState() => _GoogleWorkspaceScreenState();
}

class _GoogleWorkspaceScreenState extends State<GoogleWorkspaceScreen> {
  final GoogleWorkspaceStagingService _service = GoogleWorkspaceStagingService();
  final TextEditingController _mailQuery = TextEditingController(text: 'newer_than:30d');
  final TextEditingController _driveQuery = TextEditingController();
  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _emails = const [];
  List<Map<String, dynamic>> _files = const [];
  List<Map<String, dynamic>> _events = const [];
  List<Map<String, dynamic>> _labels = const [];
  Map<String, dynamic>? _profile;
  Map<String, dynamic>? _report;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _mailQuery.dispose();
    _driveQuery.dispose();
    _service.close();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadAll() => _run(() async {
        final values = await Future.wait([
          _service.gmailProfile(),
          _service.searchEmails(_mailQuery.text),
          _service.searchDrive(_driveQuery.text),
          _service.upcomingEvents(),
          _service.gmailLabels(),
        ]);
        if (!mounted) return;
        final savedCursor = await _service.loadGmailSyncCursor();
        setState(() {
          _gmailLastSync = savedCursor?.checkedAt;
          _profile = values[0] as Map<String, dynamic>;
          _emails = values[1] as List<Map<String, dynamic>>;
          _files = values[2] as List<Map<String, dynamic>>;
          _events = values[3] as List<Map<String, dynamic>>;
          _labels = values[4] as List<Map<String, dynamic>>;
        });
      });

  Future<void> _searchEmails() => _run(() async {
        final rows = await _service.searchEmails(_mailQuery.text);
        if (mounted) setState(() => _emails = rows);
      });

  Future<void> _searchDrive() => _run(() async {
        final rows = await _service.searchDrive(_driveQuery.text);
        if (mounted) setState(() => _files = rows);
      });

  String _friendlyActionName(String action) {
    switch (action) {
      case 'gmail.send': return 'Enviar un correo de Gmail';
      case 'gmail.draft': return 'Guardar un borrador en Gmail';
      case 'gmail.modify_labels': return 'Modificar las etiquetas de un correo';
      case 'drive.create_folder': return 'Crear una carpeta en Google Drive';
      case 'drive.upload': return 'Subir un archivo a Google Drive';
      default: return 'Ejecutar una acción de Google';
    }
  }

  String _previewLabel(String key) {
    const labels = {
      'to': 'Destinatario', 'recipient': 'Destinatario',
      'subject': 'Asunto', 'body': 'Contenido del mensaje', 'message': 'Contenido',
      'name': 'Nombre', 'fileName': 'Archivo', 'file_name': 'Archivo',
      'folder': 'Carpeta de destino', 'folderName': 'Carpeta de destino',
      'id': 'Correo o elemento afectado', 'messageId': 'Correo afectado',
      'addLabelIds': 'Etiquetas que se añadirán', 'removeLabelIds': 'Etiquetas que se quitarán',
      'size': 'Tamaño en bytes', 'mimeType': 'Tipo de archivo',
      'target': 'Destino', 'effect': 'Efecto',
    };
    return labels[key] ?? key.replaceAll('_', ' ');
  }

  String _previewValue(dynamic value) {
    if (value == null) return '—';
    if (value is bool) return value ? 'Sí' : 'No';
    if (value is Map || value is List) return const JsonEncoder.withIndent('  ').convert(value);
    return value.toString();
  }

  List<Widget> _approvalPreview(GoogleWorkspaceApproval approval) {
    final entries = approval.preview.entries.where((entry) =>
        !const {'sha256', 'approval_id', 'idempotency_key'}.contains(entry.key));
    if (entries.isEmpty) return [const Text('El servidor no entregó detalles adicionales de la acción.')];
    return [
      for (final entry in entries) ...[
        Text(_previewLabel(entry.key), style: const TextStyle(fontWeight: FontWeight.w600)),
        SelectableText(_previewValue(entry.value)),
        const SizedBox(height: 8),
      ],
    ];
  }

  Future<bool> _reviewAndConfirm(GoogleWorkspaceApproval approval) async {
    if (!mounted) return false;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_friendlyActionName(approval.action)),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Revisa el destinatario, contenido, destino y efecto antes de continuar.'),
              const SizedBox(height: 12),
              ..._approvalPreview(approval),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Detalles técnicos (JSON)'),
                children: [SelectableText(const JsonEncoder.withIndent('  ').convert(approval.preview))],
              ),
              if (approval.expiresAt != null) ...[
                const SizedBox(height: 8),
                Text('La autorización vence: ${approval.expiresAt!.toLocal()}',
                    style: Theme.of(dialogContext).textTheme.bodySmall),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Confirmar esta acción')),
        ],
      ),
    );
    if (accepted != true) return false;
    await _service.confirmAction(approval);
    return true;
  }

  Future<void> _composeEmail({bool draft = false}) async {
    final to = TextEditingController();
    final subject = TextEditingController();
    final body = TextEditingController();
    try {
      final values = await showDialog<List<String>>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(draft ? 'Crear borrador de Gmail' : 'Enviar correo con Gmail'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(controller: to, keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'Para')),
                TextField(controller: subject,
                    decoration: const InputDecoration(labelText: 'Asunto')),
                TextField(controller: body, minLines: 4, maxLines: 8,
                    decoration: const InputDecoration(labelText: 'Mensaje')),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancelar')),
            FilledButton(
              onPressed: () {
                if (to.text.trim().isEmpty || subject.text.trim().isEmpty ||
                    body.text.trim().isEmpty) return;
                Navigator.pop(dialogContext, [to.text.trim(), subject.text.trim(), body.text]);
              },
              child: Text(draft ? 'Preparar borrador' : 'Preparar envío'),
            ),
          ],
        ),
      );
      if (values == null) return;
      await _run(() async {
        final payload = {'to': values[0], 'subject': values[1], 'body': values[2]};
        final approval = await _service.prepareAction(
          draft ? 'gmail.draft' : 'gmail.send',
          payload,
        );
        if (!await _reviewAndConfirm(approval)) return;
        if (draft) {
          await _service.createDraft(
            to: values[0], subject: values[1], body: values[2],
            approvalId: approval.id,
          );
        } else {
          await _service.sendEmail(
            to: values[0], subject: values[1], body: values[2],
            approvalId: approval.id,
          );
        }
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(draft ? 'Borrador creado.' : 'Correo enviado.'),
        ));
        await _refreshEmails();
      });
    } finally {
      to.dispose();
      subject.dispose();
      body.dispose();
    }
  }

  Future<void> _refreshEmails() async {
    final rows = await _service.searchEmails(_mailQuery.text);
    if (mounted) setState(() => _emails = rows);
  }

  Future<void> _openEmail(Map<String, dynamic> email) async {
    final id = email['id']?.toString() ?? '';
    if (id.isEmpty) return;
    await _run(() async {
      final detail = await _service.readEmail(id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text((detail['headers'] as Map?)?['Subject']?.toString() ??
              email['subject']?.toString() ?? 'Correo'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min, children: [
                Text('De: ${(detail['headers'] as Map?)?['From'] ?? email['from'] ?? ''}'),
                Text('Para: ${(detail['headers'] as Map?)?['To'] ?? email['to'] ?? ''}'),
                const Divider(),
                SelectableText(detail['body']?.toString() ??
                    detail['snippet']?.toString() ?? ''),
                if (detail['attachments'] is List &&
                    (detail['attachments'] as List).isNotEmpty) ...[
                  const Divider(),
                  const Text('Archivos adjuntos',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  for (final attachment in (detail['attachments'] as List).whereType<Map>())
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.attach_file),
                      title: Text(attachment['filename']?.toString() ?? 'Adjunto'),
                      subtitle: Text(attachment['mimeType']?.toString() ?? ''),
                      trailing: IconButton(
                        tooltip: 'Descargar adjunto',
                        icon: const Icon(Icons.download_outlined),
                        onPressed: () => _downloadAttachment(
                          id,
                          Map<String, dynamic>.from(attachment),
                        ),
                      ),
                    ),
                ],
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cerrar')),
            TextButton(
              onPressed: () async {
                Navigator.pop(dialogContext);
                await _showLabelActions(id);
              },
              child: const Text('Etiquetas'),
            ),
          ],
        ),
      );
    });
  }

  Future<void> _downloadAttachment(
    String messageId,
    Map<String, dynamic> attachment,
  ) async {
    final attachmentId = attachment['attachmentId']?.toString() ?? '';
    if (attachmentId.isEmpty) return;
    await _run(() async {
      final bytes = await _service.downloadGmailAttachment(messageId, attachmentId);
      final saved = await FilePicker.platform.saveFile(
        dialogTitle: 'Guardar archivo adjunto de Gmail',
        fileName: attachment['filename']?.toString() ?? 'gmail-attachment',
        bytes: bytes,
      );
      if (mounted && saved != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Adjunto guardado: $saved')),
        );
      }
    });
  }

  Future<void> _showLabelActions(String messageId) async {
    if (_labels.isEmpty) {
      await _run(() async {
        final rows = await _service.gmailLabels();
        if (mounted) setState(() => _labels = rows);
      });
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Modificar etiquetas de Gmail')),
            for (final label in _labels)
              ListTile(
                title: Text(label['name']?.toString() ?? label['id']?.toString() ?? 'Etiqueta'),
                subtitle: Text(label['id']?.toString() ?? ''),
                trailing: Wrap(children: [
                  IconButton(
                    tooltip: 'Añadir etiqueta',
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed: () async {
                      Navigator.pop(sheetContext);
                      await _changeLabel(messageId, label['id'].toString(), add: true);
                    },
                  ),
                  IconButton(
                    tooltip: 'Quitar etiqueta',
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: () async {
                      Navigator.pop(sheetContext);
                      await _changeLabel(messageId, label['id'].toString(), add: false);
                    },
                  ),
                ]),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _changeLabel(String messageId, String labelId, {required bool add}) =>
      _run(() async {
        final approval = await _service.prepareAction('gmail.modify_labels', {
          'id': messageId,
          'addLabelIds': add ? [labelId] : [],
          'removeLabelIds': add ? [] : [labelId],
        });
        if (!await _reviewAndConfirm(approval)) return;
        await _service.changeLabels(
          messageId: messageId,
          addLabelIds: add ? [labelId] : [],
          removeLabelIds: add ? [] : [labelId],
          approvalId: approval.id,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Etiquetas actualizadas.')),
          );
        }
      });

  Future<void> _createFolder() async {
    final name = TextEditingController();
    try {
      final value = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Nueva carpeta de Drive'),
          content: TextField(controller: name, autofocus: true,
              decoration: const InputDecoration(labelText: 'Nombre de la carpeta')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancelar')),
            FilledButton(onPressed: () {
              if (name.text.trim().isNotEmpty) {
                Navigator.pop(dialogContext, name.text.trim());
              }
            }, child: const Text('Continuar')),
          ],
        ),
      );
      if (value == null) return;
      await _run(() async {
        final approval = await _service.prepareAction(
          'drive.create_folder', {'name': value},
        );
        if (!await _reviewAndConfirm(approval)) return;
        await _service.createDriveFolder(name: value, approvalId: approval.id);
        final rows = await _service.searchDrive(_driveQuery.text);
        if (mounted) setState(() => _files = rows);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Carpeta creada en Google Drive.')),
          );
        }
      });
    } finally {
      name.dispose();
    }
  }

  Future<void> _uploadFile() async {
    final picked = await FilePicker.platform.pickFiles(
      withData: true,
      allowMultiple: false,
    );
    if (picked == null || picked.files.isEmpty || !mounted) return;
    final file = picked.files.single;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
      setState(() => _error = 'No se pudo leer el archivo seleccionado.');
      return;
    }
    if (bytes.length > 10 * 1024 * 1024) {
      setState(() => _error = 'El límite de subida a Drive es 10 MB.');
      return;
    }
    await _run(() async {
      final name = file.name;
      final approval = await _service.prepareAction('drive.upload', {
        'name': name,
        'size': bytes.length,
        'sha256': _service.sha256Hex(Uint8List.fromList(bytes)),
      });
      if (!await _reviewAndConfirm(approval)) return;
      await _service.uploadDriveFile(
        name: name,
        bytes: Uint8List.fromList(bytes),
        approvalId: approval.id,
      );
      final rows = await _service.searchDrive(_driveQuery.text);
      if (mounted) setState(() => _files = rows);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Archivo subido a Google Drive.')),
        );
      }
    });
  }

  Future<void> _downloadDriveFile(Map<String, dynamic> file) async {
    final id = file['id']?.toString() ?? '';
    if (id.isEmpty) return;
    await _run(() async {
      final bytes = await _service.downloadDriveFile(id);
      final saved = await FilePicker.platform.saveFile(
        dialogTitle: 'Guardar archivo de Google Drive',
        fileName: file['name']?.toString() ?? 'google-drive-file',
        bytes: bytes,
      );
      if (mounted && saved != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Archivo guardado: $saved')),
        );
      }
    });
  }

  int? _exportPage;
  int _exportedMessageCount = 0;

  Future<void> _exportGmail() async {
    await _run(() async {
      setState(() { _exportPage = 0; _exportedMessageCount = 0; });
      final export = await _service.exportAllGmail(
        query: 'in:anywhere',
        onProgress: (page, count) {
          if (mounted) setState(() { _exportPage = page; _exportedMessageCount = count; });
        },
      );
      final bytes = Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ').convert(export)));
      final saved = await FilePicker.platform.saveFile(
        dialogTitle: 'Guardar exportación completa de Gmail',
        fileName: 'sara-gmail-export-completo.json',
        bytes: bytes,
      );
      if (mounted && saved != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Exportación completa: ${export['message_count']} correos en '
              '${export['page_count']} páginas. Guardada: $saved'),
        ));
      }
    }).whenComplete(() {
      if (mounted) setState(() => _exportPage = null);
    });
  }

  Future<void> _showReport() async {
    await _run(() async {
      final report = await _service.gmailReport();
      if (!mounted) return;
      setState(() => _report = report);
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Informe de Gmail · últimos 30 días'),
          content: SingleChildScrollView(
            child: SelectableText(const JsonEncoder.withIndent('  ').convert(report)),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cerrar')),
          ],
        ),
      );
    });
  }

  DateTime? _gmailLastSync;

  Future<void> _checkGmailChanges() async {
    final profileHistoryId = _profile?['historyId']?.toString();
    await _run(() async {
      final savedCursor = await _service.loadGmailSyncCursor();
      if (savedCursor == null) {
        if (profileHistoryId == null || profileHistoryId.isEmpty) {
          throw StateError('Gmail no devolvió historyId para iniciar la sincronización.');
        }
        await _service.saveGmailSyncCursor(profileHistoryId);
        final now = DateTime.now();
        if (mounted) setState(() => _gmailLastSync = now);
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Sincronización inicial guardada'),
            content: const Text(
              'Sara guardó el punto de partida de Gmail en este dispositivo. '
              'En la próxima consulta detectará los cambios desde este momento, '
              'incluso después de cerrar y volver a abrir la aplicación.',
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Entendido'))],
          ),
        );
        return;
      }

      final result = await _service.monitorGmail(savedCursor.historyId);
      if (!mounted) return;
      final nextHistoryId = result['historyId']?.toString();
      if (nextHistoryId == null || nextHistoryId.isEmpty) {
        throw StateError('Gmail no devolvió un nuevo historyId. Se conservó el cursor anterior.');
      }
      await _service.saveGmailSyncCursor(nextHistoryId);
      final checkedAt = DateTime.now();
      setState(() {
        _gmailLastSync = checkedAt;
        if (_profile != null) _profile = {..._profile!, 'historyId': nextHistoryId};
      });
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Cambios recientes de Gmail'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Última consulta: ${checkedAt.toLocal()}'),
                const SizedBox(height: 8),
                SelectableText(const JsonEncoder.withIndent('  ').convert(result)),
              ],
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cerrar'))],
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Google Workspace'),
          actions: [
            IconButton(
              tooltip: 'Actualizar',
              onPressed: _loading ? null : _loadAll,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: Column(children: [
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            MaterialBanner(
              content: Text(_error!),
              leading: const Icon(Icons.error_outline),
              actions: [
                TextButton(
                  onPressed: () => setState(() => _error = null),
                  child: const Text('Cerrar'),
                ),
              ],
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _buildOverview(),
                const SizedBox(height: 12),
                _buildGmail(),
                const SizedBox(height: 12),
                _buildDrive(),
                const SizedBox(height: 12),
                _buildCalendar(),
                const SizedBox(height: 20),
                const Text(
                  'Seguridad: los correos enviados, borradores, cambios de etiquetas, carpetas y subidas requieren revisar una vista previa y confirmar cada acción. Calendar permanece en solo lectura.',
                ),
              ],
            ),
          ),
        ]),
      );

  Widget _buildOverview() => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Cuenta Google', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(_profile?['emailAddress']?.toString() ?? 'Cargando cuenta…'),
            Text('Mensajes: ${_profile?['messagesTotal'] ?? '—'} · '
                'Conversaciones: ${_profile?['threadsTotal'] ?? '—'}'),
            if (_report != null)
              Text('No leídos en muestra: ${_report?['unread_in_sample'] ?? '—'}'),
            Wrap(spacing: 8, children: [
              TextButton.icon(
                onPressed: _loading ? null : _showReport,
                icon: const Icon(Icons.analytics_outlined),
                label: const Text('Informe'),
              ),
              TextButton.icon(
                onPressed: _loading ? null : _checkGmailChanges,
                icon: const Icon(Icons.sync),
                label: const Text('Consultar cambios'),
              ),
              TextButton.icon(
                onPressed: _loading ? null : _exportGmail,
                icon: const Icon(Icons.download_outlined),
                label: const Text('Exportar Gmail'),
              ),
              if (_exportPage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('Exportando: página $_exportPage · $_exportedMessageCount correos'),
                ),
              if (_gmailLastSync != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Última sincronización: ${_gmailLastSync!.toLocal()}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ]),
          ]),
        ),
      );

  Widget _buildGmail() => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Gmail', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            TextField(
              controller: _mailQuery,
              decoration: InputDecoration(
                labelText: 'Buscar correos (consulta de Gmail)',
                suffixIcon: IconButton(
                  onPressed: _loading ? null : _searchEmails,
                  icon: const Icon(Icons.search),
                ),
              ),
              onSubmitted: (_) => _searchEmails(),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              FilledButton.icon(
                onPressed: _loading ? null : () => _composeEmail(),
                icon: const Icon(Icons.send_outlined),
                label: const Text('Redactar y enviar'),
              ),
              OutlinedButton.icon(
                onPressed: _loading ? null : () => _composeEmail(draft: true),
                icon: const Icon(Icons.drafts_outlined),
                label: const Text('Crear borrador'),
              ),
            ]),
            const Divider(),
            if (_emails.isEmpty)
              const Text('No hay correos en esta búsqueda.')
            else
              for (final email in _emails)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(email['unread'] == true
                      ? Icons.mark_email_unread_outlined
                      : Icons.email_outlined),
                  title: Text(email['subject']?.toString().isNotEmpty == true
                      ? email['subject'].toString()
                      : '(Sin asunto)', maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${email['from'] ?? ''}\n${email['snippet'] ?? ''}',
                      maxLines: 2, overflow: TextOverflow.ellipsis),
                  onTap: _loading ? null : () => _openEmail(email),
                ),
          ]),
        ),
      );

  Widget _buildDrive() => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Google Drive', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            TextField(
              controller: _driveQuery,
              decoration: InputDecoration(
                labelText: 'Buscar por nombre o consulta Drive',
                suffixIcon: IconButton(
                  onPressed: _loading ? null : _searchDrive,
                  icon: const Icon(Icons.search),
                ),
              ),
              onSubmitted: (_) => _searchDrive(),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              FilledButton.icon(
                onPressed: _loading ? null : _uploadFile,
                icon: const Icon(Icons.upload_file),
                label: const Text('Subir archivo'),
              ),
              OutlinedButton.icon(
                onPressed: _loading ? null : _createFolder,
                icon: const Icon(Icons.create_new_folder_outlined),
                label: const Text('Nueva carpeta'),
              ),
            ]),
            const Divider(),
            if (_files.isEmpty)
              const Text('No hay archivos en esta búsqueda.')
            else
              for (final file in _files)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.insert_drive_file_outlined),
                  title: Text(file['name']?.toString() ?? 'Archivo',
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(file['mimeType']?.toString() ?? ''),
                  trailing: IconButton(
                    tooltip: 'Descargar',
                    onPressed: _loading ? null : () => _downloadDriveFile(file),
                    icon: const Icon(Icons.download_outlined),
                  ),
                ),
          ]),
        ),
      );

  Widget _buildCalendar() => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Google Calendar', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            const Text('Solo lectura: próximos eventos de tus calendarios.'),
            const Divider(),
            if (_events.isEmpty)
              const Text('No hay próximos eventos.')
            else
              for (final event in _events)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_outlined),
                  title: Text(event['summary']?.toString() ?? 'Evento'),
                  subtitle: Text('${event['start'] ?? ''} · ${event['calendar'] ?? ''}'),
                ),
          ]),
        ),
      );
}
