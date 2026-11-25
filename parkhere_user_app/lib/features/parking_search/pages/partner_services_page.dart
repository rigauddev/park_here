import 'package:flutter/material.dart';

import '../../rental/pages/rental_company_page.dart';
import '../../sports/pages/sports_field_booking_page.dart';
import '../../tourism/pages/tourism_services_page.dart';
import '../../car_wash/car_wash_services_page.dart';
import 'guide_partner_page.dart';
import '../models/map_service_model.dart';
import '../models/parking_model.dart';

/// Página pública do parceiro. O mapa mostra apenas um resumo; esta tela é o
/// ponto único para descobrir os serviços oferecidos pela unidade.
class PartnerServicesPage extends StatelessWidget {
  final MapServiceModel service;
  final ParkingModel? parking;
  final VoidCallback? onOpenParking;
  final List<MapServiceModel> partnerServices;

  const PartnerServicesPage({
    super.key,
    required this.service,
    this.parking,
    this.onOpenParking,
    this.partnerServices = const [],
  });

  String get _typeLabel {
    switch (service.serviceType) {
      case 'vehicle_rental':
        return 'Locação de veículos';
      case 'sports_field':
        return 'Campos e quadras';
      case 'tour_guide':
        return 'Guia turístico';
      case 'tourism_company':
        return 'Agência de turismo';
      case 'car_wash':
        return 'Lava-jato';
      default:
        return 'Estacionamento';
    }
  }

  IconData get _typeIcon {
    switch (service.serviceType) {
      case 'vehicle_rental':
        return Icons.directions_car_filled_rounded;
      case 'sports_field':
        return Icons.sports_soccer_rounded;
      case 'tour_guide':
        return Icons.tour_rounded;
      case 'tourism_company':
        return Icons.explore_rounded;
      case 'car_wash':
        return Icons.local_car_wash_rounded;
      default:
        return Icons.local_parking_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Serviços do parceiro')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Card(
            clipBehavior: Clip.antiAlias,
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF102657), Color(0xFF169FC4)],
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: Colors.white24,
                    child: Icon(_typeIcon, color: Colors.white, size: 30),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          service.name,
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$_typeLabel · ${service.city}',
                          style: const TextStyle(color: Colors.white70),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 10,
                          runSpacing: 4,
                          children: [
                            if (service.establishedYear != null)
                              _InfoChip('Desde ${service.establishedYear}'),
                            _InfoChip(
                              service.rating > 0
                                  ? '★ ${service.rating.toStringAsFixed(1)}'
                                  : 'Sem avaliações',
                            ),
                            _InfoChip(
                              service.isOpen ? 'Aberto agora' : 'Fechado',
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _description,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text('Serviços disponíveis', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          ...((partnerServices.isEmpty ? [service] : partnerServices).map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _serviceCard(context, item),
            ),
          )),
        ],
      ),
    );
  }

  String get _description {
    switch (service.serviceType) {
      case 'vehicle_rental':
        return 'Escolha o período e consulte veículos disponíveis para sua locação.';
      case 'sports_field':
        return 'Consulte campos, quadras, horários e valores por hora.';
      case 'tour_guide':
        return 'Conheça os serviços e experiências oferecidos por este guia.';
      case 'tourism_company':
        return 'Escolha passeios, datas e envie a pré-reserva ao parceiro.';
      default:
        return 'Consulte vagas, tarifas e serviços adicionais deste estacionamento.';
    }
  }

  Widget _serviceCard(BuildContext context, MapServiceModel item) {
    final actionLabel = item.serviceType == 'parking'
        ? 'Ver vagas e tarifas'
        : item.serviceType == 'vehicle_rental'
        ? 'Ver veículos disponíveis'
        : item.serviceType == 'sports_field'
        ? 'Ver campos e quadras'
        : item.serviceType == 'tourism_company'
        ? 'Ver passeios e experiências'
        : item.serviceType == 'car_wash'
        ? 'Ver lavagens'
        : 'Ver opções';
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: Icon(
          _iconFor(item.serviceType),
          color: const Color(0xFF169FC4),
        ),
        title: Text(
          _labelFor(item.serviceType),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(item.isOpen ? 'Disponível agora' : 'Consulte horários'),
        trailing: FilledButton(
          onPressed: () => _openService(context, item),
          child: Text(actionLabel),
        ),
      ),
    );
  }

  void _openService(BuildContext context, MapServiceModel item) {
    if (item.serviceType == 'parking') {
      Navigator.pop(context);
      onOpenParking?.call();
      return;
    }
    final page = item.serviceType == 'vehicle_rental'
        ? RentalCompanyPage(
            company: {'id': item.id, 'name': item.name, 'address': item.city},
          )
        : item.serviceType == 'sports_field'
        ? SportsFieldBookingPage(unitId: item.id, unitName: item.name)
        : item.serviceType == 'tourism_company'
        ? TourismServicesPage(initialUnitId: item.id)
        : item.serviceType == 'car_wash'
        ? CarWashServicesPage(initialUnitId: item.id)
        : item.serviceType == 'tour_guide'
        ? GuidePartnerPage(service: item)
        : null;
    if (page != null) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    }
  }

  String _labelFor(String type) => switch (type) {
    'vehicle_rental' => 'Locação de veículos',
    'sports_field' => 'Campos e quadras',
    'tour_guide' => 'Guia turístico',
    'tourism_company' => 'Agência de turismo',
    'car_wash' => 'Lava-jato',
    _ => 'Estacionamento',
  };

  IconData _iconFor(String type) => switch (type) {
    'vehicle_rental' => Icons.directions_car_filled_rounded,
    'sports_field' => Icons.sports_soccer_rounded,
    'tour_guide' => Icons.tour_rounded,
    'tourism_company' => Icons.explore_rounded,
    'car_wash' => Icons.local_car_wash_rounded,
    _ => Icons.local_parking_rounded,
  };
}

class _InfoChip extends StatelessWidget {
  final String label;
  const _InfoChip(this.label);

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: Colors.white24,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      label,
      style: const TextStyle(color: Colors.white, fontSize: 12),
    ),
  );
}
