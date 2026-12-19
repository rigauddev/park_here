import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../sports/pages/sports_reservation_details_page.dart';
import 'customer_service_reservation_details_page.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/i18n/app_localizations.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';
import '../../../core/widgets/api_feedback.dart';
import '../../checkin_checkout/models/pre_checkin_model.dart';
import '../../checkin_checkout/pages/checkin_page.dart';
import '../../checkin_checkout/pages/route_preview_page.dart';
import '../../parking_search/models/parking_model.dart';
import '../../parking_search/models/parking_pricing.dart';
import '../../parking_search/models/payment_plan_enum.dart';
import '../models/reservation_enum.dart';
import '../models/reservation_model.dart';
import '../services/reservation_cancellation_rules.dart';
import '../providers/pre_reservation_provider.dart';
import '../providers/reservation_provider.dart';
import 'resevation_details_page.dart';

class ReservationPage extends ConsumerStatefulWidget {
  const ReservationPage({super.key});

  @override
  ConsumerState<ReservationPage> createState() => _ReservationPageState();
}

class _ReservationPageState extends ConsumerState<ReservationPage>
    with SingleTickerProviderStateMixin {
  String serviceFilter = 'all';
  int _centralPageSize = 15;
  int _centralPage = 1;
  int _centralTotal = 0;
  List<Map<String, dynamic>> _centralReservations = [];
  String? _centralError;

  @override
  void initState() {
    super.initState();
    _loadCentralReservations();
  }

  Future<void> _loadCentralReservations() async {
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null || !mounted) return;
    try {
      final response = await ApiService().getAuthorizedMap(
        '/reservations/central?page=$_centralPage&page_size=$_centralPageSize',
        token,
      );
      if (!mounted) return;
      setState(() {
        _centralError = null;
        _centralReservations = (response['items'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        _centralTotal = (response['total'] as num?)?.toInt() ?? 0;
      });
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _centralError = 'Não foi possível atualizar a central: $error',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final reservationsAsync = ref.watch(reservationsProvider);
    final preReservationAsync = ref.watch(preReservationProvider);

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text("Reservas e serviços"),
          actions: [
            IconButton(
              icon: const Icon(Icons.link),
              tooltip: 'Vincular reserva por código',
              onPressed: () => _showClaimReservationDialog(context),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Reservas'),
              Tab(text: 'Serviços'),
            ],
          ),
        ),
        body: reservationsAsync.when(
          data: (reservations) {
            final preReservation = preReservationAsync.when(
              data: (value) => value,
              loading: () => null,
              error: (_, __) => null,
            );
            final allReservations = <ReservationModel>[
              if (preReservation != null)
                ReservationModel(
                  id: preReservation.id,
                  parkingName: preReservation.parkingName,
                  plan: PlanType.values.firstWhere(
                    (value) => value.name == preReservation.plan,
                    orElse: () => PlanType.hourly,
                  ),
                  status: preReservation.active && !preReservation.isExpired
                      ? ReservationStatus.open
                      : ReservationStatus.expired,
                  checkinAt: preReservation.createdAt,
                  estimatedValue: preReservation.total,
                  carWash: false,
                  tourGuide: false,
                  transport: false,
                  firstHourPrice: 0,
                  additionalHourPrice: 0,
                  checkinTime: preReservation.createdAt,
                  hasUnpaidServices: false,
                  unpaidServicesValue: 0,
                  validUntil: preReservation.expiresAt,
                  preCheckin: PreCheckinModel(
                    parking: ParkingModel(
                      id: preReservation.parkingId,
                      name: preReservation.parkingName,
                      city: 'Valença',
                      lat: 0,
                      lng: 0,
                      rating: 0,
                      availableSpots: preReservation.availableSpots,
                      pricing: ParkingPricing(
                        firstHourPrice: 0,
                        additionalHourPrice: 0,
                        dailyPrice: 0,
                        monthlyPrice: 0,
                      ),
                      hasCarWash: false,
                      hasTourGuide: false,
                      hasTransportService: false,
                      hasCoveredArea: false,
                      hasVipSpots: false,
                      carWashPrice: 0,
                      tourGuidePrice: 0,
                      transportPrice: 0,
                    ),
                    plan: PlanType.values.firstWhere(
                      (value) => value.name == preReservation.plan,
                      orElse: () => PlanType.hourly,
                    ),
                    carWash: false,
                    tourGuide: false,
                    transport: false,
                    total: preReservation.total,
                    reservationId: preReservation.id,
                    userLocationLat: 0,
                    userLocationLng: 0,
                  ),
                ),
              ...reservations.where(
                (item) =>
                    preReservation == null || item.id != preReservation.id,
              ),
            ];

            // The central feed also contains non-parking modules (sports,
            // tourism and rentals). Do not hide it just because the legacy
            // parking provider returned no rows.
            if (allReservations.isEmpty && _centralReservations.isEmpty) {
              return const Center(child: Text("Nenhuma reserva encontrada."));
            }

            // A reserva deve refletir a ordem da solicitação, inclusive para
            // expiradas e canceladas. checkinTime preserva o created_at da API.
            final ordered = [...allReservations]
              ..sort((a, b) => b.checkinTime.compareTo(a.checkinTime));

            final contractedServices = _contractedServices(ordered)
                .where(
                  (service) =>
                      serviceFilter == 'all' || service.code == serviceFilter,
                )
                .toList();

            return TabBarView(
              children: [
                RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(reservationsProvider);
                    await _loadCentralReservations();
                    await ref.read(reservationsProvider.future);
                  },
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      _centralHeader(context),
                      if (_centralError != null)
                        Card(
                          color: Colors.orange.shade50,
                          child: ListTile(
                            leading: const Icon(Icons.sync_problem_outlined),
                            title: Text(_centralError!),
                            trailing: IconButton(
                              tooltip: 'Tentar novamente',
                              onPressed: _loadCentralReservations,
                              icon: const Icon(Icons.refresh),
                            ),
                          ),
                        ),
                      if (_centralReservations.isNotEmpty)
                        ..._centralReservations.map(
                          (item) => _CentralReservationCard(item: item),
                        ),
                      if (_centralReservations.isNotEmpty)
                        _centralPagination(context),
                      const SizedBox(height: 8),
                      Card(
                        elevation: 0.5,
                        color: AppTheme.softCyan.withValues(alpha: 0.3),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: AppTheme.primary.withValues(alpha: 0.2),
                          ),
                        ),
                        child: ListTile(
                          leading: const CircleAvatar(
                            backgroundColor: AppTheme.primary,
                            foregroundColor: Colors.white,
                            child: Icon(Icons.qr_code_scanner, size: 20),
                          ),
                          title: const Text(
                            'Tem um código de reserva?',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          subtitle: const Text(
                            'Vincule uma reserva criada pelo operador no balcão.',
                            style: TextStyle(fontSize: 12),
                          ),
                          trailing: OutlinedButton(
                            onPressed: () =>
                                _showClaimReservationDialog(context),
                            child: const Text('Vincular'),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      for (final item in ordered)
                        _ReservationCard(
                          reservation: item,
                          onCancel: () => _cancelPreReservation(item),
                          onChanged: () => ref.invalidate(reservationsProvider),
                        ),
                    ],
                  ),
                ),
                ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: serviceFilter,
                      decoration: const InputDecoration(
                        labelText: 'Filtrar por tipo de serviço',
                      ),
                      items: const [
                        DropdownMenuItem(value: 'all', child: Text('Todos')),
                        DropdownMenuItem(
                          value: 'parking',
                          child: Text('Estacionamento'),
                        ),
                        DropdownMenuItem(
                          value: 'car_wash',
                          child: Text('Lava jato'),
                        ),
                        DropdownMenuItem(
                          value: 'tour_guide',
                          child: Text('Passeios turísticos'),
                        ),
                        DropdownMenuItem(
                          value: 'transport',
                          child: Text('Transporte'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value == null) return;
                        setState(() => serviceFilter = value);
                      },
                    ),
                    const SizedBox(height: 14),
                    if (contractedServices.isEmpty)
                      const Center(
                        child: Padding(
                          padding: EdgeInsets.only(top: 40),
                          child: Text('Nenhum serviço contratado.'),
                        ),
                      )
                    else
                      for (final service in contractedServices)
                        _ContractedServiceCard(service: service),
                  ],
                ),
              ],
            );
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text("Erro: $e")),
        ),
      ),
    );
  }

  Widget _centralHeader(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          'Central de reservas',
          style: Theme.of(
            context,
          ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
        ),
      ),
      DropdownButton<int>(
        value: _centralPageSize,
        underline: const SizedBox.shrink(),
        items: const [5, 15, 30]
            .map(
              (size) => DropdownMenuItem(
                value: size,
                child: Text('$size por página'),
              ),
            )
            .toList(),
        onChanged: (value) {
          if (value == null) return;
          setState(() {
            _centralPageSize = value;
            _centralPage = 1;
          });
          _loadCentralReservations();
        },
      ),
    ],
  );

  Widget _centralPagination(BuildContext context) {
    final pages = (_centralTotal / _centralPageSize).ceil().clamp(1, 999);
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Text('Página $_centralPage de $pages'),
        IconButton(
          onPressed: _centralPage > 1
              ? () {
                  setState(() => _centralPage--);
                  _loadCentralReservations();
                }
              : null,
          icon: const Icon(Icons.chevron_left),
        ),
        IconButton(
          onPressed: _centralPage < pages
              ? () {
                  setState(() => _centralPage++);
                  _loadCentralReservations();
                }
              : null,
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    );
  }

  Future<void> _showClaimReservationDialog(BuildContext context) async {
    final codeController = TextEditingController();
    Map<String, dynamic>? searchResult;
    bool isSearching = false;
    bool isClaiming = false;
    String? errorMessage;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.link, color: AppTheme.primary),
              SizedBox(width: 8),
              Text('Vincular Reserva', style: TextStyle(fontSize: 18)),
            ],
          ),
          content: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Cole o código recebido por WhatsApp ou no comprovante impresso para acompanhar no seu app.',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: codeController,
                          textCapitalization: TextCapitalization.characters,
                          decoration: InputDecoration(
                            labelText: 'Código da reserva',
                            hintText: 'Ex: A1B2C3',
                            prefixIcon: const Icon(Icons.receipt_outlined),
                            border: const OutlineInputBorder(),
                            isDense: true,
                            errorText: errorMessage,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: isSearching
                            ? null
                            : () async {
                                final rawCode = codeController.text
                                    .replaceAll('#', '')
                                    .trim();
                                if (rawCode.isEmpty) {
                                  setDialogState(
                                    () => errorMessage = 'Informe o código',
                                  );
                                  return;
                                }
                                setDialogState(() {
                                  isSearching = true;
                                  errorMessage = null;
                                  searchResult = null;
                                });
                                try {
                                  final token = (await LocalStorageService()
                                      .getTokens())['access'];
                                  if (token == null)
                                    throw Exception('Sessão expirada');
                                  final res = await ApiService().getAuthorizedMap(
                                    '/reservations/search-by-code?code=$rawCode',
                                    token,
                                  );
                                  setDialogState(() {
                                    searchResult = res;
                                    isSearching = false;
                                  });
                                } catch (e) {
                                  setDialogState(() {
                                    errorMessage =
                                        'Reserva não encontrada com este código.';
                                    isSearching = false;
                                  });
                                }
                              },
                        child: isSearching
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Buscar'),
                      ),
                    ],
                  ),
                  if (searchResult != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.grey.shade300),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            searchResult!['parking_name'] ?? 'Estacionamento',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Placa: ${searchResult!['vehicle_plate'] ?? 'Não informada'}',
                          ),
                          Text(
                            'Valor: R\$ ${(searchResult!['final_total'] as num? ?? 0).toStringAsFixed(2)}',
                          ),
                          Text(
                            'Status: ${searchResult!['status']} · Pagamento: ${searchResult!['payment_status']}',
                          ),
                          const SizedBox(height: 12),
                          if (searchResult!['is_mine'] == true)
                            const Text(
                              'Esta reserva já está vinculada à sua conta.',
                              style: TextStyle(
                                color: Colors.green,
                                fontWeight: FontWeight.bold,
                              ),
                            )
                          else if (searchResult!['can_claim'] == true)
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: Colors.green,
                                ),
                                onPressed: isClaiming
                                    ? null
                                    : () async {
                                        setDialogState(() => isClaiming = true);
                                        try {
                                          final token =
                                              (await LocalStorageService()
                                                  .getTokens())['access'];
                                          if (token == null)
                                            throw Exception('Sessão expirada');
                                          final rawCode = codeController.text
                                              .replaceAll('#', '')
                                              .trim();
                                          await ApiService().postAuthorized(
                                            '/reservations/associate',
                                            {'code': rawCode},
                                            token,
                                          );
                                          if (!mounted || !dialogCtx.mounted)
                                            return;
                                          Navigator.of(dialogCtx).pop();
                                          ref.invalidate(reservationsProvider);
                                          if (mounted) {
                                            await ApiFeedback.show(
                                              context,
                                              'Reserva associada com sucesso à sua conta!',
                                              isError: false,
                                            );
                                          }
                                        } catch (e) {
                                          setDialogState(() {
                                            errorMessage =
                                                'Erro ao associar: $e';
                                            isClaiming = false;
                                          });
                                        }
                                      },
                                icon: isClaiming
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(Icons.check),
                                label: const Text('Associar a Minha Conta'),
                              ),
                            )
                          else
                            const Text(
                              'Esta reserva já pertence a outro usuário.',
                              style: TextStyle(color: Colors.red),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: const Text('Fechar'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _cancelPreReservation(ReservationModel reservation) async {
    final reasonController = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cancelar pré-reserva'),
        content: TextField(
          controller: reasonController,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Motivo (opcional)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Voltar'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, reasonController.text),
            child: const Text('Cancelar pré-reserva'),
          ),
        ],
      ),
    );
    reasonController.dispose();
    if (reason == null) return;
    try {
      final token = (await LocalStorageService().getTokens())['access'];
      if (token == null) throw const ApiUnauthorizedException();
      await ApiService().postAuthorized(
        '/reservations/${reservation.id}/cancel',
        {'reason': reason.trim().isEmpty ? null : reason.trim()},
        token,
      );
      ref.invalidate(reservationsProvider);
      // Fetch the server state immediately. This prevents a committed
      // cancellation from remaining visible as an open hold in the local
      // provider after a timeout or retry.
      await ref.read(reservationsProvider.future);
    } catch (error) {
      if (mounted) {
        await ApiFeedback.show(context, '$error');
      }
    }
  }

  List<_ContractedService> _contractedServices(
    List<ReservationModel> reservations,
  ) {
    final services = <_ContractedService>[];

    for (final reservation in reservations) {
      final amount = reservation.finalValue ?? reservation.estimatedValue;
      services.add(
        _ContractedService(
          code: 'parking',
          name: 'Estacionamento',
          reservation: reservation,
          amount: amount,
        ),
      );

      if (reservation.carWash) {
        services.add(
          _ContractedService(
            code: 'car_wash',
            name: 'Lava jato',
            reservation: reservation,
            amount: 0,
          ),
        );
      }
      if (reservation.tourGuide) {
        services.add(
          _ContractedService(
            code: 'tour_guide',
            name: 'Passeio turístico',
            reservation: reservation,
            amount: 0,
          ),
        );
      }
      if (reservation.transport) {
        services.add(
          _ContractedService(
            code: 'transport',
            name: 'Transporte',
            reservation: reservation,
            amount: 0,
          ),
        );
      }
    }

    return services;
  }
}

