import 'managed_parking_model.dart';

class PartnerSlotReservation {
  final String id;
  final String status;
  final String paymentStatus;
  final String spotType;
  final String pricingPlan;
  final int durationHours;
  final double baseAmount;
  final double servicesAmount;
  final double platformFeeAmount;
  final double finalTotal;
  final List<PartnerReservationService> selectedServices;
  final String? vehiclePlate;
  final String? vehicleLabel;
  final int routeMinutes;
  final DateTime createdAt;
  final DateTime? checkedInAt;
  final DateTime arrivalEstimateAt;
  final DateTime holdExpiresAt;
  final bool isManualArrival;
  final double cancellationFeeAmount;
  final double cancellationCreditAmount;
  final int checkoutGraceMinutes;
  final int checkoutExcessMinutes;
  final double checkoutExcessAmount;
  final DateTime? checkoutExcessPaidAt;

  const PartnerSlotReservation({
    required this.id,
    required this.status,
    required this.paymentStatus,
    required this.spotType,
    required this.pricingPlan,
    required this.durationHours,
    required this.baseAmount,
    required this.servicesAmount,
    required this.platformFeeAmount,
    required this.finalTotal,
    required this.selectedServices,
    required this.vehiclePlate,
    required this.vehicleLabel,
    required this.routeMinutes,
    required this.createdAt,
    required this.checkedInAt,
    required this.arrivalEstimateAt,
    required this.holdExpiresAt,
    required this.isManualArrival,
    required this.cancellationFeeAmount,
    required this.cancellationCreditAmount,
    required this.checkoutGraceMinutes,
    required this.checkoutExcessMinutes,
    required this.checkoutExcessAmount,
    required this.checkoutExcessPaidAt,
  });

  factory PartnerSlotReservation.fromJson(Map<String, dynamic> json) {
    return PartnerSlotReservation(
      id: json['id'] as String,
      status: json['status'] as String,
      paymentStatus: json['payment_status'] as String,
      spotType: json['spot_type'] as String? ?? 'uncovered',
      pricingPlan: json['pricing_plan'] as String? ?? 'hourly',
      durationHours: json['duration_hours'] as int? ?? 1,
      baseAmount: (json['base_amount'] as num? ?? 0).toDouble(),
      servicesAmount: (json['services_amount'] as num? ?? 0).toDouble(),
      platformFeeAmount: (json['platform_fee_amount'] as num? ?? 0).toDouble(),
      finalTotal: (json['final_total'] as num).toDouble(),
      selectedServices: [
        for (final item in json['selected_services'] as List<dynamic>? ?? [])
          PartnerReservationService.fromJson(item as Map<String, dynamic>),
      ],
      vehiclePlate: json['vehicle_plate'] as String?,
      vehicleLabel: json['vehicle_label'] as String?,
      routeMinutes: json['route_minutes'] as int? ?? 0,
      createdAt: DateTime.parse(json['created_at'] as String),
      checkedInAt: json['checked_in_at'] == null
          ? null
          : DateTime.parse(json['checked_in_at'] as String),
      arrivalEstimateAt: DateTime.parse(json['arrival_estimate_at'] as String),
      holdExpiresAt: DateTime.parse(json['hold_expires_at'] as String),
      isManualArrival: json['is_manual_arrival'] as bool? ?? false,
      cancellationFeeAmount: (json['cancellation_fee_amount'] as num? ?? 0)
          .toDouble(),
      cancellationCreditAmount:
          (json['cancellation_credit_amount'] as num? ?? 0).toDouble(),
      checkoutGraceMinutes: json['checkout_grace_minutes'] as int? ?? 15,
      checkoutExcessMinutes: json['checkout_excess_minutes'] as int? ?? 0,
      checkoutExcessAmount: (json['checkout_excess_amount'] as num? ?? 0)
          .toDouble(),
      checkoutExcessPaidAt: json['checkout_excess_paid_at'] == null
          ? null
          : DateTime.parse(json['checkout_excess_paid_at'] as String),
    );
  }
}

class PartnerReservationService {
  final String code;
  final String name;
  final double price;

