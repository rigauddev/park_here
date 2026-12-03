import '../utils/manual_arrival.dart';
import 'dart:async';

import 'package:intl/intl.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/i18n/app_localizations.dart';
import '../../../core/services/api_service.dart';
import '../../../core/widgets/api_feedback.dart';
import '../../../core/widgets/form_input_formatters.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/partner_operational_models.dart';
import '../providers/partner_operations_provider.dart';
import '../../reservation/pages/incident_dailog_page.dart';

Future<void> _showCenteredError(BuildContext context, String message) {
  return showDialog<void>(
    context: context,
    useRootNavigator: true,
    builder: (dialogCtx) => AlertDialog(
      icon: const Icon(Icons.error_outline, color: Colors.red, size: 42),
      title: const Text('Não foi possível concluir'),
      content: Text(message, textAlign: TextAlign.center),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(dialogCtx, rootNavigator: true).pop(),
          child: const Text('Entendi'),
        ),
      ],
    ),
  );
}

class PartnerParkingMapPage extends ConsumerStatefulWidget {
  const PartnerParkingMapPage({super.key});

  @override
  ConsumerState<PartnerParkingMapPage> createState() =>
      _PartnerParkingMapPageState();
}

class _PartnerParkingMapPageState extends ConsumerState<PartnerParkingMapPage> {
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _refreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) ref.invalidate(partnerParkingMapProvider);
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final layouts = ref.watch(partnerParkingMapProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mapa de vagas'),
        actions: [
          IconButton(
            tooltip: 'Atualizar',
            onPressed: () => ref.invalidate(partnerParkingMapProvider),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: layouts.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('Erro: $error')),
        data: (items) {
          if (items.isEmpty) {
            return const Center(
              child: Text('Nenhum estacionamento cadastrado.'),
            );
          }

          return DefaultTabController(
            length: items.length,
            child: Column(
              children: [
                Material(
                  color: Colors.white,
                  child: TabBar(
                    isScrollable: true,
                    tabs: [for (final layout in items) Tab(text: layout.name)],
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      for (final layout in items)
                        SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
                          child: _ParkingLayoutPanel(
                            layout: layout,
                            showFinancialSummary: true,
                          ),
                        ),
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
}

class _ParkingLayoutPanel extends ConsumerWidget {
  final PartnerParkingLayout layout;
  final bool showFinancialSummary;

  const _ParkingLayoutPanel({
    required this.layout,
    required this.showFinancialSummary,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFD9E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const CircleAvatar(
                  backgroundColor: AppTheme.softCyan,
                  foregroundColor: AppTheme.primary,
                  child: Icon(Icons.local_parking),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    layout.name,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (showFinancialSummary) ...[
              if (MediaQuery.sizeOf(context).width < 600)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Resumo do turno / Shift summary'),
                  children: [_financialSummary(context, ref)],
                )
              else
                _financialSummary(context, ref),
            ],
            if (showFinancialSummary) ...[
              if (MediaQuery.sizeOf(context).width < 600)
                const SizedBox(height: 4)
              else
                const SizedBox(height: 10),
              _FeeStatementCard(onTap: () => _showFeeStatement(context, ref)),
              const SizedBox(height: 12),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _StatusChip(
                  label: '${layout.availableSpots} livres',
                  color: AppTheme.success,
                ),
                _StatusChip(
                  label: '${layout.preReservedSpots} pre-reservas',
                  color: Colors.orange,
                ),
                _StatusChip(
                  label: '${layout.occupiedSpots} ocupadas',
                  color: AppTheme.primary,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF7FBFD),
                borderRadius: BorderRadius.circular(12),
              ),
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: layout.slots.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: MediaQuery.sizeOf(context).width >= 900
                      ? 10
                      : MediaQuery.sizeOf(context).width >= 600
                      ? 6
                      : 3,
                  crossAxisSpacing: 6,
                  mainAxisSpacing: 6,
                  mainAxisExtent: MediaQuery.sizeOf(context).width < 600
                      ? 82
                      : 96,
                ),
                itemBuilder: (context, index) {
                  final slot = layout.slots[index];
                  return _ParkingSlotTile(
                    parkingId: layout.id,
                    slot: slot,
                    pricing: layout.pricingFor(slot.type),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _financialSummary(BuildContext context, WidgetRef ref) {
    return Column(
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _MoneySummaryCard(
              icon: Icons.schedule,
              label: 'Pre-reservas',
              value: 0,
              count: layout.preReservedSpots,
              showValue: false,
              color: Colors.orange,
              tooltip:
                  'Soma das pre-reservas aguardando confirmacao ou chegada.',
            ),
            _MoneySummaryCard(
              icon: Icons.verified_outlined,
              label: 'Reservas confirmadas',
              value: layout.confirmedAmount,
              color: AppTheme.success,
              tooltip: 'Soma das reservas confirmadas, com vaga bloqueada.',
            ),
            _MoneySummaryCard(
              icon: Icons.login,
              label: 'Em permanencia',
              value: layout.checkedInAmount,
              count: layout.occupiedSpots,
              color: AppTheme.primary,
              tooltip:
                  'Valores de reservas com check-in realizado e veiculo no patio.',
            ),
            _MoneySummaryCard(
              icon: Icons.point_of_sale,
              label: 'Recebido no caixa',
              value: layout.paidAmount,
              color: const Color(0xFF00897B),
              tooltip:
                  'Total ja registrado como pago para este estabelecimento.',
            ),
            _MoneySummaryCard(
              icon: Icons.pending_actions,
              label: 'A receber',
              value: layout.pendingPaymentAmount,
              color: Colors.red,
              tooltip: 'Total pendente de pagamento no check-in ou checkout.',
            ),
            _MoneySummaryCard(
              icon: Icons.cancel_outlined,
              label: 'Canceladas',
              value: layout.cancelledAmount,
              count: layout.cancelledSpots,
              color: Theme.of(context).colorScheme.error,
              tooltip:
                  'Quantidade e valor bruto das reservas canceladas neste estacionamento.',
            ),
            _MoneySummaryCard(
              icon: Icons.local_car_wash,
              label: 'Servicos pre-reserva',
              value: layout.servicesAmountByStatus['pre_reserved'] ?? 0,
              color: Colors.orange,
              tooltip: 'Soma dos servicos adicionais em pre-reservas.',
            ),
            _MoneySummaryCard(
              icon: Icons.miscellaneous_services,
              label: 'Servicos confirmados',
              value: layout.servicesAmountByStatus['confirmed'] ?? 0,
              color: AppTheme.success,
              tooltip: 'Soma dos servicos adicionais em reservas confirmadas.',
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _showFeeStatement(BuildContext context, WidgetRef ref) async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) return;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Taxas e compensações / Fees'),
        content: FutureBuilder<Map<String, dynamic>>(
          future: ApiService().getAuthorizedMap(
            '/partners/fee-statement',
            token,
          ),
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              if (snapshot.hasError) return Text('Erro: ${snapshot.error}');
              return const SizedBox(
                height: 70,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final pending = (snapshot.data!['pending_total'] as num? ?? 0)
                .toDouble();
            return Text(
              'Pendente / Pending: R\$ ${pending.toStringAsFixed(2)}',
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fechar / Close'),
          ),
        ],
      ),
    );
  }
}

class _FeeStatementCard extends StatelessWidget {
  final VoidCallback onTap;
  const _FeeStatementCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.receipt_long_outlined),
        title: const Text('Taxas e compensações / Fees'),
        subtitle: const Text(
          'Ver débitos de reservas em dinheiro e compensações.',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}

class _ParkingSlotTile extends ConsumerStatefulWidget {
  final String parkingId;
  final PartnerParkingSlot slot;
  final Map<String, double> pricing;

  const _ParkingSlotTile({
    required this.parkingId,
    required this.slot,
    required this.pricing,
  });

  @override
  ConsumerState<_ParkingSlotTile> createState() => _ParkingSlotTileState();
}

class _ParkingSlotTileState extends ConsumerState<_ParkingSlotTile> {
  Timer? timer;

  @override
  void initState() {
    super.initState();
    if (widget.slot.reservation != null) {
      timer = Timer.periodic(const Duration(minutes: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void didUpdateWidget(covariant _ParkingSlotTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.slot.reservation == null) {
      timer?.cancel();
      timer = null;
    } else {
      timer ??= Timer.periodic(const Duration(minutes: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slot = widget.slot;
    final color = switch (slot.status) {
      'occupied' => AppTheme.primary,
      'pre_reserved' => Colors.orange,
      'blocked' => Colors.grey,
      _ => AppTheme.success,
    };
    final slotTypeLabel = _slotTypeLabel(slot.type);

    return InkWell(
      onTap: slot.reservation == null
          ? slot.status == 'blocked'
                ? null
                : () => _showCreateReservation(context, widget.parkingId, slot)
          : () => _showReservation(context, ref, slot),
      onLongPress: slot.reservation == null
          ? () => _toggleBlocked(context, slot)
          : null,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.6), width: 1.4),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.08),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              slot.status == 'free'
                  ? Icons.local_parking
                  : Icons.directions_car,
              color: color,
            ),
            const SizedBox(height: 4),
            Text(
              slot.code,
              style: TextStyle(color: color, fontWeight: FontWeight.w800),
            ),
            Text(
              slotTypeLabel,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppTheme.textMuted,
                fontSize: 9,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (slot.reservation == null)
              TextButton.icon(
                onPressed: () => _toggleBlocked(context, slot),
                icon: Icon(
                  slot.status == 'blocked' ? Icons.lock_open : Icons.block,
                  size: 14,
                ),
                label: Text(
                  slot.status == 'blocked' ? 'Liberar' : 'Bloquear',
                  style: const TextStyle(fontSize: 10),
                ),
                style: TextButton.styleFrom(
                  minimumSize: Size.zero,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            if (slot.reservation != null) ...[
              const SizedBox(height: 2),
              Text(
                _timePreview(slot.reservation!),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _toggleBlocked(
    BuildContext context,
    PartnerParkingSlot slot,
  ) async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) return;
    await toggleParkingSlotBlock(
      token: token,
      parkingId: widget.parkingId,
      slotCode: slot.code,
    );
    ref.invalidate(partnerParkingMapProvider);
  }

  String _timePreview(PartnerSlotReservation reservation) {
    if (reservation.status == 'checked_in') {
      final checkedInAt = reservation.checkedInAt ?? reservation.createdAt;
      final elapsed = DateTime.now().difference(checkedInAt.toLocal());
      final included = Duration(
        minutes:
            reservation.durationHours * 60 + reservation.checkoutGraceMinutes,
      );
      if (reservation.checkoutExcessMinutes > 0 || elapsed > included) {
        final excess = elapsed - included;
        return 'Exced. ${_shortDuration(excess)}';
      }
      return 'No patio ${_shortDuration(elapsed)}';
    }

    final remaining = reservation.holdExpiresAt.toLocal().difference(
      DateTime.now(),
    );
    if (remaining.inSeconds <= 0) return 'Expirada';
    return 'Expira ${_shortDuration(remaining)}';
  }

  String _shortDuration(Duration value) {
    final minutes = value.inMinutes.abs();
    final hours = minutes ~/ 60;
    final remainingMinutes = minutes % 60;
    if (hours > 0) {
      return '${hours}h${remainingMinutes.toString().padLeft(2, '0')}';
    }
    return '${remainingMinutes}min';
  }

  void _showCreateReservation(
    BuildContext context,
    String parkingId,
    PartnerParkingSlot slot,
  ) {
    showDialog<void>(
      context: context,
      builder: (_) => _FreeSlotReservationDialog(
        parkingId: parkingId,
        slotCode: slot.code,
        slotType: slot.type,
        pricing: widget.pricing,
      ),
    );
  }

  void _showReservation(
    BuildContext context,
    WidgetRef ref,
    PartnerParkingSlot slot,
  ) {
    final reservation = slot.reservation!;
    final canCheckin =
        reservation.status == 'pre_reserved' ||
        reservation.status == 'confirmed';
    final hasUnpaidExcess =
        reservation.checkoutExcessAmount > 0 &&
        reservation.checkoutExcessPaidAt == null;
    final canCheckout =
        reservation.status == 'checked_in' &&
        reservation.paymentStatus == 'paid' &&
        !hasUnpaidExcess;
    final auth = ref.read(authProvider);
    final canCancel =
        reservation.status != 'checked_in' ||
        auth.role == 'partner_manager' ||
        auth.role == 'parking_admin';
    final paymentPurpose =
        hasUnpaidExcess && reservation.paymentStatus == 'paid'
        ? 'checkout_excess'
        : 'reservation';
    final paymentAmount = hasUnpaidExcess && reservation.paymentStatus != 'paid'
        ? reservation.finalTotal + reservation.checkoutExcessAmount
        : hasUnpaidExcess
        ? reservation.checkoutExcessAmount
        : reservation.finalTotal;
    showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.local_parking, color: AppTheme.secondary),
              const SizedBox(width: 10),
              Expanded(child: Text('Vaga ${slot.code}')),
              IconButton(
                tooltip: 'Fechar',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _StatusChip(
                        label: context.strings.reservationStatus(
                          reservation.status,
                        ),
                        color: AppTheme.primary,
                      ),
                      _StatusChip(
                        label: context.strings.paymentStatus(
                          reservation.paymentStatus,
                        ),
                        color: Colors.orange,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _DetailLine(
                    'Placa',
                    reservation.vehiclePlate ?? 'Nao informada',
                  ),
                  _DetailLine(
                    'Veiculo',
                    reservation.vehicleLabel ?? 'Nao informado',
                  ),
                  _DetailLine('Previsao chegada', _arrivalDetail(reservation)),
                  _DetailLine('Validade', _expiryDetail(reservation)),
                  _DetailLine(
                    'Vaga',
                    '${slot.code} · ${_slotTypeLabel(slot.type)}',
                  ),
                  _DetailLine('Periodo', _periodLabel(reservation)),
                  _DetailLine(
                    'Base',
                    'R\$ ${reservation.baseAmount.toStringAsFixed(2)}',
                  ),
                  _DetailLine(
                    'Servicos',
                    'R\$ ${reservation.servicesAmount.toStringAsFixed(2)}',
                  ),
                  _DetailLine(
                    'Taxa app',
                    'R\$ ${reservation.platformFeeAmount.toStringAsFixed(2)}',
                  ),
                  _DetailLine(
                    'Total',
                    'R\$ ${reservation.finalTotal.toStringAsFixed(2)}',
                  ),
                  if (reservation.status == 'checked_in') ...[
                    _DetailLine(
                      'Tolerancia checkout',
                      '${reservation.checkoutGraceMinutes} minutos',
                    ),
                    _DetailLine(
                      'Excedente',
                      hasUnpaidExcess
                          ? '${reservation.checkoutExcessMinutes} min · R\$ ${reservation.checkoutExcessAmount.toStringAsFixed(2)}'
                          : 'Sem excedente pendente',
                    ),
                    if (hasUnpaidExcess)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text(
                          'Checkout bloqueado ate o pagamento do excedente.',
                          style: TextStyle(
                            color: Colors.red,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    'Servicos contratados',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  if (reservation.selectedServices.isEmpty)
                    const Text(
                      'Nenhum servico adicional contratado.',
                      style: TextStyle(color: AppTheme.textMuted),
                    )
                  else
                    for (final service in reservation.selectedServices)
                      _DetailLine(
                        service.name,
                        'R\$ ${service.price.toStringAsFixed(2)}',
                      ),
                ],
              ),
            ),
          ),
          actions: [
            SizedBox(
              width: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.red,
                    ),
                    onPressed: canCancel
                        ? () {
                            Navigator.pop(context);
                            showDialog<void>(
                              context: context,
                              builder: (_) => _CancelReservationDialog(
                                reservationId: reservation.id,
                                checkedIn: reservation.status == 'checked_in',
                                onCompleted: () {
                                  ref.invalidate(partnerParkingMapProvider);
                                  ref.invalidate(partnerReservationsProvider);
                                },
                              ),
                            );
                          }
                        : null,
                    icon: const Icon(Icons.cancel_outlined),
                    label: const Text('Cancelar'),
                  ),
                  OutlinedButton.icon(
                    onPressed:
                        reservation.paymentStatus == 'paid' && !hasUnpaidExcess
                        ? null
                        : () {
                            Navigator.pop(context);
                            showDialog<void>(
                              context: context,
                              builder: (_) => _CashierPaymentDialog(
                                reservationId: reservation.id,
                                amount: paymentAmount,
                                purpose: paymentPurpose,
                                onCompleted: () {
                                  ref.invalidate(partnerParkingMapProvider);
                                  ref.invalidate(partnerReservationsProvider);
                                },
                              ),
                            );
                          },
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: Text(
                      hasUnpaidExcess && reservation.paymentStatus == 'paid'
                          ? 'Pagar excedente'
                          : 'Pagamento',
                    ),
                  ),
                  if (reservation.status != 'checked_in')
                    FilledButton.icon(
                      onPressed: canCheckin
                          ? () {
                              Navigator.pop(context);
                              showDialog<void>(
                                context: context,
                                builder: (_) => _CheckinPhotosDialog(
                                  reservationId: reservation.id,
                                  onCompleted: () {
                                    ref.invalidate(partnerParkingMapProvider);
                                    ref.invalidate(partnerReservationsProvider);
                                  },
                                ),
                              );
                            }
                          : null,
                      icon: const Icon(Icons.login),
                      label: const Text('Check-in'),
                    ),
                  if (reservation.status == 'checked_in')
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        showDialog<void>(
                          context: context,
                          builder: (_) => _InspectionPhotosDialog(
                            reservationId: reservation.id,
                          ),
                        );
                      },
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Ver check-in'),
                    ),
                  if (canCheckout)
                    TextButton.icon(
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => const IncidentDialog(),
                      ),
                      icon: const Icon(
                        Icons.report_problem_outlined,
                        color: Colors.red,
                      ),
                      label: const Text(
                        'Informar ocorrência',
                        style: TextStyle(color: Colors.red),
                      ),
                    ),
                  if (canCheckout)
                    FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        showDialog<void>(
                          context: context,
                          builder: (_) => _CheckoutPhotosDialog(
                            reservationId: reservation.id,
                            customerForgot: false,
                            onCompleted: () {
                              ref.invalidate(partnerParkingMapProvider);
                              ref.invalidate(partnerReservationsProvider);
                            },
                          ),
                        );
                      },
                      icon: const Icon(Icons.logout),
                      label: const Text('Registrar checkout'),
                    ),
                  if (canCheckout) ...[
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        showDialog<void>(
                          context: context,
                          builder: (_) => _CheckoutPhotosDialog(
                            reservationId: reservation.id,
                            customerForgot: true,
                            onCompleted: () {
                              ref.invalidate(partnerParkingMapProvider);
                              ref.invalidate(partnerReservationsProvider);
                            },
                          ),
                        );
                      },
                      icon: const Icon(Icons.person_off_outlined),
                      label: const Text('Registrar checkout do cliente'),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  String _periodLabel(PartnerSlotReservation reservation) {
    final plan = switch (reservation.pricingPlan) {
      'daily' => 'diaria',
      'weekly' => 'semanal',
      'monthly' => 'mensal',
      _ => '${reservation.durationHours}h',
    };
    return plan;
  }

  String _arrivalDetail(PartnerSlotReservation reservation) {
    final arrival = reservation.arrivalEstimateAt.toLocal();
    final hour = arrival.hour.toString().padLeft(2, '0');
    final minute = arrival.minute.toString().padLeft(2, '0');
    if (reservation.isManualArrival) {
      return 'Informada manualmente · ${hour}h$minute';
    }
    return '${reservation.routeMinutes} minutos · ${hour}h$minute';
  }

  String _expiryDetail(PartnerSlotReservation reservation) {
    final remaining = reservation.holdExpiresAt.toLocal().difference(
      DateTime.now(),
    );
    if (reservation.status == 'checked_in') return 'Reserva em permanencia';
    if (remaining.inSeconds <= 0) return 'Prazo expirado';
    return 'Expira em ${_shortDuration(remaining)}';
  }

  String _slotTypeLabel(String type) {
    return switch (type) {
      'covered' => 'Coberta',
      'vip' => 'VIP',
      'large' => 'Carro grande',
      'bus' => 'Onibus',
      'pickup' => 'Picape',
      _ => 'Descoberta',
    };
  }
}

class _FreeSlotReservationDialog extends ConsumerStatefulWidget {
  final String parkingId;
  final String slotCode;
  final String slotType;
  final Map<String, double> pricing;

  const _FreeSlotReservationDialog({
    required this.parkingId,
    required this.slotCode,
    required this.slotType,
    required this.pricing,
  });

  @override
  ConsumerState<_FreeSlotReservationDialog> createState() =>
      _FreeSlotReservationDialogState();
}

class _FreeSlotReservationDialogState
    extends ConsumerState<_FreeSlotReservationDialog> {
  final cashReceivedController = TextEditingController();
  final arrivalTimeController = TextEditingController();
  final plateController = TextEditingController();
  final ownerPhoneController = TextEditingController();
  bool arrivalNow = true;
  String? createdReservationId;
  _OperationalReservationMode mode = _OperationalReservationMode.preReserve;
  _OperationalPaymentMethod paymentMethod = _OperationalPaymentMethod.cash;
  _OperationalPricingPlan pricingPlan = _OperationalPricingPlan.hourly;
  _OperationalPayTiming payTiming = _OperationalPayTiming.checkout;
  TimeOfDay arrivalTime = TimeOfDay.now();
  DateTimeRange? selectedDateRange;
  String? pixQrCode;
  String? pendingPixPaymentId;
  double? finalTotal;
  double? changeAmount;
  bool isSubmitting = false;
  bool customerAcceptedTerms = false;
  Map<String, dynamic>? foundCustomer;
  bool isSearchingPlate = false;
  Timer? _plateDebounce;

  int get dailyDays {
    if (selectedDateRange == null) return 1;
    final diff = selectedDateRange!.end
        .difference(selectedDateRange!.start)
        .inDays;
    return diff > 0 ? diff : 1;
  }

  void _onPlateChanged(String text) {
    _plateDebounce?.cancel();
    final clean = text.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();
    if (clean.length < 7) {
      if (foundCustomer != null) {
        setState(() => foundCustomer = null);
      }
      return;
    }
    _plateDebounce = Timer(const Duration(milliseconds: 600), () async {
      final token = ref.read(authProvider).accessToken;
      if (token == null) return;
      setState(() => isSearchingPlate = true);
      try {
        final res = await ApiService().getAuthorizedMap(
          '/partners/customer-by-plate?plate=$clean',
          token,
        );
        if (!mounted) return;
        if (res['found'] == true) {
          setState(() {
            foundCustomer = res;
            if (ownerPhoneController.text.trim().isEmpty &&
                res['customer_phone'] != null) {
              ownerPhoneController.text = res['customer_phone'].toString();
            }
          });
        } else {
          setState(() => foundCustomer = null);
        }
      } catch (_) {
        if (mounted) setState(() => foundCustomer = null);
      } finally {
        if (mounted) setState(() => isSearchingPlate = false);
      }
    });
  }

  Future<void> _selectDailyPeriod() async {
    final now = DateTime.now();
    final initialStart = selectedDateRange?.start ?? now;
    final initialEnd =
        selectedDateRange?.end ?? now.add(const Duration(days: 1));
    final picked = await showDateRangePicker(
      context: context,
      useRootNavigator: true,
      firstDate: now.subtract(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 180)),
      initialDateRange: DateTimeRange(start: initialStart, end: initialEnd),
      helpText: 'Selecione o período da diária',
      cancelText: 'Cancelar',
      confirmText: 'Confirmar período',
    );
    if (picked != null) {
      setState(() {
        selectedDateRange = picked;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    final now = TimeOfDay.now();
    arrivalTime = now;
    arrivalTimeController.text = _formatTime(now);
  }

  @override
  void dispose() {
    _plateDebounce?.cancel();
    cashReceivedController.dispose();
    arrivalTimeController.dispose();
    plateController.dispose();
    ownerPhoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Vaga ${widget.slotCode}'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Crie uma pre-reserva sem pagamento ou uma reserva confirmada com pagamento.',
                style: TextStyle(color: AppTheme.textMuted),
              ),
              const SizedBox(height: 10),
              _DetailLine('Tipo de vaga', _slotTypeLabel(widget.slotType)),
              TextField(
                controller: plateController,
                enabled: !isSubmitting && createdReservationId == null,
                textCapitalization: TextCapitalization.characters,
                onChanged: _onPlateChanged,
                decoration: InputDecoration(
                  labelText: 'Placa do veículo',
                  prefixIcon: const Icon(Icons.directions_car),
                  suffixIcon: isSearchingPlate
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: Padding(
                            padding: EdgeInsets.all(12),
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : (foundCustomer != null
                            ? const Icon(Icons.verified, color: Colors.green)
                            : null),
                ),
              ),
              if (foundCustomer != null)
                Container(
                  margin: const EdgeInsets.only(top: 8, bottom: 4),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.green.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.green.shade300),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.person, color: Colors.green, size: 22),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Cliente: ${foundCustomer!['customer_name']}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.green,
                              ),
                            ),
                            if (foundCustomer!['vehicle_model'] != null &&
                                foundCustomer!['vehicle_model']
                                    .toString()
                                    .isNotEmpty)
                              Text(
                                'Veículo: ${foundCustomer!['vehicle_model']}',
                                style: const TextStyle(fontSize: 12),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              CountryPhoneField(
                controller: ownerPhoneController,
                labelText: 'Telefone do proprietário com DDD',
                enabled: !isSubmitting && createdReservationId == null,
                required: true,
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () async {
                    final phone = ownerPhoneController.text.replaceAll(
                      RegExp(r'\D'),
                      '',
                    );
                    if (phone.length < 10) return;
                    final plate = plateController.text.trim().toUpperCase();
                    final resCode = createdReservationId != null
                        ? 'Código da sua reserva: #${createdReservationId!.substring(createdReservationId!.length > 6 ? createdReservationId!.length - 6 : 0)}\n'
                        : '';
                    final message =
                        'Olá! Sua reserva no ParkHere para o veículo $plate foi registrada.\n'
                        '$resCode'
                        'Baixe o aplicativo para acompanhar e gerenciar sua vaga:\n'
                        '📱 Android (Google Play): https://play.google.com/store/apps/details?id=com.parkhere.app\n'
                        '🍎 iOS (App Store): https://apps.apple.com/app/parkhere/id123456789';
                    final uri = Uri.parse(
                      'https://wa.me/55$phone?text=${Uri.encodeComponent(message)}',
                    );
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  },
                  icon: const Icon(Icons.share),
                  label: const Text(
                    'Enviar comprovante e links das lojas via WhatsApp',
                  ),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Cliente já está no estacionamento'),
                subtitle: const Text(
                  'O horário atual será registrado ao confirmar.',
                ),
                value: arrivalNow,
                onChanged: isSubmitting || createdReservationId != null
                    ? null
                    : (value) => setState(() => arrivalNow = value),
              ),
              if (!arrivalNow)
                TextField(
                  controller: arrivalTimeController,
                  readOnly: true,
                  decoration: const InputDecoration(
                    labelText: 'Previsao manual de chegada',
                    prefixIcon: Icon(Icons.schedule),
                  ),
                  onTap: isSubmitting
                      ? null
                      : () async {
                          final selected = await showTimePicker(
                            context: context,
                            initialTime: arrivalTime,
                          );
                          if (selected == null) return;
                          setState(() {
                            arrivalTime = selected;
                            arrivalTimeController.text = _formatTime(selected);
                          });
                        },
                ),
              const SizedBox(height: 14),
              SegmentedButton<_OperationalReservationMode>(
                segments: const [
                  ButtonSegment(
                    value: _OperationalReservationMode.preReserve,
                    icon: Icon(Icons.schedule),
                    label: Text('Pre-reserva'),
                  ),
                  ButtonSegment(
                    value: _OperationalReservationMode.paidReservation,
                    icon: Icon(Icons.verified_outlined),
                    label: Text('Reserva'),
                  ),
                ],
                selected: {mode},
                onSelectionChanged: isSubmitting
                    ? null
                    : (values) => setState(() {
                        mode = values.first;
                        if (pricingPlan == _OperationalPricingPlan.hourly) {
                          payTiming = _OperationalPayTiming.checkout;
                        }
                        pixQrCode = null;
                        pendingPixPaymentId = null;
                        finalTotal = null;
                        changeAmount = null;
                      }),
              ),
              if (mode == _OperationalReservationMode.paidReservation) ...[
                const SizedBox(height: 14),
                DropdownButtonFormField<_OperationalPricingPlan>(
                  initialValue: pricingPlan,
                  decoration: const InputDecoration(labelText: 'Modalidade'),
                  items: const [
                    DropdownMenuItem(
                      value: _OperationalPricingPlan.hourly,
                      child: Text('Por hora'),
                    ),
                    DropdownMenuItem(
                      value: _OperationalPricingPlan.daily,
                      child: Text('Diaria'),
                    ),
                    DropdownMenuItem(
                      value: _OperationalPricingPlan.weekly,
                      child: Text('Semanal'),
                    ),
                    DropdownMenuItem(
                      value: _OperationalPricingPlan.monthly,
                      child: Text('Mensal'),
                    ),
                  ],
                  onChanged: isSubmitting
                      ? null
                      : (value) {
                          if (value == null) return;
                          setState(() {
                            pricingPlan = value;
                            if (pricingPlan == _OperationalPricingPlan.hourly) {
                              payTiming = _OperationalPayTiming.checkout;
                            }
                            pixQrCode = null;
                            pendingPixPaymentId = null;
                            finalTotal = null;
                            changeAmount = null;
                          });
                        },
                ),
                if (pricingPlan == _OperationalPricingPlan.daily) ...[
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: isSubmitting ? null : _selectDailyPeriod,
                    icon: const Icon(Icons.date_range),
                    label: Text(
                      selectedDateRange == null
                          ? 'Selecionar período no calendário'
                          : 'Alterar período ($dailyDays ${dailyDays == 1 ? "diária" : "diárias"})',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.softCyan.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: AppTheme.primary.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.calendar_today,
                          size: 18,
                          color: AppTheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            selectedDateRange == null
                                ? 'Período padrão: 1 diária selecionada'
                                : '${DateFormat("dd/MM/yyyy").format(selectedDateRange!.start)} até ${DateFormat("dd/MM/yyyy").format(selectedDateRange!.end)} ($dailyDays ${dailyDays == 1 ? "dia" : "dias"} selecionados)',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                _OperationalPricePreview(
                  plan: pricingPlan,
                  pricing: widget.pricing,
                  days: pricingPlan == _OperationalPricingPlan.daily
                      ? dailyDays
                      : 1,
                ),
                const SizedBox(height: 12),
                SegmentedButton<_OperationalPayTiming>(
                  segments: const [
                    ButtonSegment(
                      value: _OperationalPayTiming.now,
                      icon: Icon(Icons.payments_outlined),
                      label: Text('Pagar agora'),
                    ),
                    ButtonSegment(
                      value: _OperationalPayTiming.checkout,
                      icon: Icon(Icons.logout),
                      label: Text('Na volta'),
                    ),
                  ],
                  selected: {payTiming},
                  onSelectionChanged:
                      isSubmitting ||
                          pricingPlan == _OperationalPricingPlan.hourly
                      ? null
                      : (values) => setState(() {
                          payTiming = values.first;
                          pixQrCode = null;
                          pendingPixPaymentId = null;
                          finalTotal = null;
                          changeAmount = null;
                        }),
                ),
                if (pricingPlan == _OperationalPricingPlan.hourly)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Na modalidade por hora, o pagamento deve ser realizado no checkout.',
                      style: TextStyle(color: AppTheme.textMuted),
                    ),
                  ),
              ],
              TextButton.icon(
                onPressed: () => _showParkingReservationTerms(context),
                icon: const Icon(Icons.description_outlined),
                label: Text(
                  Localizations.localeOf(context).languageCode == 'en'
                      ? 'Review reservation terms'
                      : 'Consultar termos da reserva',
                ),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: customerAcceptedTerms,
                onChanged: isSubmitting || createdReservationId != null
                    ? null
                    : (value) => setState(
                        () => customerAcceptedTerms = value ?? false,
                      ),
                title: Text(
                  Localizations.localeOf(context).languageCode == 'en'
                      ? 'I confirm the customer reviewed and accepted the reservation terms.'
                      : 'Confirmo que o cliente revisou e aceitou os termos da reserva.',
                ),
              ),
              if (mode == _OperationalReservationMode.preReserve) ...[
                const SizedBox(height: 14),
                DropdownButtonFormField<_OperationalPricingPlan>(
                  initialValue: pricingPlan,
                  decoration: const InputDecoration(labelText: 'Modalidade'),
                  items: const [
                    DropdownMenuItem(
                      value: _OperationalPricingPlan.hourly,
                      child: Text('Por hora'),
                    ),
                    DropdownMenuItem(
                      value: _OperationalPricingPlan.daily,
                      child: Text('Diária'),
                    ),
                    DropdownMenuItem(
                      value: _OperationalPricingPlan.weekly,
                      child: Text('Semanal'),
                    ),
                    DropdownMenuItem(
                      value: _OperationalPricingPlan.monthly,
                      child: Text('Mensal'),
                    ),
                  ],
                  onChanged: isSubmitting
                      ? null
                      : (value) {
                          if (value != null) {
                            setState(() => pricingPlan = value);
                          }
                        },
                ),
                if (pricingPlan == _OperationalPricingPlan.daily) ...[
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: isSubmitting ? null : _selectDailyPeriod,
                    icon: const Icon(Icons.date_range),
                    label: Text(
                      selectedDateRange == null
                          ? 'Selecionar período no calendário'
                          : 'Alterar período ($dailyDays ${dailyDays == 1 ? "diária" : "diárias"})',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.softCyan.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: AppTheme.primary.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.calendar_today,
                          size: 18,
                          color: AppTheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            selectedDateRange == null
                                ? 'Período padrão: 1 diária selecionada'
                                : '${DateFormat("dd/MM/yyyy").format(selectedDateRange!.start)} até ${DateFormat("dd/MM/yyyy").format(selectedDateRange!.end)} ($dailyDays ${dailyDays == 1 ? "dia" : "dias"} selecionados)',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                _OperationalPricePreview(
                  plan: pricingPlan,
                  pricing: widget.pricing,
                  days: pricingPlan == _OperationalPricingPlan.daily
                      ? dailyDays
                      : 1,
                ),
              ],
              if (mode == _OperationalReservationMode.paidReservation &&
                  payTiming == _OperationalPayTiming.now) ...[
                const SizedBox(height: 14),
                DropdownButtonFormField<_OperationalPaymentMethod>(
                  initialValue: paymentMethod,
                  decoration: const InputDecoration(
                    labelText: 'Forma de pagamento',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: _OperationalPaymentMethod.cash,
                      child: Text('Dinheiro'),
                    ),
                    DropdownMenuItem(
                      value: _OperationalPaymentMethod.pix,
                      child: Text('Pix'),
                    ),
                    DropdownMenuItem(
                      value: _OperationalPaymentMethod.card,
                      child: Text('Cartao - maquininha V2'),
                    ),
                  ],
                  onChanged: isSubmitting
                      ? null
                      : (value) {
                          if (value == null) return;
                          setState(() {
                            paymentMethod = value;
                            pixQrCode = null;
                            pendingPixPaymentId = null;
                            finalTotal = null;
                            changeAmount = null;
                          });
                        },
                ),
                if (paymentMethod == _OperationalPaymentMethod.cash) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: cashReceivedController,
                    enabled: !isSubmitting,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Valor recebido',
                      prefixText: 'R\$ ',
                    ),
                  ),
                ],
                if (paymentMethod == _OperationalPaymentMethod.card) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Integracao com maquininha sera habilitada na V2.',
                    style: TextStyle(color: AppTheme.textMuted),
                  ),
                ],
                if (finalTotal != null) ...[
                  const SizedBox(height: 12),
                  _DetailLine('Total', 'R\$ ${finalTotal!.toStringAsFixed(2)}'),
                ],
                if (changeAmount != null)
                  _DetailLine(
                    'Troco',
                    'R\$ ${changeAmount!.toStringAsFixed(2)}',
                  ),
                if (pixQrCode != null) ...[
                  const Text('Simulação: QR demonstrativo, sem cobrança real.'),
                  const SizedBox(height: 12),
                  Center(
                    child: QrImageView(
                      data: pixQrCode!,
                      size: 180,
                      backgroundColor: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SelectableText(
                    pixQrCode!,
                    style: const TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
              if (mode == _OperationalReservationMode.paidReservation) ...[
                const SizedBox(height: 10),
                Text(
                  payTiming == _OperationalPayTiming.now
                      ? 'O pagamento fica registrado para cliente, estabelecimento e admin do sistema.'
                      : 'A reserva fica pendente no caixa para receber no checkout.',
                  style: const TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: isSubmitting ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed:
              !isSubmitting &&
                  (payTiming == _OperationalPayTiming.checkout ||
                      paymentMethod != _OperationalPaymentMethod.card)
              ? _submit
              : null,
          icon: isSubmitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.check),
          label: Text(
            pendingPixPaymentId != null
                ? 'Confirmar simulação Pix'
                : mode == _OperationalReservationMode.preReserve
                ? 'Criar pre-reserva'
                : 'Criar reserva',
          ),
        ),
      ],
    );
  }

  Future<void> _showParkingReservationTerms(BuildContext context) async {
    final english = Localizations.localeOf(context).languageCode == 'en';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          english ? 'Parking reservation terms' : 'Termos do estacionamento',
        ),
        content: SingleChildScrollView(
          child: Text(
            english
                ? 'ParkHere facilitates discovery, communication and the digital booking flow. The identified provider performs the booked service. ParkHere remains responsible for its own platform duties as required by law; this acceptance does not waive consumer rights.\n\nI reviewed the location, parking-space category, period, vehicle plate, price, fees, arrival estimate, grace period and cancellation terms. The identified business operates the parking service; statutory rights remain.'
                : 'O ParkHere facilita a descoberta, comunicação e fluxo digital da reserva. O prestador identificado executa o serviço contratado. O ParkHere mantém as obrigações próprias da plataforma conforme sua atuação e a legislação; este aceite não renuncia a direitos legais do consumidor.\n\nRevisei unidade, categoria da vaga, período, placa, preço, taxas, previsão de chegada, tolerância e cancelamento. O estabelecimento identificado opera o estacionamento e informa as regras de guarda e permanência; continuam válidos os direitos previstos em lei.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(english ? 'Close' : 'Fechar'),
          ),
        ],
      ),
    );
  }

  Future<void> _submit() async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) return;
    final termsLocale = Localizations.localeOf(context).languageCode == 'en'
        ? 'en'
        : 'pt_BR';

    setState(() => isSubmitting = true);
    try {
      if (pendingPixPaymentId != null) {
        await confirmOperationalPayment(
          token: token,
          paymentId: pendingPixPaymentId!,
        );
        ref.invalidate(partnerParkingMapProvider);
        ref.invalidate(partnerReservationsProvider);
        if (!mounted) return;
        Navigator.pop(context);
        await ApiFeedback.show(
          context,
          'Pix simulado. Nenhuma cobrança realizada.',
          isError: false,
        );
        return;
      }

      final plate = plateController.text
          .replaceAll(RegExp(r'[\s-]'), '')
          .toUpperCase();
      final phone = ownerPhoneController.text.replaceAll(RegExp(r'\D'), '');
      if (!RegExp(r'^[A-Z]{3}[0-9][A-Z0-9][0-9]{2}$').hasMatch(plate)) {
        throw Exception('Informe uma placa válida.');
      }
      if (phone.length < 10 || phone.length > 13) {
        throw Exception('Informe o telefone do proprietário com DDD.');
      }
      if (!customerAcceptedTerms) {
        throw Exception('Confirme o aceite dos termos pelo cliente.');
      }
      final reservation = createdReservationId == null
          ? await createOperationalReservation(
              token: token,
              parkingId: widget.parkingId,
              spotCode: widget.slotCode,
              spotType: widget.slotType,
              pricingPlan: pricingPlan.apiValue,
              durationHours: pricingPlan == _OperationalPricingPlan.daily
                  ? dailyDays * 24
                  : 1,
              arrivalEstimateAt:
                  (pricingPlan == _OperationalPricingPlan.daily &&
                      selectedDateRange != null)
                  ? selectedDateRange!.start
                  : (arrivalNow ? DateTime.now() : _arrivalDateTime()),
              arrivalNow: arrivalNow,
              plate: plate,
              ownerPhone: phone,
              termsAccepted: customerAcceptedTerms,
              termsLocale: termsLocale,
            )
          : {'id': createdReservationId};
      createdReservationId = reservation['id'] as String;
      ref.invalidate(partnerParkingMapProvider);
      ref.invalidate(partnerReservationsProvider);
      final reservationId = reservation['id'] as String;

      if (mode == _OperationalReservationMode.paidReservation &&
          payTiming == _OperationalPayTiming.now) {
        final payment = await createOperationalPaymentIntent(
          token: token,
          reservationId: reservationId,
          method: paymentMethod.apiValue,
          cashReceived: paymentMethod == _OperationalPaymentMethod.cash
              ? _parseMoney(cashReceivedController.text)
              : null,
        );
        final total = (payment['gross_amount'] as num).toDouble();

        if (paymentMethod == _OperationalPaymentMethod.cash) {
          final received = _parseMoney(cashReceivedController.text);
          if (received < total) {
            throw Exception('Valor recebido menor que o total.');
          }
          await confirmOperationalPayment(
            token: token,
            paymentId: payment['id'] as String,
          );
          setState(() {
            finalTotal = total;
            changeAmount = received - total;
          });
        } else if (paymentMethod == _OperationalPaymentMethod.pix) {
          setState(() {
            finalTotal = total;
            pixQrCode = payment['qr_code'] as String?;
            pendingPixPaymentId = payment['id'] as String;
          });
          return;
        }
      }

      ref.invalidate(partnerParkingMapProvider);
      ref.invalidate(partnerReservationsProvider);
      if (!mounted) return;
      Navigator.pop(context);
      await ApiFeedback.show(
        context,
        mode == _OperationalReservationMode.preReserve
            ? 'Pré-reserva criada.'
            : payTiming == _OperationalPayTiming.now
            ? 'Reserva confirmada com pagamento.'
            : 'Reserva criada para pagamento no checkout.',
        isError: false,
      );
    } catch (error) {
      if (!mounted) return;
      await ApiFeedback.show(context, 'Erro ao criar reserva: $error');
    } finally {
      if (mounted) setState(() => isSubmitting = false);
    }
  }

  double _parseMoney(String value) {
    final normalized = value.trim().replaceAll('.', '').replaceAll(',', '.');
    return double.tryParse(normalized) ?? 0;
  }

  DateTime _arrivalDateTime() {
    return manualArrival(
      now: DateTime.now(),
      hour: arrivalTime.hour,
      minute: arrivalTime.minute,
    );
  }

  String _formatTime(TimeOfDay time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '${hour}h$minute';
  }
}

class _OperationalPricePreview extends StatelessWidget {
  final _OperationalPricingPlan plan;
  final Map<String, double> pricing;
  final int days;

  const _OperationalPricePreview({
    required this.plan,
    required this.pricing,
    this.days = 1,
  });

  @override
  Widget build(BuildContext context) {
    final value = pricing[plan.apiValue];
    String text;
    if (value == null) {
      text = 'Não configurado para este tipo de vaga';
    } else if (plan == _OperationalPricingPlan.daily && days > 1) {
      final total = value * days;
      text =
          'R\$ ${total.toStringAsFixed(2)} ($days diárias x R\$ ${value.toStringAsFixed(2)})';
    } else {
      text = 'R\$ ${value.toStringAsFixed(2)}';
    }
    return InputDecorator(
      decoration: const InputDecoration(
        labelText: 'Valor cadastrado para esta modalidade',
        prefixIcon: Icon(Icons.sell_outlined),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: value == null ? AppTheme.textMuted : AppTheme.primary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

enum _OperationalReservationMode { preReserve, paidReservation }

enum _OperationalPaymentMethod {
  cash('cash'),
  pix('pix'),
  card('credit_card');

  final String apiValue;

  const _OperationalPaymentMethod(this.apiValue);
}

enum _OperationalPricingPlan {
  hourly('hourly'),
  daily('daily'),
  weekly('weekly'),
  monthly('monthly');

  final String apiValue;

  const _OperationalPricingPlan(this.apiValue);
}

enum _OperationalPayTiming { now, checkout }

class _CancelReservationDialog extends ConsumerStatefulWidget {
  final String reservationId;
  final bool checkedIn;
  final VoidCallback onCompleted;

  const _CancelReservationDialog({
    required this.reservationId,
    required this.checkedIn,
    required this.onCompleted,
  });

  @override
  ConsumerState<_CancelReservationDialog> createState() =>
      _CancelReservationDialogState();
}

class _CancelReservationDialogState
    extends ConsumerState<_CancelReservationDialog> {
  final reasonController = TextEditingController();
  bool isSubmitting = false;

  @override
  void dispose() {
    reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Cancelar reserva'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.checkedIn
                  ? 'Esta reserva ja teve check-in. Somente o gestor do parceiro pode cancelar.'
                  : 'Cancelamento em ate 5 minutos nao gera custo. Depois disso, aplica taxa administrativa configurada pelo gestor do app.',
              style: const TextStyle(color: AppTheme.textMuted),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonController,
              enabled: !isSubmitting,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Motivo do cancelamento',
                alignLabelWithHint: true,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: isSubmitting ? null : () => Navigator.pop(context),
          child: const Text('Voltar'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: Colors.red),
          onPressed: isSubmitting ? null : _cancel,
          icon: isSubmitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.cancel_outlined),
          label: const Text('Confirmar cancelamento'),
        ),
      ],
    );
  }

  Future<void> _cancel() async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) return;

    setState(() => isSubmitting = true);
    try {
      await cancelOperationalReservation(
        token: token,
        reservationId: widget.reservationId,
        reason: reasonController.text.trim(),
      );
      widget.onCompleted();
      if (!mounted) return;
      Navigator.pop(context);
      await ApiFeedback.show(context, 'Reserva cancelada.', isError: false);
    } catch (error) {
      if (!mounted) return;
      await ApiFeedback.show(context, 'Erro ao cancelar reserva: $error');
    } finally {
      if (mounted) setState(() => isSubmitting = false);
    }
  }
}

class _CashierPaymentDialog extends ConsumerStatefulWidget {
  final String reservationId;
  final double amount;
  final String purpose;
  final VoidCallback onCompleted;

  const _CashierPaymentDialog({
    required this.reservationId,
    required this.amount,
    this.purpose = 'reservation',
    required this.onCompleted,
  });

  @override
  ConsumerState<_CashierPaymentDialog> createState() =>
      _CashierPaymentDialogState();
}

class _CashierPaymentDialogState extends ConsumerState<_CashierPaymentDialog> {
  final cashReceivedController = TextEditingController();
  _OperationalPaymentMethod paymentMethod = _OperationalPaymentMethod.cash;
  bool isSubmitting = false;
  String? pixQrCode;
  String? pendingPixPaymentId;
  double? changeAmount;

  @override
  void dispose() {
    cashReceivedController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.purpose == 'checkout_excess'
            ? 'Pagamento de excedente'
            : 'Caixa do estacionamento',
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DetailLine('Total', 'R\$ ${widget.amount.toStringAsFixed(2)}'),
              if (widget.purpose == 'checkout_excess') ...[
                const SizedBox(height: 6),
                const Text(
                  'Este pagamento libera o checkout da vaga.',
                  style: TextStyle(color: AppTheme.textMuted),
                ),
              ],
              const SizedBox(height: 12),
              DropdownButtonFormField<_OperationalPaymentMethod>(
                initialValue: paymentMethod,
                decoration: const InputDecoration(
                  labelText: 'Forma de pagamento',
                ),
                items: const [
                  DropdownMenuItem(
                    value: _OperationalPaymentMethod.cash,
                    child: Text('Dinheiro'),
                  ),
                  DropdownMenuItem(
                    value: _OperationalPaymentMethod.pix,
                    child: Text('Pix'),
                  ),
                  DropdownMenuItem(
                    value: _OperationalPaymentMethod.card,
                    child: Text('Cartao - maquininha V2'),
                  ),
                ],
                onChanged: isSubmitting
                    ? null
                    : (value) {
                        if (value == null) return;
                        setState(() {
                          paymentMethod = value;
                          pixQrCode = null;
                          pendingPixPaymentId = null;
                          changeAmount = null;
                        });
                      },
              ),
              if (paymentMethod == _OperationalPaymentMethod.cash) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: cashReceivedController,
                  enabled: !isSubmitting,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Valor recebido',
                    prefixText: 'R\$ ',
                  ),
                ),
              ],
              if (paymentMethod == _OperationalPaymentMethod.card) ...[
                const SizedBox(height: 12),
                const Text(
                  'Integracao com maquininha sera habilitada na V2.',
                  style: TextStyle(color: AppTheme.textMuted),
                ),
              ],
              if (changeAmount != null) ...[
                const SizedBox(height: 12),
                _DetailLine('Troco', 'R\$ ${changeAmount!.toStringAsFixed(2)}'),
              ],
              if (pixQrCode != null) ...[
                const Text('Simulação: QR demonstrativo, sem cobrança real.'),
                const SizedBox(height: 12),
                Center(
                  child: QrImageView(
                    data: pixQrCode!,
                    size: 180,
                    backgroundColor: Colors.white,
                  ),
                ),
                const SizedBox(height: 8),
                SelectableText(
                  pixQrCode!,
                  style: const TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: isSubmitting ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed:
              !isSubmitting && paymentMethod != _OperationalPaymentMethod.card
              ? _receivePayment
              : null,
          icon: isSubmitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.point_of_sale),
          label: Text(
            pendingPixPaymentId != null
                ? 'Confirmar simulação Pix'
                : paymentMethod == _OperationalPaymentMethod.pix
                ? 'Gerar QR Pix'
                : 'Receber',
          ),
        ),
      ],
    );
  }

  Future<void> _receivePayment() async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) return;

    setState(() => isSubmitting = true);
    try {
      if (pendingPixPaymentId != null) {
        await confirmOperationalPayment(
          token: token,
          paymentId: pendingPixPaymentId!,
        );
        widget.onCompleted();
        if (!mounted) return;
        Navigator.pop(context);
        await ApiFeedback.show(
          context,
          'Pix simulado. Nenhuma cobrança realizada.',
          isError: false,
        );
        return;
      }

      final payment = await createOperationalPaymentIntent(
        token: token,
        reservationId: widget.reservationId,
        method: paymentMethod.apiValue,
        purpose: widget.purpose,
        cashReceived: paymentMethod == _OperationalPaymentMethod.cash
            ? _parseMoney(cashReceivedController.text)
            : null,
      );
      final total = (payment['gross_amount'] as num).toDouble();
      if (paymentMethod == _OperationalPaymentMethod.cash) {
        final received = _parseMoney(cashReceivedController.text);
        if (received < total) {
          throw Exception('Valor recebido menor que o total.');
        }
        await confirmOperationalPayment(
          token: token,
          paymentId: payment['id'] as String,
        );
        setState(() => changeAmount = received - total);
      } else {
        setState(() {
          pixQrCode = payment['qr_code'] as String?;
          pendingPixPaymentId = payment['id'] as String;
        });
        return;
      }

      widget.onCompleted();
      if (!mounted) return;
      Navigator.pop(context);
      await ApiFeedback.show(
        context,
        'Pagamento recebido no caixa.',
        isError: false,
      );
    } catch (error) {
      if (!mounted) return;
      await _showCenteredError(context, 'Erro no caixa: $error');
    } finally {
      if (mounted) setState(() => isSubmitting = false);
    }
  }

  double _parseMoney(String value) {
    final normalized = value.trim().replaceAll('.', '').replaceAll(',', '.');
    return double.tryParse(normalized) ?? 0;
  }
}

