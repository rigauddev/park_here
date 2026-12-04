import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/services/local_storage_service.dart';
import '../services/rental_service.dart';
import 'rental_configuration_page.dart';
import 'rental_reservations_page.dart';

/// Modelos mais comuns para acelerar o cadastro. O catálogo remoto continua
/// disponível pelo botão de busca e pode complementar esta lista.
const Map<String, List<String>> _commonVehicleModels = {
  'Fiat': ['Argo', 'Mobi', 'Strada', 'Toro', 'Cronos', 'Pulse'],
  'Volkswagen': ['Gol', 'Polo', 'T-Cross', 'Nivus', 'Saveiro', 'Virtus'],
  'Chevrolet': ['Onix', 'Onix Plus', 'Tracker', 'Spin', 'Montana', 'S10'],
  'Toyota': ['Corolla', 'Yaris', 'Hilux', 'SW4', 'Corolla Cross'],
  'Hyundai': ['HB20', 'HB20S', 'Creta', 'Tucson', 'Kona'],
  'Honda': ['City', 'Civic', 'Fit', 'HR-V', 'CG 160'],
  'Renault': ['Kwid', 'Sandero', 'Logan', 'Duster', 'Oroch'],
  'Nissan': ['Kicks', 'Versa', 'Frontier', 'March'],
  'Yamaha': ['Factor 125', 'Fazer 250', 'MT-03', 'NMAX', 'XTZ 250'],
  'BMW': ['G 310 R', 'G 310 GS', 'F 850 GS', 'X1'],
};

/// Gestão e operação da locadora.
///
/// O modo de gestão concentra frota, grupos, tarifas e manutenção; o modo
/// operacional concentra disponibilidade e reservas. Ambos usam endpoints
/// próprios e não alteram mapa, vagas ou reservas do estacionamento.
class RentalManagementPage extends StatefulWidget {
  final bool operatorMode;
  final bool managementMode;

  /// Unidade selecionada em Gestão de serviços. Quando ausente, a tela mantém
  /// o seletor legado para gestores que entraram pelo atalho global.
  final String? companyId;

  const RentalManagementPage({
    super.key,
    this.operatorMode = false,
    this.managementMode = false,
    this.companyId,
  });

  @override
  State<RentalManagementPage> createState() => _RentalManagementPageState();
}

class _RentalManagementPageState extends State<RentalManagementPage> {
  final _service = RentalService();
  late Future<_RentalDashboardData> _future;
  String? _token;
  Map<String, dynamic>? _selected;
  String _statusFilter = 'all';
  String _categoryFilter = 'all';
  String _search = '';
  bool _gridView = true;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_RentalDashboardData> _load() async {
    _token = (await LocalStorageService().getTokens())['access'];
    if (_token == null) throw Exception('Sessão expirada.');
    final allCompanies = await _service.companies(_token!);
    final companies = widget.companyId == null
        ? allCompanies
        : allCompanies
              .where((company) => company['id']?.toString() == widget.companyId)
              .toList();
    if (_selected != null) {
      final id = _selected!['id'];
      _selected = companies.where((item) => item['id'] == id).firstOrNull;
    }
    _selected ??= companies.firstOrNull;
    if (_selected == null) return _RentalDashboardData(companies: companies);
    final companyId = _selected!['id'] as String;
    final results = await Future.wait([
      _service.vehicles(companyId, _token!),
      _service.groups(companyId, _token!),
      _service.reservations(_token!),
      _service.plans(companyId, _token!),
      _service.items(companyId, _token!),
    ]);
    final vehicles = results[0] as List<Map<String, dynamic>>;
    final maintenanceRecords = <Map<String, dynamic>>[];
    for (final vehicle in vehicles) {
      try {
        final records = await _service.maintenance(
          vehicle['id'].toString(),
          _token!,
        );
        maintenanceRecords.addAll(
          records.map(
            (record) => {
              ...record,
              'vehicle_label':
                  '${vehicle['brand'] ?? ''} ${vehicle['model'] ?? ''}',
              'vehicle_plate': vehicle['plate'] ?? 'Sem placa',
            },
          ),
        );
        final odometer = (vehicle['current_odometer'] as num?)?.toInt() ?? 0;
        final dueRecords = records.where((record) {
          final due = (record['next_due_odometer'] as num?)?.toInt();
          return due != null && odometer >= due - 1000;
        }).toList();
        if (dueRecords.isNotEmpty) {
          final overdue = dueRecords.any((record) {
            final due = (record['next_due_odometer'] as num?)?.toInt() ?? 0;
            return odometer >= due;
          });
          vehicle['maintenance_alert'] = overdue ? 'overdue' : 'upcoming';
        }
      } catch (_) {
        // A missing maintenance history must not prevent the fleet screen.
      }
    }
    return _RentalDashboardData(
      companies: companies,
      vehicles: vehicles,
      groups: results[1] as List<Map<String, dynamic>>,
      reservations: (results[2] as List<Map<String, dynamic>>)
          .where((item) => item['company_id'] == companyId)
          .toList(),
      maintenance: maintenanceRecords,
      plans: results[3] as List<Map<String, dynamic>>,
      items: results[4] as List<Map<String, dynamic>>,
    );
  }

