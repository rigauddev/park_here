import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../../../core/constants/terms_constants.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/partner_operational_models.dart';

final partnerParkingMapProvider = FutureProvider<List<PartnerParkingLayout>>((
  ref,
) async {
  final token = ref.read(authProvider).accessToken;
  if (token == null) throw Exception('Sessao expirada. Entre novamente.');

  final data = await ApiService().getAuthorizedMap(
    '/partners/parking-map',
    token,
  );
  return [
    for (final item in data['parkings'] as List<dynamic>)
      PartnerParkingLayout.fromJson(item as Map<String, dynamic>),
  ];
});

final partnerReservationsProvider =
    FutureProvider<List<PartnerReservationSummary>>((ref) async {
      final token = ref.read(authProvider).accessToken;
      if (token == null) throw Exception('Sessao expirada. Entre novamente.');

      final data = await ApiService().getAuthorized(
        '/partners/reservations',
        token,
      );
      return [
        for (final item in data)
          PartnerReservationSummary.fromJson(item as Map<String, dynamic>),
      ];
    });

final partnerFinancialReportProvider =
    FutureProvider<List<PartnerReservationSummary>>((ref) async {
      final token = ref.read(authProvider).accessToken;
      if (token == null) throw Exception('Sessao expirada. Entre novamente.');

      final data = await ApiService().getAuthorized(
        '/partners/financial-report',
        token,
      );
      return [
        for (final item in data)
          PartnerReservationSummary.fromJson(item as Map<String, dynamic>),
      ];
    });

/// Normalized Finance Pro reservation ledger. The legacy report above is
/// intentionally kept only for backwards compatibility with parking screens.
final partnerFinancialReservationsProvider =
    FutureProvider.family<List<Map<String, dynamic>>, FinancialFilterParams>((
      ref,
      params,
    ) async {
      final token = ref.read(authProvider).accessToken;
      if (token == null) throw Exception('Sessao expirada. Entre novamente.');
      final query = <String>[];
      if (params.startDate != null) query.add('start_date=${params.startDate}');
      if (params.endDate != null) query.add('end_date=${params.endDate}');
      if (params.serviceType != null) {
        query.add('service_type=${params.serviceType}');
      }
      if (params.serviceUnitId != null) {
        query.add('service_unit_id=${params.serviceUnitId}');
      }
      final suffix = query.isEmpty ? '' : '?${query.join('&')}';
      final response = await ApiService().getAuthorizedMap(
        '/partners/financial/reservations$suffix',
        token,
      );
      final items = response['items'];
      return items is List
          ? items.whereType<Map<String, dynamic>>().toList()
          : <Map<String, dynamic>>[];
    });

class FinancialFilterParams {
  final int? periodDays;
  final String? startDate;
  final String? endDate;
  final String? parkingId;

  /// Generic service unit (parking, rental, tourism, sports, etc.).
  /// `parkingId` remains for compatibility with the legacy parking screen.
  final String? serviceUnitId;
  final String? serviceType;

