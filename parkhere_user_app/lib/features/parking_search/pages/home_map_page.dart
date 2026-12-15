import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/services/routes/route_service.dart';
import '../../../core/i18n/app_localizations.dart';
import '../../../core/services/location_service.dart';
import '../../../core/constants/terms_constants.dart';
import '../../../core/widgets/api_feedback.dart';
import '../../account/pages/vehicles_page.dart';
import '../../account/providers/account_provider.dart';
import '../../auth/providers/auth_provider.dart';
import '../../checkin_checkout/models/pre_checkin_model.dart';
import '../../checkin_checkout/pages/route_preview_page.dart';
import '../../rental/pages/rental_company_page.dart';
import '../../sports/pages/sports_field_booking_page.dart';
import '../../tourism/pages/tourism_services_page.dart';
import '../../car_wash/car_wash_services_page.dart';
import 'guide_partner_page.dart';
import '../../reservation/providers/pre_reservation_provider.dart';
import '../models/map_service_model.dart';
import '../models/parking_model.dart';
import '../models/payment_plan_enum.dart';
import '../providers/filter_provider.dart';
import '../providers/parking_provider.dart';
import '../providers/search_provider.dart';
import '../providers/selected_plan_provider.dart';
import '../providers/selected_services_provider.dart';
import '../widgets/filter_sheet.dart';

final selectedReservationGuideProvider = StateProvider<String?>((ref) => null);

class HomeMapPage extends ConsumerStatefulWidget {
  final String? initialParkingId;

  const HomeMapPage({super.key, this.initialParkingId});

  @override
  ConsumerState<HomeMapPage> createState() => _HomeMapPageState();
}

class _HomeMapPageState extends ConsumerState<HomeMapPage> {
  static const _brazilCenter = LatLng(-15.7942, -47.8828);
  static const _cityCenters = {
    'valença': LatLng(-13.3703, -39.0731),
    'salvador': LatLng(-12.9777, -38.5016),
    'são paulo': LatLng(-23.5505, -46.6333),
    'curitiba': LatLng(-25.4284, -49.2733),
    'rio de janeiro': LatLng(-22.9068, -43.1729),
    'belo horizonte': LatLng(-19.9167, -43.9345),
    'porto alegre': LatLng(-30.0346, -51.2177),
    'recife': LatLng(-8.0476, -34.8770),
    'fortaleza': LatLng(-3.7319, -38.5267),
    'manaus': LatLng(-3.1190, -60.0217),
    'brasilia': LatLng(-15.7942, -47.8828),
    'goiânia': LatLng(-16.6864, -49.2643),
    'campinas': LatLng(-22.9056, -47.0616),
    'natal': LatLng(-5.7945, -35.2110),
    'florianópolis': LatLng(-27.5973, -48.5480),
    'joão pessoa': LatLng(-7.1195, -34.8450),
    'aracaju': LatLng(-10.9472, -37.0748),
    'maceió': LatLng(-9.6659, -35.7353),
    'teresina': LatLng(-5.0892, -42.8090),
    'palmas': LatLng(-10.1679, -48.3325),
    'belem': LatLng(-1.4558, -48.4902),
  };

  final mapController = MapController();
  final parkingSearchController = TextEditingController();
  LatLng? userLocation;
  bool _mapReady = false;

