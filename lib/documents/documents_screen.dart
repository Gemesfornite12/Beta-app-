import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'text_document_export.dart';

/// Allows the share interaction to be tested without platform or file I/O.
typedef DocumentScreenShareAction = Future<void> Function({
  required String title,
  required String content,
  required Rect? sharePositionOrigin,
});

/// First Documents vertical slice: create a TXT and save it or share it.
class DocumentsScreen extends StatefulWidget {
  DocumentsScreen({
    super.key,
    TextDocumentExportService? exporter,
    this.shareAction,
  }) : exporter = exporter ?? TextDocumentExportService();

  final TextDocumentExportService exporter;
  final DocumentScreenShareAction? shareAction;

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  final _titleController = TextEditingController(text: 'Mi documento');
  final _contentController = TextEditingController();
  String? _workingAction;

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  Rect? _shareOrigin(BuildContext buttonContext) {
    final renderBox = buttonContext.findRenderObject() as RenderBox?;
    return renderBox == null
        ? null
        : renderBox.localToGlobal(Offset.zero) & renderBox.size;
  }

  Future<void> _share(BuildContext buttonContext) async {
    if (_workingAction != null) return;
    setState(() => _workingAction = 'share');
    try {
      final shareAction = widget.shareAction;
      if (shareAction == null) {
        await widget.exporter.createAndShare(
          title: _titleController.text,
          content: _contentController.text,
          sharePositionOrigin: _shareOrigin(buttonContext),
        );
      } else {
        await shareAction(
          title: _titleController.text,
          content: _contentController.text,
          sharePositionOrigin: _shareOrigin(buttonContext),
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Elige un destino en el menú para compartir el TXT.')),
        );
      }
    } on ArgumentError {
      _showMessage('Escribe un nombre para el documento.');
    } on FileSystemException {
      _showMessage('No se pudo preparar el archivo TXT.');
    } catch (_) {
      _showMessage('No se pudo abrir el menú para compartir.');
    } finally {
      if (mounted) setState(() => _workingAction = null);
    }
  }

  Future<void> _save() async {
    if (_workingAction != null) return;
    setState(() => _workingAction = 'save');
    try {
      final outcome = await widget.exporter.saveToDevice(
        title: _titleController.text,
        content: _contentController.text,
      );
      if (outcome.saved) {
        final message = switch (outcome.destination) {
          'downloads' => 'TXT guardado en Descargas.',
          'files' => 'TXT exportado a la ubicación que elegiste en Archivos.',
          'selected_location' =>
            'TXT guardado en la ubicación seleccionada. Elige Descargas si quieres guardarlo allí.',
          _ => 'TXT guardado en el dispositivo.',
        };
        _showMessage(message);
      } else {
        _showMessage('Guardado cancelado.');
      }
    } on ArgumentError {
      _showMessage('Escribe un nombre para el documento.');
    } on PlatformException {
      _showMessage('No se pudo guardar el archivo TXT. Inténtalo de nuevo.');
    } catch (_) {
      _showMessage('No se pudo guardar el archivo TXT.');
    } finally {
      if (mounted) setState(() => _workingAction = null);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'Documento de texto',
              style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              'Crea un archivo TXT. Guárdalo en Descargas en Android o elige una ubicación en Archivos en iOS; también puedes compartirlo.',
              style: TextStyle(color: Colors.white70, height: 1.45),
            ),
            const SizedBox(height: 20),
            TextField(
              key: const ValueKey('document-title'),
              controller: _titleController,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Nombre del documento',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('document-content'),
              controller: _contentController,
              minLines: 8,
              maxLines: 14,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Contenido',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              key: const ValueKey('save-document-txt'),
              onPressed: _workingAction != null ? null : _save,
              icon: _workingAction == 'save'
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_alt),
              label: Text(
                _workingAction == 'save' ? 'Guardando…' : 'Guardar en el dispositivo',
              ),
            ),
            const SizedBox(height: 10),
            Builder(
              builder: (buttonContext) => OutlinedButton.icon(
                key: const ValueKey('export-document-txt'),
                onPressed: _workingAction != null ? null : () => _share(buttonContext),
                icon: _workingAction == 'share'
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.ios_share),
                label: Text(
                  _workingAction == 'share' ? 'Compartiendo…' : 'Compartir TXT',
                ),
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'En Android 10 o posterior se guarda en Descargas/OmniStudio. En iOS, elige la ubicación de Archivos en el selector.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ],
        ),
      );
}