  const FinancialFilterParams({
    this.periodDays,
    this.startDate,
    this.endDate,
    this.parkingId,
    this.serviceUnitId,
    this.serviceType,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FinancialFilterParams &&
          runtimeType == other.runtimeType &&
          periodDays == other.periodDays &&
          startDate == other.startDate &&
          endDate == other.endDate &&
          parkingId == other.parkingId &&
          serviceUnitId == other.serviceUnitId &&
          serviceType == other.serviceType;

  @override
  int get hashCode =>
      periodDays.hashCode ^
      startDate.hashCode ^
      endDate.hashCode ^
      parkingId.hashCode ^
      serviceUnitId.hashCode ^
      serviceType.hashCode;
}

final partnerFilteredFinancialSummaryProvider =
    FutureProvider.family<Map<String, dynamic>, FinancialFilterParams>((
      ref,
      params,
    ) async {
      final token = ref.read(authProvider).accessToken;
      if (token == null) throw Exception('Sessao expirada. Entre novamente.');

      final queryParams = <String>[];
      if (params.startDate != null && params.endDate != null) {
        queryParams.add('start_date=${params.startDate}');
        queryParams.add('end_date=${params.endDate}');
      } else if (params.periodDays != null) {
        queryParams.add('period_days=${params.periodDays}');
      }
      if (params.parkingId != null) {
        queryParams.add('parking_id=${params.parkingId}');
      }
      if (params.serviceUnitId != null) {
        queryParams.add('service_unit_id=${params.serviceUnitId}');
      }
      if (params.serviceType != null && params.serviceType!.isNotEmpty) {
        queryParams.add(
          'service_type=${Uri.encodeQueryComponent(params.serviceType!)}',
        );
      }

      final qs = queryParams.isNotEmpty ? '?${queryParams.join('&')}' : '';
      return ApiService().getAuthorizedMap(
        '/partners/financial-summary$qs',
        token,
      );
    });

/// Tourism commissions are a financial source of their own.  Keeping it in
/// the provider layer lets the Finance Pro screen use the same date filter as
/// consolidated, service and convenience reports.
final partnerTourismCommissionsProvider =
    FutureProvider.family<Map<String, dynamic>, FinancialFilterParams>((
      ref,
      params,
    ) async {
      final token = ref.read(authProvider).accessToken;
      if (token == null) throw Exception('Sessao expirada. Entre novamente.');

      final query = <String>[];
      if (params.startDate != null) query.add('start=${params.startDate}');
      if (params.endDate != null) query.add('end=${params.endDate}');
      final suffix = query.isEmpty ? '' : '?${query.join('&')}';
      return ApiService().getAuthorizedMap(
        '/tourism/commissions/report$suffix',
        token,
      );
    });

final partnerCostCentersProvider = FutureProvider<List<Map<String, dynamic>>>((
  ref,
) async {
  final token = ref.read(authProvider).accessToken;
  if (token == null) throw Exception('Sessao expirada. Entre novamente.');

  final res = await ApiService().getAuthorized(
    '/partners/financial/cost-centers',
    token,
  );
  return res.whereType<Map<String, dynamic>>().toList();
});

final partnerFinancialAccountsProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
      final token = ref.read(authProvider).accessToken;
      if (token == null) throw Exception('Sessao expirada. Entre novamente.');
      final res = await ApiService().getAuthorized(
        '/partners/financial/accounts',
        token,
      );
      return res.whereType<Map<String, dynamic>>().toList();
    });

final partnerFinancialEntriesProvider =
    FutureProvider.family<List<Map<String, dynamic>>, FinancialFilterParams>((
      ref,
      params,
    ) async {
      final token = ref.read(authProvider).accessToken;
      if (token == null) throw Exception('Sessao expirada. Entre novamente.');

      final queryParams = <String>[];
      if (params.startDate != null && params.endDate != null) {
        queryParams.add('start_date=${params.startDate}');
        queryParams.add('end_date=${params.endDate}');
      }
      if (params.serviceUnitId != null) {
        queryParams.add('service_unit_id=${params.serviceUnitId}');
      }
      if (params.serviceType != null && params.serviceType!.isNotEmpty) {
        queryParams.add(
          'service_type=${Uri.encodeQueryComponent(params.serviceType!)}',
        );
      }

      final qs = queryParams.isNotEmpty ? '?${queryParams.join('&')}' : '';
      final res = await ApiService().getAuthorized(
        '/partners/financial/entries$qs',
        token,
      );
      return res.whereType<Map<String, dynamic>>().toList();
    });

/// Payroll remains separate from the cash-book until it is settled.  This
/// avoids counting amounts payable as an expense before they leave an account.
final partnerPayrollProvider =
    FutureProvider.family<List<Map<String, dynamic>>, String?>((
      ref,
      competence,
    ) async {
      final token = ref.read(authProvider).accessToken;
      if (token == null) throw Exception('Sessao expirada. Entre novamente.');
      final suffix = competence == null || competence.isEmpty
          ? ''
          : '?competence=$competence';
      final res = await ApiService().getAuthorized(
        '/partners/financial/payroll$suffix',
        token,
      );
      return res.whereType<Map<String, dynamic>>().toList();
    });

