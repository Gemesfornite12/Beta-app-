import 'dart:io';
import 'dart:ui' show Offset, Rect;

import 'package:flutter/material.dart';

import 'text_document_exporter.dart';
import 'text_documents_repository.dart';

/// First local-first Documents increment: create/edit TXT files on this device,
/// then hand exports to the operating system's share/save sheet.
class DocumentsScreen extends StatefulWidget {
  DocumentsScreen({
    super.key,
    TextDocumentsRepository? repository,
    TextDocumentExporter? exporter,
  })  : repository = repository ?? LocalTextDocumentsRepository(),
        exporter = exporter ?? PlatformTextDocumentExporter();

  final TextDocumentsRepository repository;
  final TextDocumentExporter exporter;

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  final _titleController = TextEditingController();
  final _contentController = TextEditingController();
  List<TextDocument> _documents = const [];
  TextDocument? _editingDocument;
  String _initialTitle = '';
  String _initialContent = '';
  bool _loading = true;
  bool _editorOpen = false;
  bool _saving = false;
  bool _exporting = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadDocuments();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  Future<void> _loadDocuments() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final documents = await widget.repository.listDocuments();
      if (!mounted) return;
      setState(() {
        _documents = documents;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'No se pudieron cargar los documentos locales.';
      });
    }
  }

  void _startNewDocument() {
    _editingDocument = null;
    _titleController.text = '';
    _contentController.text = '';
    _initialTitle = '';
    _initialContent = '';
    setState(() => _editorOpen = true);
  }

  void _openDocument(TextDocument document) {
    _editingDocument = document;
    _titleController.text = document.title;
    _contentController.text = document.content;
    _initialTitle = document.title;
    _initialContent = document.content;
    setState(() => _editorOpen = true);
  }

  bool get _hasUnsavedChanges =>
      _titleController.text != _initialTitle ||
      _contentController.text != _initialContent;

  Future<void> _closeEditor() async {
    if (_hasUnsavedChanges) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('¿Descartar cambios?'),
          content: const Text('Los cambios que no guardaste se perderán.'),
          actions: [
            TextButton(
              key: const ValueKey('keep-document-editing'),
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Seguir editando'),
            ),
            FilledButton(
              key: const ValueKey('discard-document-editing'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Descartar'),
            ),
          ],
        ),
      );
      if (discard != true) return;
    }
    if (mounted) setState(() => _editorOpen = false);
  }

  Future<TextDocument?> _saveCurrentDocument() async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      _showMessage('Escribe un nombre para el documento.');
      return null;
    }
    try {
      final saved = await widget.repository.saveDocument(
        id: _editingDocument?.id,
        title: title,
        content: _contentController.text,
      );
      _editingDocument = saved;
      _initialTitle = saved.title;
      _initialContent = saved.content;
      await _refreshList();
      return saved;
    } on ArgumentError {
      _showMessage('Escribe un nombre para el documento.');
    } on FileSystemException {
      _showMessage('No se pudo guardar el documento en este dispositivo.');
    } catch (_) {
      _showMessage('No se pudo guardar el documento en este dispositivo.');
    }
    return null;
  }

  Future<void> _saveDocument() async {
    if (_saving || _exporting) return;
    setState(() => _saving = true);
    final saved = await _saveCurrentDocument();
    if (mounted && saved != null) {
      setState(() => _editorOpen = false);
      _showMessage('Documento guardado en este dispositivo.');
    }
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _exportCurrentDocument(BuildContext shareContext) async {
    if (_saving || _exporting) return;
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      _showMessage('Escribe un nombre para el documento.');
      return;
    }
    final origin = _shareOrigin(shareContext);
    setState(() => _exporting = true);
    final saved = await _saveCurrentDocument();
    if (saved == null) {
      if (mounted) setState(() => _exporting = false);
      return;
    }
    try {
      await widget.exporter.share(
        title: saved.title,
        content: saved.content,
        sharePositionOrigin: origin,
      );
      if (mounted) {
        _showMessage(
          'TXT guardado en Documentos. Elige un destino en el menú para exportarlo.',
        );
      }
    } catch (_) {
      if (mounted) {
        _showMessage(
          'El documento quedó guardado aquí, pero no se pudo abrir el menú de exportación.',
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportSavedDocument(
    TextDocument document,
    BuildContext shareContext,
  ) async {
    if (_exporting || _saving) return;
    setState(() => _exporting = true);
    try {
      await widget.exporter.share(
        title: document.title,
        content: document.content,
        sharePositionOrigin: _shareOrigin(shareContext),
      );
      if (mounted) {
        _showMessage('Elige un destino en el menú para exportar el TXT.');
      }
    } catch (_) {
      if (mounted) _showMessage('No se pudo abrir el menú de exportación.');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Rect? _shareOrigin(BuildContext context) {
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return null;
    return renderBox.localToGlobal(Offset.zero) & renderBox.size;
  }

  Future<void> _refreshList() async {
    final documents = await widget.repository.listDocuments();
    if (mounted) setState(() => _documents = documents);
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: _editorOpen ? _buildEditor() : _buildList(),
      );

  Widget _buildList() => Stack(
        children: [
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (_loadError != null)
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_loadError!, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    key: const ValueKey('reload-local-documents'),
                    onPressed: _loadDocuments,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Reintentar'),
                  ),
                ],
              ),
            )
          else if (_documents.isEmpty)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.description_outlined, size: 52, color: Color(0xFFB6A9FF)),
                    SizedBox(height: 14),
                    Text(
                      'Todavía no hay documentos',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Crea un TXT para guardarlo de forma local en este dispositivo.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70, height: 1.45),
                    ),
                  ],
                ),
              ),
            )
          else
            ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                const Text(
                  'Documentos guardados en este dispositivo',
                  style: TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 8),
                for (final document in _documents)
                  Card(
                    color: const Color(0xFF191724),
                    child: ListTile(
                      key: ValueKey('document-item-${document.id}'),
                      leading: const Icon(Icons.description_outlined),
                      title: Text(document.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        document.content.isEmpty
                            ? 'TXT · sin contenido'
                            : '${document.content.split('\n').first} · TXT',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => _openDocument(document),
                      trailing: Builder(
                        builder: (buttonContext) => IconButton(
                          key: ValueKey('export-document-${document.id}'),
                          tooltip: 'Exportar o compartir ${document.title}',
                          icon: const Icon(Icons.ios_share),
                          onPressed: _exporting
                              ? null
                              : () => _exportSavedDocument(document, buttonContext),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                const Text(
                  'Los documentos se guardan solo en la app. Para llevar un TXT a otra carpeta, usa Exportar y elige un destino en el menú del dispositivo.',
                  style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.4),
                ),
              ],
            ),
          Positioned(
            right: 20,
            bottom: 20,
            child: FloatingActionButton.extended(
              key: const ValueKey('new-text-document'),
              onPressed: _loading || _loadError != null ? null : _startNewDocument,
              icon: const Icon(Icons.add),
              label: const Text('Nuevo TXT'),
            ),
          ),
        ],
      );

  Widget _buildEditor() => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Row(
            children: [
              IconButton(
                key: const ValueKey('back-to-documents'),
                tooltip: 'Volver a Documentos',
                onPressed: _saving || _exporting ? null : _closeEditor,
                icon: const Icon(Icons.arrow_back),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  _editingDocument == null ? 'Nuevo documento TXT' : 'Editar documento TXT',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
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
            minLines: 10,
            maxLines: 20,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Contenido',
              alignLabelWithHint: true,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const ValueKey('save-document-txt'),
            onPressed: _saving || _exporting ? null : _saveDocument,
            icon: _saving
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save_outlined),
            label: Text(_saving ? 'Guardando…' : 'Guardar en la app'),
          ),
          const SizedBox(height: 10),
          Builder(
            builder: (buttonContext) => OutlinedButton.icon(
              key: const ValueKey('export-document-txt'),
              onPressed: _saving || _exporting
                  ? null
                  : () => _exportCurrentDocument(buttonContext),
              icon: _exporting
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.ios_share),
              label: Text(_exporting ? 'Preparando TXT…' : 'Exportar o compartir TXT'),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'El archivo queda guardado en la app. Al exportarlo, el sistema abre su menú para que elijas una aplicación o ubicación; el guardado final depende de esa selección.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.4),
          ),
        ],
      );
}
