import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:http/http.dart' as http;

import '../../../core/services/api_service.dart';
import '../../../core/services/location_service.dart';
import '../models/parking_model.dart';
import '../models/map_service_model.dart';
import 'search_provider.dart';

/// Provider global
final selectedParkingProvider = StateProvider<ParkingModel?>((ref) => null);
final selectedServiceTypeProvider = StateProvider<String?>((ref) => null);
final selectedRadiusKmProvider = StateProvider<double>((ref) => 10);

final mapServicesProvider = FutureProvider<List<MapServiceModel>>((ref) async {
  final city = ref.watch(selectedCityProvider);
  final type = ref.watch(selectedServiceTypeProvider);
  final query = <String, String>{
    if (city.trim().isNotEmpty) 'city': city.trim(),
    if (type != null && type.isNotEmpty) 'service_type': type,
  };
  if (city.trim().isEmpty) {
    try {
      final position = await LocationService().getCurrentLocation();
      query['latitude'] = position.latitude.toString();
      query['longitude'] = position.longitude.toString();
      query['radius_km'] = ref.read(selectedRadiusKmProvider).toString();
    } catch (_) {
      // The user can still search by city if location permission is denied.
    }
  }
  final suffix = query.isEmpty
      ? ''
      : '?${query.entries.map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}').join('&')}';
  try {
    final payload = await ref
        .read(apiServiceProvider)
        .getMap('/parkings/services/map$suffix');
    final rows = payload['services'] as List<dynamic>? ?? const [];
    return rows
        .whereType<Map<String, dynamic>>()
        .map(MapServiceModel.fromJson)
        .toList();
  } catch (_) {
    return const <MapServiceModel>[];
  }
});

/// Provider do serviço central
final apiServiceProvider = Provider<ApiService>((ref) {
  return ApiService();
});

/// AsyncNotifier (lista de estacionamentos)
final parkingProvider =
    AsyncNotifierProvider<ParkingNotifier, List<ParkingModel>>(
      ParkingNotifier.new,
    );

class ParkingNotifier extends AsyncNotifier<List<ParkingModel>> {
  @override
  Future<List<ParkingModel>> build() async {
    return fetchParkings();
  }

  Future<List<ParkingModel>> fetchParkings({String? city}) async {
    final api = ref.read(apiServiceProvider);
    final normalizedCity = city?.trim();
    final endpoint = normalizedCity != null && normalizedCity.length >= 2
        ? "/parkings?city=${Uri.encodeQueryComponent(normalizedCity)}"
        : "/parkings";

    try {
      final data = await api.get(endpoint);
      return data
          .map((item) => ParkingModel.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      if (normalizedCity != null && normalizedCity.isNotEmpty) {
        return const <ParkingModel>[];
      }
      // Sem API, nao exibimos vagas inventadas.
      return const <ParkingModel>[];
    }
    /* return [
      ParkingModel(
        id: "1",
        name: "Estacionamento Central",
        city: "Valenca",
        lat: -13.3703,
        lng: -39.0731,
        rating: 4.9,
        availableSpots: 12,
        hasCoveredArea: true,
        hasVipSpots: true,

        pricing: ParkingPricing(
          firstHourPrice: 10,
          additionalHourPrice: 5,
          dailyPrice: 40,
          monthlyPrice: 300,
        ),

        hasCarWash: true,
        hasTourGuide: true,
        hasTransportService: false,

        carWashPrice: 30,
        tourGuidePrice: 50,
        transportPrice: 0,
      ),

      ParkingModel(
        id: "2",
        name: "Estacionamento VIP",
        city: "Valenca",
        lat: -13.3668,
        lng: -39.0705,
        rating: 4.6,
        availableSpots: 5,

        pricing: ParkingPricing(
          firstHourPrice: 20,
          additionalHourPrice: 10,
          dailyPrice: 80,
          monthlyPrice: 600,
        ),

        hasCoveredArea: true,
        hasVipSpots: true,
        hasCarWash: true,
        hasTourGuide: true,
        hasTransportService: true,
        carWashPrice: 50,
        tourGuidePrice: 100,
        transportPrice: 50,
      ),
    ]; */

    // Quando backend estiver pronto:
    /*
    final data = await api.get("/parkings");

    return data.map((e) => ParkingModel.fromJson(e)).toList();
    */
  }

  Future<void> searchByCity(String query) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() => fetchParkings(city: query));
  }
}

final citySuggestionsProvider = FutureProvider.family<List<String>, String>((
  ref,
  query,
) async {
  final value = query.trim();
  final endpoint = value.isEmpty
      ? '/parkings/cities'
      : '/parkings/cities?q=${Uri.encodeQueryComponent(value)}';
  final data = await ref.read(apiServiceProvider).getMap(endpoint);
  final cities = data['cities'] as List<dynamic>? ?? const <dynamic>[];
  final local = cities
      .map((item) => item.toString())
      .where((item) => item.isNotEmpty)
      .toList();
  if (local.isNotEmpty || value.length < 2) return local;

  try {
    final response = await http
        .get(
          Uri.parse(
            'https://servicodados.ibge.gov.br/api/v1/localidades/municipios',
          ),
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode == 200) {
      final normalized = _normalizeCity(value);
      final payload = jsonDecode(response.body) as List<dynamic>;
      return payload
          .whereType<Map<String, dynamic>>()
          .map((item) => item['nome']?.toString() ?? '')
          .where((name) => _normalizeCity(name).contains(normalized))
          .take(100)
          .toList();
    }
  } catch (_) {
    // Mantém a lista local quando o catálogo público estiver indisponível.
  }
  return local;
});

String _normalizeCity(String value) => value
    .toLowerCase()
    .replaceAll(RegExp('[áàâãä]'), 'a')
    .replaceAll(RegExp('[éêë]'), 'e')
    .replaceAll(RegExp('[íìîï]'), 'i')
    .replaceAll(RegExp('[óòôõö]'), 'o')
    .replaceAll(RegExp('[úùûü]'), 'u')
    .replaceAll('ç', 'c');
