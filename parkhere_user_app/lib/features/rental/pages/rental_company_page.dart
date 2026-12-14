import 'package:flutter/material.dart';

import '../../../core/services/local_storage_service.dart';
import '../services/rental_service.dart';

class RentalCompanyPage extends StatefulWidget {
  final Map<String, dynamic> company;

  const RentalCompanyPage({super.key, required this.company});

  @override
  State<RentalCompanyPage> createState() => _RentalCompanyPageState();
}

class _RentalCompanyPageState extends State<RentalCompanyPage> {
  final _service = RentalService();
  late Future<_RentalPageData> _future;
  List<Map<String, dynamic>>? _filteredVehicles;
  String? _periodLabel;
  DateTimeRange? _selectedPeriod;
  TimeOfDay? _pickupTime;
  TimeOfDay? _returnTime;
  String? _expandedVehicleId;
  bool _loadingAvailability = false;

  Map<String, dynamic> _asMap(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

  List<dynamic> _asList(dynamic value) => value is List ? value : const [];

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_RentalPageData> _load() async {
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null) throw Exception('Sessão expirada.');
    final companyId = widget.company['id'] as String;
    final results = await Future.wait([
      _service.vehicles(companyId, token),
      _service.groups(companyId, token),
      _service.plans(companyId, token),
      _service.items(companyId, token),
      _service.companies(token),
    ]);
    final companies = results[4];
    final configuredCompany = companies
        .cast<Map<String, dynamic>?>()
        .firstWhere(
          (item) => item?['id']?.toString() == companyId,
          orElse: () => null,
        );
    return _RentalPageData(
      vehicles: results[0],
      groups: results[1],
      plans: results[2],
      items: results[3],
      company: configuredCompany ?? widget.company,
    );
  }

  @override
  Widget build(BuildContext context) {
    final company = widget.company;
    return Scaffold(
      appBar: AppBar(title: Text(company['name'] as String? ?? 'Locadora')),
      body: RefreshIndicator(
        onRefresh: () async => setState(() => _future = _load()),
        child: FutureBuilder<_RentalPageData>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return ListView(
                children: [
                  const SizedBox(height: 120),
                  Center(child: Text('${snapshot.error}')),
                ],
              );
            }
            final data = snapshot.data!;
            final vehicles = _filteredVehicles ?? data.vehicles;
            return LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 1180
                    ? 3
                    : constraints.maxWidth >= 760
                    ? 2
                    : 1;
                final contentWidth = constraints.maxWidth - 32;
                final cardWidth =
                    (contentWidth - (16 * (columns - 1))) / columns;
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _hero(context, company, data, vehicles.length),
                    const SizedBox(height: 20),
                    Text(
                      _selectedPeriod == null
                          ? 'Escolha o veículo que mais combina com sua viagem'
                          : 'Veículos disponíveis no período escolhido',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _selectedPeriod == null
                          ? 'Defina retirada e devolução para ver a disponibilidade em tempo real.'
                          : 'A frota abaixo já considera reservas e a janela de revisão do veículo.',
                    ),
                    const SizedBox(height: 16),
                    if (_loadingAvailability)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 16),
                        child: LinearProgressIndicator(),
                      ),
                    if (vehicles.isEmpty) _emptyAvailability(context),
                    if (vehicles.isNotEmpty)
                      Wrap(
                        spacing: 16,
                        runSpacing: 16,
                        children: [
                          for (final vehicle in vehicles)
                            SizedBox(
                              width: cardWidth,
                              child: _vehicleCard(context, vehicle, data: data),
                            ),
                        ],
                      ),
                    if (_periodLabel != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Text(
                          'Disponibilidade: $_periodLabel',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _hero(
    BuildContext context,
    Map<String, dynamic> company,
    _RentalPageData data,
    int vehicleCount,
  ) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              company['name'] as String? ?? 'Locadora',
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(company['address'] as String? ?? 'Endereço não informado'),
            const SizedBox(height: 18),
            LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < 640;
                final fields = [
                  _periodField(
                    context,
                    icon: Icons.login_outlined,
                    title: 'Retirada',
                    value: _selectedPeriod == null
                        ? 'Escolha a data e a hora'
                        : _dateTime(_selectedPeriod!.start, _pickupTime),
                    onTap: _loadingAvailability
                        ? null
                        : () => _selectPickup(data),
                  ),
                  if (!compact || _pickupTime != null)
                    _periodField(
                      context,
                      icon: Icons.logout_outlined,
                      title: 'Devolução',
                      value: _returnTime == null
                          ? 'Escolha a data e a hora'
                          : _dateTime(_selectedPeriod!.end, _returnTime),
                      onTap: _pickupTime == null || _loadingAvailability
                          ? null
                          : () => _selectReturnAndSearch(data),
                    ),
                ];
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ...fields.map(
                      (field) => SizedBox(
                        width: compact ? double.infinity : 250,
                        child: field,
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: _loadingAvailability
                          ? null
                          : _pickupTime == null
                          ? () => _selectPickup(data)
                          : () => _selectReturnAndSearch(data),
                      icon: const Icon(Icons.search),
                      label: Text(
                        _pickupTime == null
                            ? 'Informar retirada'
                            : _returnTime == null
                            ? 'Informar devolução'
                            : 'Atualizar veículos',
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            Text(
              _selectedPeriod == null
                  ? 'Informe o período para consultar veículos livres.'
                  : '$vehicleCount veículo(s) disponível(is) neste período.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _periodField(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String value,
    required VoidCallback? onTap,
  }) => Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Ink(
        decoration: BoxDecoration(
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.labelMedium),
                    const SizedBox(height: 2),
                    Text(value, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              const Icon(Icons.edit_calendar_outlined, size: 18),
            ],
          ),
        ),
      ),
    ),
  );