class _InspectionPhotosDialog extends ConsumerWidget {
  final String reservationId;

  const _InspectionPhotosDialog({required this.reservationId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final token = ref.read(authProvider).accessToken;
    if (token == null) {
      return const AlertDialog(content: Text('Sessão expirada.'));
    }
    return AlertDialog(
      title: const Text('Fotos do check-in'),
      content: SizedBox(
        width: 420,
        child: FutureBuilder<dynamic>(
          future: ApiService().getAuthorized(
            '/reservations/$reservationId/photos',
            token,
          ),
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const SizedBox(
                height: 80,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError) {
              return Text(
                'Não foi possível carregar as fotos: ${snapshot.error}',
              );
            }
            final payload = snapshot.data as Map<String, dynamic>? ?? {};
            final photos = (payload['photos'] as List<dynamic>? ?? [])
                .whereType<Map<String, dynamic>>()
                .toList();
            if (photos.isEmpty) return const Text('Nenhuma foto disponível.');
            return ListView.separated(
              shrinkWrap: true,
              itemCount: photos.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, index) {
                final photo = photos[index];
                return ListTile(
                  leading: const Icon(Icons.photo_outlined),
                  title: Text('${photo['kind'] ?? ''}'.toUpperCase()),
                  subtitle: Text(
                    '${photo['filename'] ?? ''} · retenção de 7 dias',
                  ),
                );
              },
            );
          },
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fechar'),
        ),
      ],
    );
  }
}