  @override
  void initState() {
    super.initState();
    _loadUserLocation();
    if (widget.initialParkingId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openInitialParking(widget.initialParkingId!);
      });
    }
  }

  Future<void> _openInitialParking(String parkingId) async {
    try {
      final parkings = await ref.read(parkingProvider.future);
      if (!mounted) return;
      ParkingModel? parking;
      for (final item in parkings) {
        if (item.id == parkingId) {
          parking = item;
          break;
        }
      }
      if (parking == null) return;
      await openParkingDetails(
        context,
        parking,
        LatLng(parking.lat, parking.lng),
      );
    } catch (_) {
      // A falha ao abrir o detalhe não deve impedir o uso do mapa.
    }
  }

  Future<void> _loadUserLocation() async {
    try {
      final position = await LocationService().getCurrentLocation();
      if (!mounted) return;
      setState(
        () => userLocation = LatLng(position.latitude, position.longitude),
      );
      ref.invalidate(mapServicesProvider);
      // O mapa abre sempre na posição real do usuário, sem centralização
      // implícita em Valença ou em outra cidade do seed.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _mapReady) mapController.move(userLocation!, 14);
      });
    } catch (_) {
      // Sem localização, não invente a cidade de Valença: o usuário pode
      // pesquisar qualquer cidade manualmente.
      if (!mounted) return;
      setState(() => userLocation = null);
    }
  }

  @override
  void dispose() {
    parkingSearchController.dispose();
    super.dispose();
  }

  String _normalizeSearch(String value) {
    return value
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('à', 'a')
        .replaceAll('â', 'a')
        .replaceAll('ã', 'a')
        .replaceAll('é', 'e')
        .replaceAll('ê', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ô', 'o')
        .replaceAll('õ', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ç', 'c')
        .trim();
  }

  void _focusSearchResults(List<ParkingModel> parkings, String query) {
    final normalizedQuery = _normalizeSearch(query);
    if (normalizedQuery.isEmpty) {
      mapController.move(userLocation ?? _brazilCenter, 14);
      return;
    }

    final match = parkings.cast<ParkingModel?>().firstWhere((parking) {
      if (parking == null) return false;
      return _normalizeSearch(parking.name).contains(normalizedQuery) ||
          _normalizeSearch(parking.city).contains(normalizedQuery);
    }, orElse: () => null);

    if (match != null) {
      mapController.move(LatLng(match.lat, match.lng), 13);
      return;
    }

    final cityCenter = _cityCenterFor(query);
    if (cityCenter != null) {
      mapController.move(cityCenter, 12);
    }
  }

  void _focusServiceResults(List<MapServiceModel> services, String query) {
    final needle = _normalizeSearch(query);
    if (needle.isEmpty) return;
    final match = services.where((service) {
      return service.lat != null &&
          service.lng != null &&
          (_normalizeSearch(service.name).contains(needle) ||
              _normalizeSearch(service.city).contains(needle) ||
              _normalizeSearch(
                _serviceTypeLabel(service.serviceType),
              ).contains(needle));
    }).firstOrNull;
    if (match != null) mapController.move(LatLng(match.lat!, match.lng!), 14);
  }

  LatLng? _cityCenterFor(String city) {
    final normalizedCity = _normalizeSearch(city);
    if (normalizedCity.isEmpty) return null;

    for (final entry in _cityCenters.entries) {
      if (entry.key.contains(normalizedCity) ||
          normalizedCity.contains(entry.key)) {
        return entry.value;
      }
    }
    return null;
  }

  List<String> _normalizedCityList(List<ParkingModel> currentParkings) {
    final citiesByKey = <String, String>{};

    // Exiba somente cidades que possuem serviços cadastrados. Os centros
    // conhecidos continuam sendo usados apenas para busca manual.
    for (final city in currentParkings.map((parking) => parking.city)) {
      if (city.trim().isEmpty) continue;
      final key = _normalizeSearch(city);
      citiesByKey.putIfAbsent(key, () => city.trim());
    }

    final cities = citiesByKey.values.toList();
    cities.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return cities;
  }

  Future<void> _openCitySelector(List<ParkingModel> currentParkings) async {
    final currentCity = ref.read(selectedCityProvider);
    final controller = TextEditingController(text: currentCity);
    List<String> availableCities = _normalizedCityList(currentParkings);
    try {
      availableCities = await ref.read(citySuggestionsProvider('').future);
    } catch (_) {
      // Keep the cities already loaded with the parking list when the lookup
      // service is temporarily unavailable.
    }
    if (!mounted) return;

    var dialogActive = true;
    var searchRequest = 0;
    final selected = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return WillPopScope(
          onWillPop: () async {
            dialogActive = false;
            return true;
          },
          child: Dialog(
            insetPadding: const EdgeInsets.symmetric(horizontal: 20),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            child: StatefulBuilder(
              builder: (context, setDialogState) => Padding(
                padding: const EdgeInsets.all(20),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(
                        'Selecionar cidade',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: controller,
                        textInputAction: TextInputAction.search,
                        decoration: const InputDecoration(
                          labelText: 'Cidade',
                          prefixIcon: Icon(Icons.location_city_outlined),
                        ),
                        onChanged: (value) async {
                          final requestId = ++searchRequest;
                          final query = value.trim();
                          if (query.isEmpty) {
                            if (!dialogActive || !context.mounted) return;
                            setDialogState(
                              () => availableCities = _normalizedCityList(
                                currentParkings,
                              ),
                            );
                            return;
                          }
                          try {
                            final result = await ref.read(
                              citySuggestionsProvider(query).future,
                            );
                            if (dialogActive &&
                                context.mounted &&
                                requestId == searchRequest) {
                              setDialogState(() => availableCities = result);
                            }
                          } catch (_) {
                            if (dialogActive &&
                                context.mounted &&
                                requestId == searchRequest) {
                              setDialogState(() => availableCities = const []);
                            }
                          }
                        },
                        onSubmitted: (value) {
                          dialogActive = false;
                          Navigator.pop(context, value.trim());
                        },
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          for (final city in availableCities)
                            ActionChip(
                              avatar: const Icon(
                                Icons.place_outlined,
                                size: 18,
                              ),
                              label: Text(city),
                              onPressed: () {
                                dialogActive = false;
                                Navigator.pop(context, city);
                              },
                            ),
                        ],
                      ),
                      if (availableCities.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 10),
                          child: Text(
                            'Nenhuma cidade com serviço ativo. Você pode buscar outra cidade.',
                          ),
                        ),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: () {
                            dialogActive = false;
                            Navigator.pop(context, controller.text.trim());
                          },
                          icon: const Icon(Icons.search),
                          label: const Text('Buscar'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

    controller.dispose();
    if (selected == null || !mounted) return;
    await _applyCitySearch(selected);
  }

  Future<void> _applyCitySearch(String city) async {
    final normalizedCity = city.trim();
    ref.read(selectedCityProvider.notifier).state = normalizedCity;
    ref.read(searchQueryProvider.notifier).state = "";
    parkingSearchController.clear();

    await ref.read(parkingProvider.notifier).searchByCity(normalizedCity);
    if (!mounted) return;

    final parkings = ref.read(parkingProvider).value ?? const <ParkingModel>[];
    if (parkings.isNotEmpty) {
      // Preserve the canonical spelling returned by the API (for example,
      // typing "sao paulo" displays "São Paulo").
      ref.read(selectedCityProvider.notifier).state = parkings.first.city;
      _focusSearchResults(parkings, normalizedCity);
      return;
    }

    // A cidade pode ter apenas locadora/guia. Consulte o índice de serviços
    // antes de exibir estado de erro baseado apenas em estacionamentos.
    try {
      final payload = await ref
          .read(apiServiceProvider)
          .getMap(
            '/parkings/services/map?city=${Uri.encodeQueryComponent(normalizedCity)}',
          );
      final services = payload['services'] as List<dynamic>? ?? const [];
      if (services.isNotEmpty) {
        final canonical = payload['city']?.toString();
        if (canonical != null && canonical.isNotEmpty) {
          ref.read(selectedCityProvider.notifier).state = canonical;
        }
        return;
      }
    } catch (_) {
      // A mensagem abaixo é exibida apenas quando nenhum serviço foi obtido.
    }

    final cityCenter = _cityCenterFor(normalizedCity);
    if (cityCenter != null) {
      mapController.move(cityCenter, 12);
      return;
    }
    if (!mounted) return;
    await ApiFeedback.show(
      context,
      'Nenhum serviço ativo foi encontrado em "$normalizedCity". Tente outra cidade.',
    );
  }

  void _openMapService(MapServiceModel service, {ParkingModel? parking}) {
    final label = _serviceTypeLabel(service.serviceType);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade400,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                service.name,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 4),
              Text(
                '$label · ${service.city}',
                style: const TextStyle(color: Color(0xFF5D6A80)),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 6,
                children: [
                  if (service.establishedYear != null)
                    _partnerInfoChip(
                      Icons.calendar_today_outlined,
                      'Desde ${service.establishedYear}',
                    ),
                  _partnerInfoChip(
                    Icons.star_rounded,
                    service.rating > 0
                        ? '${service.rating.toStringAsFixed(1)} no ServiceHub'
                        : 'Ainda sem avaliações',
                  ),
                  _partnerInfoChip(
                    service.isOpen ? Icons.schedule : Icons.schedule_outlined,
                    service.isOpen ? 'Aberto agora' : 'Fechado agora',
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (service.operatingHours != null &&
                  service.operatingHours!.trim().isNotEmpty)
                Text(
                  'Funcionamento: ${_formatServiceHours(service.operatingHours!)}',
                  style: const TextStyle(color: Color(0xFF5D6A80)),
                ),
              if (service.description != null &&
                  service.description!.trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  service.description!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFF5D6A80)),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                service.serviceType == 'sports_field'
                    ? 'Confira campos e quadras, horários disponíveis e valores por hora.'
                    : service.serviceType == 'vehicle_rental'
                    ? 'Confira grupos de veículos, planos e disponibilidade para o período escolhido.'
                    : service.serviceType == 'tour_guide'
                    ? 'Confira as experiências e serviços oferecidos por este guia.'
                    : service.serviceType == 'tourism_company'
                    ? 'Confira passeios, datas disponíveis e envie sua pré-reserva à agência.'
                    : 'Confira as vagas, tarifas e serviços disponíveis deste parceiro.',
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    if (service.serviceType == 'parking' && parking != null) {
                      openParkingDetails(
                        context,
                        parking,
                        LatLng(parking.lat, parking.lng),
                      );
                      return;
                    }
                    final page = _publicModulePage(service);
                    if (page != null) {
                      Navigator.of(
                        context,
                      ).push(MaterialPageRoute(builder: (_) => page));
                    }
                  },
                  icon: const Icon(Icons.grid_view_rounded),
                  label: const Text('Acessar página do parceiro'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget? _publicModulePage(MapServiceModel service) {
    return switch (service.serviceType) {
      'vehicle_rental' => RentalCompanyPage(
        company: {
          'id': service.id,
          'name': service.name,
          'address': service.city,
        },
      ),
      'sports_field' => SportsFieldBookingPage(
        unitId: service.id,
        unitName: service.name,
      ),
      'tourism_company' => TourismServicesPage(initialUnitId: service.id),
      'car_wash' => CarWashServicesPage(initialUnitId: service.id),
      'tour_guide' => GuidePartnerPage(service: service),
      _ => null,
    };
  }

  Future<void> openParkingDetails(
    BuildContext context,
    ParkingModel parking,
    LatLng position,
  ) async {
    DateTime? scheduledArrival;
    if (!parking.isOpen) {
      scheduledArrival = await _pickScheduledArrival(context, parking);
      if (!context.mounted || scheduledArrival == null) return;
    }
    // Reset plano e serviços ao abrir
    ref.read(selectedPlanProvider.notifier).state = null;
    ref.read(selectedDailyPeriodProvider.notifier).state = null;
    ref.read(selectedServicesProvider.notifier).state = SelectedServices();
    ref.read(selectedReservationGuideProvider.notifier).state = null;
    ref.read(selectedArrivalEstimateProvider.notifier).state = scheduledArrival;
    final affiliatedGuidesFuture = ref
        .read(apiServiceProvider)
        .get('/parkings/${parking.id}/guides');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) {
        return Consumer(
          builder: (context, ref, child) {
            final plan = ref.watch(selectedPlanProvider);
            final selected = ref.watch(selectedServicesProvider);
            final selectedGuideId = ref.watch(selectedReservationGuideProvider);
            final areaPreference = ref.watch(selectedAreaPreferenceProvider);
            final selectedArea = areaPreference == AreaPreference.any
                ? _firstAvailableArea(parking)
                : areaPreference;

            // ===============================
            // ✅ ETAPA 1 — Escolher Plano
            // ===============================
            if (plan == null) {
              return SafeArea(
                child: SingleChildScrollView(
                  padding: EdgeInsets.only(
                    left: 20,
                    right: 20,
                    top: 20,
                    bottom: 20 + MediaQuery.viewInsetsOf(context).bottom,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Center(
                        child: Container(
                          width: 50,
                          height: 5,
                          margin: const EdgeInsets.only(bottom: 15),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade400,
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),

                      Text(
                        parking.name,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF102657),
                        ),
                      ),

                      const SizedBox(height: 20),

                      const Text(
                        "Escolha a área da vaga:",
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<AreaPreference>(
                        initialValue: selectedArea,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Tipo de vaga',
                          prefixIcon: Icon(Icons.local_parking_outlined),
                        ),
                        items: [
                          if (parking.coveredSpots > 0)
                            DropdownMenuItem(
                              value: AreaPreference.covered,
                              child: Text('Coberta (${parking.coveredSpots})'),
                            ),
                          if (parking.uncoveredSpots > 0)
                            DropdownMenuItem(
                              value: AreaPreference.uncovered,
                              child: Text(
                                'Descoberta (${parking.uncoveredSpots})',
                              ),
                            ),
                          if (parking.hasVipSpots && parking.vipSpots > 0)
                            DropdownMenuItem(
                              value: AreaPreference.vip,
                              child: Text('VIP (${parking.vipSpots})'),
                            ),
                          if (parking.largeSpots > 0)
                            DropdownMenuItem(
                              value: AreaPreference.large,
                              child: Text(
                                'Espaço grande (${parking.largeSpots})',
                              ),
                            ),
                          if (parking.motoHomeSpots > 0)
                            DropdownMenuItem(
                              value: AreaPreference.motorhome,
                              child: Text(
                                'Motorhome (${parking.motoHomeSpots})',
                              ),
                            ),
                          if (parking.busSpots > 0)
                            DropdownMenuItem(
                              value: AreaPreference.bus,
                              child: Text('Ônibus (${parking.busSpots})'),
                            ),
                          if (parking.pickupSpots > 0)
                            DropdownMenuItem(
                              value: AreaPreference.pickup,
                              child: Text('Pickup (${parking.pickupSpots})'),
                            ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            ref
                                    .read(
                                      selectedAreaPreferenceProvider.notifier,
                                    )
                                    .state =
                                value;
                          }
                        },
                      ),

                      const SizedBox(height: 18),

                      const Text(
                        "Escolha seu plano:",
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 15),

                      _PlanChoiceCard(
                        icon: Icons.access_time,
                        title: 'Avulso por hora',
                        subtitle: 'Ideal para paradas rápidas',
                        price:
                            'R\$ ${_priceForArea(parking, selectedArea, hourly: true).toStringAsFixed(2)}',
                        badge: 'Mais flexível',
                        highlighted: true,
                        onTap: () =>
                            ref.read(selectedPlanProvider.notifier).state =
                                PlanType.hourly,
                      ),
                      const SizedBox(height: 10),
                      _PlanChoiceCard(
                        icon: Icons.calendar_today,
                        title: 'Diária',
                        subtitle: 'Para permanecer o dia todo',
                        price:
                            'R\$ ${_priceForArea(parking, selectedArea).toStringAsFixed(2)}',
                        badge: 'Dia completo',
                        onTap: () {
                          ref.read(selectedDailyDaysProvider.notifier).state =
                              1;
                          ref
                              .read(selectedDailyPeriodProvider.notifier)
                              .state = DateTimeRange(
                            start: DateTime.now(),
                            end: DateTime.now(),
                          );
                          ref.read(selectedPlanProvider.notifier).state =
                              PlanType.daily;
                        },
                      ),
                      const SizedBox(height: 10),
                      _PlanChoiceCard(
                        icon: Icons.calendar_month,
                        title: 'Mensal',
                        subtitle: 'Melhor para rotina frequente',
                        price:
                            'R\$ ${_monthlyPriceForArea(parking, selectedArea).toStringAsFixed(2)}',
                        badge: 'Recorrência',
                        onTap: () =>
                            ref.read(selectedPlanProvider.notifier).state =
                                PlanType.monthly,
                      ),
                      const SizedBox(height: 10),
                      _PlanChoiceCard(
                        icon: Icons.date_range_rounded,
                        title: context.strings.isEnglish ? 'Weekly' : 'Semanal',
                        subtitle: context.strings.isEnglish
                            ? 'For stays of several days'
                            : 'Para permanências de vários dias',
                        price:
                            'R\$ ${_weeklyPriceForArea(parking, selectedArea).toStringAsFixed(2)}',
                        badge: context.strings.isEnglish ? '7 days' : '7 dias',
                        onTap: () {
                          ref.read(selectedDailyDaysProvider.notifier).state =
                              7;
                          ref
                              .read(selectedDailyPeriodProvider.notifier)
                              .state = DateTimeRange(
                            start: DateTime.now(),
                            end: DateTime.now().add(const Duration(days: 6)),
                          );
                          ref.read(selectedPlanProvider.notifier).state =
                              PlanType.weekly;
                        },
                      ),

                      const SizedBox(height: 20),
                    ],
                  ),
                ),
              );
            }

            // ===============================
            // ✅ ETAPA 2 — Detalhes do Plano
            // ===============================

            final dailyDays = ref.watch(selectedDailyDaysProvider);
            final dailyPeriod = ref.watch(selectedDailyPeriodProvider);
            double total = 0;

            switch (plan) {
              case PlanType.hourly:
                total = _priceForArea(parking, selectedArea, hourly: true);
                break;
              case PlanType.daily:
                total = _priceForArea(parking, selectedArea) * dailyDays;
                break;
              case PlanType.weekly:
                total =
                    _weeklyPriceForArea(parking, selectedArea) *
                    (dailyDays / 7).ceil();
                break;
              case PlanType.monthly:
                total = _monthlyPriceForArea(parking, selectedArea);
                break;
            }

            // Extras
            if (selected.carWash) total += parking.carWashPrice;
            if (selected.tourGuide) total += parking.tourGuidePrice;
            if (selected.transport) total += parking.transportPrice;

            return Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Barra Uber
                  Center(
                    child: Container(
                      width: 50,
                      height: 5,
                      margin: const EdgeInsets.only(bottom: 15),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade400,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),

                  TextButton.icon(
                    onPressed: () {
                      ref.read(selectedPlanProvider.notifier).state = null;
                    },
                    label: const Text(
                      "Alterar plano",
                      style: TextStyle(
                        color: Color(0xFF169FC4),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    icon: const Icon(
                      Icons.arrow_back,
                      color: Color(0xFF169FC4),
                    ),
                  ),

                  // Nome + Plano escolhido
                  Text(
                    parking.name,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF102657),
                    ),
                  ),

                  const SizedBox(height: 8),

                  Text(
                    "${context.strings.isEnglish ? 'Selected plan' : 'Plano selecionado'}: ${_planLabel(plan, context.strings.isEnglish)}",
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF169FC4),
                    ),
                  ),

                  const SizedBox(height: 15),

                  // Info de cobrança
                  if (plan == PlanType.hourly)
                    Text(
                      "⏱ Primeira hora: R\$ ${parking.pricing.firstHourPrice}\n"
                      "➕ Hora adicional: R\$ ${parking.pricing.additionalHourPrice}",
                    ),

                  if (plan == PlanType.daily || plan == PlanType.weekly)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          plan == PlanType.weekly
                              ? "📆 ${context.strings.isEnglish ? 'Weekly' : 'Semanal'}: R\$ ${_weeklyPriceForArea(parking, selectedArea).toStringAsFixed(2)}"
                              : "📅 ${context.strings.isEnglish ? 'Daily' : 'Diária'}: R\$ ${_priceForArea(parking, selectedArea).toStringAsFixed(2)} ${context.strings.isEnglish ? 'per day' : 'por dia'}",
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.date_range_rounded),
                          label: Text(
                            dailyPeriod == null
                                ? 'Selecionar período'
                                : '${dailyPeriod.start.day.toString().padLeft(2, '0')}/${dailyPeriod.start.month.toString().padLeft(2, '0')} – ${dailyPeriod.end.day.toString().padLeft(2, '0')}/${dailyPeriod.end.month.toString().padLeft(2, '0')} ($dailyDays ${dailyDays == 1 ? 'dia' : 'dias'})',
                          ),
                          onPressed: () async {
                            final now = DateTime.now();
                            final selected = await showDateRangePicker(
                              context: context,
                              firstDate: DateTime(now.year, now.month, now.day),
                              lastDate: DateTime(now.year + 2, 12, 31),
                              initialDateRange:
                                  dailyPeriod ??
                                  DateTimeRange(
                                    start: DateTime(
                                      now.year,
                                      now.month,
                                      now.day,
                                    ),
                                    end: DateTime(now.year, now.month, now.day),
                                  ),
                            );
                            if (selected == null || !context.mounted) return;
                            final days =
                                selected.end.difference(selected.start).inDays +
                                1;
                            ref
                                    .read(selectedDailyPeriodProvider.notifier)
                                    .state =
                                selected;
                            ref.read(selectedDailyDaysProvider.notifier).state =
                                days;
                          },
                        ),
                      ],
                    ),

                  if (plan == PlanType.monthly)
                    Text(
                      "📆 ${context.strings.isEnglish ? 'Monthly' : 'Mensal'}: R\$ ${_monthlyPriceForArea(parking, selectedArea).toStringAsFixed(2)}",
                    ),

                  const SizedBox(height: 16),
                  Text(
                    context.strings.isEnglish
                        ? 'Guide referral (optional)'
                        : 'Indicação de guia (opcional)',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  FutureBuilder<List<dynamic>>(
                    future: affiliatedGuidesFuture,
                    builder: (context, snapshot) {
                      final guides = snapshot.data ?? const <dynamic>[];
                      return DropdownButtonFormField<String?>(
                        initialValue: selectedGuideId,
                        isExpanded: true,
                        decoration: InputDecoration(
                          hintText:
                              snapshot.connectionState ==
                                  ConnectionState.waiting
                              ? (context.strings.isEnglish
                                    ? 'Loading guides...'
                                    : 'Carregando guias...')
                              : (context.strings.isEnglish
                                    ? 'Select a guide'
                                    : 'Selecione um guia'),
                          border: const OutlineInputBorder(),
                        ),
                        items: [
                          DropdownMenuItem<String?>(
                            value: null,
                            child: Text(
                              context.strings.isEnglish
                                  ? 'No referral'
                                  : 'Sem indicação',
                            ),
                          ),
                          for (final rawGuide in guides)
                            DropdownMenuItem<String?>(
                              value:
                                  (rawGuide as Map<String, dynamic>)['id']
                                      as String,
                              child: Text(
                                ((rawGuide)['name'] as String?)
                                            ?.trim()
                                            .isNotEmpty ==
                                        true
                                    ? (rawGuide)['name'] as String
                                    : (rawGuide)['email'] as String? ??
                                          (context.strings.isEnglish
                                              ? 'Guide'
                                              : 'Guia'),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (value) =>
                            ref
                                    .read(
                                      selectedReservationGuideProvider.notifier,
                                    )
                                    .state =
                                value,
                      );
                    },
                  ),

                  const SizedBox(height: 20),

                  // Serviços adicionais
                  const Text(
                    "Serviços adicionais:",
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),

                  if (parking.hasCarWash)
                    CheckboxListTile(
                      title: Text("Lavagem (+R\$ ${parking.carWashPrice})"),
                      value: selected.carWash,
                      onChanged: (v) {
                        ref.read(selectedServicesProvider.notifier).state =
                            selected.copyWith(carWash: v);
                      },
                    ),

                  if (parking.hasTourGuide)
                    CheckboxListTile(
                      title: Text(
                        "Guia turístico (+R\$ ${parking.tourGuidePrice})",
                      ),
                      value: selected.tourGuide,
                      onChanged: (v) {
                        ref.read(selectedServicesProvider.notifier).state =
                            selected.copyWith(tourGuide: v);
                      },
                    ),

                  if (parking.hasTransportService)
                    CheckboxListTile(
                      title: Text(
                        "Transporte (+R\$ ${parking.transportPrice})",
                      ),
                      value: selected.transport,
                      onChanged: (v) {
                        ref.read(selectedServicesProvider.notifier).state =
                            selected.copyWith(transport: v);
                      },
                    ),

                  if (plan != PlanType.hourly)
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.calendar_month_outlined),
                        label: Text(
                          ref.watch(selectedArrivalEstimateProvider) == null
                              ? 'Agendar reserva'
                              : 'Chegada: ${_formatArrival(ref.watch(selectedArrivalEstimateProvider)!)}',
                        ),
                        onPressed: () async {
                          final arrival = await _pickScheduledArrival(
                            context,
                            parking,
                          );
                          if (!context.mounted || arrival == null) return;
                          ref
                                  .read(
                                    selectedArrivalEstimateProvider.notifier,
                                  )
                                  .state =
                              arrival;
                        },
                      ),
                    ),

                  const SizedBox(height: 15),

                  // Total estimado
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEAFBFF),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text("Total estimado:"),
                        Text(
                          "R\$ $total",
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 18,
                            color: Color(0xFF169FC4),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  // Botão continuar
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF169FC4),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                      onPressed: () {
                        _startRoute(
                          parking: parking,
                          plan: plan,
                          selected: selected,
                          total: total,
                          dailyDays: dailyDays,
                          userLocationLat: position.latitude,
                          userLocationLng: position.longitude,
                          guideUserId: selectedGuideId,
                          scheduledArrival: ref.read(
                            selectedArrivalEstimateProvider,
                          ),
                        );
                      },
                      child: const Text(
                        "Iniciar rota",
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 10),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<DateTime?> _pickScheduledArrival(
    BuildContext context,
    ParkingModel parking,
  ) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = await showDatePicker(
      context: context,
      firstDate: parking.isOpen ? today : today.add(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 365)),
      initialDate: parking.isOpen ? today : today.add(const Duration(days: 1)),
      helpText: 'Escolha o dia da reserva',
    );
    if (date == null || !context.mounted) return null;
    final time = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 8, minute: 0),
      helpText: 'Escolha o horário de chegada',
    );
    if (time == null || !context.mounted) return null;
    final arrival = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    if (!arrival.isAfter(now)) {
      ApiFeedback.show(context, 'Escolha uma data e horário futuros.');
      return null;
    }
    return arrival;
  }

  String _formatArrival(DateTime arrival) {
    final day = arrival.day.toString().padLeft(2, '0');
    final month = arrival.month.toString().padLeft(2, '0');
    final hour = arrival.hour.toString().padLeft(2, '0');
    final minute = arrival.minute.toString().padLeft(2, '0');
    return '$day/$month ${hour}h$minute';
  }

  @override
  Widget build(BuildContext context) {
    // Lista de parques carregada do provider
    final parkingState = ref.watch(parkingProvider);

    // Texto digitado no campo de busca
    final searchQuery = ref.watch(searchQueryProvider);
    final selectedCity = ref.watch(selectedCityProvider);
    final mapServicesState = ref.watch(mapServicesProvider);
    final selectedServiceType = ref.watch(selectedServiceTypeProvider);
    final selectedRadiusKm = ref.watch(selectedRadiusKmProvider);

    return Scaffold(
      body: parkingState.when(
        loading: () => const Center(child: CircularProgressIndicator()),

        error: (err, stack) => Center(child: Text("Erro ao carregar: $err")),

        data: (parkings) {
          // ✅ Filtrar por nome
          // final filteredParkings = parkings.where((p) {
          //   return p.name.toLowerCase().contains(
          //         searchQuery.toLowerCase(),
          //       );
          // }).toList();

          final filter = ref.watch(filterProvider);

          final query = _normalizeSearch(searchQuery);
          final filteredParkings = parkings.where((p) {
            if (selectedCity.trim().isEmpty && userLocation != null) {
              final distance = const Distance().as(
                LengthUnit.Meter,
                userLocation!,
                LatLng(p.lat, p.lng),
              );
              if (distance > selectedRadiusKm * 1000) return false;
            }
            if (selectedServiceType != null &&
                selectedServiceType != 'parking') {
              return false;
            }
            if (filter.covered && !p.hasCoveredArea) return false;
            if (filter.vip && !p.hasVipSpots) return false;
            if (query.isEmpty) return true;
            return _normalizeSearch(p.name).contains(query);
          }).toList();

          filteredParkings.sort((a, b) {
            if (userLocation != null) {
              final distance = const Distance();
              final aDistance = distance.as(
                LengthUnit.Meter,
                userLocation!,
                LatLng(a.lat, a.lng),
              );
              final bDistance = distance.as(
                LengthUnit.Meter,
                userLocation!,
                LatLng(b.lat, b.lng),
              );
              return aDistance.compareTo(bDistance);
            }
            return b.rating.compareTo(a.rating);
          });
          final filteredServices =
              (mapServicesState.asData?.value ?? const <MapServiceModel>[])
                  .where((service) {
                    // Afiliados divulgam serviços, mas não são unidades
                    // prestadoras e, portanto, nunca viram marcador no mapa.
                    if (service.serviceType == 'affiliate' ||
                        service.serviceType == 'afiliado')
                      return false;
                    if (selectedServiceType != null &&
                        service.serviceType != selectedServiceType)
                      return false;
                    if (selectedCity.trim().isNotEmpty &&
                        _normalizeSearch(service.city) !=
                            _normalizeSearch(selectedCity))
                      return false;
                    if (selectedCity.trim().isEmpty &&
                        userLocation != null &&
                        service.lat != null &&
                        service.lng != null) {
                      if (const Distance().as(
                            LengthUnit.Meter,
                            userLocation!,
                            LatLng(service.lat!, service.lng!),
                          ) >
                          selectedRadiusKm * 1000)
                        return false;
                    }
                    if (query.isNotEmpty) {
                      return _normalizeSearch(service.name).contains(query) ||
                          _normalizeSearch(service.city).contains(query);
                    }
                    return true;
                  })
                  .toList();
          final selectedCityCenter = _cityCenterFor(selectedCity);
          final showSelectedCityMarker =
              selectedCityCenter != null && filteredParkings.isEmpty;

          return Stack(
            children: [
              // ✅ MAPA FULLSCREEN
              FlutterMap(
                mapController: mapController,
                options: MapOptions(
                  initialCenter: userLocation ?? _brazilCenter,
                  initialZoom: 14,
                  onMapReady: () {
                    _mapReady = true;
                    final position = userLocation;
                    if (position != null) {
                      mapController.move(position, 14);
                    }
                  },
                  interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.all,
                  ),
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        "https://tile.openstreetmap.org/{z}/{x}/{y}.png",
                    subdomains: const ['a', 'b', 'c', 'd'],
                    userAgentPackageName: 'br.com.rptech.parkhere_user_app',
                  ),

                  MarkerLayer(
                    markers: [
                      if (userLocation != null)
                        Marker(
                          point: userLocation!,
                          child: const _UserLocationMarker(),
                        ),
                      if (showSelectedCityMarker)
                        Marker(
                          point: selectedCityCenter,
                          width: 54,
                          height: 54,
                          child: const _CitySearchMarker(),
                        ),
                      ...(mapServicesState.asData?.value ??
                              const <MapServiceModel>[])
                          .where(
                            (service) =>
                                service.serviceType != 'affiliate' &&
                                service.serviceType != 'afiliado' &&
                                service.lat != null &&
                                service.lng != null &&
                                (selectedCity.trim().isNotEmpty ||
                                    userLocation == null ||
                                    const Distance().as(
                                          LengthUnit.Meter,
                                          userLocation!,
                                          LatLng(service.lat!, service.lng!),
                                        ) <=
                                        selectedRadiusKm * 1000) &&
                                service.serviceType != 'parking' &&
                                (selectedServiceType == null ||
                                    service.serviceType == selectedServiceType),
                          )
                          .map(
                            (service) => Marker(
                              point: LatLng(service.lat!, service.lng!),
                              width: 58,
                              height: 68,
                              child: GestureDetector(
                                onTap: () => _openMapService(service),
                                child: _ServiceMarker(service: service),
                              ),
                            ),
                          ),
                      ...filteredParkings.map((parking) {
                        return Marker(
                          point: LatLng(parking.lat, parking.lng),
                          width: 54,
                          height: 64,
                          child: GestureDetector(
                            onTap: () => _openMapService(
                              MapServiceModel(
                                id: parking.id,
                                name: parking.name,
                                city: parking.city,
                                lat: parking.lat,
                                lng: parking.lng,
                                serviceType: 'parking',
                                partnerId: parking.tenantId,
                                availableCount: parking.availableSpots,
                                isOpen: parking.isOpen,
                                rating: parking.rating,
                                operatingHours: parking.operatingHours.isEmpty
                                    ? null
                                    : 'horários configurados',
                                description: parking.city,
                              ),
                              parking: parking,
                            ),
                            child: _ParkingMarker(parking: parking),
                          ),
                        );
                      }),
                    ],
                  ),
                ],
              ),

              // ✅ CAMPO DE BUSCA + FILTRO FIXO NO TOPO
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: parkingSearchController,
                        decoration: InputDecoration(
                          hintText: 'Buscar serviço ou cidade...',
                          prefixIcon: IconButton(
                            tooltip: 'Selecionar cidade',
                            icon: const Icon(Icons.location_city_outlined),
                            onPressed: () async {
                              try {
                                await _openCitySelector(parkings);
                              } catch (error) {
                                if (context.mounted) {
                                  ApiFeedback.show(
                                    context,
                                    'Não foi possível abrir a busca de cidades.',
                                  );
                                }
                              }
                            },
                          ),
                          suffixIcon: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (searchQuery.isNotEmpty)
                                IconButton(
                                  icon: const Icon(Icons.close),
                                  onPressed: () {
                                    parkingSearchController.clear();
                                    ref
                                            .read(searchQueryProvider.notifier)
                                            .state =
                                        '';
                                    _focusSearchResults(parkings, selectedCity);
                                  },
                                ),
                              IconButton(
                                tooltip: 'Filtros por serviço',
                                icon: const Icon(
                                  Icons.filter_list,
                                  color: Color(0xFF169FC4),
                                ),
                                onPressed: () => showModalBottomSheet(
                                  context: context,
                                  shape: const RoundedRectangleBorder(
                                    borderRadius: BorderRadius.vertical(
                                      top: Radius.circular(24),
                                    ),
                                  ),
                                  builder: (_) => const ParkingFilterSheet(),
                                ),
                              ),
                            ],
                          ),
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: BorderSide.none,
                          ),
                        ),
                        onChanged: (value) {
                          ref.read(searchQueryProvider.notifier).state = value;
                          if (value.trim().isEmpty) {
                            _focusSearchResults(parkings, selectedCity);
                            return;
                          }
                          final match = parkings.where((parking) {
                            return _normalizeSearch(
                              parking.name,
                            ).contains(_normalizeSearch(value));
                          }).toList();
                          _focusSearchResults(match, value);
                          _focusServiceResults(
                            mapServicesState.asData?.value ?? const [],
                            value,
                          );
                        },
                        onSubmitted: (value) async {
                          final query = value.trim();
                          if (query.length >= 2 &&
                              !parkings.any(
                                (parking) => _normalizeSearch(
                                  parking.name,
                                ).contains(_normalizeSearch(query)),
                              )) {
                            try {
                              await _applyCitySearch(query);
                            } catch (_) {
                              if (context.mounted) {
                                ApiFeedback.show(
                                  context,
                                  'Não foi possível buscar esta cidade.',
                                );
                              }
                            }
                          }
                        },
                      ),
                      if (selectedCity.trim().isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEAFBFF),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: const Color(0xFFD9E8F0),
                              ),
                            ),
                            child: Text(
                              'Cidade selecionada: $selectedCity',
                              style: const TextStyle(
                                color: Color(0xFF102657),
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              Positioned(
                right: 14,
                bottom: 190,
                child: FloatingActionButton.small(
                  heroTag: 'home-map-location',
                  tooltip: 'Usar minha localização',
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF169FC4),
                  onPressed: () async {
                    if (userLocation == null) await _loadUserLocation();
                    if (!mounted) return;
                    mapController.move(userLocation ?? _brazilCenter, 15);
                  },
                  child: const Icon(Icons.my_location),
                ),
              ),

              // ✅ BOTTOMSHEET DESLIZANTE (ESTILO UBER)
              DraggableScrollableSheet(
                initialChildSize: 0.25, // começa pequeno
                minChildSize: 0.18,
                maxChildSize: 0.75, // pode expandir bastante
                builder: (context, scrollController) {
                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(24),
                      ),
                      boxShadow: [
                        BoxShadow(blurRadius: 10, color: Colors.black26),
                      ],
                    ),

                    child: Column(
                      children: [
                        // ✅ Barra superior
                        Container(
                          width: 50,
                          height: 5,
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade400,
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),

                        const Text(
                          "Serviços próximos",
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF102657),
                          ),
                        ),

                        const SizedBox(height: 10),

                        // ✅ LISTA DE CARDS
                        Expanded(
                          child:
                              filteredParkings.isEmpty &&
                                  filteredServices.isEmpty
                              ? _EmptyCitySearch(
                                  city: selectedCity,
                                  query: searchQuery,
                                  scrollController: scrollController,
                                )
                              : ListView.builder(
                                  controller: scrollController,
                                  itemCount: filteredServices.isNotEmpty
                                      ? filteredServices.length
                                      : filteredParkings.length,
                                  itemBuilder: (context, index) {
                                    if (filteredServices.isNotEmpty) {
                                      final service = filteredServices[index];
                                      return Card(
                                        margin: const EdgeInsets.symmetric(
                                          vertical: 8,
                                        ),
                                        child: ListTile(
                                          leading: Icon(
                                            _iconForService(
                                              service.serviceType,
                                            ),
                                            color: const Color(0xFF169FC4),
                                          ),
                                          title: Text(service.name),
                                          subtitle: Text(
                                            '${_serviceTypeLabel(service.serviceType)} · ${service.city}',
                                          ),
                                          trailing: const Icon(
                                            Icons.chevron_right,
                                          ),
                                          onTap: () => _openMapService(service),
                                        ),
                                      );
                                    }
                                    final parking = filteredParkings[index];

                                    return Card(
                                      margin: const EdgeInsets.symmetric(
                                        vertical: 8,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(18),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            // ✅ Nome + Preço
                                            Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment
                                                      .spaceBetween,
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    parking.name,
                                                    style: const TextStyle(
                                                      fontSize: 16,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                    ),
                                                  ),
                                                ),
                                                Text(
                                                  "R\$ ${parking.pricing.firstHourPrice}/h",
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    color: Color(0xFF169FC4),
                                                  ),
                                                ),
                                              ],
                                            ),

                                            const SizedBox(height: 4),

                                            // ✅ Vagas + Avaliação
                                            Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment
                                                      .spaceBetween,
                                              children: [
                                                Text(
                                                  "${parking.city} · Vagas: ${parking.availableSpots}",
                                                  style: const TextStyle(
                                                    fontSize: 14,
                                                  ),
                                                ),
                                                Text(
                                                  "⭐ ${parking.rating}",
                                                  style: const TextStyle(
                                                    fontSize: 14,
                                                  ),
                                                ),
                                              ],
                                            ),

                                            if (!parking.isOpen) ...[
                                              const SizedBox(height: 6),
                                              Row(
                                                children: [
                                                  const Icon(
                                                    Icons.schedule,
                                                    size: 16,
                                                    color: Colors.orange,
                                                  ),
                                                  const SizedBox(width: 5),
                                                  Expanded(
                                                    child: Text(
                                                      'Fechado agora · ${_operatingHoursText(parking)}',
                                                      style: const TextStyle(
                                                        fontSize: 13,
                                                        color: Colors.orange,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],

                                            const SizedBox(height: 10),

                                            _ArrivalPreview(
                                              parking: parking,
                                              userLocation:
                                                  userLocation ??
                                                  LatLng(
                                                    parking.lat,
                                                    parking.lng,
                                                  ),
                                            ),

                                            const SizedBox(height: 10),

                                            // ✅ Chips de serviços
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 6,
                                              children: [
                                                if (parking.hasCarWash)
                                                  _serviceChip(
                                                    "Lavagem",
                                                    Icons.local_car_wash,
                                                  ),

                                                if (parking.hasTourGuide)
                                                  _serviceChip(
                                                    "Guia",
                                                    Icons.map,
                                                  ),

                                                if (parking.hasTransportService)
                                                  _serviceChip(
                                                    "Transporte",
                                                    Icons.directions_car,
                                                  ),
                                              ],
                                            ),

                                            const SizedBox(height: 10),

                                            // ✅ Botão de detalhes
                                            Align(
                                              alignment: Alignment.centerRight,
                                              child: TextButton(
                                                onPressed: () =>
                                                    _openMapService(
                                                      MapServiceModel(
                                                        id: parking.id,
                                                        name: parking.name,
                                                        city: parking.city,
                                                        lat: parking.lat,
                                                        lng: parking.lng,
                                                        serviceType: 'parking',
                                                        availableCount: parking
                                                            .availableSpots,
                                                        isOpen: parking.isOpen,
                                                      ),
                                                      parking: parking,
                                                    ),
                                                child: Text(
                                                  "Ver detalhes",
                                                  style: TextStyle(
                                                    color: Color(0xFF169FC4),
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  String _operatingHoursText(ParkingModel parking) {
    if (parking.operatingHours.isEmpty) {
      return 'consulte o horário de funcionamento';
    }
    const keys = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
    final rule = parking.operatingHours[keys[DateTime.now().weekday - 1]];
    if (rule is Map && rule['closed'] == true) return 'fechado hoje';
    if (rule is Map && rule['open'] != null && rule['close'] != null) {
      return 'hoje ${rule['open']}–${rule['close']}';
    }
    return 'consulte o horário de funcionamento';
  }

  Future<void> _startRoute({
    required ParkingModel parking,
    required PlanType plan,
    required SelectedServices selected,
    required double total,
    required int dailyDays,
    required double userLocationLat,
    required double userLocationLng,
    required String? guideUserId,
    DateTime? scheduledArrival,
  }) async {
    final configuredArea = ref.read(selectedAreaPreferenceProvider);
    final areaPreference = configuredArea == AreaPreference.any
        ? _firstAvailableArea(parking)
        : configuredArea;
    await ref.read(accountProvider.notifier).syncVehicles();
    if (!mounted) return;
    final account = ref.read(accountProvider);
    final activeVehicle = account.activeVehicle;
    if (activeVehicle == null) {
      final rootNavigator = Navigator.of(context, rootNavigator: true);
      final messenger = ScaffoldMessenger.of(context);

      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: const Text(
            "Cadastre um veiculo ativo para realizar uma reserva.",
          ),
          action: SnackBarAction(
            label: "Veiculos",
            onPressed: () {
              rootNavigator.push(
                MaterialPageRoute(builder: (_) => const VehiclesPage()),
              );
            },
          ),
        ),
      );
      return;
    }

    final routeService = RouteService();

    final minutes = await routeService.calculateRouteTime(
      startLat: userLocationLat,
      startLng: userLocationLng,
      endLat: parking.lat,
      endLng: parking.lng,
    );

    if (!mounted) return;

    if (!mounted) return;

    Navigator.of(context).pop();
    final termsLocale = Localizations.localeOf(context).languageCode == 'en'
        ? 'en'
        : 'pt_BR';

    final preCheckin = PreCheckinModel(
      parking: parking,
      plan: plan,
      carWash: selected.carWash,
      tourGuide: selected.tourGuide,
      transport: selected.transport,
      total: total,
      reservationId: null,
      platformFeeAmount: 0,
      userLocationLat: userLocationLat,
      userLocationLng: userLocationLng,
      scheduledArrival: scheduledArrival,
    );
    Future<String?> createPreReservation(DateTime? arrival) async {
      final token = ref.read(authProvider).accessToken;
      if (token == null) throw Exception('Sessao expirada. Entre novamente.');
      final response = await ref.read(apiServiceProvider).postAuthorized(
        '/reservations/pre-checkin',
        {
          'parking_id': parking.id,
          'terms_accepted': true,
          'terms_version': reservationTermsVersion,
          'terms_locale': termsLocale,
          'route_minutes': minutes,
          if (arrival != null)
            'arrival_estimate_at': arrival.toUtc().toIso8601String(),
          'estimated_total': total,
          'vehicle_id': activeVehicle.id,
          'spot_type': switch (areaPreference) {
            AreaPreference.covered => 'covered',
            AreaPreference.uncovered => 'uncovered',
            AreaPreference.vip => 'vip',
            AreaPreference.large => 'large',
            AreaPreference.motorhome => 'motorhome',
            AreaPreference.bus => 'bus',
            AreaPreference.pickup => 'pickup',
            AreaPreference.any => 'any',
          },
          'area_preference': areaPreference.name,
          'pricing_plan': plan.name,
          'duration_hours': (plan == PlanType.daily || plan == PlanType.weekly)
              ? dailyDays * 24
              : 1,
          if (guideUserId != null) 'guide_user_id': guideUserId,
          'service_codes': [
            if (selected.carWash) 'car_wash',
            if (selected.tourGuide) 'tour_guide',
            if (selected.transport) 'transport',
          ],
        },
        token,
      );
      if (response['notification_status'] ==
          'awaiting_operating_hours_approval') {
        if (!mounted) return null;
        ApiFeedback.show(
          context,
          'O horário está fora do expediente. O pagamento ficará retido até o estacionamento aceitar a entrada.',
        );
      }
      final reservationId = response['id'] as String?;
      preCheckin.reservationId = reservationId;
      await ref
          .read(preReservationProvider.notifier)
          .createPreReservation(
            parkingId: parking.id,
            parkingName: parking.name,
            routeMinutes: minutes,
            reservationId: reservationId,
            plan: plan.name,
            spotType: areaPreference.name,
            total: total,
            availableSpots: parking.availableSpots,
          );
      return reservationId;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RoutePreviewPage(
          preCheckin: preCheckin,
          onRouteSelected: () => createPreReservation(scheduledArrival),
          onGuaranteeReservation: createPreReservation,
        ),
      ),
    );
  }

  double _priceForArea(
    ParkingModel parking,
    AreaPreference area, {
    bool hourly = false,
  }) {
    final category = parking.categoryPricing[area.name];
    final configured = category == null
        ? 0.0
        : hourly
        ? category.firstHourPrice
        : category.dailyPrice;
    if (configured > 0) return configured;
    final covered =
        area == AreaPreference.covered || area == AreaPreference.vip;
    if (hourly) {
      return covered
          ? parking.pricing.coveredFirstHourPrice
          : area == AreaPreference.uncovered
          ? parking.pricing.uncoveredFirstHourPrice
          : parking.pricing.firstHourPrice;
    }
    return covered
        ? parking.pricing.coveredDailyPrice
        : area == AreaPreference.uncovered
        ? parking.pricing.uncoveredDailyPrice
        : parking.pricing.dailyPrice;
  }

  String _planLabel(PlanType plan, bool english) => switch (plan) {
    PlanType.hourly => english ? 'HOURLY' : 'POR HORA',
    PlanType.daily => english ? 'DAILY' : 'DIÁRIA',
    PlanType.weekly => english ? 'WEEKLY' : 'SEMANAL',
    PlanType.monthly => english ? 'MONTHLY' : 'MENSAL',
  };

  double _monthlyPriceForArea(ParkingModel parking, AreaPreference area) {
    final configured = parking.categoryPricing[area.name]?.monthlyPrice ?? 0;
    if (configured > 0) return configured;
    return parking.pricing.monthlyPrice;
  }

  double _weeklyPriceForArea(ParkingModel parking, AreaPreference area) {
    final configured = parking.categoryPricing[area.name]?.weeklyPrice ?? 0;
    if (configured > 0) return configured;
    return parking.pricing.weeklyPrice;
  }

  AreaPreference _firstAvailableArea(ParkingModel parking) {
    if (parking.coveredSpots > 0) return AreaPreference.covered;
    if (parking.uncoveredSpots > 0) return AreaPreference.uncovered;
    if (parking.hasVipSpots && parking.vipSpots > 0) return AreaPreference.vip;
    if (parking.largeSpots > 0) return AreaPreference.large;
    if (parking.motoHomeSpots > 0) return AreaPreference.motorhome;
    if (parking.busSpots > 0) return AreaPreference.bus;
    return AreaPreference.pickup;
  }
}

class _ParkingMarker extends StatelessWidget {
  final ParkingModel parking;

  const _ParkingMarker({required this.parking});

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.strings.isEnglish;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: const Color(0xFF169FC4),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33102657),
                blurRadius: 10,
                offset: Offset(0, 5),
              ),
            ],
          ),
          child: Center(
            child: Text(
              isEnglish ? 'P' : 'E',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
        Container(width: 3, height: 8, color: const Color(0xFF169FC4)),
      ],
    );
  }
}

