class PartnerPaymentAccountSummary {
  final String provider;
  final String status;
  final String accountLabel;

  const PartnerPaymentAccountSummary({
    required this.provider,
    required this.status,
    required this.accountLabel,
  });

  factory PartnerPaymentAccountSummary.fromJson(Map<String, dynamic> json) {
    return PartnerPaymentAccountSummary(
      provider: json['provider'] as String? ?? 'mercado_pago',
      status: json['status'] as String? ?? 'pending_verification',
      accountLabel: json['account_label'] as String? ?? 'Conta do parceiro',
    );
  }
}

class PartnerServiceUnit {
  final String id;
  final String serviceType;
  final String name;
  final String unitKind;
  final String? parentUnitId;
  final bool isActive;

  const PartnerServiceUnit({
    required this.id,
    required this.serviceType,
    required this.name,
    required this.unitKind,
    required this.parentUnitId,
    required this.isActive,
  });

  factory PartnerServiceUnit.fromJson(Map<String, dynamic> json) =>
      PartnerServiceUnit(
        id: json['id'] as String? ?? '',
        serviceType: json['service_type'] as String? ?? '',
        name: json['name'] as String? ?? '',
        unitKind: json['unit_kind'] as String? ?? 'branch',
        parentUnitId: json['parent_unit_id'] as String?,
        isActive: json['is_active'] == true,
      );

  String get serviceLabel => switch (serviceType) {
    'parking' => 'Estacionamento',
    'vehicle_rental' => 'Locadora de veículos',
    'tour_guide' => 'Guia turístico',
    'affiliate' => 'Afiliado',
    'sports_field' => 'Campos esportivos',
    // The drawer/category name is intentionally the same for agencies and
    // guides: the partner unit remains `tourism_company` internally, while
    // the user-facing service category is simply Turismo.
    'tourism_company' => 'Turismo',
    _ => serviceType,
  };
}

class PartnerProfileModel {
  final bool requiresShift;
  final String tenantId;
  final String role;
  final List<String> permissions;
  final Map<String, String> availableOperatorPermissions;
  final String userEmail;
  final String? serviceType;
  final bool hasRentalService;
  final List<String> serviceTypes;
  final List<PartnerServiceUnit> serviceUnits;
  final String? companyName;
  final String approvalStatus;
  final PartnerPaymentAccountSummary? paymentAccount;
  final Map<String, dynamic> features;
  final int unitCount;
  final int unitLimit;
  final int serviceCount;
  final int serviceLimit;
  final int operatorCount;
  final int operatorLimit;

  const PartnerProfileModel({
    this.requiresShift = true,
    required this.tenantId,
    required this.role,
    required this.permissions,
    required this.availableOperatorPermissions,
    required this.userEmail,
    required this.serviceType,
    required this.hasRentalService,
    required this.serviceTypes,
    required this.serviceUnits,
    required this.companyName,
    required this.approvalStatus,
    required this.paymentAccount,
    required this.features,
    required this.unitCount,
    required this.unitLimit,
    required this.serviceCount,
    required this.serviceLimit,
    required this.operatorCount,
    required this.operatorLimit,
  });

  factory PartnerProfileModel.fromJson(Map<String, dynamic> json) {
    final paymentJson = json['payment_account'];

    return PartnerProfileModel(
      requiresShift: json['requires_shift'] != false,
      tenantId: json['tenant_id'] as String? ?? '',
      role: json['role'] as String? ?? '',
      permissions: [
        for (final item in (json['permissions'] as List<dynamic>? ?? []))
          item as String,
      ],
      availableOperatorPermissions:
          (json['available_operator_permissions'] as Map<String, dynamic>? ??
                  {})
              .map((key, value) => MapEntry(key, value as String)),
      userEmail: json['user_email'] as String? ?? '',
      serviceType: json['service_type'] as String?,
      hasRentalService: json['has_rental_service'] == true,
      serviceTypes: [
        for (final value in (json['service_types'] as List<dynamic>? ?? []))
          value.toString(),
      ],
      serviceUnits: [
        for (final value in (json['service_units'] as List<dynamic>? ?? []))
          if (value is Map<String, dynamic>) PartnerServiceUnit.fromJson(value),
      ],
      companyName: json['company_name'] as String?,
      approvalStatus: json['approval_status'] as String? ?? 'missing_profile',
      paymentAccount: paymentJson is Map<String, dynamic>
          ? PartnerPaymentAccountSummary.fromJson(paymentJson)
          : null,
      features: (json['features'] as Map<String, dynamic>?) ?? const {},
      unitCount: (json['unit_count'] as num?)?.toInt() ?? 1,
      unitLimit: (json['unit_limit'] as num?)?.toInt() ?? 1,
      serviceCount: (json['service_count'] as num?)?.toInt() ?? 0,
      serviceLimit: (json['service_limit'] as num?)?.toInt() ?? 1,
      operatorCount: (json['operator_count'] as num?)?.toInt() ?? 0,
      operatorLimit: (json['operator_limit'] as num?)?.toInt() ?? 2,
    );
  }

  bool hasFeature(String key) =>
      (features[key] as Map<String, dynamic>?)?['is_enabled'] == true;

  Map<String, dynamic>? featureDetails(String key) =>
      features[key] as Map<String, dynamic>?;

  String get serviceTypeLabel {
    switch (serviceType) {
      case 'parking':
        return 'Estacionamento';
      case 'car_wash':
        return 'Lava jato';
      case 'tour_guide':
        return 'Guia turistico';
      case 'affiliate':
        return 'Afiliado';
      case 'vehicle_rental':
        return 'Locação de veículos';
      case 'tourism_company':
        return 'Empresa de turismo';
      case 'hotel':
        return 'Hotel';
      case 'restaurant':
        return 'Restaurante';
      case 'transport':
        return 'Transporte';
      default:
        return 'Tipo de servico pendente';
    }
  }

  String get approvalStatusLabel {
    switch (approvalStatus) {
      case 'approved':
        return 'Aprovado';
      case 'waiting_documents':
        return 'Aguardando documentos';
      case 'waiting_inspection':
        return 'Aguardando vistoria';
      case 'rejected':
        return 'Reprovado';
      case 'suspended':
        return 'Suspenso';
      case 'missing_profile':
        return 'Perfil pendente';
      default:
        return approvalStatus;
    }
  }
}