class _CheckinPhotosDialog extends ConsumerStatefulWidget {
  final String reservationId;
  final VoidCallback onCompleted;

  const _CheckinPhotosDialog({
    required this.reservationId,
    required this.onCompleted,
  });

  @override
  ConsumerState<_CheckinPhotosDialog> createState() =>
      _CheckinPhotosDialogState();
}

class _CheckinPhotosDialogState extends ConsumerState<_CheckinPhotosDialog> {
  final Map<String, XFile?> photos = {
    'Frente': null,
    'Traseira': null,
    'Lateral esquerda': null,
    'Lateral direita': null,
  };
  bool isSubmitting = false;

  bool get hasAllPhotos => photos.values.every((photo) => photo != null);

  @override
  Widget build(BuildContext context) {
    final canUseCamera =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);

    return AlertDialog(
      title: const Text('Check-in com fotos'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Capture frente, traseira e laterais do veiculo antes de confirmar o check-in.',
                style: TextStyle(color: AppTheme.textMuted),
              ),
              const SizedBox(height: 14),
              for (final entry in photos.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: OutlinedButton.icon(
                    onPressed: canUseCamera && !isSubmitting
                        ? () => _takePhoto(entry.key)
                        : null,
                    icon: Icon(
                      entry.value == null
                          ? Icons.photo_camera_outlined
                          : Icons.check_circle,
                    ),
                    label: Text(entry.key),
                  ),
                ),
              if (!canUseCamera)
                const Text(
                  'O check-in com fotos deve ser feito no celular.',
                  style: TextStyle(color: Colors.red),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: isSubmitting ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: hasAllPhotos && !isSubmitting ? _confirmCheckin : null,
          icon: isSubmitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.login),
          label: const Text('Confirmar check-in'),
        ),
      ],
    );
  }

  Future<void> _takePhoto(String label) async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;
    setState(() => photos[label] = picked);
  }

  Future<void> _confirmCheckin() async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) return;

    setState(() => isSubmitting = true);
    try {
      for (final entry in photos.entries) {
        final photo = entry.value!;
        await ApiService().uploadAuthorizedFile(
          '/reservations/${widget.reservationId}/photos?kind=${_photoKind(entry.key)}',
          token,
          photo.name,
          await photo.readAsBytes(),
        );
      }
      await checkinOperationalReservation(
        token: token,
        reservationId: widget.reservationId,
      );
      widget.onCompleted();
      if (!mounted) return;
      Navigator.pop(context);
      await ApiFeedback.show(context, 'Check-in realizado.', isError: false);
    } catch (error) {
      if (!mounted) return;
      await _showCenteredError(context, 'Erro ao realizar check-in: $error');
    } finally {
      if (mounted) setState(() => isSubmitting = false);
    }
  }

  String _photoKind(String label) => switch (label) {
    'Frente' => 'front',
    'Traseira' => 'rear',
    'Lateral esquerda' => 'left',
    _ => 'right',
  };
}

