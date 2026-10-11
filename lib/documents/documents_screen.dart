import 'dart:io';

import 'package:flutter/material.dart';

import 'text_document_export.dart';

/// First Documents vertical slice: create a plain-text document and hand it to
/// the platform's visible share/save UI.
class DocumentsScreen extends StatefulWidget {
  DocumentsScreen({super.key, TextDocumentExportService? exporter})
      : exporter = exporter ?? TextDocumentExportService();

  final TextDocumentExportService exporter;

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  final _titleController = TextEditingController(text: 'Mi documento');
  final _contentController = TextEditingController();
  bool _exporting = false;

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  Future<void> _export(BuildContext shareContext) async {
    if (_exporting) return;
    final renderBox = shareContext.findRenderObject() as RenderBox?;
    final origin = renderBox == null
        ? null
        : renderBox.localToGlobal(Offset.zero) & renderBox.size;
    setState(() => _exporting = true);
    try {
      await widget.exporter.createAndShare(
        title: _titleController.text,
        content: _contentController.text,
        sharePositionOrigin: origin,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Elige un destino en el menú para compartir y guardar el archivo TXT.',
            ),
          ),
        );
      }
    } on ArgumentError {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Escribe un nombre para el documento.')),
        );
      }
    } on FileSystemException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo preparar el archivo TXT.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo abrir el menú para exportar.')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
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
              'Crea un archivo TXT y elige dónde compartirlo o guardarlo en el menú del dispositivo.',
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
            Builder(
              builder: (buttonContext) => FilledButton.icon(
                key: const ValueKey('export-document-txt'),
                onPressed: _exporting ? null : () => _export(buttonContext),
                icon: _exporting
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.ios_share),
                label: Text(_exporting ? 'Preparando…' : 'Crear y exportar TXT'),
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'El archivo se prepara para compartir; la copia en una carpeta visible depende del destino que elijas.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ],
        ),
      );
}