String _displayReservationNumber(String id) {
  final compact = id.replaceAll('-', '').toUpperCase();
  return 'PH-${compact.substring(0, compact.length.clamp(0, 8))}';
}

class _ContractedService {
  final String code;
  final String name;
  final ReservationModel reservation;
  final double amount;

  const _ContractedService({
    required this.code,
    required this.name,
    required this.reservation,
    required this.amount,
  });
}

class _ContractedServiceCard extends StatelessWidget {
  final _ContractedService service;

  const _ContractedServiceCard({required this.service});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: AppTheme.softCyan,
          foregroundColor: AppTheme.primary,
          child: Icon(_iconFor(service.code)),
        ),
        title: Text(service.name),
        subtitle: Text(service.reservation.parkingName),
        trailing: service.amount > 0
            ? Text(
                'R\$ ${service.amount.toStringAsFixed(2)}',
                style: const TextStyle(
                  color: AppTheme.primary,
                  fontWeight: FontWeight.w900,
                ),
              )
            : const Text('Incluído'),
      ),
    );
  }

  IconData _iconFor(String code) {
    return switch (code) {
      'car_wash' => Icons.local_car_wash,
      'tour_guide' => Icons.tour,
      'transport' => Icons.local_taxi,
      _ => Icons.local_parking,
    };
  }
}