String _serviceTypeLabel(String type) => switch (type) {
  'parking' => 'Estacionamento',
  'vehicle_rental' => 'Locação de veículos',
  'tour_guide' => 'Guia turístico',
  'sports_field' => 'Campos e quadras',
  'tourism_company' => 'Agência de turismo',
  'car_wash' => 'Lava-jato',
  'hotel' || 'lodging' => 'Hotel e pousada',
  'convenience' || 'store' => 'Conveniência',
  'electronics' => 'Eletrônicos',
  _ => type,
};

Widget _partnerInfoChip(IconData icon, String text) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    Icon(icon, size: 16, color: Color(0xFF169FC4)),
    const SizedBox(width: 4),
    Text(text, style: const TextStyle(fontSize: 12, color: Color(0xFF5D6A80))),
  ],
);

String _formatServiceHours(String value) {
  // Parking stores the weekly schedule as JSON. Keep the summary readable in
  // the discovery sheet instead of exposing the raw payload to customers.
  if (value == '24h' || value.toLowerCase().contains('24')) return '24 horas';
  if (value.startsWith('{')) return 'horários configurados';
  return value;
}

IconData _iconForService(String type) => switch (type) {
  'parking' => Icons.local_parking_outlined,
  'vehicle_rental' => Icons.directions_car_outlined,
  'tour_guide' => Icons.person_pin_circle_outlined,
  'sports_field' => Icons.sports_soccer_outlined,
  'tourism_company' => Icons.explore_outlined,
  'car_wash' => Icons.local_car_wash_outlined,
  'hotel' || 'lodging' => Icons.hotel_outlined,
  'convenience' || 'store' => Icons.storefront_outlined,
  'electronics' => Icons.devices_other_outlined,
  _ => Icons.miscellaneous_services_outlined,
};