class _CheckoutPhotosDialog extends ConsumerStatefulWidget {
  final String reservationId;
  final bool customerForgot;
  final VoidCallback onCompleted;

  const _CheckoutPhotosDialog({
    required this.reservationId,
    required this.customerForgot,
    required this.onCompleted,
  });

  @override
  ConsumerState<_CheckoutPhotosDialog> createState() =>
      _CheckoutPhotosDialogState();
}

class _CheckoutPhotosDialogState extends ConsumerState<_CheckoutPhotosDialog> {
  XFile? spotPhoto;
  final reasonController = TextEditingController(
    text: 'Cliente deixou o estacionamento sem realizar o checkout.',
  );
  bool isSubmitting = false;

  bool get hasPhoto => spotPhoto != null;

  @override
  void dispose() {
    reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canUseCamera =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);

    return AlertDialog(
      title: Text(
        widget.customerForgot
            ? 'Checkout do cliente sem registro'
            : 'Checkout normal com fotos',
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.customerForgot
                    ? 'O cliente esqueceu de registrar o checkout. Fotografe a vaga liberada e registre o motivo.'
                    : 'Registre as fotos da saída do veículo para concluir o checkout normal.',
                style: TextStyle(color: AppTheme.textMuted),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: canUseCamera && !isSubmitting ? _takePhoto : null,
                icon: Icon(
                  spotPhoto == null
                      ? Icons.photo_camera_outlined
                      : Icons.check_circle,
                ),
                label: Text(
                  spotPhoto == null ? 'Fotografar vaga' : 'Foto registrada',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: reasonController,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Motivo'),
              ),
              if (!canUseCamera)
                const Text(
                  'O checkout com fotos deve ser feito no celular.',
                  style: TextStyle(color: Colors.red),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: isSubmitting ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: hasPhoto && !isSubmitting ? _confirmCheckout : null,
          icon: isSubmitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.logout),
          label: const Text('Confirmar checkout'),
        ),
      ],
    );
  }

  Future<void> _takePhoto() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;
    setState(() => spotPhoto = picked);
  }

  Future<void> _confirmCheckout() async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) return;

    setState(() => isSubmitting = true);
    try {
      final bytes = await spotPhoto!.readAsBytes();
      if (widget.customerForgot) {
        await ApiService().postAuthorizedMultipart(
          '/reservations/${widget.reservationId}/operator-checkout',
          token,
          fields: {'reason': reasonController.text.trim()},
          fileName: spotPhoto!.name,
          bytes: bytes,
        );
      } else {
        await ApiService().uploadAuthorizedFile(
          '/reservations/${widget.reservationId}/photos?kind=spot_exit',
          token,
          spotPhoto!.name,
          bytes,
        );
        await ApiService().postAuthorized(
          '/reservations/${widget.reservationId}/checkout',
          {},
          token,
        );
      }
      widget.onCompleted();
      if (!mounted) return;
      Navigator.pop(context);
      await ApiFeedback.show(context, 'Checkout realizado.', isError: false);
    } catch (error) {
      if (!mounted) return;
      await _showCenteredError(context, 'Erro ao realizar checkout: $error');
    } finally {
      if (mounted) setState(() => isSubmitting = false);
    }
  }
}