class _ReservationCard extends StatelessWidget {
  final ReservationModel reservation;
  final VoidCallback onCancel;
  final VoidCallback onChanged;

  const _ReservationCard({
    required this.reservation,
    required this.onCancel,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final status = _statusInfo(reservation.status);
    final remaining = reservation.validUntil.difference(DateTime.now());
    final remainingText = remaining.isNegative
        ? 'Expirado'
        : 'Expira em ${_formatDuration(remaining)}';

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: AppTheme.softCyan,
                  foregroundColor: AppTheme.primary,
                  child: const Icon(Icons.local_parking),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${reservation.parkingName} · ${_displayReservationNumber(reservation.id)}',
                        style: const TextStyle(
                          color: AppTheme.primary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _formatDate(reservation.checkinAt),
                        style: const TextStyle(color: AppTheme.textMuted),
                      ),
                    ],
                  ),
                ),
                _StatusBadge(label: status.$1, color: status.$2),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: remaining.isNegative
                    ? Colors.red.shade50
                    : AppTheme.softCyan,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(
                    remaining.isNegative
                        ? Icons.timer_off_outlined
                        : Icons.timer_outlined,
                    color: remaining.isNegative ? Colors.red : AppTheme.primary,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    remainingText,
                    style: TextStyle(
                      color: remaining.isNegative
                          ? Colors.red
                          : AppTheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _InfoPill(
                    label: "Plano",
                    value: reservation.plan.name.toUpperCase(),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _InfoPill(
                    label: "Valor",
                    value:
                        "R\$ ${(reservation.finalValue ?? reservation.estimatedValue).toStringAsFixed(2)}",
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (reservation.tourGuide)
                  const _InfoPill(label: 'Guia', value: 'Indicado'),
              ],
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 8,
                children: [
                  if (reservation.status == ReservationStatus.open &&
                      !reservation.checkedIn)
                    OutlinedButton.icon(
                      onPressed: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                CheckinPage(preCheckin: reservation.preCheckin),
                          ),
                        );
                        onChanged();
                      },
                      icon: const Icon(Icons.login),
                      label: const Text('Check-in'),
                    ),
                  if (reservation.status == ReservationStatus.open &&
                      reservation.paymentStatus == 'paid')
                    OutlinedButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => RoutePreviewPage(
                            preCheckin: reservation.preCheckin,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.route_outlined),
                      label: const Text('Rota'),
                    ),
                  if (ReservationCancellationRules.canCustomerCancel(
                    apiStatus: reservation.apiStatus,
                    paymentStatus: reservation.paymentStatus,
                    status: reservation.status,
                    checkedIn: reservation.checkedIn,
                    holdExpiresAt: reservation.validUntil,
                  ))
                    OutlinedButton.icon(
                      onPressed: onCancel,
                      icon: const Icon(Icons.cancel_outlined),
                      label: const Text('Cancelar pré-reserva'),
                    ),
                  if (reservation.cancelledByName != null)
                    Text('Cancelada por ${reservation.cancelledByName}'),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              ReservationDetailsPage(reservation: reservation),
                        ),
                      );
                    },
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text("Detalhes"),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  (String, Color) _statusInfo(ReservationStatus status) {
    switch (status) {
      case ReservationStatus.open:
        return ("Aberta", Colors.orange);
      case ReservationStatus.finished:
        return ("Finalizada", AppTheme.success);
      case ReservationStatus.cancelled:
        return ("Cancelada", Colors.red);
      case ReservationStatus.expired:
        return ("Expirada", Colors.grey);
    }
  }

  String _formatDate(DateTime date) {
    date = date.toLocal();
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return "$day/$month/${date.year} as $hour:$minute";
  }

  String _formatDuration(Duration duration) {
    final hours = duration.inHours.remainder(24).toString().padLeft(2, '0');
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$hours:$minutes:$seconds';
  }
}