  Future<void> _selectPickup(_RentalPageData data) async {
    final date = await showDatePicker(
      context: context,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDate: _selectedPeriod?.start ?? DateTime.now(),
      helpText: 'Data de retirada',
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: _pickupTime ?? const TimeOfDay(hour: 9, minute: 0),
      helpText: 'Hora de retirada',
    );
    if (time == null || !mounted) return;
    setState(() {
      _selectedPeriod = DateTimeRange(start: date, end: date);
      _pickupTime = time;
      _returnTime = null;
      _filteredVehicles = null;
      _periodLabel = null;
    });
  }

  Future<void> _selectReturnAndSearch(_RentalPageData data) async {
    final pickupDate = _selectedPeriod?.start;
    final pickupTime = _pickupTime;
    if (pickupDate == null || pickupTime == null) {
      await _selectPickup(data);
      return;
    }
    final date = await showDatePicker(
      context: context,
      firstDate: pickupDate,
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDate: _selectedPeriod?.end ?? pickupDate,
      helpText: 'Data de devolução',
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: _returnTime ?? pickupTime,
      helpText: 'Hora de devolução',
    );
    if (time == null || !mounted) return;
    final start = DateTime(
      pickupDate.year,
      pickupDate.month,
      pickupDate.day,
      pickupTime.hour,
      pickupTime.minute,
    );
    final end = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    if (!end.isAfter(start)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('A devolução deve ser posterior à retirada.'),
        ),
      );
      return;
    }
    await _searchAvailability(
      data,
      period: DateTimeRange(start: pickupDate, end: date),
      pickup: pickupTime,
      returned: time,
    );
  }

  Future<void> _searchAvailability(
    _RentalPageData data, {
    required DateTimeRange period,
    required TimeOfDay pickup,
    required TimeOfDay returned,
  }) async {
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null || !mounted) return;
    final start = DateTime(
      period.start.year,
      period.start.month,
      period.start.day,
      pickup.hour,
      pickup.minute,
    );
    final end = DateTime(
      period.end.year,
      period.end.month,
      period.end.day,
      returned.hour,
      returned.minute,
    );
    setState(() => _loadingAvailability = true);
    try {
      final available = await _service.availableVehicles(
        companyId: widget.company['id'] as String,
        token: token,
        start: start,
        end: end,
      );
      if (!mounted) return;
      setState(() {
        _filteredVehicles = available;
        _selectedPeriod = period;
        _pickupTime = pickup;
        _returnTime = returned;
        _periodLabel =
            '${_dateTime(period.start, pickup)} até ${_dateTime(period.end, returned)}';
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível consultar disponibilidade: $error'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _loadingAvailability = false);
      }
    }
  }

  Future<void> _showReservationDialog(
    _RentalPageData data, {
    Map<String, dynamic>? initialVehicle,
    DateTimeRange? initialRange,
    TimeOfDay? initialPickupTime,
    TimeOfDay? initialReturnTime,
  }) async {
    Map<String, dynamic>? vehicle = initialVehicle;
    if (vehicle == null) return;
    final plan = data.plans.cast<Map<String, dynamic>?>().firstWhere(
      (item) =>
          item?['group_id']?.toString() == vehicle?['group_id']?.toString() ||
          item?['group_id'] == null,
      orElse: () => null,
    );
    final companySettings = _asMap(data.company['settings']);
    final configuredProtections =
        (_asList(companySettings['protection_options']).isNotEmpty
                ? _asList(companySettings['protection_options'])
                : _asList(plan?['protection_options']))
            .whereType<Map<String, dynamic>>()
            .toList();
    final protections = configuredProtections.isEmpty
        ? <Map<String, dynamic>>[
            {
              'code': 'basic',
              'name': 'Proteção básica',
              'description': 'Cobertura obrigatória',
              'price_per_day': 0,
              'mandatory': true,
            },
          ]
        : configuredProtections;
    String protectionCode = 'basic';
    final reservationFeeMode =
        companySettings['reservation_fee_mode']?.toString() ??
        plan?['reservation_fee_mode']?.toString() ??
        'percentage';
    final configuredReservationFee =
        (companySettings['reservation_fee_value'] as num?)?.toDouble() ??
        (plan?['reservation_fee_value'] as num?)?.toDouble() ??
        (plan?['reservation_fee_percent'] as num?)?.toDouble() ??
        0;
    String paymentMode = configuredReservationFee > 0
        ? 'reservation_fee'
        : 'full';
    bool termsAccepted = false;
    DateTimeRange? range = initialRange;
    TimeOfDay? pickupTime = initialPickupTime;
    TimeOfDay? returnTime = initialReturnTime;
    final selectedItems = <String>{};
    String? createdReservationId;
    final companyId = widget.company['id'] as String;
    final token = (await LocalStorageService().getTokens())['access'];
    if (!mounted || token == null) return;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final days = range == null
              ? 0
              : ((() {
                  final start = DateTime(
                    range!.start.year,
                    range!.start.month,
                    range!.start.day,
                    pickupTime?.hour ?? 0,
                    pickupTime?.minute ?? 0,
                  );
                  final end = DateTime(
                    range!.end.year,
                    range!.end.month,
                    range!.end.day,
                    returnTime?.hour ?? pickupTime?.hour ?? 0,
                    returnTime?.minute ?? pickupTime?.minute ?? 0,
                  );
                  final hours = end.difference(start).inMinutes / 60;
                  return hours <= 0 ? 1 : (hours / 24).ceil();
                })());
          final daily =
              (plan?['price_per_day'] as num?)?.toDouble() ??
              (vehicle?['price_per_day'] as num?)?.toDouble() ??
              0;
          final protection = protections.firstWhere(
            (item) => item['code'] == protectionCode,
            orElse: () => protections.first,
          );
          final protectionDaily =
              (protection['price_per_day'] as num?)?.toDouble() ?? 0;
          final accessoriesDaily = data.items
              .where((item) => selectedItems.contains(item['id']?.toString()))
              .fold<double>(
                0,
                (sum, item) =>
                    sum + ((item['price_per_day'] as num?)?.toDouble() ?? 0),
              );
          final estimate = days * (daily + protectionDaily + accessoriesDaily);
          final reservationFee = reservationFeeMode == 'fixed'
              ? configuredReservationFee.clamp(0, estimate).toDouble()
              : estimate * configuredReservationFee / 100;
          return AlertDialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 24,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            title: Row(
              children: [
                const CircleAvatar(child: Icon(Icons.directions_car_filled)),
                const SizedBox(width: 12),
                const Expanded(child: Text('Nova reserva de locação')),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560, maxHeight: 560),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Card(
                      color: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            const Icon(Icons.info_outline),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Veículo selecionado. Informe retirada e devolução para consultar a disponibilidade e calcular o valor.',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 150,
                      child: _photoCarousel(_asList(vehicle?['photo_urls'])),
                    ),
                    const SizedBox(height: 10),
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.directions_car_filled),
                        title: Text(
                          '${vehicle?['brand'] ?? ''} ${vehicle?['model'] ?? ''}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${vehicle?['year'] ?? ''} · R\$ ${daily.toStringAsFixed(2)} / dia',
                        ),
                        trailing: vehicle == null
                            ? const Icon(
                                Icons.warning_amber_rounded,
                                color: Colors.orange,
                              )
                            : const Icon(
                                Icons.check_circle,
                                color: Colors.green,
                              ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await showDateRangePicker(
                          context: context,
                          firstDate: DateTime.now(),
                          lastDate: DateTime.now().add(
                            const Duration(days: 365),
                          ),
                          initialDateRange: range,
                        );
                        if (picked != null) {
                          if (!context.mounted) return;
                          final pickup = await showTimePicker(
                            context: context,
                            initialTime: pickupTime ?? TimeOfDay.now(),
                            helpText: 'Horário de retirada',
                          );
                          if (pickup == null || !context.mounted) return;
                          final returned = await showTimePicker(
                            context: context,
                            initialTime: returnTime ?? pickup,
                            helpText: 'Horário de devolução',
                          );
                          if (returned != null) {
                            final selectedReturn = returned;
                            setDialogState(() {
                              range = picked;
                              pickupTime = pickup;
                              returnTime = selectedReturn;
                            });
                            try {
                              final start = DateTime(
                                picked.start.year,
                                picked.start.month,
                                picked.start.day,
                                pickup.hour,
                                pickup.minute,
                              );
                              final end = DateTime(
                                picked.end.year,
                                picked.end.month,
                                picked.end.day,
                                selectedReturn.hour,
                                selectedReturn.minute,
                              );
                              final result = await _service.availableVehicles(
                                companyId: companyId,
                                token: token,
                                start: start,
                                end: end,
                                groupId: null,
                              );
                              if (!context.mounted) return;
                              setDialogState(() {
                                final selectedId = vehicle?['id']?.toString();
                                vehicle = result
                                    .cast<Map<String, dynamic>?>()
                                    .firstWhere(
                                      (item) =>
                                          item?['id']?.toString() == selectedId,
                                      orElse: () => null,
                                    );
                              });
                            } catch (_) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Não foi possível consultar os veículos disponíveis.',
                                    ),
                                  ),
                                );
                              }
                            }
                          }
                        }
                      },
                      icon: const Icon(Icons.date_range),
                      label: Text(
                        range == null
                            ? 'Escolher data e horário'
                            : '${_dateTime(range!.start, pickupTime)} até ${_dateTime(range!.end, returnTime)}',
                      ),
                    ),
                    if (days > 0) ...[
                      const SizedBox(height: 12),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '$days ${days == 1 ? 'diária' : 'diárias'}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    'R\$ ${daily.toStringAsFixed(2)} / dia',
                                    style: const TextStyle(
                                      color: Colors.black54,
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                'R\$ ${estimate.toStringAsFixed(2)}',
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Proteção da locação',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      ...protections.map(
                        (option) => RadioListTile<String>(
                          value: option['code']?.toString() ?? 'basic',
                          groupValue: protectionCode,
                          onChanged: (value) => setDialogState(
                            () => protectionCode = value ?? 'basic',
                          ),
                          title: Text(option['name']?.toString() ?? 'Proteção'),
                          subtitle: Text(
                            "${option['description'] ?? ''} · R\$ ${((option['price_per_day'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)} / dia",
                          ),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      if (configuredReservationFee > 0)
                        SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(
                              value: 'reservation_fee',
                              label: Text('Taxa de reserva'),
                            ),
                            ButtonSegment(
                              value: 'full',
                              label: Text('Pagar tudo'),
                            ),
                          ],
                          selected: {paymentMode},
                          onSelectionChanged: (value) =>
                              setDialogState(() => paymentMode = value.first),
                        ),
                      if (data.items.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        const Text(
                          'Opcionais',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                        ...data.items.map((item) {
                          final id = item['id']?.toString() ?? '';
                          return CheckboxListTile(
                            value: selectedItems.contains(id),
                            contentPadding: EdgeInsets.zero,
                            title: Text(item['name']?.toString() ?? 'Opcional'),
                            subtitle: Text(
                              '${item['description']?.toString() ?? 'Adicional da locadora'} · R\$ ${((item['price_per_day'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)} / dia',
                            ),
                            onChanged: id.isEmpty
                                ? null
                                : (value) => setDialogState(() {
                                    if (value == true) {
                                      selectedItems.add(id);
                                    } else {
                                      selectedItems.remove(id);
                                    }
                                  }),
                          );
                        }),
                      ],
                      const SizedBox(height: 8),
                      CheckboxListTile(
                        value: termsAccepted,
                        onChanged: (value) => setDialogState(
                          () => termsAccepted = value ?? false,
                        ),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Li e aceito os termos da locação'),
                        subtitle: const Text(
                          'Devolver o veículo no prazo, nas condições registradas na vistoria e respeitar os limites contratados.',
                        ),
                        secondary: IconButton(
                          tooltip: 'Ler termos completos',
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (_) => const AlertDialog(
                              title: Text('Termos da locação'),
                              content: Text(
                                'O contrato será disponibilizado para leitura e aceite antes do pagamento.',
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.description_outlined),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (_) => const AlertDialog(
                              title: Text('Termos completos da locação'),
                              content: SingleChildScrollView(
                                child: Text(
                                  'O cliente receberá o veículo conforme a vistoria de retirada, respeitará o período contratado, os limites de quilometragem e devolverá o veículo para a vistoria final. Em caso de atraso, danos, multas ou itens faltantes, poderão ser cobrados os valores previstos no contrato.',
                                ),
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.open_in_new),
                          label: const Text('Ler termos completos'),
                        ),
                      ),
                      if (days > 0 &&
                          paymentMode == 'reservation_fee' &&
                          configuredReservationFee > 0)
                        Text(
                          'Pagamento inicial: R\$ ${reservationFee.toStringAsFixed(2)} · saldo na retirada: R\$ ${(estimate - reservationFee).toStringAsFixed(2)}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed:
                    range == null ||
                        vehicle == null ||
                        pickupTime == null ||
                        returnTime == null ||
                        !termsAccepted
                    ? null
                    : () async {
                        try {
                          final start = DateTime(
                            range!.start.year,
                            range!.start.month,
                            range!.start.day,
                            pickupTime!.hour,
                            pickupTime!.minute,
                          );
                          final end = DateTime(
                            range!.end.year,
                            range!.end.month,
                            range!.end.day,
                            returnTime!.hour,
                            returnTime!.minute,
                          );
                          if (!end.isAfter(start)) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'A devolução deve ser posterior à retirada.',
                                  ),
                                ),
                              );
                            }
                            return;
                          }
                          final created = await _service.reserve(
                            companyId: companyId,
                            vehicleId: vehicle!['id'] as String,
                            planId: null,
                            start: start,
                            end: end,
                            token: token,
                            protectionCode: protectionCode,
                            paymentMode: paymentMode,
                            termsAccepted: termsAccepted,
                            extras: selectedItems.isEmpty
                                ? null
                                : {'item_ids': selectedItems.toList()},
                          );
                          createdReservationId = created['id']?.toString();
                          if (context.mounted) Navigator.pop(context);
                        } catch (error) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Não foi possível reservar: $error',
                                ),
                              ),
                            );
                          }
                        }
                      },
                child: const Text('Criar reserva'),
              ),
            ],
          );
        },
      ),
    );
    if (createdReservationId != null && mounted) {
      await _showPaymentDialog(createdReservationId!);
    }
  }

  Future<void> _showPaymentDialog(String reservationId) async {
    String method = 'pix';
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Garantir reserva'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Escolha como deseja pagar a reserva. O pagamento será confirmado antes da retirada.',
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: method,
                decoration: const InputDecoration(
                  labelText: 'Forma de pagamento',
                ),
                items: const [
                  DropdownMenuItem(value: 'pix', child: Text('PIX')),
                  DropdownMenuItem(
                    value: 'credit_card',
                    child: Text('Cartão de crédito'),
                  ),
                  DropdownMenuItem(
                    value: 'debit_card',
                    child: Text('Cartão de débito'),
                  ),
                ],
                onChanged: (value) => setState(() => method = value ?? 'pix'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Decidir depois'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, method),
              child: const Text('Registrar forma'),
            ),
          ],
        ),
      ),
    );
    if (selected == null || !mounted) return;
    try {
      final token = (await LocalStorageService().getTokens())['access'];
      if (token == null) throw Exception('Sessão expirada.');
      final result = await _service.payReservation(
        reservationId: reservationId,
        token: token,
        method: selected,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result['payment_status']?.toString() == 'method_registered'
                ? 'Forma de pagamento registrada. Nenhuma cobrança foi realizada.'
                : 'Forma de pagamento registrada.',
          ),
        ),
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Reserva criada, mas não foi possível registrar a forma de pagamento: $error',
            ),
          ),
        );
    }
  }

  String _date(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}';

  String _dateTime(DateTime date, TimeOfDay? time) =>
      '${_date(date)} ${time?.format(context) ?? '--:--'}';

  Widget _vehicleCard(
    BuildContext context,
    Map<String, dynamic> vehicle, {
    required _RentalPageData data,
  }) {
    final photos = _asList(vehicle['photo_urls']);
    final id = vehicle['id']?.toString() ?? '';
    final expanded = _expandedVehicleId == id;
    final daily = (vehicle['price_per_day'] as num?)?.toDouble() ?? 0;
    final days =
        _selectedPeriod == null || _pickupTime == null || _returnTime == null
        ? 1
        : _daysFor(_selectedPeriod!, _pickupTime!, _returnTime!);
    final total = daily * days;
    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(
              child: Text(
                'Retirada na agência',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            const Divider(height: 24),
            Text(
              '${vehicle['brand'] ?? ''} ${vehicle['model'] ?? ''}'.trim(),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              '${vehicle['year'] ?? ''} · ${_vehicleCategory(vehicle)}',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            SizedBox(height: 180, child: _photoCarousel(photos)),
            const SizedBox(height: 12),
            if (!expanded) ...[
              if (_asMap(vehicle['specifications'])['rental_conditions'] !=
                  null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _asMap(
                      vehicle['specifications'],
                    )['rental_conditions'].toString(),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      const Text('A partir de'),
                      Text(
                        'R\$ ${daily.toStringAsFixed(2)} / dia',
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        'R\$ ${total.toStringAsFixed(2)} no total de ${days == 1 ? '1 diária' : '$days diárias'}',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Taxas aplicáveis e eventual parcelamento serão detalhados antes do pagamento.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () async {
                  if (!context.mounted) return;
                  try {
                    await _showReservationDialog(
                      data,
                      initialVehicle: vehicle,
                      initialRange: _returnTime == null
                          ? null
                          : _selectedPeriod,
                      initialPickupTime: _returnTime == null
                          ? null
                          : _pickupTime,
                      initialReturnTime: _returnTime,
                    );
                  } catch (error) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Não foi possível abrir a reserva: $error',
                        ),
                      ),
                    );
                  }
                },
                child: const Text('Reservar'),
              ),
              Align(
                alignment: Alignment.center,
                child: TextButton(
                  onPressed: id.isEmpty
                      ? null
                      : () => setState(() => _expandedVehicleId = id),
                  child: const Text('Detalhes'),
                ),
              ),
            ] else ...[
              _vehicleDetails(context, vehicle),
              Align(
                alignment: Alignment.center,
                child: TextButton.icon(
                  onPressed: () => setState(() => _expandedVehicleId = null),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Voltar'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  int _daysFor(DateTimeRange period, TimeOfDay pickup, TimeOfDay returned) {
    final start = DateTime(
      period.start.year,
      period.start.month,
      period.start.day,
      pickup.hour,
      pickup.minute,
    );
    final end = DateTime(
      period.end.year,
      period.end.month,
      period.end.day,
      returned.hour,
      returned.minute,
    );
    return (end.difference(start).inMinutes / 60 / 24).ceil().clamp(1, 365);
  }

  String _vehicleCategory(Map<String, dynamic> vehicle) {
    final specifications = _asMap(vehicle['specifications']);
    return specifications['category']?.toString() ??
        vehicle['vehicle_type']?.toString() ??
        'Veículo';
  }

  Widget _vehicleDetails(BuildContext context, Map<String, dynamic> vehicle) {
    final specs = Map<String, dynamic>.from(_asMap(vehicle['specifications']));
    final features = <({IconData icon, String label})>[
      if (specs['transmission']?.toString().toLowerCase().contains('auto') ??
          false)
        (icon: Icons.settings, label: 'Automático'),
      if (specs['air_conditioning'] == true)
        (icon: Icons.ac_unit, label: 'Ar-condicionado'),
      if (specs['power_steering'] == true)
        (icon: Icons.directions_car_outlined, label: 'Direção hidráulica'),
      if (specs['electric_windows'] == true)
        (icon: Icons.window_outlined, label: 'Vidros elétricos'),
      if (specs['abs'] == true)
        (icon: Icons.safety_check_outlined, label: 'ABS'),
      if (specs['seats'] != null)
        (icon: Icons.people_outline, label: '${specs['seats']} pessoas'),
      if (specs['trunk_liters'] != null)
        (
          icon: Icons.luggage_outlined,
          label: '${specs['trunk_liters']} L de porta-malas',
        ),
    ];
    if (features.isEmpty) {
      features.add((
        icon: Icons.info_outline,
        label: 'Detalhes a confirmar com a locadora',
      ));
    }
    final conditions = specs['rental_conditions']?.toString();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: features
              .map(
                (feature) => Container(
                  width: 142,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(feature.icon, size: 18),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          feature.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              )
              .toList(),
        ),
        if (conditions != null && conditions.trim().isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Condições da locadora',
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(conditions),
        ],
      ],
    );
  }

  Widget _emptyAvailability(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          const Icon(Icons.event_busy_outlined, size: 40),
          const SizedBox(height: 8),
          Text(
            _selectedPeriod == null
                ? 'Informe o período para ver a frota disponível.'
                : 'Não encontramos veículos livres neste período.',
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
  );

  Widget _photoCarousel(List<dynamic> photos) {
    if (photos.isEmpty)
      return const DecoratedBox(
        decoration: BoxDecoration(color: Color(0xFFEAF2FF)),
        child: Icon(Icons.directions_car_filled, size: 38),
      );
    return PageView.builder(
      itemCount: photos.length,
      itemBuilder: (_, index) => Image.network(
        photos[index].toString(),
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) =>
            const Icon(Icons.directions_car_filled, size: 38),
      ),
    );
  }
}

class _RentalPageData {
  final List<Map<String, dynamic>> vehicles;
  final List<Map<String, dynamic>> groups;
  final List<Map<String, dynamic>> plans;
  final List<Map<String, dynamic>> items;
  final Map<String, dynamic> company;

  const _RentalPageData({
    required this.vehicles,
    required this.company,
    this.groups = const [],
    this.plans = const [],
    this.items = const [],
  });
}