  Future<void> _createGroup() async {
    if (_selected == null || _token == null) return;
    final name = TextEditingController();
    final description = TextEditingController();
    final price = TextEditingController();
    String type = 'car';
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Nova categoria de veículos'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Nome do grupo'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'Tipo'),
                  items: const [
                    DropdownMenuItem(value: 'car', child: Text('Carro')),
                    DropdownMenuItem(value: 'motorcycle', child: Text('Moto')),
                    DropdownMenuItem(
                      value: 'bicycle',
                      child: Text('Bicicleta'),
                    ),
                  ],
                  onChanged: (value) => setState(() => type = value ?? 'car'),
                ),
                TextField(
                  controller: price,
                  decoration: const InputDecoration(
                    labelText: 'Preço sugerido por dia',
                  ),
                  keyboardType: TextInputType.number,
                ),
                TextField(
                  controller: description,
                  decoration: const InputDecoration(
                    labelText: 'Descrição do grupo',
                  ),
                  maxLines: 3,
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
      ),
    );
    if (result != true || name.text.trim().isEmpty) return;
    try {
      await _service.createGroup(
        companyId: _selected!['id'].toString(),
        token: _token!,
        name: name.text,
        vehicleType: type,
        description: description.text,
        suggestedPricePerDay: double.tryParse(price.text.replaceAll(',', '.')),
      );
      if (mounted) {
        _message('Categoria cadastrada.');
        setState(() => _future = _load());
      }
    } catch (error) {
      if (mounted) _message('Não foi possível cadastrar categoria: $error');
    }
  }

  Future<void> _createItem() async {
    if (_selected == null || _token == null) return;
    final name = TextEditingController();
    final description = TextEditingController();
    final price = TextEditingController(text: '0');
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Novo acessório'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Nome'),
            ),
            TextField(
              controller: price,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Valor por diária (R\$)',
              ),
            ),
            TextField(
              controller: description,
              decoration: const InputDecoration(labelText: 'Descrição'),
            ),
          ],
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
    if (result != true || name.text.trim().isEmpty) return;
    try {
      await _service.createItem(
        companyId: _selected!['id'].toString(),
        token: _token!,
        name: name.text,
        description: description.text,
        pricePerDay: double.tryParse(price.text.replaceAll(',', '.')) ?? 0,
      );
      if (mounted) {
        _message('Acessório cadastrado e disponível para reservas.');
        setState(() => _future = _load());
      }
    } catch (error) {
      if (mounted) _message('Não foi possível cadastrar acessório: $error');
    }
  }

  Future<void> _manageItems(List<Map<String, dynamic>> items) async {
    if (_token == null) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Acessórios disponíveis'),
        content: SizedBox(
          width: 440,
          child: items.isEmpty
              ? const Text('Nenhum acessório cadastrado.')
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final item in items)
                      SwitchListTile(
                        title: Text(item['name']?.toString() ?? 'Acessório'),
                        subtitle: Text(
                          item['description']?.toString() ??
                              'Disponível para a reserva',
                        ),
                        value: item['is_active'] != false,
                        onChanged: (active) async {
                          try {
                            await _service.setItemActive(
                              itemId: item['id'].toString(),
                              token: _token!,
                              active: active,
                            );
                            if (dialogContext.mounted)
                              Navigator.pop(dialogContext);
                            if (mounted) setState(() => _future = _load());
                          } catch (error) {
                            if (mounted)
                              _message(
                                'Não foi possível atualizar o acessório: $error',
                              );
                          }
                        },
                      ),
                  ],
                ),
        ),
        actions: [
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(dialogContext);
              _createItem();
            },
            icon: const Icon(Icons.add),
            label: const Text('Novo acessório'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  Future<void> _createPlan(List<Map<String, dynamic>> groups) async {
    if (_selected == null || _token == null) return;
    final name = TextEditingController();
    final price = TextEditingController();
    final reservationFee = TextEditingController(text: '0');
    final basic = TextEditingController(text: '0');
    final intermediate = TextEditingController(text: '0');
    final premium = TextEditingController(text: '0');
    final description = TextEditingController();
    String reservationFeeMode = 'percentage';
    String? groupId;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Novo plano e tarifas'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Nome do plano'),
                ),
                TextField(
                  controller: price,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Diária (R\$)'),
                ),
                TextField(
                  controller: reservationFee,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Valor da taxa de reserva',
                  ),
                ),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'percentage',
                      label: Text('Porcentagem'),
                      icon: Icon(Icons.percent),
                    ),
                    ButtonSegment(
                      value: 'fixed',
                      label: Text('Valor fixo'),
                      icon: Icon(Icons.attach_money),
                    ),
                  ],
                  selected: {reservationFeeMode},
                  onSelectionChanged: (value) =>
                      setState(() => reservationFeeMode = value.first),
                ),
                const SizedBox(height: 4),
                Text(
                  reservationFeeMode == 'percentage'
                      ? 'Calculada sobre o total da reserva.'
                      : 'Cobrada uma vez, limitada ao total da reserva.',
                  style: Theme.of(dialogContext).textTheme.bodySmall,
                ),
                DropdownButtonFormField<String>(
                  initialValue: groupId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Grupo (opcional)',
                  ),
                  items: [
                    const DropdownMenuItem<String>(
                      value: null,
                      child: Text('Todos os grupos'),
                    ),
                    for (final group in groups)
                      DropdownMenuItem<String>(
                        value: group['id']?.toString(),
                        child: Text(
                          group['name']?.toString() ?? 'Grupo',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) => setState(() => groupId = value),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Proteções por diária',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                TextField(
                  controller: basic,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Básica (obrigatória)',
                  ),
                ),
                TextField(
                  controller: intermediate,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Intermediária'),
                ),
                TextField(
                  controller: premium,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Premium'),
                ),
                TextField(
                  controller: description,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Descrição'),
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
      ),
    );
    if (result != true || name.text.trim().isEmpty) return;
    final priceValue = double.tryParse(price.text.replaceAll(',', '.'));
    if (priceValue == null || priceValue <= 0) {
      if (mounted) _message('Informe uma diária maior que zero.');
      return;
    }
    try {
      await _service.createPlan(
        companyId: _selected!['id'].toString(),
        token: _token!,
        name: name.text.trim(),
        groupId: groupId,
        pricePerDay: priceValue,
        reservationFeeMode: reservationFeeMode,
        reservationFeeValue:
            double.tryParse(reservationFee.text.replaceAll(',', '.')) ?? 0,
        reservationFeePercent: reservationFeeMode == 'percentage'
            ? double.tryParse(reservationFee.text.replaceAll(',', '.')) ?? 0
            : 0,
        description: description.text.trim(),
        protectionOptions: [
          {
            'code': 'basic',
            'name': 'Proteção básica',
            'description': 'Cobertura obrigatória',
            'price_per_day':
                double.tryParse(basic.text.replaceAll(',', '.')) ?? 0,
            'mandatory': true,
          },
          if ((double.tryParse(intermediate.text.replaceAll(',', '.')) ?? 0) >
              0)
            {
              'code': 'intermediate',
              'name': 'Proteção intermediária',
              'description': 'Cobertura ampliada',
              'price_per_day':
                  double.tryParse(intermediate.text.replaceAll(',', '.')) ?? 0,
              'mandatory': false,
            },
          if ((double.tryParse(premium.text.replaceAll(',', '.')) ?? 0) > 0)
            {
              'code': 'premium',
              'name': 'Proteção premium',
              'description': 'Cobertura completa',
              'price_per_day':
                  double.tryParse(premium.text.replaceAll(',', '.')) ?? 0,
              'mandatory': false,
            },
        ],
      );
      if (mounted) {
        _message('Plano cadastrado.');
        setState(() => _future = _load());
      }
    } catch (error) {
      if (mounted) _message('Não foi possível cadastrar o plano: $error');
    }
  }

  Future<void> _createCompany() async {
    final result = await _showCompanyDialog();
    if (result == null || _token == null) return;
    try {
      final company = await _service.createCompany(
        token: _token!,
        name: result.name,
        address: result.address,
        cnpj: result.cnpj,
        responsibleName: result.responsibleName,
        documentType: result.documentType,
        documentNumber: result.documentNumber,
      );
      if (result.logoName != null && result.logoBytes != null) {
        await _service.uploadCompanyLogo(
          companyId: company['id'].toString(),
          token: _token!,
          fileName: result.logoName!,
          bytes: result.logoBytes!,
        );
      }
      if (mounted) setState(() => _future = _load());
    } catch (error) {
      if (mounted) _message('Não foi possível criar o serviço: $error');
    }
  }

  Future<void> _createVehicle() async {
    final company = _selected;
    if (company == null || _token == null) return;
    final groups = await _service.groups(company['id'] as String, _token!);
    final result = await _showVehicleDialog(groups);
    if (result == null) return;
    try {
      final created = await _service.createVehicle(
        companyId: company['id'] as String,
        token: _token!,
        vehicleType: result.type,
        brand: result.brand,
        model: result.model,
        pricePerDay: result.price,
        year: result.year,
        plate: result.plate,
        groupId: result.groupId,
        photoUrls: result.photoUrls,
        specifications: result.specifications,
        manufactureYear: result.manufactureYear,
        crlvCode: result.crlvCode,
        renavam: result.renavam,
        chassis: result.chassis,
        vehicleCondition: result.vehicleCondition,
        currentOdometer: result.currentOdometer,
        lastServiceOdometer: result.lastServiceOdometer,
      );
      if (result.crlvFileName != null &&
          result.crlvBytes != null &&
          created['id'] != null) {
        await _service.uploadCrlv(
          vehicleId: created['id'].toString(),
          token: _token!,
          fileName: result.crlvFileName!,
          bytes: result.crlvBytes!,
        );
      }
      if (result.ownPhotoName != null &&
          result.ownPhotoBytes != null &&
          created['id'] != null) {
        await _service.uploadVehiclePhoto(
          vehicleId: created['id'].toString(),
          token: _token!,
          fileName: result.ownPhotoName!,
          bytes: result.ownPhotoBytes!,
        );
      }
      if (mounted) _message('Veículo cadastrado com sucesso.');
      if (mounted) setState(() => _future = _load());
    } catch (error) {
      if (mounted) _message('Não foi possível cadastrar o veículo: $error');
    }
  }

  Future<void> _editVehicle(Map<String, dynamic> vehicle) async {
    if (_token == null || _selected == null) return;
    final groups = await _service.groups(_selected!['id'] as String, _token!);
    final result = await _showVehicleDialog(groups, vehicle: vehicle);
    if (result == null) return;
    try {
      await _service.updateVehicle(
        vehicleId: vehicle['id'].toString(),
        token: _token!,
        groupId: result.groupId,
        vehicleType: result.type,
        brand: result.brand,
        model: result.model,
        pricePerDay: result.price,
        year: result.year,
        manufactureYear: result.manufactureYear,
        plate: result.plate,
        crlvCode: result.crlvCode,
        renavam: result.renavam,
        chassis: result.chassis,
        vehicleCondition: result.vehicleCondition,
        currentOdometer: result.currentOdometer,
        lastServiceOdometer: result.lastServiceOdometer,
        photoUrls: result.photoUrls,
        specifications: result.specifications,
      );
      if (result.crlvFileName != null && result.crlvBytes != null) {
        await _service.uploadCrlv(
          vehicleId: vehicle['id'].toString(),
          token: _token!,
          fileName: result.crlvFileName!,
          bytes: result.crlvBytes!,
        );
      }
      if (result.ownPhotoName != null && result.ownPhotoBytes != null) {
        await _service.uploadVehiclePhoto(
          vehicleId: vehicle['id'].toString(),
          token: _token!,
          fileName: result.ownPhotoName!,
          bytes: result.ownPhotoBytes!,
        );
      }
      if (mounted) {
        _message('Veículo atualizado com sucesso.');
        setState(() => _future = _load());
      }
    } catch (error) {
      if (mounted) _message('Não foi possível atualizar o veículo: $error');
    }
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.managementMode ? 'Gestão da frota' : 'Operação da frota',
        ),
        actions: [
          if (widget.managementMode)
            IconButton(
              tooltip: 'Reservas e operação',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => RentalReservationsPage(
                    companyId: _selected?['id']?.toString(),
                  ),
                ),
              ),
              icon: const Icon(Icons.assignment_outlined),
            ),
          IconButton(
            onPressed: () => setState(() => _future = _load()),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<_RentalDashboardData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting)
            return const Center(child: CircularProgressIndicator());
          if (snapshot.hasError)
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('${snapshot.error}'),
              ),
            );
          final data = snapshot.data!;
          final companies = data.companies;
          if (companies.isEmpty)
            return Center(
              child: FilledButton.icon(
                onPressed: _createCompany,
                icon: const Icon(Icons.add_business),
                label: const Text('Cadastrar locadora'),
              ),
            );
          return _dashboard(context, data);
        },
      ),
    );
  }

  Widget _dashboard(BuildContext context, _RentalDashboardData data) {
    final vehicles = data.vehicles.where((vehicle) {
      final status = vehicle['status']?.toString() ?? '';
      final groupId = vehicle['group_id']?.toString();
      final text =
          '${vehicle['brand'] ?? ''} ${vehicle['model'] ?? ''} ${vehicle['plate'] ?? ''}'
              .toLowerCase();
      return (_statusFilter == 'all' || status == _statusFilter) &&
          (_categoryFilter == 'all' || groupId == _categoryFilter) &&
          (_search.isEmpty || text.contains(_search.toLowerCase()));
    }).toList();
    final available = data.vehicles
        .where((v) => v['status'] == 'available')
        .length;
    final reserved = data.vehicles
        .where((v) => v['status'] == 'reserved')
        .length;
    final maintenance = data.vehicles
        .where((v) => v['status'] == 'maintenance')
        .length;
    final paid = data.reservations
        .where((r) => r['payment_status'] == 'paid')
        .toList();
    final pending = data.reservations
        .where((r) => r['payment_status'] != 'paid')
        .toList();
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 900;
        return RefreshIndicator(
          onRefresh: () async => setState(() => _future = _load()),
          child: ListView(
            padding: EdgeInsets.all(compact ? 16 : 28),
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                runSpacing: 12,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Parceiro de locação',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      Text(
                        widget.managementMode
                            ? 'Gestão da frota'
                            : 'Operação da frota',
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        widget.managementMode
                            ? 'Cadastre veículos, grupos, tarifas e revisões da unidade.'
                            : 'Disponibilidade, reservas e status dos veículos da unidade.',
                      ),
                    ],
                  ),
                  SizedBox(
                    width: compact ? constraints.maxWidth : 300,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _selected?['id'] as String?,
                      decoration: const InputDecoration(
                        labelText: 'Unidade',
                        prefixIcon: Icon(Icons.location_on_outlined),
                      ),
                      items: [
                        for (final item in data.companies)
                          DropdownMenuItem(
                            value: item['id'] as String,
                            child: Text(
                              item['name'] as String? ?? 'Locadora',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (id) {
                        if (id == null) return;
                        setState(() {
                          _selected = data.companies.firstWhere(
                            (item) => item['id'] == id,
                          );
                          _future = _load();
                        });
                      },
                    ),
                  ),
                  if (widget.managementMode)
                    OutlinedButton.icon(
                      onPressed: _selected == null
                          ? null
                          : () async {
                              final changed = await Navigator.of(context)
                                  .push<bool>(
                                    MaterialPageRoute(
                                      builder: (_) => RentalConfigurationPage(
                                        company: _selected!,
                                      ),
                                    ),
                                  );
                              if (changed == true && mounted) {
                                setState(() => _future = _load());
                              }
                            },
                      icon: const Icon(Icons.tune_outlined),
                      label: const Text('Configurar locadora'),
                    ),
                ],
              ),
              const SizedBox(height: 22),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _Metric(
                    label: 'Veículos na frota',
                    value: '${data.vehicles.length}',
                    icon: Icons.directions_car_outlined,
                    color: Colors.blue,
                  ),
                  _Metric(
                    label: 'Disponíveis',
                    value: '$available',
                    icon: Icons.check_circle_outline,
                    color: Colors.green,
                  ),
                  _Metric(
                    label: 'Em locação',
                    value: '$reserved',
                    icon: Icons.event_available_outlined,
                    color: Colors.indigo,
                  ),
                  _Metric(
                    label: 'Em manutenção',
                    value: '$maintenance',
                    icon: Icons.build_outlined,
                    color: Colors.teal,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: compact ? constraints.maxWidth : 190,
                    child: DropdownButtonFormField<String>(
                      initialValue: _statusFilter,
                      decoration: const InputDecoration(labelText: 'Status'),
                      items: const [
                        DropdownMenuItem(
                          value: 'all',
                          child: Text('Todos os status'),
                        ),
                        DropdownMenuItem(
                          value: 'available',
                          child: Text('Disponíveis'),
                        ),
                        DropdownMenuItem(
                          value: 'reserved',
                          child: Text('Reservados'),
                        ),
                        DropdownMenuItem(
                          value: 'maintenance',
                          child: Text('Manutenção'),
                        ),
                      ],
                      onChanged: (value) =>
                          setState(() => _statusFilter = value ?? 'all'),
                    ),
                  ),
                  SizedBox(
                    width: compact ? constraints.maxWidth : 190,
                    child: DropdownButtonFormField<String>(
                      initialValue: _categoryFilter,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Categoria'),
                      items: [
                        const DropdownMenuItem(
                          value: 'all',
                          child: Text('Todas as categorias'),
                        ),
                        for (final group in data.groups)
                          DropdownMenuItem(
                            value: group['id'] as String,
                            child: Text(
                              group['name'] as String? ?? 'Categoria',
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                          ),
                      ],
                      onChanged: (value) =>
                          setState(() => _categoryFilter = value ?? 'all'),
                    ),
                  ),
                  SizedBox(
                    width: compact ? constraints.maxWidth : 260,
                    child: TextField(
                      onChanged: (value) =>
                          setState(() => _search = value.trim()),
                      decoration: const InputDecoration(
                        labelText: 'Buscar veículo',
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Placa, modelo ou código',
                      ),
                    ),
                  ),
                  if (!widget.operatorMode)
                    OutlinedButton.icon(
                      onPressed: () => _manageGroups(data.groups),
                      icon: const Icon(Icons.block_outlined),
                      label: const Text('Categorias'),
                    ),
                  // A diária é definida no próprio veículo. As regras
                  // comerciais (taxa, cancelamento e proteções) ficam em
                  // Configurar locadora, evitando dois preços concorrentes.
                  if (!widget.operatorMode)
                    OutlinedButton.icon(
                      onPressed: () => _manageItems(data.items),
                      icon: const Icon(Icons.extension_outlined),
                      label: Text('Acessórios (${data.items.length})'),
                    ),
                  if (!widget.operatorMode)
                    FilledButton.icon(
                      onPressed: _createVehicle,
                      icon: const Icon(Icons.add),
                      label: const Text('Cadastrar veículo'),
                    ),
                ],
              ),
              const SizedBox(height: 24),
              _sectionHeader(
                context,
                'Mapa de disponibilidade da frota',
                'Visão por veículo e status em tempo real.',
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  const Text('Exibir por: '),
                  IconButton(
                    onPressed: () => setState(() => _gridView = true),
                    icon: Icon(
                      Icons.grid_view,
                      color: _gridView
                          ? Theme.of(context).colorScheme.primary
                          : null,
                    ),
                  ),
                  IconButton(
                    onPressed: () => setState(() => _gridView = false),
                    icon: Icon(
                      Icons.view_list,
                      color: !_gridView
                          ? Theme.of(context).colorScheme.primary
                          : null,
                    ),
                  ),
                ],
              ),
              _gridView
                  ? _vehicleGrid(vehicles, data.maintenance)
                  : _vehicleList(vehicles),
              const SizedBox(height: 24),
              _maintenanceSection(context, data.maintenance, vehicles),
              if (!widget.managementMode) ...[
                const SizedBox(height: 28),
                _sectionHeader(
                  context,
                  'Reservas',
                  'Acompanhe as reservas por status de pagamento.',
                ),
                const SizedBox(height: 12),
                if (compact)
                  Column(
                    children: [
                      _reservationPanel(
                        context,
                        'Confirmadas e pagas',
                        paid,
                        Colors.green,
                      ),
                      const SizedBox(height: 16),
                      _reservationPanel(
                        context,
                        'Aguardando pagamento',
                        pending,
                        Colors.orange,
                      ),
                    ],
                  )
                else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _reservationPanel(
                          context,
                          'Confirmadas e pagas',
                          paid,
                          Colors.green,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _reservationPanel(
                          context,
                          'Aguardando pagamento',
                          pending,
                          Colors.orange,
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 18),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _sectionHeader(BuildContext context, String title, String subtitle) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
        ],
      );

  Widget _maintenanceSection(
    BuildContext context,
    List<Map<String, dynamic>> records,
    List<Map<String, dynamic>> vehicles,
  ) {
    final visible = records.take(6).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.build_circle_outlined),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Revisões e manutenção',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (!widget.operatorMode)
                  TextButton.icon(
                    onPressed: vehicles.isEmpty
                        ? null
                        : () => _showMaintenanceDialog(vehicles),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Registrar revisão'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (visible.isEmpty)
              const Text('Nenhuma revisão registrada para esta unidade.'),
            for (final record in visible)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  record['status'] == 'scheduled'
                      ? Icons.event_outlined
                      : Icons.check_circle_outline,
                  color: record['status'] == 'scheduled'
                      ? Colors.orange
                      : Colors.green,
                ),
                title: Text(
                  '${record['vehicle_label']} • ${record['vehicle_plate']}',
                ),
                subtitle: Text(
                  '${record['maintenance_type'] ?? 'Revisão'} · próxima: ${record['next_due_at'] ?? 'não informada'}',
                ),
                trailing: Text(record['status']?.toString() ?? 'completed'),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showMaintenanceDialog(
    List<Map<String, dynamic>> vehicles,
  ) async {
    if (_token == null) return;
    final type = TextEditingController(text: 'Troca de óleo');
    final description = TextEditingController();
    final odometer = TextEditingController();
    final intervalKm = TextEditingController(text: '10000');
    final nextDueDate = TextEditingController();
    final parts = TextEditingController();
    final incident = TextEditingController();
    final cost = TextEditingController();
    final List<PlatformFile> photos = [];
    String? vehicleId = vehicles.first['id']?.toString();
    var maintenanceStatus = 'completed';
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Registrar revisão'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: vehicleId,
                decoration: const InputDecoration(labelText: 'Veículo'),
                items: [
                  for (final vehicle in vehicles)
                    DropdownMenuItem(
                      value: vehicle['id']?.toString(),
                      child: Text(
                        '${vehicle['brand'] ?? ''} ${vehicle['model'] ?? ''} · ${vehicle['plate'] ?? 'Sem placa'}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) => vehicleId = value,
              ),
              DropdownButtonFormField<String>(
                initialValue: type.text,
                decoration: const InputDecoration(labelText: 'Tipo de revisão'),
                items: const [
                  DropdownMenuItem(
                    value: 'Troca de óleo',
                    child: Text('Troca de óleo'),
                  ),
                  DropdownMenuItem(
                    value: 'Óleo e filtros',
                    child: Text('Óleo e filtros'),
                  ),
                  DropdownMenuItem(
                    value: 'Revisão completa',
                    child: Text('Revisão completa'),
                  ),
                  DropdownMenuItem(value: 'Freios', child: Text('Freios')),
                  DropdownMenuItem(value: 'Pneus', child: Text('Pneus')),
                  DropdownMenuItem(value: 'Outro', child: Text('Outro')),
                ],
                onChanged: (value) => type.text = value ?? type.text,
              ),
              TextField(
                controller: odometer,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Quilometragem'),
              ),
              TextField(
                controller: intervalKm,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Intervalo (km)'),
              ),
              TextField(
                controller: nextDueDate,
                readOnly: true,
                decoration: const InputDecoration(
                  labelText: 'Próxima revisão (opcional)',
                  hintText: 'Selecione uma data',
                  suffixIcon: Icon(Icons.calendar_today_outlined),
                ),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: dialogContext,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 3650)),
                    initialDate: DateTime.now().add(const Duration(days: 30)),
                  );
                  if (picked != null) {
                    nextDueDate.text =
                        '${picked.day.toString().padLeft(2, '0')}/${picked.month.toString().padLeft(2, '0')}/${picked.year}';
                  }
                },
              ),
              DropdownButtonFormField<String>(
                initialValue: maintenanceStatus,
                decoration: const InputDecoration(labelText: 'Status'),
                items: const [
                  DropdownMenuItem(value: 'scheduled', child: Text('Agendada')),
                  DropdownMenuItem(
                    value: 'completed',
                    child: Text('Concluída'),
                  ),
                ],
                onChanged: (value) => maintenanceStatus = value ?? 'completed',
              ),
              TextField(
                controller: cost,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Custo (opcional)',
                ),
              ),
              TextField(
                controller: description,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Observações'),
              ),
              TextField(
                controller: parts,
                decoration: const InputDecoration(
                  labelText: 'Peças trocadas (separe por vírgula)',
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await FilePicker.platform.pickFiles(
                      type: FileType.image,
                      allowMultiple: true,
                      withData: true,
                    );
                    if (picked == null) return;
                    photos
                      ..clear()
                      ..addAll(
                        picked.files.where((file) => file.bytes != null),
                      );
                  },
                  icon: const Icon(Icons.add_a_photo_outlined),
                  label: Text(
                    photos.isEmpty
                        ? 'Anexar fotos das peças'
                        : '${photos.length} foto(s) selecionada(s)',
                  ),
                ),
              ),
              TextField(
                controller: incident,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Incidente/avaria (opcional)',
                ),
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
              if (vehicleId == null || type.text.trim().isEmpty) return;
              try {
                final created = await _service.createMaintenance(
                  vehicleId: vehicleId!,
                  token: _token!,
                  maintenanceType: type.text,
                  performedAt: DateTime.now(),
                  odometer: int.tryParse(odometer.text),
                  cost: double.tryParse(cost.text.replaceAll(',', '.')),
                  description: description.text,
                  intervalKm: int.tryParse(intervalKm.text),
                  parts: parts.text
                      .split(',')
                      .map((item) => item.trim())
                      .where((item) => item.isNotEmpty)
                      .toList(),
                  partDetails: parts.text
                      .split(',')
                      .map((item) => item.trim())
                      .where((item) => item.isNotEmpty)
                      .map((item) => {'name': item})
                      .toList(),
                  incident: incident.text,
                  nextDueAt: _parseMaintenanceDate(nextDueDate.text),
                  status: maintenanceStatus,
                );
                for (final photo in photos) {
                  await _service.uploadMaintenancePhoto(
                    maintenanceId: created['id'].toString(),
                    token: _token!,
                    fileName: photo.name,
                    bytes: photo.bytes!,
                  );
                }
                if (dialogContext.mounted) Navigator.pop(dialogContext, true);
              } catch (error) {
                if (dialogContext.mounted) {
                  _message('Não foi possível registrar a revisão: $error');
                }
              }
            },
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (saved == true && mounted) setState(() => _future = _load());
  }

  DateTime? _parseMaintenanceDate(String value) {
    final parts = value.split('/');
    if (parts.length != 3) return null;
    final day = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final year = int.tryParse(parts[2]);
    if (day == null || month == null || year == null) return null;
    return DateTime(year, month, day, 12);
  }

  Widget _vehicleGrid(
    List<Map<String, dynamic>> vehicles,
    List<Map<String, dynamic>> maintenance,
  ) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= 1100
          ? 4
          : constraints.maxWidth >= 700
          ? 3
          : 2;
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: vehicles.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 1.05,
        ),
        itemBuilder: (_, index) => _VehicleTile(
          vehicle: vehicles[index],
          onMaintenance: () => _showVehicleMaintenanceHistory(
            vehicles[index],
            maintenance
                .where((item) => item['vehicle_id'] == vehicles[index]['id'])
                .toList(),
          ),
          onEdit: widget.operatorMode
              ? null
              : () => _editVehicle(vehicles[index]),
          onBlock:
              !widget.operatorMode &&
                  vehicles[index]['maintenance_alert'] == 'overdue' &&
                  vehicles[index]['status'] != 'maintenance'
              ? () => _setVehicleStatus(vehicles[index], 'maintenance')
              : null,
          onRelease:
              !widget.operatorMode && vehicles[index]['status'] == 'maintenance'
              ? () => _setVehicleStatus(vehicles[index], 'available')
              : null,
        ),
      );
    },
  );

  Future<void> _showVehicleMaintenanceHistory(
    Map<String, dynamic> vehicle,
    List<Map<String, dynamic>> records,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          'Revisões · ${vehicle['brand'] ?? ''} ${vehicle['model'] ?? ''}',
        ),
        content: SizedBox(
          width: 460,
          child: records.isEmpty
              ? const Text('Nenhuma revisão registrada.')
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: records.length,
                  itemBuilder: (_, index) {
                    final item = records[index];
                    final photoUrls =
                        (item['photo_urls'] as List<dynamic>?)
                            ?.map((value) => value.toString())
                            .toList() ??
                        const <String>[];
                    final partDetails =
                        (item['part_details'] as List<dynamic>?)
                            ?.map(
                              (value) => value is Map
                                  ? (value['name'] ??
                                            value['description'] ??
                                            value.toString())
                                        .toString()
                                  : value.toString(),
                            )
                            .where((value) => value.isNotEmpty)
                            .toList() ??
                        const <String>[];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.build_circle_outlined),
                            title: Text(
                              item['maintenance_type']?.toString() ?? 'Revisão',
                            ),
                            subtitle: Text(
                              'Km ${item['odometer'] ?? '-'} · próxima em ${item['next_due_odometer'] ?? '-'} km\n'
                              '${partDetails.isNotEmpty
                                  ? partDetails.join(', ')
                                  : item['parts'] is List
                                  ? (item['parts'] as List).join(', ')
                                  : 'Nenhuma peça informada'}',
                            ),
                            trailing: item['cost'] == null
                                ? null
                                : Text('R\$ ${item['cost']}'),
                          ),
                          if (photoUrls.isNotEmpty)
                            SizedBox(
                              height: 72,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: photoUrls.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(width: 8),
                                itemBuilder: (_, photoIndex) {
                                  final url = photoUrls[photoIndex];
                                  final name = url.split('/').last;
                                  return FutureBuilder<List<int>>(
                                    future: _service.maintenancePhotoBytes(
                                      maintenanceId: item['id'].toString(),
                                      name: name,
                                      token: _token!,
                                    ),
                                    builder: (_, snapshot) {
                                      if (!snapshot.hasData) {
                                        return const SizedBox(
                                          width: 72,
                                          child: Center(
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          ),
                                        );
                                      }
                                      return ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: Image.memory(
                                          Uint8List.fromList(snapshot.data!),
                                          width: 72,
                                          height: 72,
                                          fit: BoxFit.cover,
                                        ),
                                      );
                                    },
                                  );
                                },
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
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

  Future<void> _setVehicleStatus(
    Map<String, dynamic> vehicle,
    String status,
  ) async {
    if (_token == null) return;
    final label = status == 'maintenance' ? 'bloquear para revisão' : 'liberar';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          status == 'maintenance' ? 'Bloquear veículo' : 'Liberar veículo',
        ),
        content: Text(
          status == 'maintenance'
              ? 'O veículo ficará indisponível para novas reservas até a revisão ser concluída.'
              : 'Liberar este veículo para novas reservas?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(label),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _service.setVehicleStatus(
        vehicleId: vehicle['id'].toString(),
        status: status,
        token: _token!,
      );
      if (mounted) setState(() => _future = _load());
    } catch (error) {
      if (mounted) _message('Não foi possível alterar o status: $error');
    }
  }

  Widget _vehicleList(List<Map<String, dynamic>> vehicles) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (final vehicle in vehicles)
          ListTile(
            leading: _VehicleThumb(vehicle: vehicle, size: 58),
            title: Text('${vehicle['brand'] ?? ''} ${vehicle['model'] ?? ''}'),
            subtitle: Text(
              '${vehicle['plate'] ?? 'Sem placa'} • ${vehicle['vehicle_type'] ?? 'car'}',
            ),
            trailing: _StatusChip(
              status: vehicle['status']?.toString() ?? 'available',
            ),
          ),
      ],
    ),
  );

  Widget _reservationPanel(
    BuildContext context,
    String title,
    List<Map<String, dynamic>> reservations,
    Color color,
  ) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.circle, size: 12, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Chip(label: Text('${reservations.length}')),
            ],
          ),
          const Divider(),
          if (reservations.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Nenhuma reserva neste status.'),
            ),
          for (final reservation in reservations.take(5))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('#${reservation['id'] ?? '—'}'),
              subtitle: Text(
                '${reservation['start_date'] ?? '—'} → ${reservation['end_date'] ?? '—'}',
              ),
              trailing: Text(
                'R\$ ${reservation['final_total'] ?? reservation['total_price'] ?? '—'}',
              ),
            ),
        ],
      ),
    ),
  );

  Future<void> _manageGroups(List<Map<String, dynamic>> groups) async {
    if (_token == null) {
      _message('Sessão expirada.');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Bloqueio de categorias'),
        content: SizedBox(
          width: 420,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final group in groups)
                SwitchListTile(
                  title: Text(group['name'] as String? ?? 'Categoria'),
                  subtitle: Text(
                    (group['is_blocked'] == true)
                        ? 'Bloqueada para novas reservas'
                        : 'Disponível para reservas',
                  ),
                  value: group['is_blocked'] == true,
                  onChanged: (value) async {
                    try {
                      await _service.setGroupBlocked(
                        groupId: group['id'] as String,
                        token: _token!,
                        blocked: value,
                      );
                      if (dialogContext.mounted) Navigator.pop(dialogContext);
                      if (mounted) setState(() => _future = _load());
                    } catch (error) {
                      _message(
                        'Não foi possível atualizar a categoria: $error',
                      );
                    }
                  },
                ),
            ],
          ),
        ),
        actions: [
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(dialogContext);
              _createGroup();
            },
            icon: const Icon(Icons.add),
            label: const Text('Nova categoria'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  Future<_CompanyForm?> _showCompanyDialog() async {
    final name = TextEditingController();
    final responsible = TextEditingController();
    final address = TextEditingController();
    final cnpj = TextEditingController();
    String? logoName;
    List<int>? logoBytes;
    return showDialog<_CompanyForm>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Novo serviço de locação'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Nome'),
              ),
              TextField(
                controller: address,
                decoration: const InputDecoration(labelText: 'Endereço'),
              ),
              TextField(
                controller: responsible,
                decoration: const InputDecoration(
                  labelText: 'Nome do responsável',
                ),
              ),
              TextField(
                controller: cnpj,
                decoration: const InputDecoration(labelText: 'CNPJ (opcional)'),
              ),
              const SizedBox(height: 8),
              StatefulBuilder(
                builder: (context, setLogoState) => OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await FilePicker.platform.pickFiles(
                      type: FileType.image,
                      withData: true,
                    );
                    if (picked != null && picked.files.single.bytes != null) {
                      setLogoState(() {
                        logoName = picked.files.single.name;
                        logoBytes = picked.files.single.bytes;
                      });
                    }
                  },
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(
                    logoName == null
                        ? 'Adicionar logo da empresa'
                        : 'Logo: $logoName',
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              if (name.text.trim().length >= 2)
                Navigator.pop(
                  context,
                  _CompanyForm(
                    name.text,
                    address.text,
                    cnpj.text,
                    responsible.text,
                    cnpj.text.replaceAll(RegExp(r'\D'), '').length > 11
                        ? 'cnpj'
                        : 'cpf',
                    cnpj.text,
                    logoName,
                    logoBytes,
                  ),
                );
            },
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
  }

  Future<_VehicleForm?> _showVehicleDialog(
    List<Map<String, dynamic>> groups, {
    Map<String, dynamic>? vehicle,
  }) async {
    final brand = TextEditingController(text: vehicle?['brand']?.toString());
    final model = TextEditingController(text: vehicle?['model']?.toString());
    final year = TextEditingController(
      text: (vehicle?['manufacture_year'] ?? vehicle?['year'])?.toString(),
    );
    final crlvCode = TextEditingController(
      text: vehicle?['crlv_code']?.toString(),
    );
    final renavam = TextEditingController(
      text: vehicle?['renavam']?.toString(),
    );
    final chassis = TextEditingController(
      text: vehicle?['chassis']?.toString(),
    );
    String? crlvFileName;
    List<int>? crlvBytes;
    String? ownPhotoName;
    List<int>? ownPhotoBytes;
    final price = TextEditingController(
      text: vehicle?['price_per_day']?.toString(),
    );
    final plate = TextEditingController(text: vehicle?['plate']?.toString());
    final currentOdometer = TextEditingController(
      text: (vehicle?['current_odometer'] ?? 0).toString(),
    );
    final lastServiceOdometer = TextEditingController(
      text: vehicle?['last_service_odometer']?.toString(),
    );
    final rentalConditions = TextEditingController(
      text: vehicle?['specifications']?['rental_conditions']?.toString(),
    );
    var vehicleCondition = vehicle?['vehicle_condition']?.toString() ?? 'new';
    var type = vehicle?['vehicle_type']?.toString() ?? 'car';
    String? groupId =
        vehicle?['group_id']?.toString() ??
        groups.firstOrNull?['id'] as String?;
    var groupCode =
        vehicle?['specifications']?['group_code']?.toString() ??
        groups.firstOrNull?['code']?.toString() ??
        'A';
    var category =
        vehicle?['specifications']?['category']?.toString() ?? 'hatch';
    List<Map<String, dynamic>> suggestions = const [];
    List<String> photoUrls = [
      ...((vehicle?['photo_urls'] as List?) ?? const [])
          .map((item) => item.toString())
          .where((item) => item.isNotEmpty),
    ];
    Map<String, dynamic> specifications = Map<String, dynamic>.from(
      vehicle?['specifications'] as Map? ?? const {},
    );
    var searching = false;
    var step = 0;
    final currentYear = DateTime.now().year;
    final brandOptions = <String>{
      'Fiat',
      'Volkswagen',
      'Chevrolet',
      'Toyota',
      'Hyundai',
      'Honda',
      'Renault',
      'Nissan',
      'Yamaha',
      'BMW',
      'Outra',
      if (brand.text.trim().isNotEmpty) brand.text.trim(),
    }.toList();
    return showDialog<_VehicleForm>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> searchCatalog() async {
            final parsedYear = int.tryParse(year.text);
            if (brand.text.trim().isEmpty || parsedYear == null) return;
            setDialogState(() => searching = true);
            try {
              final found = await _service.catalogModels(
                make: brand.text,
                year: parsedYear,
                vehicleType: type,
                token: _token!,
              );
              setDialogState(() {
                suggestions = found;
                searching = false;
              });
            } catch (_) {
              setDialogState(() {
                suggestions = [];
                searching = false;
              });
            }
          }

          List<String> modelOptions() {
            final curated = _commonVehicleModels[brand.text.trim()] ?? const [];
            final catalog = suggestions
                .map((item) => item['model']?.toString() ?? '')
                .where((item) => item.isNotEmpty);
            return {...curated, ...catalog}.toList()..sort();
          }

          void finish() {
            final parsed = double.tryParse(price.text.replaceAll(',', '.'));
            if (brand.text.trim().isEmpty ||
                model.text.trim().isEmpty ||
                parsed == null ||
                parsed <= 0) {
              return;
            }
            Navigator.of(dialogContext).pop(
              _VehicleForm(
                type,
                brand.text,
                model.text,
                parsed,
                int.tryParse(year.text),
                groupId,
                photoUrls.where((item) => item.isNotEmpty).toList(),
                {
                  ...specifications,
                  'group_code': groupCode,
                  'category': category,
                  'maintenance_profile': const [
                    {'type': 'Troca de óleo', 'interval_km': 10000},
                    {'type': 'Óleo e filtros', 'interval_km': 10000},
                    {'type': 'Revisão completa', 'interval_km': 20000},
                  ],
                  if (rentalConditions.text.trim().isNotEmpty)
                    'rental_conditions': rentalConditions.text.trim(),
                },
                int.tryParse(year.text),
                crlvCode.text,
                renavam.text,
                chassis.text,
                plate.text,
                crlvFileName,
                crlvBytes,
                ownPhotoName,
                ownPhotoBytes,
                vehicleCondition,
                int.tryParse(currentOdometer.text) ?? 0,
                int.tryParse(lastServiceOdometer.text),
              ),
            );
          }

          final steps = [
            Step(
              title: const Text('Grupo e tipo'),
              isActive: step >= 0,
              content: Column(
                children: [
                  if (groups.isNotEmpty)
                    DropdownButtonFormField<String>(
                      initialValue: groupId,
                      decoration: const InputDecoration(
                        labelText: 'Grupo do veículo',
                      ),
                      items: [
                        for (final group in groups)
                          DropdownMenuItem(
                            value: group['id'] as String,
                            child: SizedBox(
                              width: 360,
                              child: Text(
                                group['name'] as String? ?? 'Grupo',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                      ],
                      onChanged: (value) {
                        final selected = groups.firstWhere(
                          (group) => group['id'] == value,
                        );
                        setDialogState(() {
                          groupId = value;
                          groupCode = selected['code']?.toString() ?? groupCode;
                          type = selected['vehicle_type'] as String? ?? 'car';
                          if (price.text.isEmpty &&
                              selected['suggested_price_per_day'] != null) {
                            price.text =
                                '${selected['suggested_price_per_day']}';
                          }
                        });
                      },
                    ),
                  if (groups.isEmpty)
                    DropdownButtonFormField<String>(
                      initialValue: groupCode,
                      decoration: const InputDecoration(
                        labelText: 'Grupo do veículo',
                      ),
                      items: const [
                        DropdownMenuItem(value: 'A', child: Text('Grupo A')),
                        DropdownMenuItem(value: 'B', child: Text('Grupo B')),
                        DropdownMenuItem(value: 'C', child: Text('Grupo C')),
                      ],
                      onChanged: (value) =>
                          setDialogState(() => groupCode = value ?? groupCode),
                    ),
                  DropdownButtonFormField<String>(
                    initialValue: type,
                    decoration: const InputDecoration(
                      labelText: 'Tipo de veículo',
                    ),
                    items: const [
                      DropdownMenuItem(value: 'car', child: Text('Carro')),
                      DropdownMenuItem(
                        value: 'motorcycle',
                        child: Text('Motocicleta'),
                      ),
                      DropdownMenuItem(
                        value: 'bicycle',
                        child: Text('Bicicleta'),
                      ),
                      DropdownMenuItem(
                        value: 'quadricycle',
                        child: Text('Quadriciclo'),
                      ),
                    ],
                    onChanged: (value) =>
                        setDialogState(() => type = value ?? 'car'),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: category,
                    decoration: const InputDecoration(labelText: 'Categoria'),
                    items: const [
                      DropdownMenuItem(value: 'hatch', child: Text('Hatch')),
                      DropdownMenuItem(value: 'sedan', child: Text('Sedan')),
                      DropdownMenuItem(value: 'suv', child: Text('SUV')),
                      DropdownMenuItem(value: 'pickup', child: Text('Picape')),
                      DropdownMenuItem(value: 'truck', child: Text('Caminhão')),
                      DropdownMenuItem(value: 'van', child: Text('Van')),
                    ],
                    onChanged: (value) =>
                        setDialogState(() => category = value ?? 'hatch'),
                  ),
                ],
              ),
            ),
            Step(
              title: const Text('Modelo'),
              isActive: step >= 1,
              content: Column(
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: brandOptions.contains(brand.text)
                        ? brand.text
                        : 'Outra',
                    decoration: const InputDecoration(labelText: 'Marca'),
                    items: [
                      for (final option in brandOptions)
                        DropdownMenuItem(value: option, child: Text(option)),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      setDialogState(() {
                        brand.text = value == 'Outra' ? '' : value;
                        suggestions = const [];
                        model.clear();
                      });
                    },
                  ),
                  if (brand.text.trim().isEmpty || brand.text == 'Outra')
                    TextField(
                      controller: model,
                      decoration: const InputDecoration(labelText: 'Modelo'),
                    )
                  else
                    DropdownButtonFormField<String>(
                      initialValue: modelOptions().contains(model.text)
                          ? model.text
                          : null,
                      decoration: const InputDecoration(labelText: 'Modelo'),
                      items: [
                        for (final option in modelOptions())
                          DropdownMenuItem(
                            value: option,
                            child: Text(
                              option,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (value) {
                        final selected = suggestions
                            .where((item) => item['model']?.toString() == value)
                            .firstOrNull;
                        setDialogState(() {
                          model.text = value ?? '';
                          if (selected != null) {
                            photoUrls = [
                              for (final url
                                  in (selected['photo_urls']
                                          as List<dynamic>? ??
                                      const []))
                                url.toString(),
                            ];
                            specifications =
                                (selected['specifications']
                                    as Map<String, dynamic>?) ??
                                const {};
                          }
                        });
                      },
                    ),
                  DropdownButtonFormField<int>(
                    initialValue: int.tryParse(year.text),
                    decoration: const InputDecoration(
                      labelText: 'Ano do modelo',
                    ),
                    items: [
                      for (var value = currentYear + 1; value >= 1980; value--)
                        DropdownMenuItem(value: value, child: Text('$value')),
                    ],
                    onChanged: (value) => setDialogState(
                      () => year.text = value?.toString() ?? '',
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: searchCatalog,
                      icon: const Icon(Icons.search),
                      label: const Text('Buscar modelo e especificações'),
                    ),
                  ),
                  if (brand.text.trim().isNotEmpty &&
                      model.text.trim().isNotEmpty)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () async {
                          final query = Uri.encodeQueryComponent(
                            '${brand.text} ${model.text} ${year.text} manual proprietário',
                          );
                          await launchUrl(
                            Uri.parse('https://www.google.com/search?q=$query'),
                            mode: LaunchMode.externalApplication,
                          );
                        },
                        icon: const Icon(Icons.menu_book_outlined),
                        label: const Text('Consultar manual online'),
                      ),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await FilePicker.platform.pickFiles(
                          type: FileType.image,
                          withData: true,
                        );
                        if (picked != null &&
                            picked.files.single.bytes != null) {
                          setDialogState(() {
                            ownPhotoName = picked.files.single.name;
                            ownPhotoBytes = picked.files.single.bytes;
                            photoUrls = [...photoUrls, ''];
                          });
                        }
                      },
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: Text(
                        ownPhotoName == null
                            ? 'Adicionar foto do veículo'
                            : 'Foto adicionada: $ownPhotoName',
                      ),
                    ),
                  ),
                  if (searching)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: LinearProgressIndicator(),
                    ),
                  if (!searching &&
                      modelOptions().isEmpty &&
                      brand.text.trim().isNotEmpty)
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Nenhum modelo catalogado. Informe o modelo manualmente.',
                      ),
                    ),
                  if (photoUrls.isNotEmpty)
                    SizedBox(
                      height: 90,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: photoUrls.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, index) => ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.network(
                            photoUrls[index],
                            width: 120,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                const Icon(Icons.broken_image),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Step(
              title: const Text('Documentos e preço'),
              isActive: step >= 2,
              content: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: crlvCode,
                    decoration: const InputDecoration(
                      labelText: 'Código do CRLV',
                    ),
                  ),
                  TextField(
                    controller: renavam,
                    decoration: const InputDecoration(labelText: 'RENAVAM'),
                  ),
                  TextField(
                    controller: chassis,
                    decoration: const InputDecoration(labelText: 'Chassi'),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: vehicleCondition,
                    decoration: const InputDecoration(
                      labelText: 'Condição do veículo',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'new',
                        child: Text('Veículo novo'),
                      ),
                      DropdownMenuItem(
                        value: 'used',
                        child: Text('Veículo usado'),
                      ),
                    ],
                    onChanged: (value) =>
                        setDialogState(() => vehicleCondition = value ?? 'new'),
                  ),
                  TextField(
                    controller: plate,
                    decoration: const InputDecoration(labelText: 'Placa'),
                  ),
                  TextField(
                    controller: currentOdometer,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Quilometragem atual',
                    ),
                  ),
                  if (vehicleCondition == 'used')
                    TextField(
                      controller: lastServiceOdometer,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Km da última revisão',
                      ),
                    ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await FilePicker.platform.pickFiles(
                        type: FileType.custom,
                        allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
                        withData: true,
                      );
                      if (picked != null && picked.files.single.bytes != null)
                        setDialogState(() {
                          crlvFileName = picked.files.single.name;
                          crlvBytes = picked.files.single.bytes;
                        });
                    },
                    icon: const Icon(Icons.attach_file),
                    label: Text(
                      crlvFileName == null
                          ? 'Anexar CRLV (PDF ou imagem)'
                          : 'CRLV: $crlvFileName',
                    ),
                  ),
                  TextField(
                    controller: price,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Diária (R\$)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: rentalConditions,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Condições exibidas no card do veículo',
                      hintText:
                          'Ex.: diária de 24h, devolução lavado, caução...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (ownPhotoBytes != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.memory(
                          Uint8List.fromList(ownPhotoBytes!),
                          height: 130,
                          width: double.infinity,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  if (photoUrls.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        '${photoUrls.length} foto(s) sugerida(s) encontrada(s). Você poderá substituir por fotos próprias após o cadastro.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  const SizedBox(height: 8),
                  Text('Tipo: $type'),
                  Text('Modelo: ${brand.text} ${model.text}'),
                ],
              ),
            ),
          ];

          return AlertDialog(
            title: Row(
              children: [
                const Expanded(child: Text('Cadastro de veículo da frota')),
                IconButton(
                  tooltip: 'Fechar',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(dialogContext).pop(),
                ),
              ],
            ),
            content: SizedBox(
              width: 560,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 560),
                child: SingleChildScrollView(
                  child: Stepper(
                    currentStep: step,
                    physics: const ClampingScrollPhysics(),
                    onStepTapped: (value) => setDialogState(() => step = value),
                    onStepContinue: () {
                      if (step < steps.length - 1) {
                        setDialogState(() => step += 1);
                      } else {
                        finish();
                      }
                    },
                    onStepCancel: () {
                      if (step > 0) {
                        setDialogState(() => step -= 1);
                      } else {
                        Navigator.of(dialogContext).pop();
                      }
                    },
                    controlsBuilder: (context, details) => Row(
                      children: [
                        FilledButton(
                          onPressed: details.onStepContinue,
                          child: Text(
                            step == steps.length - 1
                                ? 'Salvar veículo'
                                : 'Avançar',
                          ),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: details.onStepCancel,
                          child: Text(step == 0 ? 'Cancelar' : 'Voltar'),
                        ),
                      ],
                    ),
                    steps: steps,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _RentalDashboardData {
  final List<Map<String, dynamic>> companies;
  final List<Map<String, dynamic>> vehicles;
  final List<Map<String, dynamic>> groups;
  final List<Map<String, dynamic>> plans;
  final List<Map<String, dynamic>> items;
  final List<Map<String, dynamic>> reservations;
  final List<Map<String, dynamic>> maintenance;
  const _RentalDashboardData({
    required this.companies,
    this.vehicles = const [],
    this.groups = const [],
    this.plans = const [],
    this.items = const [],
    this.reservations = const [],
    this.maintenance = const [],
  });
}

class _Metric extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  const _Metric({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 210,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: color.withValues(alpha: .12),
              foregroundColor: color,
              child: Icon(icon),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: Theme.of(context).textTheme.bodySmall),
                  Text(
                    value,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _VehicleTile extends StatelessWidget {
  final Map<String, dynamic> vehicle;
  final VoidCallback? onEdit;
  final VoidCallback? onMaintenance;
  final VoidCallback? onBlock;
  final VoidCallback? onRelease;
  const _VehicleTile({
    required this.vehicle,
    this.onEdit,
    this.onMaintenance,
    this.onBlock,
    this.onRelease,
  });
  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              _VehicleThumb(vehicle: vehicle),
              Positioned(
                top: 8,
                right: 8,
                child: _StatusChip(
                  status: vehicle['status']?.toString() ?? 'available',
                ),
              ),
              if (vehicle['maintenance_alert'] != null)
                Positioned(
                  left: 8,
                  top: 8,
                  child: Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      vehicle['maintenance_alert'] == 'overdue'
                          ? 'Revisão vencida'
                          : 'Revisão próxima',
                      style: const TextStyle(fontSize: 10),
                    ),
                    backgroundColor:
                        (vehicle['maintenance_alert'] == 'overdue'
                                ? Colors.red
                                : Colors.amber)
                            .withValues(alpha: .92),
                    side: BorderSide.none,
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${vehicle['brand'] ?? ''} ${vehicle['model'] ?? ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${vehicle['plate'] ?? 'Sem placa'} • ${vehicle['vehicle_type'] ?? 'car'}',
                      style: Theme.of(context).textTheme.bodySmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (onEdit != null)
                    IconButton(
                      tooltip: 'Editar veículo',
                      onPressed: onEdit,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                    ),
                ],
              ),
              Builder(
                builder: (context) {
                  final specs = vehicle['specifications'] is Map
                      ? Map<String, dynamic>.from(
                          vehicle['specifications'] as Map,
                        )
                      : const <String, dynamic>{};
                  final ipva = specs['ipva_due_at']?.toString();
                  final returnAt = specs['rental_return_at']?.toString();
                  if (ipva == null && returnAt == null)
                    return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      [
                        if (ipva != null && ipva.isNotEmpty) 'IPVA: $ipva',
                        if (returnAt != null && returnAt.isNotEmpty)
                          'Retorno: $returnAt',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  );
                },
              ),
              TextButton.icon(
                onPressed: onMaintenance,
                icon: const Icon(Icons.build_outlined, size: 16),
                label: const Text('Revisões'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 28),
                ),
              ),
              if (onBlock != null)
                TextButton.icon(
                  onPressed: onBlock,
                  icon: const Icon(Icons.block_outlined, size: 16),
                  label: const Text('Bloquear para revisão'),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.red,
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 28),
                  ),
                ),
              if (onRelease != null)
                TextButton.icon(
                  onPressed: onRelease,
                  icon: const Icon(Icons.check_circle_outline, size: 16),
                  label: const Text('Concluir revisão e liberar'),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.green.shade700,
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 28),
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _VehicleThumb extends StatelessWidget {
  final Map<String, dynamic> vehicle;
  final double? size;
  const _VehicleThumb({required this.vehicle, this.size});
  @override
  Widget build(BuildContext context) {
    final photos = (vehicle['photo_urls'] as List<dynamic>?) ?? const [];
    final url = photos.isNotEmpty ? photos.first.toString() : '';
    final fallback = Container(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Icon(Icons.directions_car_outlined, size: size == null ? 42 : 28),
    );
    if (url.isEmpty)
      return SizedBox(width: size, height: size, child: fallback);
    return Image.network(
      url,
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => fallback,
    );
  }
}

class _StatusChip extends StatelessWidget {
  final String status;
  const _StatusChip({required this.status});
  @override
  Widget build(BuildContext context) {
    final normalized = status.toLowerCase();
    final (label, color) = switch (normalized) {
      'reserved' => ('Em locação', Colors.indigo),
      'maintenance' => ('Manutenção', Colors.orange),
      'blocked' => ('Bloqueado', Colors.red),
      _ => ('Disponível', Colors.green),
    };
    return Chip(
      label: Text(label, style: TextStyle(color: color, fontSize: 11)),
      backgroundColor: color.withValues(alpha: .12),
      side: BorderSide.none,
      visualDensity: VisualDensity.compact,
    );
  }
}

class _CompanyForm {
  final String name,
      address,
      cnpj,
      responsibleName,
      documentType,
      documentNumber;
  final String? logoName;
  final List<int>? logoBytes;
  const _CompanyForm(
    this.name,
    this.address,
    this.cnpj,
    this.responsibleName,
    this.documentType,
    this.documentNumber,
    this.logoName,
    this.logoBytes,
  );
}

class _VehicleForm {
  final String type, brand, model;
  final double price;
  final int? year;
  final String? groupId;
  final List<String> photoUrls;
  final Map<String, dynamic> specifications;
  final int? manufactureYear;
  final String crlvCode;
  final String renavam;
  final String chassis;
  final String plate;
  final String? crlvFileName;
  final List<int>? crlvBytes;
  final String? ownPhotoName;
  final List<int>? ownPhotoBytes;
  final String vehicleCondition;
  final int currentOdometer;
  final int? lastServiceOdometer;
  const _VehicleForm(
    this.type,
    this.brand,
    this.model,
    this.price,
    this.year,
    this.groupId,
    this.photoUrls,
    this.specifications,
    this.manufactureYear,
    this.crlvCode,
    this.renavam,
    this.chassis,
    this.plate,
    this.crlvFileName,
    this.crlvBytes,
    this.ownPhotoName,
    this.ownPhotoBytes, [
    this.vehicleCondition = 'new',
    this.currentOdometer = 0,
    this.lastServiceOdometer,
  ]);
}