class _ServiceMarker extends StatelessWidget {
  final MapServiceModel service;

  const _ServiceMarker({required this.service});

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (service.serviceType) {
      'vehicle_rental' => (
        const Color(0xFF6B5CE7),
        Icons.directions_car_filled,
      ),
      'tour_guide' => (const Color(0xFFE58A22), Icons.person_pin_circle),
      'sports_field' => (const Color(0xFF35A96B), Icons.sports_soccer),
      'tourism_company' => (const Color(0xFF13A6A6), Icons.explore),
      'car_wash' => (const Color(0xFF1F9AB5), Icons.local_car_wash),
      'hotel' || 'lodging' => (const Color(0xFF8B5CF6), Icons.hotel),
      'convenience' || 'store' => (const Color(0xFFDB8A28), Icons.storefront),
      'electronics' => (const Color(0xFF475569), Icons.devices_other),
      _ => (const Color(0xFF169FC4), Icons.local_parking),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: const [
              BoxShadow(color: Color(0x33102657), blurRadius: 10),
            ],
          ),
          child: Icon(icon, color: Colors.white, size: 23),
        ),
        Container(width: 3, height: 8, color: color),
      ],
    );
  }
}

class _UserLocationMarker extends StatelessWidget {
  const _UserLocationMarker();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: const Color(0xFF102657),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: const [BoxShadow(color: Color(0x33102657), blurRadius: 10)],
      ),
      child: const Icon(
        Icons.directions_car_filled,
        color: Colors.white,
        size: 16,
      ),
    );
  }
}

