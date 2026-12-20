import 'package:flutter/material.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';

/// Simple waiter workspace: locate a comanda by CPF or table and inspect its items.
class ConvenienceWaiterPage extends StatefulWidget {
  final String parkingId;
  final String parkingName;
  final String serviceType;
  const ConvenienceWaiterPage({
    super.key,
    required this.parkingId,
    required this.parkingName,
    this.serviceType = 'parking',
  });
  @override
  State<ConvenienceWaiterPage> createState() => _ConvenienceWaiterPageState();
}

class _ConvenienceWaiterPageState extends State<ConvenienceWaiterPage> {
  final _api = ApiService();
  final _search = TextEditingController();
  List<Map<String, dynamic>> _orders = [];
  bool _loading = false;
  String get _basePath => widget.serviceType == 'parking'
      ? '/partners/parking-management/${widget.parkingId}'
      : '/partners/service-convenience/${widget.serviceType}/${widget.parkingId}';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null) return;
    setState(() => _loading = true);
    try {
      final rows = await _api.getAuthorized(
        '$_basePath/convenience-orders?customer_cpf=${Uri.encodeQueryComponent(_search.text.trim())}',
        token,
      );
      if (mounted) {
        setState(
          () => _orders = rows.whereType<Map<String, dynamic>>().toList(),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Atendimento · ${widget.parkingName}')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(
              'Localize a comanda pelo CPF do cliente ou use o número da mesa.',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _search,
                    decoration: const InputDecoration(
                      labelText: 'CPF ou mesa',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _find(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _find,
                  icon: const Icon(Icons.search),
                  label: const Text('Buscar'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_loading) const CircularProgressIndicator(),
            Expanded(
              child: ListView(children: _orders.map(_orderCard).toList()),
            ),
          ],
        ),
      ),
    );
  }

  Widget _orderCard(Map<String, dynamic> order) {
    final items =
        (order['items'] as List?)?.whereType<Map>().toList() ?? const [];
    final amount = ((order['total_amount'] as num?) ?? 0).toStringAsFixed(2);
    return Card(
      child: ListTile(
        leading: const Icon(Icons.receipt_long),
        title: Text(
          order['table_name'] == null
              ? 'Comanda'
              : 'Mesa ${order['table_name']}',
        ),
        subtitle: Text(
          '${order['customer_name'] ?? 'Cliente não informado'}\n${items.length} itens · R\$ $amount',
        ),
        isThreeLine: true,
        trailing: const Icon(Icons.chevron_right),
        onTap: () => showDialog(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text('Itens da comanda'),
            content: Text(
              items
                  .map(
                    (item) =>
                        '${item['quantity']} × ${item['product_id']} · ${item['fulfillment_status'] ?? 'novo'}',
                  )
                  .join('\n'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Fechar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
