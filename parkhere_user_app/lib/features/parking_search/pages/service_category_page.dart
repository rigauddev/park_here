import 'package:flutter/material.dart';
import '../models/map_service_model.dart';
import '../../rental/pages/rental_company_page.dart';
import '../../sports/pages/sports_field_booking_page.dart';
import '../../tourism/pages/tourism_services_page.dart';
import '../../car_wash/car_wash_services_page.dart';
import 'guide_partner_page.dart';
import 'home_map_page.dart';
import '../../../core/services/api_service.dart';

/// Public category listing. It deliberately shows only units belonging to the
/// selected context and opens the chosen module directly (no second picker).
class ServiceCategoryPage extends StatefulWidget {
  final String category;
  const ServiceCategoryPage({super.key, required this.category});
  @override
  State<ServiceCategoryPage> createState() => _ServiceCategoryPageState();
}

class _ServiceCategoryPageState extends State<ServiceCategoryPage> {
  bool loading = true;
  List<MapServiceModel> services = const [];
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final payload = await ApiService().getMap('/parkings/services/map');
      final rows = (payload['services'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(MapServiceModel.fromJson)
          .where(_belongs)
          .toList();
      if (mounted)
        setState(() {
          services = rows;
          loading = false;
        });
    } catch (_) {
      if (mounted) setState(() => loading = false);
    }
  }

  bool _belongs(MapServiceModel s) => switch (widget.category) {
    'Mobilidade' => {
      'parking',
      'vehicle_rental',
      'car_wash',
    }.contains(s.serviceType),
    'Turismo' => {
      'tourism_company',
      'tourism',
      'tour_guide',
    }.contains(s.serviceType),
    'Esportes' => s.serviceType == 'sports_field',
    _ => true,
  };
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.category)),
    body: loading
        ? const Center(child: CircularProgressIndicator())
        : services.isEmpty
        ? Center(
            child: Text(
              'Nenhum serviço de ${widget.category.toLowerCase()} encontrado.',
            ),
          )
        : ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: services.length,
            itemBuilder: (_, i) => _card(context, services[i]),
          ),
  );
  Widget _card(BuildContext context, MapServiceModel s) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: ListTile(
      leading: CircleAvatar(child: Icon(_icon(s.serviceType))),
      title: Text(s.name),
      subtitle: Text(
        '${_label(s.serviceType)} · ${s.city}\n${s.isOpen ? 'Aberto agora' : 'Fechado'}',
      ),
      isThreeLine: true,
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _open(context, s),
    ),
  );
  IconData _icon(String t) => switch (t) {
    'vehicle_rental' => Icons.directions_car,
    'sports_field' => Icons.sports_soccer,
    'tourism_company' || 'tourism' || 'tour_guide' => Icons.tour,
    'car_wash' => Icons.local_car_wash,
    _ => Icons.local_parking,
  };
  String _label(String t) => switch (t) {
    'vehicle_rental' => 'Locação de veículos',
    'sports_field' => 'Campos e quadras',
    'tourism_company' || 'tourism' => 'Agência de turismo',
    'tour_guide' => 'Guia turístico',
    'car_wash' => 'Lava-jato',
    _ => 'Estacionamento',
  };
  void _open(BuildContext context, MapServiceModel s) {
    final Widget? page = switch (s.serviceType) {
      'parking' => HomeMapPage(initialParkingId: s.id),
      'vehicle_rental' => RentalCompanyPage(
        company: {'id': s.id, 'name': s.name, 'address': s.city},
      ),
      'sports_field' => SportsFieldBookingPage(unitId: s.id, unitName: s.name),
      'tourism_company' ||
      'tourism' => TourismServicesPage(initialUnitId: s.id),
      'tour_guide' => GuidePartnerPage(service: s),
      'car_wash' => CarWashServicesPage(initialUnitId: s.id),
      _ => null,
    };
    if (page != null)
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }
}
