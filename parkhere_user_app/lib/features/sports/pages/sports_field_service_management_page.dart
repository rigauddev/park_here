import 'package:flutter/material.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';

/// Gestão do módulo esportivo por unidade. A unidade (matriz ou filial)
/// possui regras próprias, enquanto os campos são ofertas editáveis.
class SportsFieldServiceManagementPage extends StatefulWidget {
  final String unitId;
  final String unitName;
  const SportsFieldServiceManagementPage({
    super.key,
    required this.unitId,
    required this.unitName,
  });

  @override
  State<SportsFieldServiceManagementPage> createState() =>
      _SportsFieldServiceManagementPageState();
}

class _SportsFieldServiceManagementPageState
    extends State<SportsFieldServiceManagementPage> {
  final _api = ApiService();
  List<Map<String, dynamic>> _fields = [];
  List<Map<String, dynamic>> _extras = [];
  bool _loading = true;
  bool _allowSplit = true;
  String _approval = 'recurring';
  int _minDurationMinutes = 60;
  int _timeIncrementMinutes = 10;
  bool _onlinePayment = true;
  final Set<String> _paymentMethods = {
    'pix',
    'credit_card',
    'debit_card',
    'cash',
  };

  Future<String> _token() async {
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null) throw Exception('Sessão expirada.');
    return token;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final token = await _token();
      final fields = await _api.getAuthorized(
        '/sports/units/${widget.unitId}/fields',
        token,
      );
      final extras = await _api.getAuthorized(
        '/sports/units/${widget.unitId}/extras',
        token,
      );
      Map<String, dynamic>? settings;
      try {
        settings = await _api.getMapAuthorized(
          '/sports/units/${widget.unitId}/settings',
          token,
        );
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _fields = fields.whereType<Map<String, dynamic>>().toList();
        _extras = extras.whereType<Map<String, dynamic>>().toList();
        _approval = '${settings?['approval_mode'] ?? _approval}';
        _allowSplit = settings?['allow_split_payment'] as bool? ?? _allowSplit;
        _minDurationMinutes =
            (settings?['min_duration_minutes'] as num?)?.toInt() ?? 60;
        _timeIncrementMinutes =
            (settings?['time_increment_minutes'] as num?)?.toInt() ?? 10;
        _onlinePayment = settings?['online_payment_enabled'] as bool? ?? true;
        _paymentMethods
          ..clear()
          ..addAll(
            (settings?['payment_methods'] as List? ?? const []).map(
              (item) => '$item',
            ),
          );
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _editExtra([Map<String, dynamic>? current]) async {
    final name = TextEditingController(text: '${current?['name'] ?? ''}');
    final description = TextEditingController(
      text: '${current?['description'] ?? ''}',
    );
    final price = TextEditingController(text: '${current?['price'] ?? 0}');
    var mode = '${current?['pricing_mode'] ?? 'fixed'}';
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text(
            current == null
                ? 'Novo serviço opcional'
                : 'Editar serviço opcional',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Nome *'),
                ),
                TextField(
                  controller: description,
                  decoration: const InputDecoration(labelText: 'Descrição'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: mode,
                  decoration: const InputDecoration(labelText: 'Cobrança'),
                  items: const [
                    DropdownMenuItem(
                      value: 'fixed',
                      child: Text('Valor fixo por reserva'),
                    ),
                    DropdownMenuItem(
                      value: 'hourly',
                      child: Text('Valor por hora'),
                    ),
                  ],
                  onChanged: (v) => setDialog(() => mode = v ?? mode),
                ),
                TextField(
                  controller: price,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Valor'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () async {
                if (name.text.trim().length < 2) return;
                final payload = {
                  'name': name.text.trim(),
                  'description': description.text.trim().isEmpty
                      ? null
                      : description.text.trim(),
                  'pricing_mode': mode,
                  'price':
                      double.tryParse(price.text.replaceAll(',', '.')) ?? 0,
                  'is_active': true,
                };
                try {
                  final token = await _token();
                  if (current == null) {
                    await _api.postAuthorized(
                      '/sports/units/${widget.unitId}/extras',
                      payload,
                      token,
                    );
                  } else {
                    await _api.putAuthorized(
                      '/sports/units/${widget.unitId}/extras/${current['id']}',
                      payload,
                      token,
                    );
                  }
                  if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                } catch (error) {
                  if (dialogContext.mounted)
                    Navigator.pop(dialogContext, false);
                  if (mounted)
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text('$error')));
                }
              },
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    description.dispose();
    price.dispose();
    if (saved == true) _load();
  }

  Future<void> _saveSettings() async {
    try {
      await _api.putAuthorized('/sports/units/${widget.unitId}/settings', {
        'approval_mode': _approval,
        'allow_split_payment': _allowSplit,
        'checkin_mode': 'checkin_checkout',
        'min_duration_minutes': _minDurationMinutes,
        'time_increment_minutes': _timeIncrementMinutes,
        'payment_methods': _paymentMethods.toList(),
        'online_payment_enabled': _onlinePayment,
      }, await _token());
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Configurações salvas.')));
      }
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _edit([Map<String, dynamic>? current]) async {
    final name = TextEditingController(text: '${current?['name'] ?? ''}');
    final description = TextEditingController(
      text: '${current?['description'] ?? ''}',
    );
    final capacity = TextEditingController(
      text: '${current?['capacity'] ?? 10}',
    );
    final price = TextEditingController(
      text: '${current?['price_per_hour'] ?? 0}',
    );
    final quantity = TextEditingController(
      text: '${current?['quantity'] ?? 1}',
    );
    var type = '${current?['field_type'] ?? 'society'}';
    var blocked = current?['is_blocked'] == true;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text(
            current == null ? 'Novo campo ou quadra' : 'Editar campo',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Nome *'),
                ),
                TextField(
                  controller: description,
                  decoration: const InputDecoration(labelText: 'Descrição'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'Categoria'),
                  items:
                      const [
                            'society',
                            'futsal',
                            'volleyball',
                            'basketball',
                            'tennis',
                          ]
                          .map(
                            (value) => DropdownMenuItem(
                              value: value,
                              child: Text(value),
                            ),
                          )
                          .toList(),
                  onChanged: (value) => setDialog(() => type = value ?? type),
                ),
                TextField(
                  controller: capacity,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Capacidade'),
                ),
                TextField(
                  controller: price,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Preço por hora',
                  ),
                ),
                TextField(
                  controller: quantity,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Quantidade de campos/quadras',
                  ),
                ),
                SwitchListTile(
                  value: blocked,
                  onChanged: (value) => setDialog(() => blocked = value),
                  title: const Text('Bloquear para novas reservas'),
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () async {
                if (name.text.trim().length < 2) return;
                final payload = {
                  'name': name.text.trim(),
                  'description': description.text.trim().isEmpty
                      ? null
                      : description.text.trim(),
                  'field_type': type,
                  'capacity': int.tryParse(capacity.text) ?? 10,
                  'price_per_hour':
                      double.tryParse(price.text.replaceAll(',', '.')) ?? 0,
                  'quantity': int.tryParse(quantity.text) ?? 1,
                  'is_active': true,
                  'is_blocked': blocked,
                };
                try {
                  final token = await _token();
                  if (current == null) {
                    await _api.postAuthorized(
                      '/sports/units/${widget.unitId}/fields',
                      payload,
                      token,
                    );
                  } else {
                    await _api.putAuthorized(
                      '/sports/units/${widget.unitId}/fields/${current['id']}',
                      payload,
                      token,
                    );
                  }
                  if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                } catch (error) {
                  if (dialogContext.mounted)
                    Navigator.pop(dialogContext, false);
                  if (mounted)
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text('$error')));
                }
              },
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    description.dispose();
    capacity.dispose();
    price.dispose();
    quantity.dispose();
    if (saved == true) _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Configuração · ${widget.unitName}')),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Regras do módulo',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        DropdownButtonFormField<String>(
                          initialValue: _approval,
                          decoration: const InputDecoration(
                            labelText: 'Aprovação de reservas',
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'none',
                              child: Text('Avulsas e recorrentes automáticas'),
                            ),
                            DropdownMenuItem(
                              value: 'recurring',
                              child: Text(
                                'Somente recorrentes exigem aprovação',
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'all',
                              child: Text('Todas exigem aprovação'),
                            ),
                          ],
                          onChanged: (value) =>
                              setState(() => _approval = value ?? _approval),
                        ),
                        SwitchListTile(
                          value: _allowSplit,
                          onChanged: (value) =>
                              setState(() => _allowSplit = value),
                          title: const Text(
                            'Permitir divisão do pagamento entre participantes',
                          ),
                          contentPadding: EdgeInsets.zero,
                        ),
                        const Divider(),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Duração da reserva',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        DropdownButtonFormField<int>(
                          initialValue: _minDurationMinutes,
                          decoration: const InputDecoration(
                            labelText: 'Tempo mínimo',
                          ),
                          items: const [60, 90, 120, 180]
                              .map(
                                (value) => DropdownMenuItem(
                                  value: value,
                                  child: Text('$value minutos'),
                                ),
                              )
                              .toList(),
                          onChanged: (value) =>
                              setState(() => _minDurationMinutes = value ?? 60),
                        ),
                        DropdownButtonFormField<int>(
                          initialValue: _timeIncrementMinutes,
                          decoration: const InputDecoration(
                            labelText: 'Incremento permitido',
                          ),
                          items: const [5, 10, 15, 30, 60]
                              .map(
                                (value) => DropdownMenuItem(
                                  value: value,
                                  child: Text('A cada $value minutos'),
                                ),
                              )
                              .toList(),
                          onChanged: (value) => setState(
                            () => _timeIncrementMinutes = value ?? 10,
                          ),
                        ),
                        const Divider(),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Configurações de pagamento',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        SwitchListTile(
                          value: _onlinePayment,
                          onChanged: (value) =>
                              setState(() => _onlinePayment = value),
                          title: const Text('Permitir pagamento online'),
                          contentPadding: EdgeInsets.zero,
                        ),
                        ...const <String, String>{
                          'pix': 'PIX',
                          'credit_card': 'Cartão de crédito',
                          'debit_card': 'Cartão de débito',
                          'cash': 'Presencial / dinheiro',
                        }.entries.map(
                          (entry) => CheckboxListTile(
                            value: _paymentMethods.contains(entry.key),
                            onChanged: (value) => setState(() {
                              if (value == true) {
                                _paymentMethods.add(entry.key);
                              } else if (_paymentMethods.length > 1) {
                                _paymentMethods.remove(entry.key);
                              }
                            }),
                            title: Text(entry.value),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: FilledButton(
                            onPressed: _saveSettings,
                            child: const Text('Salvar regras'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Campos e quadras',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    FilledButton.icon(
                      onPressed: () => _edit(),
                      icon: const Icon(Icons.add),
                      label: const Text('Novo campo'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_fields.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Nenhum campo cadastrado.'),
                    ),
                  ),
                ..._fields.map(
                  (field) => Card(
                    child: ListTile(
                      leading: Icon(
                        field['is_blocked'] == true
                            ? Icons.block
                            : Icons.sports_soccer,
                        color: field['is_blocked'] == true
                            ? Colors.red
                            : Colors.green,
                      ),
                      title: Text('${field['name']}'),
                      subtitle: Text(
                        '${field['field_type']} · ${field['capacity']} jogadores · R\$ ${field['price_per_hour']} / hora',
                      ),
                      trailing: IconButton(
                        onPressed: () => _edit(field),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Serviços opcionais',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    FilledButton.icon(
                      onPressed: () => _editExtra(),
                      icon: const Icon(Icons.add),
                      label: const Text('Adicionar'),
                    ),
                  ],
                ),
                const Text(
                  'Itens como área gourmet e churrasqueira podem ser adicionados à reserva e cobrados por hora ou por valor fixo.',
                ),
                const SizedBox(height: 8),
                if (_extras.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Nenhum serviço opcional cadastrado.'),
                    ),
                  ),
                ..._extras.map(
                  (extra) => Card(
                    child: ListTile(
                      leading: const Icon(Icons.add_business),
                      title: Text('${extra['name']}'),
                      subtitle: Text(
                        '${extra['pricing_mode'] == 'hourly' ? 'Por hora' : 'Valor fixo'} · R\$ ${extra['price']}',
                      ),
                      trailing: IconButton(
                        onPressed: () => _editExtra(extra),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
  );
}