final partnerFinancialSummaryProvider =
    FutureProvider.family<Map<String, dynamic>, int>((ref, periodDays) async {
      final token = ref.read(authProvider).accessToken;
      if (token == null) throw Exception('Sessao expirada. Entre novamente.');

      return ApiService().getAuthorizedMap(
        '/partners/financial-summary?period_days=$periodDays',
        token,
      );
    });

Future<Map<String, dynamic>> createOperationalReservation({
  required String token,
  required String parkingId,
  required String spotCode,
  required String spotType,
  required String pricingPlan,
  required int durationHours,
  required DateTime arrivalEstimateAt,
  required bool arrivalNow,
  required String plate,
  required String ownerPhone,
  required bool termsAccepted,
  required String termsLocale,
}) async {
  return ApiService().postAuthorized('/reservations/pre-checkin', {
    'parking_id': parkingId,
    'terms_accepted': termsAccepted,
    'terms_version': reservationTermsVersion,
    'terms_locale': termsLocale,
    'route_minutes': 1,
    'spot_code': spotCode,
    'spot_type': spotType,
    'arrival_estimate_at': arrivalEstimateAt.toUtc().toIso8601String(),
    'arrival_now': arrivalNow,
    'walk_in_plate': plate,
    'walk_in_phone': ownerPhone,
    'is_manual_arrival': true,
    'pricing_plan': pricingPlan,
    'duration_hours': durationHours,
    'service_codes': <String>[],
  }, token);
}

Future<void> cancelOperationalReservation({
  required String token,
  required String reservationId,
  required String reason,
}) async {
  await ApiService().postAuthorized('/reservations/$reservationId/cancel', {
    'reason': reason,
  }, token);
}

Future<void> reviewArrivalApproval({
  required String token,
  required String reservationId,
  required String decision,
}) async {
  await ApiService().postAuthorized(
    '/reservations/$reservationId/arrival-approval',
    {'decision': decision},
    token,
  );
}

Future<void> toggleParkingSlotBlock({
  required String token,
  required String parkingId,
  required String slotCode,
}) async {
  await ApiService().postAuthorized(
    '/partners/parking-map/$parkingId/slots/$slotCode/block',
    {},
    token,
  );
}

Future<Map<String, dynamic>> createOperationalPaymentIntent({
  required String token,
  required String reservationId,
  required String method,
  String purpose = 'reservation',
  double? cashReceived,
}) async {
  final payment = await ApiService()
      .postAuthorized('/payments/reservations/$reservationId/intent', {
        'method': method,
        'purpose': purpose,
        if (cashReceived != null) 'cash_received': cashReceived,
      }, token);
  if (payment['is_simulated'] != true) {
    throw Exception('Pagamento aguarda confirmação do provedor.');
  }
  return payment;
}

Future<void> confirmOperationalPayment({
  required String token,
  required String paymentId,
}) async {
  await ApiService().postAuthorized('/payments/$paymentId/confirm', {}, token);
}

Future<void> checkinOperationalReservation({
  required String token,
  required String reservationId,
}) async {
  await ApiService().postAuthorized(
    '/reservations/$reservationId/checkin',
    {},
    token,
  );
}

Future<void> checkoutOperationalReservation({
  required String token,
  required String reservationId,
}) async {
  await ApiService().postAuthorized(
    '/reservations/$reservationId/checkout',
    {},
    token,
  );
}

Future<Map<String, dynamic>> fetchCashSession({required String token}) async {
  return ApiService().getAuthorizedMap('/partners/cash-session', token);
}

Future<Map<String, dynamic>> openPartnerCashSession({
  required String token,
  required String parkingId,
  double parkingOpeningCash = 0,
  double convenienceOpeningCash = 0,
}) async {
  return ApiService().postAuthorized('/partners/cash-session', {
    'parking_id': parkingId,
    'parking_opening_cash': parkingOpeningCash,
    'convenience_opening_cash': convenienceOpeningCash,
  }, token);
}

Future<Map<String, dynamic>> closePartnerCashSession({
  required String token,
  double parkingClosingCash = 0,
  double convenienceClosingCash = 0,
  String? closingNotes,
}) async {
  return ApiService().postAuthorized('/partners/cash-session/close', {
    'parking_closing_cash': parkingClosingCash,
    'convenience_closing_cash': convenienceClosingCash,
    if (closingNotes != null && closingNotes.trim().isNotEmpty)
      'closing_notes': closingNotes.trim(),
  }, token);
}

