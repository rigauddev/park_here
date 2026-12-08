import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/partner_operator_model.dart';

final partnerOperatorsProvider =
    AsyncNotifierProvider<PartnerOperatorsNotifier, List<PartnerOperatorModel>>(
      PartnerOperatorsNotifier.new,
    );

class PartnerOperatorsNotifier
    extends AsyncNotifier<List<PartnerOperatorModel>> {
  final _api = ApiService();

  @override
  Future<List<PartnerOperatorModel>> build() async {
    return fetch();
  }

  Future<List<PartnerOperatorModel>> fetch() async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) throw Exception('Sessao expirada. Entre novamente.');

    final data = await _api.getAuthorized('/partners/operators', token);
    final managers = await _api.getAuthorized('/partners/managers', token);
    return [
      for (final item in data)
        PartnerOperatorModel.fromJson(item as Map<String, dynamic>),
      for (final item in managers)
        PartnerOperatorModel.fromJson(item as Map<String, dynamic>),
    ];
  }

  Future<void> createManager({
    required String name,
    required String email,
    required String phone,
    String? cpf,
    required String password,
    required bool acceptedTerms,
  }) async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) throw Exception('Sessao expirada. Entre novamente.');
    await _api.postAuthorized('/partners/managers', {
      'name': name,
      'email': email,
      'phone': phone,
      if (cpf != null && cpf.trim().isNotEmpty) 'cpf': cpf.trim(),
      'password': password,
      'accepted_terms': acceptedTerms,
    }, token);
    state = const AsyncLoading();
    state = await AsyncValue.guard(fetch);
  }

  Future<void> createOperator({
    required String name,
    required String email,
    required String phone,
    String? cpf,
    required String password,
    required bool acceptedTerms,
    required List<String> permissions,
    bool requiresShift = true,
    String commissionType = 'percentage',
    double? commissionValue,
    double? salaryAmount,
  }) async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) throw Exception('Sessao expirada. Entre novamente.');

    await _api.postAuthorized('/partners/operators', {
      'name': name,
      'email': email,
      'phone': phone,
      if (cpf != null && cpf.trim().isNotEmpty) 'cpf': cpf.trim(),
      'password': password,
      'accepted_terms': acceptedTerms,
      'permissions': permissions,
      'requires_shift': requiresShift,
      'commission_type': commissionType,
      if (commissionValue != null) 'commission_value': commissionValue,
      if (salaryAmount != null) 'salary_amount': salaryAmount,
    }, token);

    state = const AsyncLoading();
    state = await AsyncValue.guard(fetch);
  }

  Future<void> requestOperatorPackage({
    required int quantity,
    required String packageType,
  }) async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) throw Exception('Sessão expirada. Entre novamente.');
    await _api.postAuthorized('/partners/operator-packages/requests', {
      'quantity': quantity,
      'package_type': packageType,
      'amount': 0,
    }, token);
  }

  Future<void> assignParkings(
    String operatorId,
    List<String> parkingIds,
  ) async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) throw Exception('Sessão expirada.');
    await _api.putAuthorized('/partners/operators/$operatorId/parkings', {
      'parking_ids': parkingIds,
    }, token);
    state = const AsyncLoading();
    state = await AsyncValue.guard(fetch);
  }

  Future<void> setShiftRequirement(
    String operatorId,
    bool requiresShift,
  ) async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) throw Exception('Sessão expirada.');
    await _api.putAuthorized(
      '/partners/operators/$operatorId/shift-requirement',
      {'requires_shift': requiresShift},
      token,
    );
    state = const AsyncLoading();
    state = await AsyncValue.guard(fetch);
  }

  Future<void> setCompensation(
    String operatorId, {
    required String commissionType,
    required double commissionValue,
    double? salaryAmount,
  }) async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) throw Exception('Sessão expirada.');
    await _api.putAuthorized('/partners/operators/$operatorId/compensation', {
      'commission_type': commissionType,
      'commission_value': commissionValue,
      if (salaryAmount != null) 'salary_amount': salaryAmount,
    }, token);
    state = const AsyncLoading();
    state = await AsyncValue.guard(fetch);
  }

  Future<List<String>> fetchOperatorParkings(String operatorId) async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) throw Exception('Sessão expirada.');
    final data = await _api.getAuthorized(
      '/partners/operators/$operatorId/parkings',
      token,
    );
    return data.cast<String>();
  }

  Future<List<Map<String, dynamic>>> fetchOperatorServiceUnits(
    String operatorId,
  ) async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) throw Exception('Sessão expirada.');
    final data = await _api.getAuthorized(
      '/partners/operators/$operatorId/service-units',
      token,
    );
    return data.cast<Map<String, dynamic>>();
  }

  Future<void> assignServiceUnits(
    String operatorId,
    List<Map<String, String>> units,
  ) async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) throw Exception('Sessão expirada.');
    await _api.putAuthorized('/partners/operators/$operatorId/service-units', {
      'service_units': units,
    }, token);
    state = const AsyncLoading();
    state = await AsyncValue.guard(fetch);
  }

  Future<void> createShift({
    String? operatorId,
    String? parkingId,
    String? serviceType,
    String? tourismUnitId,
    required DateTime startsAt,
    required DateTime endsAt,
  }) async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) throw Exception('Sessão expirada.');
    await _api.postAuthorized('/partners/shifts', {
      'operator_id': operatorId,
      if (parkingId != null) 'parking_id': parkingId,
      if (serviceType != null) 'service_type': serviceType,
      if (tourismUnitId != null) 'tourism_unit_id': tourismUnitId,
      'starts_at': _localIso(startsAt),
      'ends_at': _localIso(endsAt),
    }, token);
  }

  Future<Map<String, dynamic>> suggestShifts({
    String? parkingId,
    String? tourismUnitId,
    String serviceType = 'parking',
    required List<String> operatorIds,
    required DateTime startsOn,
    required DateTime endsOn,
    double dailyHours = 8,
    String? openingTime,
    String? closingTime,
    String workRegime = 'commercial',
  }) async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) throw Exception('Sessão expirada.');
    final response = await _api.postAuthorized('/partners/shifts/suggest', {
      if (parkingId != null) 'parking_id': parkingId,
      if (tourismUnitId != null) 'tourism_unit_id': tourismUnitId,
      'service_type': serviceType,
      'operator_ids': operatorIds,
      'starts_on': _localIso(startsOn),
      'ends_on': _localIso(endsOn),
      'daily_hours': dailyHours,
      'work_regime': workRegime,
      if (openingTime != null) 'opening_time': openingTime,
      if (closingTime != null) 'closing_time': closingTime,
    }, token);
    return response;
  }

  String _localIso(DateTime value) => DateTime(
    value.year,
    value.month,
    value.day,
    value.hour,
    value.minute,
    value.second,
  ).toIso8601String();

  Future<List<Map<String, dynamic>>> fetchShifts() async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) throw Exception('Sessão expirada.');
    final data = await _api.getAuthorized('/partners/shifts', token);
    return data.cast<Map<String, dynamic>>();
  }

  Future<void> cancelShift(String shiftId) async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) throw Exception('Sessão expirada.');
    await _api.deleteAuthorized('/partners/shifts/$shiftId', token);
  }

  Future<void> updateShift({
    required String shiftId,
    required String? operatorId,
    required DateTime startsAt,
    required DateTime endsAt,
  }) async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) throw Exception('Sessão expirada.');
    await _api.putAuthorized('/partners/shifts/$shiftId', {
      'operator_id': operatorId,
      'starts_at': _localIso(startsAt),
      'ends_at': _localIso(endsAt),
    }, token);
  }
}
