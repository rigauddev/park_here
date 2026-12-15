import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// Detalhes seguros da reserva para o cliente.
///
/// A operação do parceiro possui telas próprias. Esta página deliberadamente
/// não exibe dados internos como operador, comissões, manutenção ou anotações.
class CustomerServiceReservationDetailsPage extends StatelessWidget {
  final Map<String, dynamic> reservation;

  const CustomerServiceReservationDetailsPage({
    super.key,
    required this.reservation,
  });

  String _text(String key, [String fallback = '—']) {
    final value = reservation[key]?.toString().trim();
    return value == null || value.isEmpty ? fallback : value;
  }

  String _serviceLabel() => switch (_text('service_type', 'service')) {
    'vehicle_rental' => 'Locação de veículos',
    'tourism' || 'tourism_company' || 'tour' => 'Turismo',
    'sports_field' => 'Campos e quadras',
    'parking' => 'Estacionamento',
    _ => 'Serviço reservado',
  };

  String _money(dynamic value) {
    final amount = value is num ? value.toDouble() : double.tryParse('$value');
    if (amount == null) return '—';
    return 'R\$ ${amount.toStringAsFixed(2).replaceAll('.', ',')}';
  }

  @override
  Widget build(BuildContext context) {
    final status = _text('status', 'Em análise');
    final amount = reservation['amount'] ?? reservation['total_amount'];
    final number = _text('reservation_number', _text('code', 'Reserva'));
    final service = _serviceLabel();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Detalhes da reserva'),
        actions: [
          IconButton(
            tooltip: 'Atualizar',
            onPressed: () {},
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        number,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    Chip(
                      label: Text(status),
                      backgroundColor: AppTheme.softCyan,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(service, style: const TextStyle(color: Colors.black54)),
                const SizedBox(height: 16),
                _SectionCard(
                  title: 'Serviço e parceiro',
                  icon: Icons.storefront_outlined,
                  children: [
                    _DetailRow('Parceiro', _text('partner_name', 'Parceiro')),
                    _DetailRow('Serviço', _text('service_name', service)),
                    if (_text('location').isNotEmpty)
                      _DetailRow('Local', _text('location')),
                  ],
                ),
                const SizedBox(height: 12),
                _SectionCard(
                  title: 'Período da reserva',
                  icon: Icons.calendar_month_outlined,
                  children: [
                    _DetailRow('Início', _text('starts_at')),
                    _DetailRow('Fim', _text('ends_at')),
                  ],
                ),
                const SizedBox(height: 12),
                _SectionCard(
                  title: 'Pagamento',
                  icon: Icons.payments_outlined,
                  children: [
                    _DetailRow('Status', _text('payment_status', status)),
                    _DetailRow('Forma', _text('payment_method', 'A definir')),
                    _DetailRow('Total', _money(amount)),
                    if (reservation['customer_fee_amount'] != null)
                      _DetailRow(
                        'Taxa administrativa',
                        _money(reservation['customer_fee_amount']),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                if (reservation['can_pay'] == true ||
                    _text('payment_status').toLowerCase().contains('pend'))
                  FilledButton.icon(
                    onPressed: () {},
                    icon: const Icon(Icons.lock_outline),
                    label: const Text('Pagar reserva'),
                  ),
                OutlinedButton.icon(
                  onPressed: () {},
                  icon: const Icon(Icons.support_agent_outlined),
                  label: const Text('Falar com o parceiro'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Widget> children;

  const _SectionCard({
    required this.title,
    required this.icon,
    required this.children,
  });

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: AppTheme.primary),
              const SizedBox(width: 8),
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
          const Divider(height: 24),
          ...children,
        ],
      ),
    ),
  );
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;

  const _DetailRow(this.label, this.value);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 150,
          child: Text(label, style: const TextStyle(color: Colors.black54)),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}