  const PartnerReservationService({
    required this.code,
    required this.name,
    required this.price,
  });

  factory PartnerReservationService.fromJson(Map<String, dynamic> json) {
    return PartnerReservationService(
      code: json['code'] as String? ?? '',
      name: json['name'] as String? ?? 'Servico',
      price: (json['price'] as num? ?? 0).toDouble(),
    );
  }
}

class PartnerParkingSlot {
  final String code;
  final String type;
  final String status;
  final PartnerSlotReservation? reservation;

  const PartnerParkingSlot({
    required this.code,
    required this.type,
    required this.status,
    required this.reservation,
  });

  factory PartnerParkingSlot.fromJson(Map<String, dynamic> json) {
    final reservationJson = json['reservation'];
    return PartnerParkingSlot(
      code: json['code'] as String,
      type: json['type'] as String? ?? 'uncovered',
      status: json['status'] as String,
      reservation: reservationJson is Map<String, dynamic>
          ? PartnerSlotReservation.fromJson(reservationJson)
          : null,
    );
  }
}

class PartnerParkingLayout {
  final String id;
  final String name;
  final int totalSpots;
  final int availableSpots;
  final int preReservedSpots;
  final int occupiedSpots;
  final int cancelledSpots;
  final double preReservedAmount;
  final double confirmedAmount;
  final double checkedInAmount;
  final double cancelledAmount;
  final double pendingPaymentAmount;
  final double paidAmount;
  final Map<String, double> servicesAmountByStatus;
  final List<PartnerParkingSlot> slots;
  final Map<String, ParkingAreaPricingModel> categoryPricing;
  final ParkingAreaPricingModel? uncoveredPricing;
  final ParkingAreaPricingModel? coveredPricing;

  const PartnerParkingLayout({
    required this.id,
    required this.name,
    required this.totalSpots,
    required this.availableSpots,
    required this.preReservedSpots,
    required this.occupiedSpots,
    required this.cancelledSpots,
    required this.preReservedAmount,
    required this.confirmedAmount,
    required this.checkedInAmount,
    required this.cancelledAmount,
    required this.pendingPaymentAmount,
    required this.paidAmount,
    required this.servicesAmountByStatus,
    required this.slots,
    this.categoryPricing = const {},
    this.uncoveredPricing,
    this.coveredPricing,
  });

  factory PartnerParkingLayout.fromJson(Map<String, dynamic> json) {
    return PartnerParkingLayout(
      id: json['id'] as String,
      name: json['name'] as String,
      totalSpots: json['total_spots'] as int,
      availableSpots: json['available_spots'] as int,
      preReservedSpots: json['pre_reserved_spots'] as int,
      occupiedSpots: json['occupied_spots'] as int,
      cancelledSpots: json['cancelled_spots'] as int? ?? 0,
      preReservedAmount: (json['pre_reserved_amount'] as num? ?? 0).toDouble(),
      confirmedAmount: (json['confirmed_amount'] as num? ?? 0).toDouble(),
      checkedInAmount: (json['checked_in_amount'] as num? ?? 0).toDouble(),
      cancelledAmount: (json['cancelled_amount'] as num? ?? 0).toDouble(),
      pendingPaymentAmount: (json['pending_payment_amount'] as num? ?? 0)
          .toDouble(),
      paidAmount: (json['paid_amount'] as num? ?? 0).toDouble(),
      servicesAmountByStatus: {
        for (final entry
            in (json['services_amount_by_status'] as Map<String, dynamic>? ??
                    {})
                .entries)
          entry.key: (entry.value as num? ?? 0).toDouble(),
      },
      slots: [
        for (final item in json['slots'] as List<dynamic>)
          PartnerParkingSlot.fromJson(item as Map<String, dynamic>),
      ],
      categoryPricing: {
        for (final entry
            in (json['category_pricing'] as Map<String, dynamic>? ?? {})
                .entries)
          entry.key: ParkingAreaPricingModel.fromJson(
            entry.value as Map<String, dynamic>,
          ),
      },
      uncoveredPricing: json['uncovered_pricing'] is Map<String, dynamic>
          ? ParkingAreaPricingModel.fromJson(
              json['uncovered_pricing'] as Map<String, dynamic>,
            )
          : null,
      coveredPricing: json['covered_pricing'] is Map<String, dynamic>
          ? ParkingAreaPricingModel.fromJson(
              json['covered_pricing'] as Map<String, dynamic>,
            )
          : null,
    );
  }