class _CitySearchMarker extends StatelessWidget {
  const _CitySearchMarker();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFF169FC4), width: 3),
        boxShadow: const [BoxShadow(color: Color(0x33102657), blurRadius: 12)],
      ),
      child: const Icon(
        Icons.location_city,
        color: Color(0xFF169FC4),
        size: 26,
      ),
    );
  }
}

class _EmptyCitySearch extends StatelessWidget {
  final String city;
  final String query;
  final ScrollController scrollController;

  const _EmptyCitySearch({
    required this.city,
    required this.query,
    required this.scrollController,
  });

  @override
  Widget build(BuildContext context) {
    final hasCity = city.trim().isNotEmpty;
    final target = hasCity ? city.trim() : query.trim();
    final title = target.isEmpty ? 'Nenhum serviço encontrado' : target;
    final message = hasCity
        ? 'Ainda não temos serviços cadastrados nesta cidade.'
        : 'Selecione uma cidade ou ajuste a busca para encontrar serviços.';

    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      children: [
        const Icon(
          Icons.location_off_outlined,
          color: Color(0xFF169FC4),
          size: 34,
        ),
        const SizedBox(height: 10),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Color(0xFF102657),
            fontWeight: FontWeight.w900,
            fontSize: 16,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFF55708F)),
        ),
      ],
    );
  }
}

