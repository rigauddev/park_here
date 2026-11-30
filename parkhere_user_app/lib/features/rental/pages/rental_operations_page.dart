import 'package:flutter/material.dart';

import '../../../core/services/local_storage_service.dart';
import '../services/rental_service.dart';
import 'rental_reservations_page.dart';

/// Painel operacional da locadora. Gestão comercial/frota permanece em
/// [RentalManagementPage]; aqui a equipe acompanha retirada, devolução e a
/// revisão obrigatória antes da nova disponibilidade.
class RentalOperationsPage extends StatefulWidget {
  final String? companyId;

  const RentalOperationsPage({super.key, this.companyId});

  @override
  State<RentalOperationsPage> createState() => _RentalOperationsPageState();
}

class _RentalOperationsPageState extends State<RentalOperationsPage> {
  final _service = RentalService();
  late Future<_RentalOperationData> _future;
  DateTime _selectedDay = DateUtils.dateOnly(DateTime.now());

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_RentalOperationData> _load() async {
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null || token.isEmpty) throw Exception('Sessão expirada.');
    final allCompanies = await _service.companies(token);
    final companies = widget.companyId == null
        ? allCompanies
        : allCompanies
              .where((company) => company['id']?.toString() == widget.companyId)
              .toList();
    final results = await Future.wait([_service.reservations(token)]);
    final reservations = results.single
        .where(
          (row) =>
              companies.any((company) => company['id'] == row['company_id']),
        )
        .toList();
    final vehicleLists = await Future.wait(
      companies.map(
        (company) => _service.vehicles(company['id'].toString(), token),
      ),
    );
    return _RentalOperationData(
      token: token,
      companies: companies,
      reservations: reservations,
      vehicles: vehicleLists.expand((items) => items).toList(),
    );
  }

  bool _sameDay(Object? value, DateTime day) {
    final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    return date != null && DateUtils.isSameDay(date, day);
  }

  String _labelDate(DateTime date) =>
      '${const ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'][date.weekday - 1]}, ${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}';

  String _vehicleLabel(Map<String, dynamic> reservation) {
    final name = reservation['vehicle_name']?.toString();
    return name?.trim().isNotEmpty == true ? name! : 'Veículo da reserva';
  }

  Future<void> _completeInspection(
    _RentalOperationData data,
    Map<String, dynamic> vehicle,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Concluir revisão breve'),
        content: Text(
          'Confirmar que ${vehicle['brand'] ?? ''} ${vehicle['model'] ?? ''} foi conferido, lavado quando necessário e pode voltar à disponibilidade?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Liberar veículo'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _service.completeVehicleInspection(
        vehicleId: vehicle['id'].toString(),
        token: data.token,
      );
      if (mounted) {
        setState(() => _future = _load());
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Revisão concluída. Veículo disponível para locação.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível concluir a revisão: $error'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Operação da frota'),
      actions: [
        IconButton(
          onPressed: () => setState(() => _future = _load()),
          icon: const Icon(Icons.refresh),
          tooltip: 'Atualizar',
        ),
      ],
    ),
    body: FutureBuilder<_RentalOperationData>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Não foi possível carregar a operação.\n${snapshot.error}',
              ),
            ),
          );
        }
        return _content(context, snapshot.data!);
      },
    ),
  );

  Widget _content(BuildContext context, _RentalOperationData data) {
    final dayReservations = data.reservations
        .where(
          (row) =>
              _sameDay(row['start_date'], _selectedDay) ||
              _sameDay(row['end_date'], _selectedDay),
        )
        .toList();
    final todayPickups = dayReservations
        .where(
          (row) =>
              _sameDay(row['start_date'], _selectedDay) &&
              row['status'] == 'confirmed',
        )
        .toList();
    final todayReturns = dayReservations
        .where(
          (row) =>
              _sameDay(row['end_date'], _selectedDay) &&
              row['status'] == 'checked_in',
        )
        .toList();
    final inspections = data.vehicles
        .where((row) => row['status'] == 'inspection')
        .toList();
    final inUse = data.reservations
        .where((row) => row['status'] == 'checked_in')
        .length;
    final compact = MediaQuery.sizeOf(context).width < 760;
    return RefreshIndicator(
      onRefresh: () async => setState(() => _future = _load()),
      child: ListView(
        padding: EdgeInsets.all(compact ? 16 : 28),
        children: [
          Text(
            'Operação da frota',
            style: Theme.of(
              context,
            ).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          const Text(
            'Retiradas, devoluções e revisão breve em uma única fila operacional.',
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _metric(
                'Retiradas',
                '${todayPickups.length}',
                Icons.key_outlined,
                Colors.blue,
              ),
              _metric(
                'Em locação',
                '$inUse',
                Icons.directions_car_filled_outlined,
                Colors.indigo,
              ),
              _metric(
                'Devoluções',
                '${todayReturns.length}',
                Icons.assignment_return_outlined,
                Colors.orange,
              ),
              _metric(
                'Aguardando revisão',
                '${inspections.length}',
                Icons.cleaning_services_outlined,
                Colors.teal,
              ),
            ],
          ),
          const SizedBox(height: 20),
          _dateStrip(data),
          const SizedBox(height: 20),
          LayoutBuilder(
            builder: (context, constraints) {
              final stacked = constraints.maxWidth < 980;
              final pickup = _queueCard(
                'Retiradas de ${_labelDate(_selectedDay)}',
                todayPickups,
                Icons.login,
                'Abrir atendimento',
              );
              final returns = _queueCard(
                'Devoluções de ${_labelDate(_selectedDay)}',
                todayReturns,
                Icons.logout,
                'Registrar devolução',
              );
              if (stacked) {
                return Column(
                  children: [pickup, const SizedBox(height: 16), returns],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: pickup),
                  const SizedBox(width: 16),
                  Expanded(child: returns),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          _inspectionCard(data, inspections),
        ],
      ),
    );
  }

  Widget _metric(String label, String value, IconData icon, Color color) =>
      SizedBox(
        width: 205,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: color.withValues(alpha: .12),
                  child: Icon(icon, color: color),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label),
                    Text(
                      value,
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );

  Widget _dateStrip(_RentalOperationData data) {
    final start = _selectedDay.subtract(const Duration(days: 3));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            IconButton(
              onPressed: () => setState(
                () => _selectedDay = _selectedDay.subtract(
                  const Duration(days: 7),
                ),
              ),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.spaceAround,
                spacing: 4,
                runSpacing: 8,
                children: List.generate(7, (index) {
                  final day = start.add(Duration(days: index));
                  final count = data.reservations
                      .where((row) => _sameDay(row['start_date'], day))
                      .length;
                  final selected = DateUtils.isSameDay(day, _selectedDay);
                  return InkWell(
                    onTap: () => setState(() => _selectedDay = day),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 72,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color: selected
                            ? Theme.of(context).colorScheme.primary
                            : null,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                      child: Column(
                        children: [
                          Text(
                            _labelDate(day),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: selected ? Colors.white : null,
                            ),
                          ),
                          Text(
                            '$count reserva${count == 1 ? '' : 's'}',
                            style: TextStyle(
                              fontSize: 11,
                              color: selected ? Colors.white : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ),
            ),
            IconButton(
              onPressed: () => setState(
                () => _selectedDay = _selectedDay.add(const Duration(days: 7)),
              ),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      ),
    );
  }

  Widget _queueCard(
    String title,
    List<Map<String, dynamic>> rows,
    IconData icon,
    String action,
  ) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Chip(label: Text('${rows.length}')),
            ],
          ),
          const Divider(),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Text('Nenhuma operação nesta fila.'),
            )
          else
            ...rows.map(
              (row) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(
                  child: Icon(Icons.directions_car_outlined),
                ),
                title: Text(_vehicleLabel(row)),
                subtitle: Text(
                  'Reserva ${row['id'].toString().substring(0, 8).toUpperCase()} · ${row['payment_status'] == 'paid' ? 'Pagamento integral' : 'Taxa paga'}',
                ),
                trailing: OutlinedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          RentalReservationsPage(companyId: widget.companyId),
                    ),
                  ),
                  child: Text(action),
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _inspectionCard(
    _RentalOperationData data,
    List<Map<String, dynamic>> inspections,
  ) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Revisão e preparação para próxima locação',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          const Text(
            'Depois da devolução, confira itens, lavagem e ocorrências antes de liberar o veículo.',
          ),
          const SizedBox(height: 12),
          if (inspections.isEmpty)
            const Text('Nenhum veículo aguardando revisão.')
          else
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: inspections
                  .map(
                    (vehicle) => SizedBox(
                      width: 310,
                      child: ListTile(
                        tileColor: Colors.orange.withValues(alpha: .08),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        leading: const Icon(
                          Icons.cleaning_services_outlined,
                          color: Colors.orange,
                        ),
                        title: Text(
                          '${vehicle['brand'] ?? ''} ${vehicle['model'] ?? ''}',
                        ),
                        subtitle: Text(
                          vehicle['plate']?.toString() ?? 'Sem placa',
                        ),
                        trailing: FilledButton(
                          onPressed: () => _completeInspection(data, vehicle),
                          child: const Text('Liberar'),
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
        ],
      ),
    ),
  );
}

class _RentalOperationData {
  final String token;
  final List<Map<String, dynamic>> companies;
  final List<Map<String, dynamic>> reservations;
  final List<Map<String, dynamic>> vehicles;
  const _RentalOperationData({
    required this.token,
    required this.companies,
    required this.reservations,
    required this.vehicles,
  });
}
