import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../../auth/providers/auth_provider.dart';

/// Partner-side affiliate management, distinct from the affiliate workspace
/// and from guide operational screens.
class PartnerAffiliatesPage extends ConsumerStatefulWidget {
  const PartnerAffiliatesPage({super.key});
  @override
  ConsumerState<PartnerAffiliatesPage> createState() =>
      _PartnerAffiliatesPageState();
}

class _PartnerAffiliatesPageState extends ConsumerState<PartnerAffiliatesPage>
    with SingleTickerProviderStateMixin {
  final _api = ApiService();
  late final TabController _tabs = TabController(length: 2, vsync: this);
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _items = const [];
  Map<String, dynamic> _summary = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _api.getAuthorizedMap('/partners/affiliates', token);
      if (!mounted) return;
      setState(() {
        _items = (data['items'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _summary = Map<String, dynamic>.from(data['summary'] as Map? ?? {});
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Não foi possível carregar os afiliados.';
          _loading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Color _statusColor(String status) => switch (status) {
    'approved' => const Color(0xff15803d),
    'pending' => const Color(0xffb45309),
    _ => const Color(0xff64748b),
  };
  String _statusLabel(String status) => switch (status) {
    'approved' => 'Aprovado',
    'pending' => 'Pendente',
    'rejected' => 'Recusado',
    _ => status,
  };

  Widget _metric(String label, String value, IconData icon, Color color) =>
      Card(
        elevation: 0,
        color: color.withValues(alpha: .09),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: .16),
                foregroundColor: color,
                child: Icon(icon),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: const TextStyle(fontSize: 12)),
                    Text(
                      value,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );

  Widget _header() {
    final payable = ((_summary['commission_to_pay'] as num?) ?? 0).toDouble();
    final money = 'R\$ ${payable.toStringAsFixed(2).replaceAll('.', ',')}';
    final cards = [
      _metric(
        'Afiliados',
        '${_summary['total_affiliates'] ?? 0}',
        Icons.people_alt_outlined,
        Colors.blue,
      ),
      _metric(
        'Vínculos aprovados',
        '${_summary['approved'] ?? 0}',
        Icons.verified_outlined,
        Colors.green,
      ),
      _metric(
        'Reservas convertidas',
        '${_summary['converted_reservations'] ?? 0}',
        Icons.event_available,
        Colors.indigo,
      ),
      _metric(
        'Comissões a pagar',
        money,
        Icons.payments_outlined,
        Colors.orange,
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Afiliados e indicações',
          style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          'Acompanhe quem divulga seus serviços e quais indicações viraram reservas.',
          style: TextStyle(color: Colors.blueGrey.shade700),
        ),
        const SizedBox(height: 18),
        LayoutBuilder(
          builder: (context, constraints) => constraints.maxWidth < 720
              ? GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  childAspectRatio: 2.8,
                  children: cards,
                )
              : Row(
                  children: cards
                      .map(
                        (c) => Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: c,
                          ),
                        ),
                      )
                      .toList(),
                ),
        ),
        const SizedBox(height: 18),
        Card(
          elevation: 0,
          child: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabs: const [
              Tab(text: 'Afiliados'),
              Tab(text: 'Solicitações'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _affiliateTable() {
    final active = _items
        .where((item) => item['status'] == 'approved')
        .toList();
    if (active.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Text(
            'Nenhum afiliado ou indicação vinculada a este parceiro.',
          ),
        ),
      );
    }
    return Card(
      elevation: 0,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columns: const [
            DataColumn(label: Text('Afiliado')),
            DataColumn(label: Text('Serviço')),
            DataColumn(label: Text('Comissão')),
            DataColumn(label: Text('Reservas')),
            DataColumn(label: Text('Status')),
          ],
          rows: active.map((item) {
            final status = item['status']?.toString() ?? '';
            final type = item['commission_type'] == 'fixed' ? 'fixa' : '%';
            return DataRow(
              cells: [
                DataCell(
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item['affiliate_name']?.toString() ?? '—',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        item['affiliate_code']?.toString() ?? 'Sem código',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ],
                  ),
                ),
                DataCell(Text(item['service_name']?.toString() ?? '—')),
                DataCell(Text('${item['commission_value'] ?? 0} $type')),
                DataCell(
                  Text(item['converted_reservations']?.toString() ?? '0'),
                ),
                DataCell(
                  Chip(
                    label: Text(_statusLabel(status)),
                    labelStyle: TextStyle(
                      color: _statusColor(status),
                      fontSize: 12,
                    ),
                    backgroundColor: _statusColor(
                      status,
                    ).withValues(alpha: .10),
                  ),
                ),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _requests() {
    final pending = _items
        .where((item) => item['status'] == 'pending')
        .toList();
    if (pending.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Text('Não há novas solicitações de afiliação.'),
        ),
      );
    }
    return Column(
      children: pending.map((item) {
        return Card(
          child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person_outline)),
            title: Text(item['affiliate_name']?.toString() ?? 'Afiliado'),
            subtitle: Text(
              '${item['affiliate_email'] ?? ''}\n${item['service_name'] ?? ''}',
            ),
            isThreeLine: true,
            trailing: FilledButton(
              onPressed: () => _approve(item),
              child: const Text('Aceitar'),
            ),
          ),
        );
      }).toList(),
    );
  }

  Future<void> _approve(Map<String, dynamic> item) async {
    final value = TextEditingController(text: '1');
    var type = 'percentage';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Aceitar afiliado'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: type,
                items: const [
                  DropdownMenuItem(
                    value: 'percentage',
                    child: Text('Percentual (%)'),
                  ),
                  DropdownMenuItem(
                    value: 'fixed',
                    child: Text('Valor fixo (R\$)'),
                  ),
                ],
                onChanged: (value) =>
                    setDialogState(() => type = value ?? type),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: value,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Comissão',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Aceitar'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    final token = ref.read(authProvider).accessToken;
    final amount = double.tryParse(value.text.replaceAll(',', '.'));
    if (token == null || amount == null || amount < 0) return;
    await _api.postAuthorized('/partners/affiliates/${item['id']}/approve', {
      'commission_type': type,
      'commission_value': amount,
    }, token);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null) {
      body = Center(
        child: TextButton(onPressed: _load, child: Text(_error!)),
      );
    } else {
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            _header(),
            const SizedBox(height: 20),
            SizedBox(
              height: 460,
              child: TabBarView(
                controller: _tabs,
                children: [_affiliateTable(), _requests()],
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Afiliados e indicações'),
        actions: [
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: body,
    );
  }
}