class _ArrivalPreview extends StatelessWidget {
  final ParkingModel parking;
  final LatLng userLocation;

  const _ArrivalPreview({required this.parking, required this.userLocation});

  @override
  Widget build(BuildContext context) {
    final meters = LocationService().calculateDistance(
      startLat: userLocation.latitude,
      startLng: userLocation.longitude,
      endLat: parking.lat,
      endLng: parking.lng,
    );
    final minutes = (meters / 350).ceil().clamp(3, 90).toInt();
    final arrival = DateTime.now().add(Duration(minutes: minutes));
    final hour = arrival.hour.toString().padLeft(2, '0');
    final minute = arrival.minute.toString().padLeft(2, '0');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFEAFBFF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFD9E8F0)),
      ),
      child: Row(
        children: [
          const Icon(Icons.route, size: 18, color: Color(0xFF169FC4)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Previsão de chegada: $minutes minutos · ${hour}h$minute',
              style: const TextStyle(
                color: Color(0xFF102657),
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlanChoiceCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String price;
  final String badge;
  final bool highlighted;
  final VoidCallback onTap;

  const _PlanChoiceCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.price,
    required this.badge,
    this.highlighted = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = highlighted
        ? const Color(0xFF169FC4)
        : const Color(0xFF102657);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: highlighted ? const Color(0xFFEAFBFF) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: highlighted
                ? const Color(0xFF64D6E6)
                : const Color(0xFFD9E8F0),
            width: highlighted ? 1.6 : 1,
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x10102657),
              blurRadius: 14,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: accent.withValues(alpha: 0.1),
              foregroundColor: accent,
              child: Icon(icon),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            color: Color(0xFF102657),
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          badge,
                          style: TextStyle(
                            color: accent,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(color: Color(0xFF55708F)),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    price,
                    style: TextStyle(
                      color: accent,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _serviceChip(String label, IconData icon) {
  return Chip(
    avatar: Icon(icon, size: 16, color: const Color(0xFF169FC4)),
    label: Text(
      label,
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
    ),
    backgroundColor: const Color(0xFFEAFBFF),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
  );
}