class _CentralReservationCard extends StatelessWidget {
  final Map<String, dynamic> item;
  const _CentralReservationCard({required this.item});

  String _serviceLabel(String? value) => switch (value) {
    'parking' => 'Estacionamento',
    'vehicle_rental' => 'Locação de veículos',
    'sports_field' => 'Campos e quadras',
    'tourism' || 'tourism_company' => 'Turismo',
    _ => 'Serviço',
  };

  String _statusLabel(BuildContext context, String value) {
    return context.strings.reservationStatus(value);
  }

  @override
  Widget build(BuildContext context) {
    final service = _serviceLabel(item['service_type']?.toString());
    final name = item['service_name']?.toString();
    final status = _statusLabel(
      context,
      item['status']?.toString() ?? 'pending',
    );
    final partner = item['partner_name']?.toString() ?? 'Parceiro';
    final date = item['starts_at']?.toString() ?? '—';
    final amount = (item['amount'] as num?)?.toDouble() ?? 0;
    final rawId = item['id']?.toString() ?? '';
    final number =
        item['reservation_number']?.toString() ??
        (rawId.isEmpty
            ? 'Reserva'
            : 'RES-${rawId.substring(0, rawId.length > 8 ? 8 : rawId.length).toUpperCase()}');
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: item['service_type'] == 'sports_field' && item['id'] != null
            ? () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SportsReservationDetailsPage(
                    // The central endpoint uses a generic `amount` field;
                    // the sports detail screen consumes the sports contract
                    // (`total_amount`). Normalize it at the boundary so
                    // the same detail screen works from both entry points.
                    reservation: {
                      ...item,
                      'total_amount': item['total_amount'] ?? item['amount'],
                      'field_name': item['service_name'],
                    },
                  ),
                ),
              )
            : item['service_type'] == 'vehicle_rental' ||
                  item['service_type'] == 'tourism' ||
                  item['service_type'] == 'tourism_company'
            ? () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      CustomerServiceReservationDetailsPage(reservation: item),
                ),
              )
            : item['id'] != null
            ? () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      CustomerServiceReservationDetailsPage(reservation: item),
                ),
              )
            : null,
        leading: CircleAvatar(
          backgroundColor: AppTheme.softCyan,
          foregroundColor: AppTheme.primary,
          child: Icon(
            item['service_type'] == 'sports_field'
                ? Icons.sports_soccer
                : item['service_type'] == 'vehicle_rental'
                ? Icons.directions_car_outlined
                : item['service_type'] == 'tourism'
                ? Icons.tour_outlined
                : item['service_type'] == 'tourism_company'
                ? Icons.explore_outlined
                : Icons.local_parking,
          ),
        ),
        title: Text(
          '$number · ${name == null || name.isEmpty ? service : '$service · $name'}',
        ),
        subtitle: Text('$partner\n$date · R\$ ${amount.toStringAsFixed(2)}'),
        isThreeLine: true,
        trailing:
            item['service_type'] == 'sports_field' ||
                item['service_type'] == 'vehicle_rental' ||
                item['service_type'] == 'tourism' ||
                item['service_type'] == 'tourism_company'
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Chip(label: Text(status)),
                  const Icon(Icons.chevron_right),
                ],
              )
            : Chip(label: Text(status)),
      ),
    );
  }
}

class _InfoPill extends StatelessWidget {
  final String label;
  final String value;

  const _InfoPill({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.softCyan,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: AppTheme.textMuted)),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              color: AppTheme.primary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String label;
  final Color color;

  const _StatusBadge({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontWeight: FontWeight.w800),
      ),
    );
  }
}
