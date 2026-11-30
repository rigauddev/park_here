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
    final configuredCompany = companies.cast<Map<String, dynamic>?>().firstWhere(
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
                // Em web/tablet, os grupos ocupam colunas legíveis em vez de
                // uma sequência de cards com largura total da janela.
                final isWide = constraints.maxWidth >= 760;
                final contentWidth = constraints.maxWidth - 32;
                final cardWidth = isWide
                    ? (contentWidth - 16) / 2
                    : contentWidth;
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _hero(context, company, data, vehicles.length),
                    _promotionCarousel(context, company),
                    const SizedBox(height: 20),
                    Text(
                      'Veículos disponíveis',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    if (vehicles.isEmpty)
                      const Text(
                        'Nenhum veículo disponível para o período selecionado.',
                      ),
                    if (_periodLabel != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Disponibilidade: $_periodLabel',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    if (data.groups.isNotEmpty)
                      Wrap(
                        spacing: 16,
                        runSpacing: 16,
                        children: [
                          for (final group in data.groups)
                            SizedBox(
                              width: cardWidth,
                              child: _groupCard(context, group, data, vehicles),
                            ),
                        ],
                      ),
                    if (data.groups.isEmpty)
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final vehicle in vehicles)
                            SizedBox(
                              width: cardWidth,
                              child: _vehicleCard(
                                context,
                                vehicle,
                                onReserve: () => _showReservationDialog(
                                  data,
                                  initialVehicle: vehicle,
                                ),
                              ),
                            ),
                        ],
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

  Widget _promotionCarousel(
    BuildContext context,
    Map<String, dynamic> company,
  ) {
    final promotions =
        (company['promotions'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .toList() ??
        const <Map<String, dynamic>>[];
    if (promotions.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 118,
      child: PageView.builder(
        controller: PageController(viewportFraction: .92),
        itemCount: promotions.length,
        itemBuilder: (_, index) => Card(
          color: const Color(0xFFE8F8FF),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  promotions[index]['title']?.toString() ?? 'Oferta especial',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  promotions[index]['description']?.toString() ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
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
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF102657), Color(0xFF169FC4)],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.directions_car_filled,
              color: Colors.white,
              size: 42,
            ),
            const SizedBox(height: 12),
            Text(
              company['name'] as String? ?? 'Locadora',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              company['address'] as String? ?? 'Endereço não informado',
              style: const TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => _showPeriodFilter(data),
              icon: const Icon(Icons.calendar_month),
              label: const Text('Escolher período'),
            ),
            const SizedBox(height: 6),
            Text(
              '$vehicleCount veículos disponíveis',
              style: const TextStyle(color: Colors.white70),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPeriodFilter(_RentalPageData data) async {
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null || !mounted) return;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    // A seleção inicial serve apenas para filtrar a frota. Horários fazem
    // parte da reserva do veículo escolhido, para não antecipar decisões e
    // tornar a busca em desktop e celular desnecessariamente longa.
    const pickup = TimeOfDay(hour: 9, minute: 0);
    const returned = TimeOfDay(hour: 9, minute: 0);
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
      returned.hour,
      returned.minute,
    );
    if (!end.isAfter(start)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('A devolução deve ser posterior à retirada.'),
        ),
      );
      return;
    }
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
        _periodLabel =
            '${_date(start)} até ${_date(end)}';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${available.length} veículo(s) disponível(is). Selecione um para reservar.',
          ),
        ),
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível consultar disponibilidade: $error'),
          ),
        );
    }
  }

  Future<void> _showReservationDialog(
    _RentalPageData data, {
    Map<String, dynamic>? initialVehicle,
  }) async {
    Map<String, dynamic>? vehicle = initialVehicle;
    if (vehicle == null) return;
    final plan = data.plans.cast<Map<String, dynamic>?>().firstWhere(
      (item) =>
          item?['group_id']?.toString() == vehicle?['group_id']?.toString() ||
          item?['group_id'] == null,
      orElse: () => null,
    );
    final companySettings =
        (data.company['settings'] as Map<String, dynamic>?) ?? const {};
    final configuredProtections =
        ((companySettings['protection_options'] as List<dynamic>?) ??
                (plan?['protection_options'] as List<dynamic>?) ??
                const [])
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
    DateTimeRange? range;
    TimeOfDay? pickupTime;
    TimeOfDay? returnTime;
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
                      child: _photoCarousel(
                        (vehicle?['photo_urls'] as List<dynamic>?) ?? const [],
                      ),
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
                  DropdownMenuItem(
                    value: 'pix',
                    child: Text('PIX (simulação)'),
                  ),
                  DropdownMenuItem(
                    value: 'credit_card',
                    child: Text('Cartão de crédito (simulação)'),
                  ),
                  DropdownMenuItem(
                    value: 'debit_card',
                    child: Text('Cartão de débito (simulação)'),
                  ),
                ],
                onChanged: (value) => setState(() => method = value ?? 'pix'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Pagar depois'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, method),
              child: const Text('Pagar agora'),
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
      final waiting =
          result['payment_status']?.toString() == 'reservation_fee_paid';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            waiting
                ? 'Taxa paga. A locadora precisa confirmar a reserva.'
                : 'Pagamento aprovado e reserva confirmada.',
          ),
        ),
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Reserva criada, mas o pagamento não foi concluído: $error',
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
    VoidCallback? onReserve,
  }) {
    final photos = (vehicle['photo_urls'] as List<dynamic>?) ?? const [];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            SizedBox(width: 110, height: 76, child: _photoCarousel(photos)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${vehicle['brand'] ?? ''} ${vehicle['model'] ?? ''}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    '${vehicle['vehicle_type'] ?? 'car'} • ${vehicle['year'] ?? ''}',
                  ),
                  Text(
                    'R\$ ${(vehicle['price_per_day'] as num?)?.toStringAsFixed(2) ?? '0,00'} / dia',
                  ),
                ],
              ),
            ),
            if (onReserve != null)
              FilledButton(onPressed: onReserve, child: const Text('Reservar')),
          ],
        ),
      ),
    );
  }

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

  Widget _groupCard(
    BuildContext context,
    Map<String, dynamic> group,
    _RentalPageData data,
    List<Map<String, dynamic>> visibleVehicles,
  ) {
    final groupId = group['id']?.toString();
    final vehicles = visibleVehicles
        .where((item) => item['group_id']?.toString() == groupId)
        .toList();
    if (vehicles.isEmpty) return const SizedBox.shrink();
    final first = vehicles.first;
    final photos = (first['photo_urls'] as List<dynamic>?) ?? const [];
    final price =
        (group['suggested_price_per_day'] ?? first['price_per_day']) as num?;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 150,
              width: double.infinity,
              child: photos.isEmpty
                  ? const Icon(Icons.directions_car_filled, size: 72)
                  : Image.network(
                      photos.first.toString(),
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) =>
                          const Icon(Icons.directions_car_filled, size: 72),
                    ),
            ),
            const SizedBox(height: 8),
            Text(
              group['name']?.toString() ?? 'Grupo de veículos',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            Text(
              vehicles
                  .map((v) => '${v['brand'] ?? ''} ${v['model'] ?? ''}'.trim())
                  .join(', '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if ((group['description']?.toString() ?? '').isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                group['description'].toString(),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'A partir de R\$ ${price?.toStringAsFixed(2) ?? '0,00'} / dia',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: () =>
                  _showReservationDialog(data, initialVehicle: first),
              icon: const Icon(Icons.calendar_month_outlined),
              label: const Text('Reservar veículo disponível'),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton(
                  onPressed: () => _showGroupDetails(context, group, first),
                  child: const Text('Mostrar detalhes do grupo'),
                ),
              ],
            ),
            for (final vehicle in vehicles)
              _vehicleCard(
                context,
                vehicle,
                onReserve: () =>
                    _showReservationDialog(data, initialVehicle: vehicle),
              ),
            const Text(
              '* Modelo sujeito à disponibilidade da agência.',
              style: TextStyle(fontSize: 11, color: Colors.black54),
            ),
          ],
        ),
      ),
    );
  }

  void _showGroupDetails(
    BuildContext context,
    Map<String, dynamic> group,
    Map<String, dynamic> vehicle,
  ) {
    final specs =
        vehicle['specifications'] as Map<String, dynamic>? ?? const {};
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(group['name']?.toString() ?? 'Detalhes do grupo'),
        content: SingleChildScrollView(
          child: Text(
            [
              group['description']?.toString() ?? '',
              if (specs.isNotEmpty)
                specs.entries
                    .map((entry) => '${entry.key}: ${entry.value}')
                    .join('\n'),
            ].where((item) => item.trim().isNotEmpty).join('\n\n'),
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
