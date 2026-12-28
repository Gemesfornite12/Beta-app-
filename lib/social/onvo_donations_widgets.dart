import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'onvo_donations_client.dart';

class OnvoHostPriceSetupPanel extends StatefulWidget {
  const OnvoHostPriceSetupPanel({super.key, required this.livestreamId});
  final String livestreamId;

  @override
  State<OnvoHostPriceSetupPanel> createState() => _OnvoHostPriceSetupPanelState();
}

class _OnvoHostPriceSetupPanelState extends State<OnvoHostPriceSetupPanel> {
  final OnvoDonationsClient _client = OnvoDonationsClient();
  String _currency = 'CRC';
  bool _busy = false;
  String? _message;
  bool _success = false;

  Future<void> _prepare() async {
    if (_busy || !kOnvoDonationsUiEnabled) return;
    setState(() { _busy = true; _message = null; });
    try {
      await _client.createLivestreamPrice(livestreamId: widget.livestreamId, currency: _currency);
      if (mounted) {
        setState(() {
          _success = true;
          _message = 'La opción de donación ' + _currency + ' quedó preparada en ONVO TEST.';
        });
      }
    } catch (error) {
      if (mounted) setState(() { _success = false; _message = error.toString(); });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!kOnvoDonationsUiEnabled) {
      return const Card(
        child: ListTile(
          leading: Icon(Icons.volunteer_activism_outlined),
          title: Text('Donaciones para este directo'),
          subtitle: Text('Próximamente. La función permanece desactivada hasta completar las pruebas y la aprobación comercial.'),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Preparar donaciones', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            const Text('Requiere que ONVO haya activado previamente tu cuenta de anfitrión.'),
            DropdownButtonFormField<String>(
              value: _currency,
              decoration: const InputDecoration(labelText: 'Moneda'),
              items: const [
                DropdownMenuItem(value: 'CRC', child: Text('Colones (CRC)')),
                DropdownMenuItem(value: 'USD', child: Text('Dólares (USD)')),
              ],
              onChanged: _busy ? null : (value) => setState(() => _currency = value ?? 'CRC'),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy ? null : _prepare,
              child: Text(_busy ? 'Preparando…' : 'Preparar donaciones'),
            ),
            if (_message != null) ...[
              const SizedBox(height: 8),
              Text(_message!, style: TextStyle(color: _success ? Colors.green : Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
    );
  }
}

class OnvoDonationPanel extends StatefulWidget {
  const OnvoDonationPanel({super.key, required this.livestreamId});
  final String livestreamId;

  @override
  State<OnvoDonationPanel> createState() => _OnvoDonationPanelState();
}

class _OnvoDonationPanelState extends State<OnvoDonationPanel> {
  final OnvoDonationsClient _client = OnvoDonationsClient();
  final TextEditingController _amount = TextEditingController(text: '1000');
  String _currency = 'CRC';
  String? _donationId;
  OnvoDonationStatus? _status;
  bool _busy = false;
  String? _message;

  int? get _amountMinor => parseOnvoDonationAmountMinor(_amount.text, _currency);

  String _money(int minor, String currency) => currency + ' ' + (minor / 100).toStringAsFixed(2);

  Future<void> _donate() async {
    final amountMinor = _amountMinor;
    if (_busy || amountMinor == null || !kOnvoDonationsUiEnabled) return;
    setState(() { _busy = true; _message = null; });
    try {
      final checkout = await _client.createCheckout(
        livestreamId: widget.livestreamId,
        amountMinor: amountMinor,
        currency: _currency,
        idempotencyKey: _client.newIdempotencyKey(),
      );
      if (!mounted) return;
      setState(() => _donationId = checkout.donationId);
      final opened = await launchUrl(Uri.parse(checkout.checkoutUrl), mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        setState(() => _message = 'No se pudo abrir el Checkout seguro. Inténtalo de nuevo.');
      } else if (mounted) {
        setState(() => _message = 'Checkout abierto. Al regresar, consulta el estado para confirmar el pago.');
      }
    } catch (error) {
      if (mounted) setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refreshStatus() async {
    final id = _donationId;
    if (id == null || _busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final status = await _client.getDonationStatus(id);
      if (mounted) {
        setState(() {
          _status = status;
          _message = status.isConfirmed
              ? 'Donación confirmada por ONVO: ' + _money(status.settledAmountMinor!, status.currency)
              : 'Estado: ' + status.status + '. El pago solo se confirma mediante webhook verificado.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!kOnvoDonationsUiEnabled) {
      return const Card(
        child: ListTile(
          leading: Icon(Icons.volunteer_activism_outlined),
          title: Text('Apoya a este streamer'),
          subtitle: Text('Las donaciones estarán disponibles cuando se aprueben y prueben los pagos de Staging.'),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Apoya a este streamer', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            const Text('Elige el monto. ONVO mostrará el Checkout seguro y confirmará el importe final.'),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _currency,
              decoration: const InputDecoration(labelText: 'Moneda'),
              items: const [
                DropdownMenuItem(value: 'CRC', child: Text('Colones (CRC)')),
                DropdownMenuItem(value: 'USD', child: Text('Dólares (USD)')),
              ],
              onChanged: _busy ? null : (value) => setState(() { _currency = value ?? 'CRC'; _status = null; }),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Monto sugerido',
                prefixText: _currency == 'CRC' ? '₡ ' : r'$ ',
                helperText: 'Entre 1 y 10.000 ' + _currency + '; el servidor valida los límites definitivos.',
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (_amount.text.isNotEmpty && _amountMinor == null)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('Introduce un monto válido con hasta dos decimales.', style: TextStyle(color: Colors.orangeAccent)),
              ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _busy || _amountMinor == null ? null : _donate,
              icon: const Icon(Icons.favorite_outline),
              label: Text(_busy ? 'Procesando…' : 'Continuar con ONVO'),
            ),
            if (_donationId != null) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy ? null : _refreshStatus,
                icon: const Icon(Icons.refresh),
                label: const Text('Consultar estado de donación'),
              ),
            ],
            if (_message != null) ...[
              const SizedBox(height: 8),
              Text(_message!, style: TextStyle(color: _status?.isConfirmed == true ? Colors.green : Theme.of(context).colorScheme.onSurface)),
            ],
          ],
        ),
      ),
    );
  }
}
