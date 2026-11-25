import 'package:flutter/material.dart';
import '../../core/services/api_service.dart';
import '../../core/services/local_storage_service.dart';

class CarWashServicesPage extends StatefulWidget {
  final String? initialUnitId;
  final bool managementMode;
  const CarWashServicesPage({
    super.key,
    this.initialUnitId,
    this.managementMode = false,
  });
  @override
  State<CarWashServicesPage> createState() => _CarWashServicesPageState();
}

class _CarWashServicesPageState extends State<CarWashServicesPage> {
  final _api = ApiService();
  bool _loading = true;
  String? _error;
  String? _token;
  List<Map<String, dynamic>> _units = [];
  List<Map<String, dynamic>> _services = [];
  Map<String, dynamic>? _unit;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _token = (await LocalStorageService().getTokens())['access'];
      if (_token == null) throw Exception('Sessão expirada.');
      _units = (await _api.getAuthorized(
        '/car-wash/units',
        _token!,
      )).cast<Map<String, dynamic>>();
      _unit = _units.firstWhere(
        (u) => u['id']?.toString() == widget.initialUnitId,
        orElse: () => _units.isEmpty ? <String, dynamic>{} : _units.first,
      );
      if (_unit?['id'] != null) {
        _services = (await _api.getAuthorized(
          '/car-wash/units/${_unit!['id']}/services',
          _token!,
        )).cast<Map<String, dynamic>>();
      }
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _createService() async {
    if (!widget.managementMode || _token == null || _unit?['id'] == null)
      return;
    final name = TextEditingController();
    final description = TextEditingController();
    final prices = List.generate(4, (_) => TextEditingController(text: '0'));
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Novo serviço de lavagem'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Nome'),
              ),
              TextField(
                controller: description,
                decoration: const InputDecoration(labelText: 'Descrição'),
              ),
              for (var i = 0; i < prices.length; i++)
                TextField(
                  controller: prices[i],
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: [
                      'Carro pequeno',
                      'Carro médio',
                      'Carro grande',
                      'Caminhão',
                    ][i],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    await _api.postAuthorized('/car-wash/services', {
      'unit_id': _unit!['id'],
      'name': name.text.trim(),
      'description': description.text.trim(),
      'small_vehicle_price':
          double.tryParse(prices[0].text.replaceAll(',', '.')) ?? 0,
      'medium_vehicle_price':
          double.tryParse(prices[1].text.replaceAll(',', '.')) ?? 0,
      'large_vehicle_price':
          double.tryParse(prices[2].text.replaceAll(',', '.')) ?? 0,
      'truck_vehicle_price':
          double.tryParse(prices[3].text.replaceAll(',', '.')) ?? 0,
    }, _token!);
    await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.managementMode ? 'Gestão do lava-jato' : 'Serviços de lava-jato',
      ),
      actions: [
        if (widget.managementMode)
          IconButton(
            onPressed: _createService,
            icon: const Icon(Icons.add),
            tooltip: 'Novo serviço',
          ),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? Center(child: Text(_error!))
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_unit != null && _unit!['id'] != null)
                  Card(
                    child: ListTile(
                      leading: const CircleAvatar(
                        child: Icon(Icons.local_car_wash),
                      ),
                      title: Text(_unit!['name']?.toString() ?? 'Lava-jato'),
                      subtitle: Text(
                        _unit!['address']?.toString() ??
                            _unit!['city']?.toString() ??
                            '',
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                Text(
                  'Escolha o serviço',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                if (_services.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('Nenhum serviço publicado.'),
                    ),
                  ),
                ..._services.map(
                  (service) => Card(
                    child: ListTile(
                      leading: const Icon(
                        Icons.water_drop_outlined,
                        color: Color(0xFF169FC4),
                      ),
                      title: Text(service['name']?.toString() ?? 'Lavagem'),
                      subtitle: Text(
                        service['description']?.toString() ??
                            'Preço conforme o porte do veículo.',
                      ),
                      trailing: PopupMenuButton<String>(
                        onSelected: (_) =>
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Selecione o porte do veículo no próximo passo.',
                                ),
                              ),
                            ),
                        itemBuilder: (_) => (service['prices'] as Map? ?? {})
                            .entries
                            .map(
                              (e) => PopupMenuItem(
                                value: e.key.toString(),
                                child: Text('${e.key}: R\$ ${e.value}'),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
  );
}
