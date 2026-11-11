import 'package:flutter/material.dart';

/// Guided repository setup. Provider writes stay disabled until server OAuth
/// and the one-time approval API are configured and verified.
class RepositoryManagementScreen extends StatefulWidget {
  const RepositoryManagementScreen({super.key});

  @override
  State<RepositoryManagementScreen> createState() => _RepositoryManagementScreenState();
}

class _RepositoryManagementScreenState extends State<RepositoryManagementScreen> {
  static const _providers = ['GitLab', 'GitHub', 'Bitbucket', 'Azure DevOps', 'Gitea / Forgejo'];
  String _provider = 'GitLab';
  String _name = '';
  String _visibility = 'Privado';
  bool _allConnected = false;
  int _step = 0;
  bool _review = false;

  bool get _validName =>
      _name.trim().isNotEmpty &&
      _name.trim().length <= 100 &&
      RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(_name.trim()) &&
      _name.trim() != '.' && _name.trim() != '..';

  void _next() {
    if (_step == 1 && !_validName) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Escribe un nombre válido para el repositorio.')),
      );
      return;
    }
    setState(() {
      if (_step < 3) {
        _step++;
      } else {
        _review = true;
      }
    });
  }

  Widget _providerChoice(String provider) {
    final enabled = provider == 'GitLab';
    return RadioListTile<String>(
      value: provider,
      groupValue: _provider,
      onChanged: enabled ? (value) => setState(() => _provider = value!) : null,
      title: Text(provider),
      subtitle: Text(enabled ? 'Plataforma principal · conexión OAuth pendiente' : 'Próximamente · no conectada'),
      secondary: Icon(enabled ? Icons.code : Icons.lock_outline,
          color: enabled ? Colors.lightBlueAccent : Colors.white38),
      dense: true,
    );
  }

  Widget _stepContent() {
    switch (_step) {
      case 0:
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('¿En qué plataforma quieres crear el repositorio?',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          ..._providers.map(_providerChoice),
        ]);
      case 1:
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('¿Qué nombre tendrá el repositorio?',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          TextFormField(
            key: const ValueKey('repository-name'),
            initialValue: _name,
            maxLength: 100,
            autofocus: true,
            onChanged: (value) => setState(() => _name = value),
            decoration: const InputDecoration(
              labelText: 'Nombre del repositorio',
              hintText: 'mi-proyecto',
              border: OutlineInputBorder(),
            ),
          ),
        ]);
      case 2:
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('¿Qué visibilidad tendrá?',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          RadioListTile<String>(
            value: 'Privado',
            groupValue: _visibility,
            onChanged: (value) => setState(() => _visibility = value!),
            title: const Text('Privado'),
            subtitle: const Text('Solo las personas autorizadas podrán acceder.'),
          ),
          RadioListTile<String>(
            value: 'Público',
            groupValue: _visibility,
            onChanged: (value) => setState(() => _visibility = value!),
            title: const Text('Público'),
            subtitle: const Text('El repositorio será visible públicamente.'),
          ),
        ]);
      default:
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('¿Quieres crear este mismo repositorio en todas las plataformas conectadas?',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          RadioListTile<bool>(
            value: false,
            groupValue: _allConnected,
            onChanged: (value) => setState(() => _allConnected = value!),
            title: const Text('No, solo en GitLab'),
          ),
          const RadioListTile<bool>(
            value: true,
            groupValue: false,
            onChanged: null,
            title: Text('Sí, en todas las plataformas conectadas'),
            subtitle: Text('Disponible cuando haya más proveedores conectados.'),
          ),
        ]);
    }
  }

  Widget _reviewRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(width: 105, child: Text(label, style: const TextStyle(color: Colors.white60))),
      Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w600))),
    ]),
  );

  Widget _reviewCard() => Card(child: Padding(
    padding: const EdgeInsets.all(16),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Revisa la solicitud antes de autorizarla',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      const SizedBox(height: 16),
      _reviewRow('Plataforma', _provider),
      _reviewRow('Repositorio', _name.trim()),
      _reviewRow('Visibilidad', _visibility),
      _reviewRow('Destino', _allConnected ? 'Todas las conectadas' : 'Solo GitLab'),
      const Divider(height: 24),
      const Text(
        'La creación todavía no se enviará: falta habilitar la conexión OAuth de GitLab y el endpoint seguro de aprobación en el servidor.',
        style: TextStyle(color: Colors.orangeAccent),
      ),
      const SizedBox(height: 12),
      const Text('La autorización final debe ser de un solo uso y cubrir exactamente estos datos.',
          style: TextStyle(color: Colors.white70, fontSize: 12)),
    ]),
  ));

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        const Icon(Icons.source_outlined, size: 28, color: Color(0xFFB6A9FF)),
        const SizedBox(width: 10),
        Expanded(child: Text(_review ? 'Confirmación' : 'Crear repositorio',
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700))),
        if (_step > 0 || _review)
          IconButton(
            tooltip: 'Atrás',
            onPressed: () => setState(() {
              if (_review) { _review = false; } else { _step--; }
            }),
            icon: const Icon(Icons.arrow_back),
          ),
      ]),
      const SizedBox(height: 6),
      Text(_review ? 'Resumen de la operación' : 'Paso del asistente: ' + (_step + 1).toString() + ' de 4',
          style: const TextStyle(color: Colors.white60)),
      const SizedBox(height: 12),
      if (!_review) ...[
        LinearProgressIndicator(value: (_step + 1) / 4),
        const SizedBox(height: 20),
        _stepContent(),
        const SizedBox(height: 24),
        FilledButton(
          key: const ValueKey('repository-next'),
          onPressed: _next,
          child: Text(_step == 3 ? 'Revisar solicitud' : 'Continuar'),
        ),
      ] else ...[
        _reviewCard(),
        const SizedBox(height: 16),
        const FilledButton.icon(
          key: ValueKey('repository-approval-disabled'),
          onPressed: null,
          icon: Icon(Icons.lock_outline),
          label: Text('Crear · conexión pendiente'),
        ),
        TextButton(
          onPressed: () => setState(() { _review = false; _step = 0; }),
          child: const Text('Cancelar solicitud'),
        ),
      ],
    ]),
  );
}
