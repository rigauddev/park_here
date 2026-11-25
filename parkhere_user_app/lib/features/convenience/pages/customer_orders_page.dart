import 'package:flutter/material.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';

/// Customer view of tabs opened by an operator. Customers can inspect items,
/// optional charges and payment status; payment execution remains in the POS.
class CustomerOrdersPage extends StatefulWidget {
  const CustomerOrdersPage({super.key});

  @override
  State<CustomerOrdersPage> createState() => _CustomerOrdersPageState();
}

class _CustomerOrdersPageState extends State<CustomerOrdersPage> {
  final _api = ApiService();
  bool _loading = true;
  List<Map<String, dynamic>> _orders = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final token = (await LocalStorageService().getTokens())['access'];
      if (token == null) throw Exception('Sessão expirada.');
      final rows = await _api.getAuthorized(
        '/customer-assets/convenience-orders',
        token,
      );
      if (!mounted) return;
      setState(() {
        _orders = rows.whereType<Map<String, dynamic>>().toList();
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível carregar suas comandas: $error'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Minhas comandas'),
        actions: [
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _orders.isEmpty
          ? const Center(child: Text('Você ainda não possui comandas.'))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: _orders.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, index) => _OrderCard(
                  order: _orders[index],
                  onPay: () => _payOrder(_orders[index]),
                  onClose: () => _closeOrder(_orders[index]),
                ),
              ),
            ),
    );
  }

  Future<void> _closeOrder(Map<String, dynamic> order) async {
    try {
      final token = (await LocalStorageService().getTokens())['access'];
      if (token == null) throw Exception('Sessão expirada.');
      await _api.postAuthorized(
        '/customer-assets/convenience-orders/${order['id']}/close',
        const {},
        token,
      );
      await _load();
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _payOrder(Map<String, dynamic> order) async {
    var location = 'cashier';
    var method = 'pix';
    final cash = TextEditingController();
    final tipFood = TextEditingController();
    var includeTip = false;
    var foodRating = 0;
    var serviceRating = 0;
    var spaceRating = 0;
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Finalizar comanda'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: location,
                decoration: const InputDecoration(labelText: 'Pagamento'),
                items: const [
                  DropdownMenuItem(
                    value: 'cashier',
                    child: Text('Direto no caixa'),
                  ),
                  DropdownMenuItem(
                    value: 'table',
                    child: Text('Garçom na mesa'),
                  ),
                ],
                onChanged: (value) =>
                    setState(() => location = value ?? 'cashier'),
              ),
              DropdownButtonFormField<String>(
                initialValue: method,
                decoration: const InputDecoration(
                  labelText: 'Forma de pagamento',
                ),
                items: const [
                  DropdownMenuItem(value: 'pix', child: Text('Pix')),
                  DropdownMenuItem(
                    value: 'credit_card',
                    child: Text('Cartão de crédito'),
                  ),
                  DropdownMenuItem(
                    value: 'debit_card',
                    child: Text('Cartão de débito'),
                  ),
                  DropdownMenuItem(value: 'cash', child: Text('Dinheiro')),
                ],
                onChanged: (value) => setState(() => method = value ?? 'pix'),
              ),
              if (location == 'cashier' && method == 'cash')
                TextField(
                  controller: cash,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Valor recebido',
                  ),
                ),
              const Divider(),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Adicionar gorjeta'),
                subtitle: const Text('Escolha o valor e avalie a experiência.'),
                value: includeTip,
                onChanged: (value) => setState(() => includeTip = value),
              ),
              if (includeTip)
                TextField(
                  controller: tipFood,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Valor da gorjeta',
                  ),
                ),
              if (includeTip)
                _ratingRow(
                  'Comida',
                  (v) => setState(() => foodRating = v),
                  foodRating,
                ),
              if (includeTip)
                _ratingRow(
                  'Atendimento',
                  (v) => setState(() => serviceRating = v),
                  serviceRating,
                ),
              if (includeTip)
                _ratingRow(
                  'Espaço',
                  (v) => setState(() => spaceRating = v),
                  spaceRating,
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, {
                'location': location,
                'method': method,
                'cash': cash.text,
                'tip_food': tipFood.text,
                'tip_service': '0',
                'food_rating': '$foodRating',
                'service_rating': '$serviceRating',
                'space_rating': '$spaceRating',
              }),
              child: const Text('Continuar'),
            ),
          ],
        ),
      ),
    );
    cash.dispose();
    tipFood.dispose();
    if (result == null || !mounted) return;
    try {
      final token = (await LocalStorageService().getTokens())['access'];
      if (token == null) throw Exception('Sessão expirada.');
      final response = await _api.postAuthorized(
        '/customer-assets/convenience-orders/${order['id']}/pay',
        {
          'payment_location': result['location'],
          'payment_method': result['method'],
          if (result['method'] == 'cash' && result['cash']!.trim().isNotEmpty)
            'cash_received': double.tryParse(
              result['cash']!.replaceAll(',', '.'),
            ),
          'tip_food_amount':
              double.tryParse(result['tip_food']!.replaceAll(',', '.')) ?? 0,
          'tip_service_amount': 0,
          'tip_amount':
              double.tryParse(result['tip_food']!.replaceAll(',', '.')) ?? 0,
          if ((int.tryParse(result['food_rating']!) ?? 0) > 0)
            'tip_food_rating': int.tryParse(result['food_rating']!),
          if ((int.tryParse(result['service_rating']!) ?? 0) > 0)
            'tip_service_rating': int.tryParse(result['service_rating']!),
          if ((int.tryParse(result['space_rating']!) ?? 0) > 0)
            'tip_space_rating': int.tryParse(result['space_rating']!),
        },
        token,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            response['status'] == 'paid'
                ? 'Comanda finalizada'
                : 'Pagamento solicitado',
          ),
          content: Text(
            response['status'] == 'paid'
                ? 'Pagamento registrado. Apresente o comprovante na saída.'
                : 'O garçom foi notificado para concluir o pagamento na mesa.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }
}

Widget _ratingRow(String label, ValueChanged<int> onChanged, int value) => Row(
  children: [
    SizedBox(width: 92, child: Text(label)),
    for (var i = 1; i <= 5; i++)
      IconButton(
        visualDensity: VisualDensity.compact,
        tooltip: 'Avaliar $label com $i estrelas',
        icon: Icon(
          i <= value ? Icons.star : Icons.star_border,
          color: Colors.amber,
        ),
        onPressed: () => onChanged(i),
      ),
  ],
);

class _OrderCard extends StatelessWidget {
  final Map<String, dynamic> order;
  final VoidCallback onPay;
  final VoidCallback onClose;
  const _OrderCard({
    required this.order,
    required this.onPay,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final paid = order['status'] == 'paid';
    final closed = order['status'] == 'closed';
    final items = (order['items'] as List<dynamic>? ?? const []);
    final total = (order['total_amount'] as num? ?? 0).toDouble();
    return Card(
      child: ExpansionTile(
        leading: Icon(
          paid ? Icons.check_circle : Icons.receipt_long,
          color: paid ? Colors.green : Colors.orange,
        ),
        title: Text(
          paid
              ? 'Comanda paga'
              : closed
              ? 'Comanda fechada'
              : 'Comanda aberta',
        ),
        subtitle: Text('Total R\$ ${total.toStringAsFixed(2)}'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          for (final item in items)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${item['quantity']}x Produto'),
              trailing: Text(
                'R\$ ${(item['total_price'] as num? ?? 0).toStringAsFixed(2)}',
              ),
            ),
          const Divider(),
          _AmountRow('Subtotal', order['subtotal']),
          if ((order['cover_amount'] as num? ?? 0) > 0)
            _AmountRow('Couvert', order['cover_amount']),
          if ((order['waiter_service_amount'] as num? ?? 0) > 0)
            _AmountRow('Taxa de serviço', order['waiter_service_amount']),
          if ((order['tip_amount'] as num? ?? 0) > 0)
            _AmountRow('Caixinha do garçom', order['tip_amount']),
          if (!paid && !closed)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  onPressed: onClose,
                  icon: const Icon(Icons.lock_outline),
                  label: const Text('Fechar comanda'),
                ),
              ),
            ),
          if (closed)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  onPressed: onPay,
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('Pagar comanda'),
                ),
              ),
            ),
          const SizedBox(height: 4),
          _AmountRow('Total', order['total_amount'], emphasize: true),
          if (paid && order['payment_method'] != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('Pagamento: ${order['payment_method']}'),
              ),
            ),
          if ((order['tip_reason'] as String?)?.isNotEmpty == true)
            Align(
              alignment: Alignment.centerLeft,
              child: Text('Motivo da gorjeta: ${order['tip_reason']}'),
            ),
        ],
      ),
    );
  }
}

class _AmountRow extends StatelessWidget {
  final String label;
  final dynamic value;
  final bool emphasize;
  const _AmountRow(this.label, this.value, {this.emphasize = false});

  @override
  Widget build(BuildContext context) {
    final amount = (value as num? ?? 0).toDouble();
    return Row(
      children: [
        Text(
          label,
          style: emphasize
              ? const TextStyle(fontWeight: FontWeight.bold)
              : null,
        ),
        const Spacer(),
        Text(
          'R\$ ${amount.toStringAsFixed(2)}',
          style: emphasize
              ? const TextStyle(fontWeight: FontWeight.bold)
              : null,
        ),
      ],
    );
  }
}
