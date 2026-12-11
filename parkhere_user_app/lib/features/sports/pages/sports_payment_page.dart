import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';

class SportsPaymentPage extends StatefulWidget {
  final Map<String, dynamic> reservation;
  final Map<String, dynamic>? participant;
  const SportsPaymentPage({
    super.key,
    required this.reservation,
    this.participant,
  });

  @override
  State<SportsPaymentPage> createState() => _SportsPaymentPageState();
}

class _SportsPaymentPageState extends State<SportsPaymentPage> {
  final _api = ApiService();
  String _method = 'pix';
  bool _busy = false;
  final _transaction = TextEditingController();

  @override
  void dispose() {
    _transaction.dispose();
    super.dispose();
  }

  Future<void> _pay() async {
    setState(() => _busy = true);
    try {
      final access = (await LocalStorageService().getTokens())['access'];
      if (access == null) throw Exception('Sessão expirada.');
      await _api.postAuthorized(
        '/sports/reservations/${widget.reservation['id']}/pay',
        {
          'method': _method,
          if (widget.participant?['id'] != null)
            'participant_id': widget.participant!['id'],
          if (_transaction.text.trim().isNotEmpty)
            'transaction_number': _transaction.text.trim(),
        },
        access,
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Pagamento registrado.')));
        Navigator.pop(context, true);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = (widget.reservation['total_amount'] as num? ?? 0).toDouble();
    return Scaffold(
      appBar: AppBar(title: const Text('Pagamento da reserva')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(20),
            shrinkWrap: true,
            children: [
              Card(
                child: ListTile(
                  title: const Text('Valor da reserva'),
                  trailing: Text(
                    'R\$ ${total.toStringAsFixed(2)}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'pix',
                    label: Text('PIX'),
                    icon: Icon(Icons.qr_code_2),
                  ),
                  ButtonSegment(
                    value: 'credit_card',
                    label: Text('Cartão'),
                    icon: Icon(Icons.credit_card),
                  ),
                  ButtonSegment(
                    value: 'cash',
                    label: Text('Presencial'),
                    icon: Icon(Icons.payments_outlined),
                  ),
                ],
                selected: {_method},
                onSelectionChanged: (selection) =>
                    setState(() => _method = selection.first),
              ),
              if (_method == 'credit_card' ||
                  _method == 'debit_card' ||
                  _method == 'cash') ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _transaction,
                  decoration: const InputDecoration(
                    labelText: 'Número da transação (opcional)',
                  ),
                ),
              ],
              if (_method == 'pix') ...[
                const SizedBox(height: 12),
                Center(
                  child: QrImageView(
                    data: 'servicehub://sports/${widget.reservation['id']}',
                    size: 140,
                  ),
                ),
                const Center(
                  child: Text('PIX simulado — QR e código copia e cola.'),
                ),
              ],
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _busy ? null : _pay,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check),
                label: Text(
                  _busy
                      ? 'Registrando...'
                      : widget.participant == null
                      ? 'Confirmar pagamento total'
                      : 'Pagar minha parte',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
