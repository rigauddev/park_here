import 'package:flutter/material.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';
import 'tourism_services_page.dart';

class TourismOffersManagementPage extends StatefulWidget {
  final String? initialUnitId;
  const TourismOffersManagementPage({super.key, this.initialUnitId});
  @override
  State<TourismOffersManagementPage> createState() =>
      _TourismOffersManagementPageState();
}

class _TourismOffersManagementPageState
    extends State<TourismOffersManagementPage> {
  final api = ApiService();
  String? token;
  String? unitId;
  List<Map<String, dynamic>> offers = [];
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      token = (await LocalStorageService().getTokens())['access'];
      final units = (await api.getAuthorized(
        '/tourism/units?mine=true',
        token!,
      )).cast<Map<String, dynamic>>();
      unitId =
          widget.initialUnitId ??
          (units.isNotEmpty ? units.first['id']?.toString() : null);
      offers = unitId == null
          ? []
          : (await api.getAuthorized(
              '/tourism/units/$unitId/offers',
              token!,
            )).cast<Map<String, dynamic>>();
    } catch (e) {
      error = e.toString();
    }
    if (mounted) setState(() => loading = false);
  }

  void _openEditor() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            TourismServicesPage(managementMode: true, initialUnitId: unitId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loading)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (error != null) return Scaffold(body: Center(child: Text(error!)));
    return Scaffold(
      backgroundColor: const Color(0xfff4f8fd),
      appBar: AppBar(
        title: const Text('Gestão de passeios'),
        actions: [
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 850;
          return SingleChildScrollView(
            padding: EdgeInsets.all(narrow ? 14 : 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Turismo / Minha empresa / Gestão do serviço',
                            style: TextStyle(color: Colors.blueGrey),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Gestão de passeios',
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Cadastre, edite e publique os serviços oferecidos pela agência.',
                          ),
                        ],
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: _openEditor,
                      icon: const Icon(Icons.add),
                      label: const Text('Novo passeio'),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    const SizedBox(
                      width: 240,
                      child: TextField(
                        decoration: InputDecoration(
                          prefixIcon: Icon(Icons.search),
                          labelText: 'Buscar passeio',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 180,
                      child: DropdownButtonFormField<String>(
                        decoration: const InputDecoration(
                          labelText: 'Tipo',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'all',
                            child: Text('Todos os tipos'),
                          ),
                          DropdownMenuItem(
                            value: 'nautical',
                            child: Text('Náutico'),
                          ),
                          DropdownMenuItem(
                            value: 'terrestrial',
                            child: Text('Terrestre'),
                          ),
                        ],
                        onChanged: (_) {},
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _offersTable(),
                if (offers.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: Text('Nenhum passeio cadastrado nesta unidade.'),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _offersTable() {
    return Card(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columns: const [
            DataColumn(label: Text('Passeio')),
            DataColumn(label: Text('Tipo')),
            DataColumn(label: Text('Preço/pessoa')),
            DataColumn(label: Text('Afiliado')),
            DataColumn(label: Text('Transporte')),
            DataColumn(label: Text('Status')),
            DataColumn(label: Text('')),
          ],
          rows: offers.map((offer) {
            return DataRow(
              cells: [
                DataCell(Text(offer['name']?.toString() ?? '—')),
                DataCell(Text(offer['offer_type']?.toString() ?? '—')),
                DataCell(Text(_money(offer['price']))),
                DataCell(
                  Text(offer['affiliate_commission_value']?.toString() ?? '—'),
                ),
                DataCell(
                  Text(
                    (offer['fleet_ids'] as List?)?.isNotEmpty == true
                        ? 'Frota autorizada'
                        : 'Opcional',
                  ),
                ),
                const DataCell(Text('Ativo')),
                DataCell(
                  TextButton(
                    onPressed: _openEditor,
                    child: const Text('Ver mais'),
                  ),
                ),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  String _money(dynamic value) => value == null
      ? 'Consultar'
      : 'R\$ ${(double.tryParse(value.toString()) ?? 0).toStringAsFixed(2).replaceAll('.', ',')}';
}