  Map<String, double> pricingFor(String type) {
    final category = categoryPricing[type];
    final fallback = type == 'covered' || type == 'vip'
        ? coveredPricing
        : uncoveredPricing;
    final selected = category ?? fallback;
    if (selected == null) return const {};
    return {
      'hourly': selected.firstHourPrice,
      'daily': selected.dailyPrice,
      'weekly': selected.weeklyPrice,
      'monthly': selected.monthlyPrice,
    };
  }
}

class PartnerReservationSummary {
  final String id;
  final String parkingName;
  final String serviceType;
  final String customerName;
  final String? vehiclePlate;
  final String? vehicleLabel;
  final String status;
  final String paymentStatus;
  final String spotType;
  final String pricingPlan;
  final double baseAmount;
  final double servicesAmount;
  final double platformFeeAmount;
  final double finalTotal;
  final List<PartnerReservationService> selectedServices;
  final DateTime createdAt;
  final DateTime holdExpiresAt;
  final int checkoutExcessMinutes;
  final double checkoutExcessAmount;
  final String? cancelledByName;
  final String? customerPhone;
  final String? createdByName;
  final String? createdByPhone;
  final String? notificationStatus;

  const PartnerReservationSummary({
    required this.id,
    required this.parkingName,
    this.serviceType = 'parking',
    required this.customerName,
    required this.vehiclePlate,
    required this.vehicleLabel,
    required this.status,
    required this.paymentStatus,
    required this.spotType,
    required this.pricingPlan,
    required this.baseAmount,
    required this.servicesAmount,
    required this.platformFeeAmount,
    required this.finalTotal,
    required this.selectedServices,
    required this.createdAt,
    required this.holdExpiresAt,
    this.checkoutExcessMinutes = 0,
    this.checkoutExcessAmount = 0,
    this.cancelledByName,
    this.customerPhone,
    this.createdByName,
    this.createdByPhone,
    this.notificationStatus,
  });

  factory PartnerReservationSummary.fromJson(Map<String, dynamic> json) {
    return PartnerReservationSummary(
      id: json['id'] as String,
      parkingName: json['parking_name'] as String,
      serviceType: json['service_type'] as String? ?? 'parking',
      customerName: json['customer_name'] as String,
      vehiclePlate: json['vehicle_plate'] as String?,
      vehicleLabel: json['vehicle_label'] as String?,
      status: json['status'] as String,
      paymentStatus: json['payment_status'] as String,
      spotType: json['spot_type'] as String,
      pricingPlan: json['pricing_plan'] as String,
      baseAmount: (json['base_amount'] as num? ?? 0).toDouble(),
      servicesAmount: (json['services_amount'] as num? ?? 0).toDouble(),
      platformFeeAmount: (json['platform_fee_amount'] as num? ?? 0).toDouble(),
      finalTotal: (json['final_total'] as num).toDouble(),
      selectedServices: [
        for (final item in json['selected_services'] as List<dynamic>? ?? [])
          PartnerReservationService.fromJson(item as Map<String, dynamic>),
      ],
      createdAt: DateTime.parse(json['created_at'] as String),
      holdExpiresAt: DateTime.parse(json['hold_expires_at'] as String),
      checkoutExcessMinutes:
          (json['checkout_excess_minutes'] as num?)?.toInt() ?? 0,
      checkoutExcessAmount:
          (json['checkout_excess_amount'] as num?)?.toDouble() ?? 0,
      cancelledByName: json['cancelled_by_name'] as String?,
      customerPhone: json['customer_phone'] as String?,
      createdByName: json['created_by_name'] as String?,
      createdByPhone: json['created_by_phone'] as String?,
      notificationStatus: json['notification_status'] as String?,
    );
  }
}