class _MoneySummaryCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final double value;
  final int? count;
  final Color color;
  final String tooltip;
  final bool showValue;

  const _MoneySummaryCard({
    required this.icon,
    required this.label,
    required this.value,
    this.count,
    required this.color,
    required this.tooltip,
    this.showValue = true,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: MediaQuery.sizeOf(context).width >= 900
          ? 220
          : MediaQuery.sizeOf(context).width - 52,
      height: 104,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.24)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppTheme.textMuted),
                      ),
                    ),
                    Tooltip(
                      message: tooltip,
                      triggerMode: TooltipTriggerMode.tap,
                      child: Icon(Icons.info_outline, color: color, size: 16),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                if (showValue)
                  Text(
                    'R\$ ${value.toStringAsFixed(2)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.primary,
                      fontWeight: FontWeight.w900,
                      fontSize: 18,
                    ),
                  ),
                if (count != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    '$count reservas',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _slotTypeLabel(String type) {
  return switch (type) {
    'covered' => 'Coberta',
    'vip' => 'VIP',
    'large' => 'Carro grande',
    'bus' => 'Onibus',
    'pickup' => 'Picape',
    _ => 'Descoberta',
  };
}

class _DetailLine extends StatelessWidget {
  final String label;
  final String value;

  const _DetailLine(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: const TextStyle(color: AppTheme.textMuted),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final String label;
  final Color color;

  const _StatusChip({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Chip(
      label: Text(label),
      backgroundColor: color.withValues(alpha: 0.1),
      side: BorderSide.none,
      labelStyle: TextStyle(color: color, fontWeight: FontWeight.w700),
    );
  }
}