Future<Map<String, dynamic>> createPartnerFinancialEntry({
  required String token,
  required String entryType,
  required String category,
  required String description,
  required double amount,
  required String paymentMethod,
  String? costCenterId,
  String? parkingId,
  String? notes,
  String? accountName,
  String? accountId,
  DateTime? entryDate,
  String? employeeId,
}) async {
  return ApiService().postAuthorized('/partners/financial/entries', {
    'entry_type': entryType,
    'category': category,
    'description': description,
    'amount': amount,
    'payment_method': paymentMethod,
    if (costCenterId != null) 'cost_center_id': costCenterId,
    if (parkingId != null) 'parking_id': parkingId,
    if (notes != null && notes.isNotEmpty) 'notes': notes,
    if (accountName != null && accountName.trim().isNotEmpty)
      'account_name': accountName.trim(),
    if (accountId != null && accountId.trim().isNotEmpty)
      'account_id': accountId,
    if (entryDate != null) 'entry_date': entryDate.toIso8601String(),
    if (employeeId != null && employeeId.trim().isNotEmpty)
      'employee_id': employeeId,
  }, token);
}

Future<Map<String, dynamic>> createPartnerFinancialAccount({
  required String token,
  required String name,
  required String accountType,
  double openingBalance = 0,
  String? serviceType,
  String? serviceUnitId,
}) async {
  return ApiService().postAuthorized('/partners/financial/accounts', {
    'name': name,
    'account_type': accountType,
    'opening_balance': openingBalance,
    if (serviceType != null) 'service_type': serviceType,
    if (serviceUnitId != null) 'service_unit_id': serviceUnitId,
  }, token);
}

Future<void> deactivatePartnerFinancialAccount({
  required String token,
  required String accountId,
}) async {
  await ApiService().deleteAuthorized(
    '/partners/financial/accounts/$accountId',
    token,
  );
}

Future<Map<String, dynamic>> createPartnerCostCenter({
  required String token,
  required String name,
  String? code,
  String type = 'both',
  String? parkingId,
}) async {
  return ApiService().postAuthorized('/partners/financial/cost-centers', {
    'name': name,
    if (code != null && code.isNotEmpty) 'code': code,
    'type': type,
    if (parkingId != null) 'parking_id': parkingId,
  }, token);
}

Future<void> deactivatePartnerCostCenter({
  required String token,
  required String costCenterId,
}) async {
  await ApiService().deleteAuthorized(
    '/partners/financial/cost-centers/$costCenterId',
    token,
  );
}

Future<Map<String, dynamic>> createPartnerPayrollRecord({
  required String token,
  required String employeeName,
  String? employeeId,
  required String competence,
  required double grossAmount,
  required double discountsAmount,
  required DateTime dueDate,
  required String accountId,
  String? costCenterId,
  String? serviceType,
  String? serviceUnitId,
  String? notes,
}) => ApiService().postAuthorized('/partners/financial/payroll', {
  'employee_name': employeeName,
  if (employeeId != null && employeeId.isNotEmpty) 'employee_id': employeeId,
  'competence': competence,
  'gross_amount': grossAmount,
  'discounts_amount': discountsAmount,
  'due_date': dueDate.toIso8601String(),
  'account_id': accountId,
  if (costCenterId != null && costCenterId.isNotEmpty)
    'cost_center_id': costCenterId,
  if (serviceType != null && serviceType.isNotEmpty)
    'service_type': serviceType,
  if (serviceUnitId != null && serviceUnitId.isNotEmpty)
    'service_unit_id': serviceUnitId,
  if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
}, token);

Future<Map<String, dynamic>> payPartnerPayrollRecord({
  required String token,
  required String payrollId,
  String paymentMethod = 'bank_transfer',
}) => ApiService().postAuthorized(
  '/partners/financial/payroll/$payrollId/pay',
  {'payment_method': paymentMethod},
  token,
);
