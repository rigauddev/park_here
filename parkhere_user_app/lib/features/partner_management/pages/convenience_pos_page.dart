import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';
import '../../../core/widgets/form_input_formatters.dart';
import 'barcode_scanner_page.dart';
import '../services/convenience_offline_queue.dart';

class ConveniencePosPage extends StatefulWidget {
  final String parkingId;
  final String parkingName;
  final String serviceType;

  const ConveniencePosPage({
    super.key,
    required this.parkingId,
    required this.parkingName,
    this.serviceType = 'parking',
  });

  @override
  State<ConveniencePosPage> createState() => _ConveniencePosPageState();
}

class _ConveniencePosPageState extends State<ConveniencePosPage>
    with SingleTickerProviderStateMixin {
  final _api = ApiService();
  final _offlineQueue = ConvenienceOfflineQueue();
  final _search = TextEditingController();
  final _received = TextEditingController();
  final _cpfController = TextEditingController();
  final _customerName = TextEditingController();
  final _customerPhone = TextEditingController();

  late TabController _tabController;

  List<Map<String, dynamic>> _products = [];
  final Map<String, int> _cart = {};
  final Map<String, double> _discounts = {}; // product_id -> discount_percent

  List<Map<String, dynamic>> _salesHistory = [];
  List<Map<String, dynamic>> _orders = [];
  Map<String, dynamic> _settings = const {};
  bool _loadingSales = false;
  bool _loadingOrders = false;

  String _paymentMethod = 'cash';
  bool _loading = true;
  bool _saving = false;
  int _offlinePending = 0;
  String? _activeOrderId;

  String get _basePath => widget.serviceType == 'parking'
      ? '/partners/parking-management/${widget.parkingId}'
      : '/partners/service-convenience/${widget.serviceType}/${widget.parkingId}';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(() {
      if (_tabController.index == 1 && !_tabController.indexIsChanging) {
        _loadSalesHistory();
      }
      if (_tabController.index == 2 && !_tabController.indexIsChanging) {
        _loadOrders();
      }
    });
    _loadProducts();
    _loadSalesHistory();
    _loadOrders();
  }

  @override
  void dispose() {
    _search.dispose();
    _received.dispose();
    _cpfController.dispose();
    _customerName.dispose();
    _customerPhone.dispose();
    _tabController.dispose();
    super.dispose();
  }

  Future<String> _token() async {
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null) throw Exception('Sessão expirada.');
    return token;
  }

  Future<void> _loadProducts() async {
    try {
      final result = await _api.getAuthorized(
        '$_basePath/conveniences',
        await _token(),
      );
      final settings = await _api.getAuthorizedMap(
        '$_basePath/convenience-menu/settings',
        await _token(),
      );
      if (!mounted) return;
      setState(() {
        _products = result.whereType<Map<String, dynamic>>().toList();
        _settings = settings;
        _loading = false;
      });
      await _syncOfflineQueue();
    } catch (error) {
      if (mounted) setState(() => _loading = false);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Future<void> _syncOfflineQueue() async {
    final queue = await _offlineQueue.read();
    if (queue.isEmpty) return;
    final pending = <Map<String, dynamic>>[];
    for (final payload in queue) {
      try {
        await _api.postAuthorized(
          '$_basePath/convenience-orders',
          payload,
          await _token(),
        );
      } catch (_) {
        pending.add(payload);
      }
    }
    await _offlineQueue.replace(pending);
    if (mounted) setState(() => _offlinePending = pending.length);
  }

  Future<void> _loadSalesHistory() async {
    setState(() => _loadingSales = true);
    try {
      final result = await _api.getAuthorized(
        '$_basePath/convenience-sales?limit=50',
        await _token(),
      );
      if (!mounted) return;
      setState(() {
        _salesHistory = result.whereType<Map<String, dynamic>>().toList();
        _loadingSales = false;
      });
    } catch (error) {
      if (mounted) setState(() => _loadingSales = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao carregar histórico: $error')),
        );
      }
    }
  }

  Future<void> _loadOrders() async {
    setState(() => _loadingOrders = true);
    try {
      final result = await _api.getAuthorized(
        '$_basePath/convenience-orders',
        await _token(),
      );
      if (!mounted) return;
      setState(() {
        _orders = result.whereType<Map<String, dynamic>>().toList();
        _loadingOrders = false;
      });
    } catch (error) {
      if (mounted) setState(() => _loadingOrders = false);
    }
  }

  Future<void> _createOrder() async {
    if (_cart.isEmpty) return;
    setState(() => _saving = true);
    try {
      final payload = {
        'items': _cart.entries
            .map((entry) => {'product_id': entry.key, 'quantity': entry.value})
            .toList(),
        if (_customerName.text.trim().isNotEmpty)
          'customer_name': _customerName.text.trim(),
        if (_customerPhone.text.trim().isNotEmpty)
          'customer_phone': _customerPhone.text.trim(),
        if (_cpfController.text.trim().isNotEmpty)
          'customer_cpf': _cpfController.text.trim(),
      };
      await _api.postAuthorized(
        _activeOrderId == null
            ? '$_basePath/convenience-orders'
            : '$_basePath/convenience-orders/$_activeOrderId/items',
        payload,
        await _token(),
      );
      if (!mounted) return;
      setState(() {
        _cart.clear();
        _discounts.clear();
        _customerName.clear();
        _customerPhone.clear();
        _cpfController.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Comanda aberta com sucesso.')),
      );
      _loadOrders();
    } catch (error) {
      // A temporary network failure should not discard the customer's order.
      // It is queued locally and synchronized on the next successful load.
      if (error.toString().contains('SocketException') ||
          error.toString().contains('Failed host lookup') ||
          error.toString().contains('Network')) {
        await _offlineQueue.enqueue({
          'items': _cart.entries
              .map(
                (entry) => {'product_id': entry.key, 'quantity': entry.value},
              )
              .toList(),
          if (_customerName.text.trim().isNotEmpty)
            'customer_name': _customerName.text.trim(),
          if (_customerPhone.text.trim().isNotEmpty)
            'customer_phone': _customerPhone.text.trim(),
          if (_cpfController.text.trim().isNotEmpty)
            'customer_cpf': _cpfController.text.trim(),
        });
        if (mounted) {
          setState(() {
            _offlinePending += 1;
            _cart.clear();
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Sem conexão. Comanda salva na fila e será enviada quando a rede voltar.',
              ),
            ),
          );
        }
        return;
      }
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  List<Map<String, dynamic>> get _filteredProducts {
    final query = _search.text.trim().toLowerCase();
    if (query.isEmpty) return _products;
    return _products.where((item) {
      final name = '${item['name']} ${item['barcode'] ?? ''}'.toLowerCase();
      return name.contains(query);
    }).toList();
  }

  double get _total => _cart.entries.fold(0.0, (sum, entry) {
    final product = _products.firstWhere((item) => item['id'] == entry.key);
    final price = (product['price'] as num? ?? 0).toDouble();
    final discount = _discounts[entry.key] ?? 0.0;
    final itemTotal = (price * entry.value) * (1.0 - (discount / 100.0));
    return sum + itemTotal;
  });

  double get _rawTotal => _cart.entries.fold(0.0, (sum, entry) {
    final product = _products.firstWhere((item) => item['id'] == entry.key);
    final price = (product['price'] as num? ?? 0).toDouble();
    return sum + (price * entry.value);
  });

  double get _totalDiscount => _rawTotal - _total;

  Future<void> _setDiscount(String productId) async {
    final currentDiscount = _discounts[productId] ?? 0.0;
    final controller = TextEditingController(
      text: currentDiscount > 0 ? currentDiscount.toStringAsFixed(0) : '',
    );

    final newDiscount = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Aplicar Desconto'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Informe a porcentagem de desconto (0 a 100%):'),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Desconto (%)',
                suffixText: '%',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 0.0),
            child: const Text('Remover'),
          ),
          FilledButton(
            onPressed: () {
              final val = double.tryParse(controller.text.replaceAll(',', '.'));
              if (val != null && val >= 0 && val <= 100) {
                Navigator.pop(ctx, val);
              } else {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(
                    content: Text('Porcentagem inválida (0 a 100).'),
                  ),
                );
              }
            },
            child: const Text('Aplicar'),
          ),
        ],
      ),
    );

    if (newDiscount != null && mounted) {
      setState(() {
        if (newDiscount > 0) {
          _discounts[productId] = newDiscount;
        } else {
          _discounts.remove(productId);
        }
      });
    }
  }

  Future<void> _finishSale() async {
    if (_cart.isEmpty) return;
    final received = double.tryParse(_received.text.replaceAll(',', '.'));
    if (_paymentMethod == 'cash' && (received == null || received < _total)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Informe o valor recebido para calcular o troco.'),
        ),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final cpf = _cpfController.text.trim();
      final result = await _api.postAuthorized('$_basePath/convenience-sales', {
        'items': _cart.entries
            .map(
              (entry) => {
                'product_id': entry.key,
                'quantity': entry.value,
                'discount_percent': _discounts[entry.key] ?? 0.0,
              },
            )
            .toList(),
        'payment_method': _paymentMethod,
        if (received != null) 'cash_received': received,
        if (cpf.isNotEmpty) 'customer_cpf': cpf,
      }, await _token());
      if (!mounted) return;
      setState(() {
        _cart.clear();
        _discounts.clear();
        _received.clear();
        _cpfController.clear();
      });

      final totalPaid = (result['total_amount'] as num? ?? 0).toDouble();
      final changeVal = (result['change_amount'] as num? ?? 0).toDouble();
      final discountVal = (result['discount_total'] as num? ?? 0).toDouble();

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.check_circle, color: Colors.green),
              SizedBox(width: 8),
              Text('Venda registrada!'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Total: R\$ ${totalPaid.toStringAsFixed(2)}',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
              if (discountVal > 0)
                Text(
                  'Desconto aplicado: R\$ ${discountVal.toStringAsFixed(2)}',
                  style: const TextStyle(color: Colors.green),
                ),
              if (_paymentMethod == 'cash')
                Text('Troco: R\$ ${changeVal.toStringAsFixed(2)}'),
              if (cpf.isNotEmpty) Text('CPF no comprovante: $cpf'),
              const Divider(height: 20),
              const Text(
                'Comprovante não fiscal emitido com sucesso.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ),
          actions: [
            TextButton(
              // Pop the confirmation dialog only. Using the page context here
              // pops the POS route itself and leaves the operator on a blank
              // screen after a successful sale.
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('OK'),
            ),
          ],
        ),
      );

      if (_paymentMethod == 'pix' && mounted) {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Pix simulado'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Use este QR Code apenas para simulação local.'),
                const SizedBox(height: 12),
                QrImageView(
                  data:
                      'PARKHERE-MOCK-PIX-${result['id']}-${result['total_amount']}',
                  size: 220,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Fechar'),
              ),
            ],
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _cancelSale(Map<String, dynamic> sale) async {
    final saleId = sale['id'] as String;
    final reasonController = TextEditingController();
    final passwordController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancelar Venda'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Venda: #${saleId.substring(saleId.length > 6 ? saleId.length - 6 : 0)}',
              ),
              Text(
                'Valor: R\$ ${(sale['total_amount'] as num? ?? 0).toStringAsFixed(2)}',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonController,
                decoration: const InputDecoration(
                  labelText: 'Motivo do cancelamento *',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: passwordController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Senha do gestor (se necessário)',
                  helperText:
                      'Obrigatória caso o operador não tenha permissão.',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Voltar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () {
              if (reasonController.text.trim().isEmpty) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(
                    content: Text('Informe o motivo do cancelamento.'),
                  ),
                );
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: const Text('Confirmar Cancelamento'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      final token = await _token();
      final body = <String, dynamic>{
        'reason': reasonController.text.trim(),
        if (passwordController.text.trim().isNotEmpty)
          'manager_password': passwordController.text.trim(),
      };

      await _api.postAuthorized(
        '$_basePath/convenience-sales/$saleId/cancel',
        body,
        token,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Venda cancelada com sucesso! Estoque estornado.'),
        ),
      );
      _loadSalesHistory();
      _loadProducts(); // recarrega estoque atualizado
      _activeOrderId = null;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Erro ao cancelar venda: $e')));
      }
    }
  }

  Future<void> _findOpenOrderByCpf() async {
    final cpf = _cpfController.text.trim();
    if (cpf.isEmpty) return;
    try {
      final rows = await _api.getAuthorized(
        '$_basePath/convenience-orders?status=open&customer_cpf=${Uri.encodeQueryComponent(cpf)}',
        await _token(),
      );
      if (!mounted) return;
      final orders = rows.whereType<Map<String, dynamic>>().toList();
      if (orders.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Nenhuma comanda aberta encontrada para este CPF.'),
          ),
        );
        return;
      }
      setState(() {
        _activeOrderId = orders.first['id']?.toString();
        _customerName.text = orders.first['customer_name']?.toString() ?? '';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Comanda encontrada. Os próximos itens serão acrescentados nela.',
          ),
        ),
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Caixa · ${widget.parkingName}'
          '${_offlinePending > 0 ? ' · $_offlinePending pendente(s)' : ''}',
        ),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(icon: Icon(Icons.point_of_sale), text: 'Frente de Caixa'),
            Tab(icon: Icon(Icons.receipt_long), text: 'Últimas Vendas'),
            Tab(icon: Icon(Icons.table_restaurant), text: 'Comandas'),
          ],
        ),
      ),
      body: SafeArea(
        bottom: true,
        child: TabBarView(
          controller: _tabController,
          children: [
            _buildPosTab(),
            _buildSalesHistoryTab(),
            _buildOrdersTab(),
          ],
        ),
      ),
    );
  }

  Widget _buildPosTab() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final products = _filteredProducts;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        final catalog = _catalog(products);
        final cart = _cartPanel();
        return wide
            ? Row(
                children: [
                  Expanded(child: catalog),
                  SizedBox(width: 380, child: cart),
                ],
              )
            : Column(
                children: [
                  Expanded(child: catalog),
                  Flexible(child: cart),
                ],
              );
      },
    );
  }

  Widget _buildSalesHistoryTab() {
    if (_loadingSales) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_salesHistory.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.receipt_long_outlined,
              size: 64,
              color: Colors.grey,
            ),
            const SizedBox(height: 12),
            const Text('Nenhuma venda registrada recentemente.'),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _loadSalesHistory,
              icon: const Icon(Icons.refresh),
              label: const Text('Atualizar'),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadSalesHistory,
      child: ListView.separated(
        padding: const EdgeInsets.all(12),
        itemCount: _salesHistory.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final sale = _salesHistory[index];
          final isCancelled = sale['status'] == 'cancelled';
          final total = (sale['total_amount'] as num? ?? 0).toDouble();
          final discount = (sale['discount_total'] as num? ?? 0).toDouble();
          final items = (sale['items'] as List<dynamic>? ?? []);
          final cpf = sale['customer_cpf'] as String?;
          final saleId = sale['id'] as String? ?? '';
          final shortId = saleId.length > 6
              ? saleId.substring(saleId.length - 6)
              : saleId;
          final createdAt = sale['created_at'] != null
              ? DateTime.tryParse(sale['created_at'] as String)
              : null;
          final dateStr = createdAt != null
              ? '${createdAt.day.toString().padLeft(2, '0')}/${createdAt.month.toString().padLeft(2, '0')} ${createdAt.hour.toString().padLeft(2, '0')}:${createdAt.minute.toString().padLeft(2, '0')}'
              : '';

          return Card(
            elevation: 1,
            color: isCancelled ? Colors.grey.shade100 : null,
            child: ExpansionTile(
              leading: CircleAvatar(
                backgroundColor: isCancelled
                    ? Colors.red.shade100
                    : Colors.green.shade100,
                foregroundColor: isCancelled ? Colors.red : Colors.green,
                child: Icon(isCancelled ? Icons.cancel : Icons.check),
              ),
              title: Row(
                children: [
                  Text(
                    '#$shortId · R\$ ${total.toStringAsFixed(2)}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const Spacer(),
                  Chip(
                    label: Text(
                      isCancelled ? 'CANCELADA' : 'CONCLUÍDA',
                      style: TextStyle(
                        fontSize: 10,
                        color: isCancelled ? Colors.red : Colors.green,
                      ),
                    ),
                    padding: EdgeInsets.zero,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    backgroundColor: isCancelled
                        ? Colors.red.shade50
                        : Colors.green.shade50,
                  ),
                ],
              ),
              subtitle: Text(
                '$dateStr · ${_paymentLabel(sale['payment_method'] as String? ?? '')}'
                '${cpf != null && cpf.isNotEmpty ? ' · CPF: $cpf' : ''}',
                style: const TextStyle(fontSize: 12),
              ),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Divider(),
                      const Text(
                        'Itens da venda:',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 4),
                      for (final item in items)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: [
                              Text(
                                '${item['quantity']}x ${item['product_name'] ?? 'Produto'}',
                              ),
                              const Spacer(),
                              Text(
                                'R\$ ${(item['total_price'] as num? ?? 0).toStringAsFixed(2)}',
                              ),
                            ],
                          ),
                        ),
                      if (discount > 0) ...[
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            const Text(
                              'Desconto concedido:',
                              style: TextStyle(color: Colors.green),
                            ),
                            const Spacer(),
                            Text(
                              '- R\$ ${discount.toStringAsFixed(2)}',
                              style: const TextStyle(color: Colors.green),
                            ),
                          ],
                        ),
                      ],
                      if (isCancelled && sale['cancel_reason'] != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Motivo do cancelamento: ${sale['cancel_reason']}',
                          style: const TextStyle(
                            color: Colors.red,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ],
                      if (!isCancelled) ...[
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerRight,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.red,
                            ),
                            onPressed: () => _cancelSale(sale),
                            icon: const Icon(Icons.cancel_outlined, size: 18),
                            label: const Text('Cancelar Venda'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildOrdersTab() {
    if (_loadingOrders) return const Center(child: CircularProgressIndicator());
    if (_orders.isEmpty) {
      return const Center(child: Text('Nenhuma comanda registrada.'));
    }
    return RefreshIndicator(
      onRefresh: _loadOrders,
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: _orders.length,
        itemBuilder: (context, index) {
          final order = _orders[index];
          final status = order['status'] as String? ?? 'open';
          final total = (order['total_amount'] as num? ?? 0).toDouble();
          final name = (order['customer_name'] as String?)?.trim();
          return Card(
            child: ListTile(
              leading: Icon(
                status == 'paid' ? Icons.check_circle : Icons.table_restaurant,
                color: status == 'paid' ? Colors.green : Colors.orange,
              ),
              title: Text(
                name?.isNotEmpty == true ? name! : 'Comanda sem cliente',
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${status == 'paid'
                        ? 'Paga'
                        : status == 'closed'
                        ? 'Fechada — aguardando pagamento'
                        : 'Aberta'} · R\$ ${total.toStringAsFixed(2)}',
                  ),
                  if (status == 'open' &&
                      _settings['cover_charge_enabled'] == true)
                    const Text(
                      'Couvert disponível no fechamento',
                      style: TextStyle(fontSize: 11),
                    ),
                  if (status == 'open' &&
                      _settings['waiter_service_enabled'] == true)
                    Text(
                      'Taxa de serviço disponível (${(_settings['waiter_service_percent'] as num? ?? 10).toStringAsFixed(0)}%)',
                      style: const TextStyle(fontSize: 11),
                    ),
                ],
              ),
              trailing: Wrap(
                spacing: 4,
                children: [
                  if (status == 'open')
                    TextButton(
                      onPressed: () => _closeOrder(order),
                      child: const Text('Fechar comanda'),
                    ),
                  if (status == 'closed')
                    TextButton(
                      onPressed: () => _payOrder(order),
                      child: const Text('Pagar'),
                    ),
                  if (status == 'open' &&
                      (order['customer_phone'] as String?)?.isNotEmpty == true)
                    IconButton(
                      tooltip: 'Enviar comanda via WhatsApp',
                      onPressed: () => _sendOrderWhatsapp(order),
                      icon: const Icon(Icons.share_outlined),
                    ),
                  IconButton(
                    tooltip: 'Ver detalhes',
                    onPressed: () => _showOrderDetails(order),
                    icon: const Icon(Icons.visibility_outlined),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _closeOrder(Map<String, dynamic> order) async {
    try {
      await _api.postAuthorized(
        '$_basePath/convenience-orders/${order['id']}/close',
        const {},
        await _token(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Comanda fechada. Não é possível adicionar novos itens.',
          ),
        ),
      );
      _loadOrders();
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _sendOrderWhatsapp(Map<String, dynamic> order) async {
    try {
      final result = await _api.postAuthorized(
        '$_basePath/convenience-orders/${order['id']}/whatsapp-link',
        const {},
        await _token(),
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Comanda enviada'),
          content: SelectableText(
            result['message'] as String? ?? 'Link gerado para o cliente.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _showOrderDetails(Map<String, dynamic> order) async {
    final items = (order['items'] as List<dynamic>? ?? const []);
    await showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(order['customer_name'] as String? ?? 'Comanda sem cliente'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final item in items)
                Text(
                  '${item['quantity']}x ${item['product_name'] ?? 'Produto'} — R\$ ${(item['total_price'] as num? ?? 0).toStringAsFixed(2)}',
                ),
              const Divider(),
              Text(
                'Subtotal: R\$ ${(order['subtotal'] as num? ?? 0).toStringAsFixed(2)}',
              ),
              if ((order['cover_amount'] as num? ?? 0) > 0)
                Text(
                  'Couvert: R\$ ${(order['cover_amount'] as num).toStringAsFixed(2)}',
                ),
              if ((order['waiter_service_amount'] as num? ?? 0) > 0)
                Text(
                  'Taxa de serviço: R\$ ${(order['waiter_service_amount'] as num).toStringAsFixed(2)}',
                ),
              if ((order['tip_amount'] as num? ?? 0) > 0)
                Text(
                  'Gorjeta: R\$ ${(order['tip_amount'] as num).toStringAsFixed(2)}',
                ),
              const SizedBox(height: 8),
              Text(
                'Total: R\$ ${(order['total_amount'] as num? ?? 0).toStringAsFixed(2)}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  Future<void> _payOrder(Map<String, dynamic> order) async {
    final received = TextEditingController();
    var method = 'cash';
    var includeCover = _settings['cover_charge_required'] == true;
    var includeWaiter = _settings['waiter_service_required'] == true;
    var tipAmount = 0.0;
    var includeTip = false;
    var foodRating = 0;
    var serviceRating = 0;
    var spaceRating = 0;
    final waiterPercent = (_settings['waiter_service_percent'] as num? ?? 10)
        .toDouble();
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Pagar comanda'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: method,
                items: const [
                  DropdownMenuItem(value: 'cash', child: Text('Dinheiro')),
                  DropdownMenuItem(value: 'pix', child: Text('Pix')),
                  DropdownMenuItem(
                    value: 'credit_card',
                    child: Text('Cartão de crédito'),
                  ),
                  DropdownMenuItem(
                    value: 'debit_card',
                    child: Text('Cartão de débito'),
                  ),
                ],
                onChanged: (value) => setState(() => method = value ?? 'cash'),
              ),
              if (method == 'cash')
                TextField(
                  controller: received,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Valor recebido',
                  ),
                ),
              if (_settings['cover_charge_enabled'] == true)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Couvert R\$ ${(_settings['cover_charge'] as num? ?? 0).toStringAsFixed(2)}',
                  ),
                  value: includeCover,
                  onChanged: _settings['cover_charge_required'] == true
                      ? null
                      : (value) => setState(() => includeCover = value),
                ),
              if (_settings['waiter_service_enabled'] == true)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Taxa de serviço (${waiterPercent.toStringAsFixed(0)}%)',
                  ),
                  value: includeWaiter,
                  onChanged: _settings['waiter_service_required'] == true
                      ? null
                      : (value) => setState(() => includeWaiter = value),
                ),
              if (_settings['tips_enabled'] == true) ...[
                const Divider(),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Adicionar gorjeta'),
                  subtitle: const Text(
                    'Escolha o valor e avalie a experiência.',
                  ),
                  value: includeTip,
                  onChanged: (value) => setState(() => includeTip = value),
                ),
                if (includeTip)
                  TextField(
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Valor da gorjeta',
                    ),
                    onChanged: (value) => tipAmount =
                        double.tryParse(value.replaceAll(',', '.')) ?? 0,
                  ),
                if (includeTip)
                  _ratingRow(
                    'Comida',
                    (value) => setState(() => foodRating = value),
                    foodRating,
                  ),
                if (includeTip)
                  _ratingRow(
                    'Atendimento',
                    (value) => setState(() => serviceRating = value),
                    serviceRating,
                  ),
                if (includeTip)
                  _ratingRow(
                    'Espaço',
                    (value) => setState(() => spaceRating = value),
                    spaceRating,
                  ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                tipAmount = includeTip ? tipAmount : 0;
                Navigator.pop(dialogContext, {
                  'method': method,
                  'received': received.text,
                  'include_cover': includeCover,
                  'include_waiter': includeWaiter,
                  'tip_amount': tipAmount,
                  'tip_food': 0,
                  'tip_service': includeTip ? tipAmount : 0,
                  'tip_food_rating': foodRating,
                  'tip_service_rating': serviceRating,
                  'tip_space_rating': spaceRating,
                });
              },
              child: const Text('Confirmar'),
            ),
          ],
        ),
      ),
    );
    received.dispose();
    if (result == null || !mounted) return;
    try {
      final body = <String, dynamic>{'payment_method': result['method']};
      body['include_cover'] = result['include_cover'] == true;
      body['include_waiter_service'] = result['include_waiter'] == true;
      body['tip_amount'] = result['tip_amount'] ?? 0;
      body['tip_food_amount'] = result['tip_food'] ?? 0;
      body['tip_service_amount'] = result['tip_service'] ?? 0;
      if ((result['tip_food_rating'] as int? ?? 0) > 0) {
        body['tip_food_rating'] = result['tip_food_rating'];
      }
      if ((result['tip_service_rating'] as int? ?? 0) > 0) {
        body['tip_service_rating'] = result['tip_service_rating'];
      }
      if ((result['tip_space_rating'] as int? ?? 0) > 0) {
        body['tip_space_rating'] = result['tip_space_rating'];
      }
      if (result['method'] == 'cash') {
        body['cash_received'] = double.tryParse(
          (result['received'] as String).replaceAll(',', '.'),
        );
      }
      final paid = await _api.postAuthorized(
        '$_basePath/convenience-orders/${order['id']}/pay',
        body,
        await _token(),
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Comanda paga'),
          content: Text(
            'Total: R\$ ${(paid['total_amount'] as num? ?? 0).toStringAsFixed(2)}\nTroco: R\$ ${(paid['change_amount'] as num? ?? 0).toStringAsFixed(2)}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      _loadOrders();
      _loadProducts();
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Widget _ratingRow(String label, ValueChanged<int> onChanged, int value) =>
      Row(
        children: [
          SizedBox(width: 90, child: Text(label)),
          for (var i = 1; i <= 5; i++)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Gorjeta: avalie $label com $i estrelas',
              icon: Icon(
                i <= value ? Icons.star : Icons.star_border,
                color: Colors.amber,
              ),
              onPressed: () => onChanged(i),
            ),
        ],
      );

  Widget _catalog(List<Map<String, dynamic>> products) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Buscar por nome ou código de barras',
            prefixIcon: Icon(Icons.search),
            border: OutlineInputBorder(),
          ),
        ),
      ),
      Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: OutlinedButton.icon(
            onPressed: () async {
              final barcode = await Navigator.push<String>(
                context,
                MaterialPageRoute(builder: (_) => const BarcodeScannerPage()),
              );
              if (barcode == null || !mounted) return;
              setState(() {
                _search.text = barcode;
              });
            },
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('Ler com câmera'),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Expanded(
        child: Builder(
          builder: (context) {
            final grouped = <String, List<Map<String, dynamic>>>{};
            for (final product in products) {
              final category = (product['category'] as String?)?.trim();
              grouped
                  .putIfAbsent(
                    category == null || category.isEmpty
                        ? 'Sem categoria'
                        : category,
                    () => <Map<String, dynamic>>[],
                  )
                  .add(product);
            }
            final children = <Widget>[];
            for (final entry in grouped.entries) {
              children.add(
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                  child: Text(
                    entry.key,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              );
              for (final product in entry.value) {
                children.add(_productTile(product));
              }
            }
            return ListView(children: children);
          },
        ),
      ),
    ],
  );

  Widget _productTile(Map<String, dynamic> product) {
    final id = product['id'] as String;
    final quantity = _cart[id] ?? 0;
    final discount = _discounts[id] ?? 0.0;
    final price = (product['price'] as num? ?? 0).toDouble();

    return ListTile(
      title: Text(product['name'] as String? ?? ''),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${product['barcode'] ?? 'Sem código'} · R\$ ${price.toStringAsFixed(2)}',
          ),
          if (quantity > 0 && discount > 0)
            Text(
              'Desconto: ${discount.toStringAsFixed(0)}% (R\$ ${(price * (1 - discount / 100)).toStringAsFixed(2)} un)',
              style: const TextStyle(color: Colors.green, fontSize: 12),
            ),
        ],
      ),
      trailing: quantity == 0
          ? IconButton(
              icon: const Icon(Icons.add_shopping_cart),
              onPressed: () => setState(() => _cart[id] = 1),
            )
          : Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  icon: const Icon(Icons.percent, size: 20),
                  tooltip: 'Aplicar desconto',
                  color: discount > 0 ? Colors.green : null,
                  onPressed: () => _setDiscount(id),
                ),
                IconButton(
                  icon: const Icon(Icons.remove),
                  onPressed: () => setState(() {
                    if (quantity == 1) {
                      _cart.remove(id);
                      _discounts.remove(id);
                    } else {
                      _cart[id] = quantity - 1;
                    }
                  }),
                ),
                Text(
                  '$quantity',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                IconButton(
                  icon: const Icon(Icons.add),
                  onPressed: () => setState(() => _cart[id] = quantity + 1),
                ),
              ],
            ),
    );
  }

  Widget _cartPanel() => Card(
    margin: const EdgeInsets.all(12),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: SingleChildScrollView(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Text(
                  'Venda atual',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                if (_cart.isNotEmpty)
                  TextButton(
                    onPressed: () => setState(() {
                      _cart.clear();
                      _discounts.clear();
                    }),
                    child: const Text(
                      'Limpar',
                      style: TextStyle(color: Colors.red),
                    ),
                  ),
              ],
            ),
            Text(
              'Total: R\$ ${_total.toStringAsFixed(2)}',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
                color: Colors.blue.shade900,
              ),
            ),
            if (_totalDiscount > 0)
              Text(
                'Desconto: - R\$ ${_totalDiscount.toStringAsFixed(2)}',
                style: const TextStyle(
                  color: Colors.green,
                  fontWeight: FontWeight.w600,
                ),
              ),
            const SizedBox(height: 8),
            TextField(
              controller: _cpfController,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'CPF do Cliente (opcional)',
                prefixIcon: Icon(Icons.badge_outlined),
                suffixIcon: IconButton(
                  onPressed: _findOpenOrderByCpf,
                  tooltip: 'Buscar comanda aberta',
                  icon: Icon(Icons.search),
                ),
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _customerName,
              decoration: const InputDecoration(
                labelText: 'Nome do cliente (comanda opcional)',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            CountryPhoneField(
              controller: _customerPhone,
              labelText: 'Telefone do cliente (opcional)',
              isDense: true,
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _paymentMethod,
              decoration: const InputDecoration(
                labelText: 'Pagamento',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('Dinheiro')),
                DropdownMenuItem(value: 'pix', child: Text('Pix')),
                DropdownMenuItem(
                  value: 'credit_card',
                  child: Text('Cartão de crédito'),
                ),
                DropdownMenuItem(
                  value: 'debit_card',
                  child: Text('Cartão de débito'),
                ),
              ],
              onChanged: (value) =>
                  setState(() => _paymentMethod = value ?? 'cash'),
            ),
            if (_paymentMethod == 'cash') ...[
              const SizedBox(height: 8),
              TextField(
                controller: _received,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Valor recebido',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
              if (double.tryParse(_received.text.replaceAll(',', '.')) !=
                      null &&
                  double.tryParse(_received.text.replaceAll(',', '.'))! >=
                      _total)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Troco: R\$ ${(double.parse(_received.text.replaceAll(',', '.')) - _total).toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Colors.green,
                      ),
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: (_saving || _cart.isEmpty) ? null : _createOrder,
              icon: const Icon(Icons.table_restaurant),
              label: const Text('Abrir comanda'),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: (_saving || _cart.isEmpty) ? null : _finishSale,
              icon: const Icon(Icons.point_of_sale),
              label: Text(
                _saving
                    ? 'Registrando...'
                    : 'Finalizar venda (R\$ ${_total.toStringAsFixed(2)})',
              ),
            ),
            if (_orders.any((order) => order['status'] == 'closed')) ...[
              const SizedBox(height: 16),
              const Divider(),
              const Text(
                'Comandas fechadas · aguardando pagamento',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              for (final order in _orders.where(
                (order) => order['status'] == 'closed',
              ))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(
                    (order['customer_name'] as String?)?.trim().isNotEmpty ==
                            true
                        ? order['customer_name'] as String
                        : 'Comanda sem cliente',
                  ),
                  subtitle: Text(
                    'R\$ ${(order['total_amount'] as num? ?? 0).toStringAsFixed(2)}',
                  ),
                  trailing: TextButton(
                    onPressed: () => _payOrder(order),
                    child: const Text('Pagar'),
                  ),
                ),
            ],
          ],
        ),
      ),
    ),
  );

  String _paymentLabel(String method) {
    return switch (method) {
      'cash' => 'Dinheiro',
      'pix' => 'Pix',
      'credit_card' => 'Cartão de Crédito',
      'debit_card' => 'Cartão de Débito',
      _ => method,
    };
  }
}
