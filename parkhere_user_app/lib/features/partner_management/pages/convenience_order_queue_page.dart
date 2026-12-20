import 'package:flutter/material.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';

/// Kitchen/bar queue. Payment state remains separate from preparation state.
class ConvenienceOrderQueuePage extends StatefulWidget {
  final String parkingId;
  final String parkingName;
  final String serviceType;
  const ConvenienceOrderQueuePage({
    super.key,
    required this.parkingId,
    required this.parkingName,
    this.serviceType = 'parking',
  });
  @override
  State<ConvenienceOrderQueuePage> createState() =>
      _ConvenienceOrderQueuePageState();
}

class _ConvenienceOrderQueuePageState extends State<ConvenienceOrderQueuePage> {
  final _api = ApiService();
  List<Map<String, dynamic>> _orders = [];
  bool _loading = true;
  String get _basePath => widget.serviceType == 'parking'
      ? '/partners/parking-management/${widget.parkingId}'
      : '/partners/service-convenience/${widget.serviceType}/${widget.parkingId}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final token = (await LocalStorageService().getTokens())['access'];
      if (token == null) throw Exception('Sessão expirada');
      final rows = await _api.getAuthorized(
        '$_basePath/convenience-orders',
        token,
      );
      if (mounted) {
        setState(() {
          _orders = rows.whereType<Map<String, dynamic>>().toList();
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _action(Map<String, dynamic> order, String action) async {
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null) return;
    if (!mounted) return;
    String? reason;
    if (action == 'reject') {
      final controller = TextEditingController();
      reason = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Recusar pedido'),
          content: TextField(
            controller: controller,
            decoration: const InputDecoration(labelText: 'Motivo'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text),
              child: const Text('Recusar'),
            ),
          ],
        ),
      );
      if (reason == null || reason.trim().isEmpty) return;
    }
    try {
      await _api.postAuthorized(
        '$_basePath/convenience-orders/${order['id']}/workflow',
        {'action': action, if (reason != null) 'reason': reason},
        token,
      );
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível atualizar a fila: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final columns = <String, List<Map<String, dynamic>>>{
      for (final s in ['new', 'accepted', 'preparing', 'ready', 'served'])
        s: _orders
            .where((o) => (o['fulfillment_status'] ?? 'new') == s)
            .toList(),
    };
    return Scaffold(
      appBar: AppBar(
        title: Text('Fila de pedidos · ${widget.parkingName}'),
        actions: [
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 900;
                final content = columns.entries
                    .map(
                      (entry) => _QueueColumn(
                        title: _label(entry.key),
                        color: _color(entry.key),
                        orders: entry.value,
                        onAction: _action,
                      ),
                    )
                    .toList();
                return wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: content
                            .map(
                              (w) => Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: w,
                                ),
                              ),
                            )
                            .toList(),
                      )
                    : ListView(
                        padding: const EdgeInsets.all(8),
                        children: content
                            .map(
                              (w) => Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: w,
                              ),
                            )
                            .toList(),
                      );
              },
            ),
    );
  }

  String _label(String value) =>
      {
        'new': 'Novos',
        'accepted': 'Aceitos',
        'preparing': 'Em preparo',
        'ready': 'Prontos',
        'served': 'Servidos',
      }[value] ??
      value;
  Color _color(String value) =>
      {
        'new': Colors.blue,
        'accepted': Colors.indigo,
        'preparing': Colors.orange,
        'ready': Colors.green,
        'served': Colors.grey,
      }[value] ??
      Colors.blue;
}

class _QueueColumn extends StatelessWidget {
  final String title;
  final Color color;
  final List<Map<String, dynamic>> orders;
  final Future<void> Function(Map<String, dynamic>, String) onAction;
  const _QueueColumn({
    required this.title,
    required this.color,
    required this.orders,
    required this.onAction,
  });
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(radius: 5, backgroundColor: color),
              const SizedBox(width: 8),
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
              const Spacer(),
              Text('${orders.length}'),
            ],
          ),
          const Divider(),
          ...orders.map(
            (order) => Card(
              color: color.withValues(alpha: .06),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      order['table_name'] == null
                          ? 'Comanda'
                          : 'Mesa ${order['table_name']}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(order['customer_name'] ?? 'Cliente não informado'),
                    Text(
                      'R\$ ${((order['total_amount'] as num?) ?? 0).toStringAsFixed(2)} · ${((order['items'] as List?)?.length ?? 0)} itens',
                    ),
                    const SizedBox(height: 6),
                    _actions(context, order),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
  Widget _actions(BuildContext context, Map<String, dynamic> o) {
    final status = o['fulfillment_status'] ?? 'new';
    final actions = <String, String>{
      'new': 'accept',
      'accepted': 'preparing',
      'preparing': 'ready',
      'ready': 'served',
    };
    final action = actions[status];
    if (action == null) return const SizedBox.shrink();
    final labels = {
      'accept': 'Aceitar pedido',
      'preparing': 'Iniciar preparo',
      'ready': 'Pronto para servir',
      'served': 'Pedido servido',
    };
    return Wrap(
      spacing: 6,
      children: [
        FilledButton.tonal(
          onPressed: () => onAction(o, action),
          child: Text(labels[action]!),
        ),
        if (status == 'new')
          TextButton(
            onPressed: () => onAction(o, 'reject'),
            child: const Text('Recusar'),
          ),
      ],
    );
  }
}
