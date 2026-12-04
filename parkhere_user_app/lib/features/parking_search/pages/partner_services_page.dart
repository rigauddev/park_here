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
    final imageUrl = _imageFor(item.serviceType);
    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 132,
            child: Image.network(
              imageUrl,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Container(
                color: const Color(0xFFE8F2FA),
                alignment: Alignment.center,
                child: Icon(
                  _iconFor(item.serviceType),
                  size: 48,
                  color: const Color(0xFF169FC4),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      _iconFor(item.serviceType),
                      size: 18,
                      color: const Color(0xFF169FC4),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _labelFor(item.serviceType),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    Text(
                      item.isOpen ? 'Aberto' : 'Fechado',
                      style: TextStyle(
                        fontSize: 12,
                        color: item.isOpen
                            ? Colors.green.shade700
                            : Colors.grey.shade700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  _descriptionFor(item),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _showServiceDetails(context, item),
                        child: const Text('Saiba mais'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => _openService(context, item),
                        child: Text(actionLabel),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _descriptionFor(MapServiceModel item) {
    if (item.description?.trim().isNotEmpty == true) return item.description!;
    return switch (item.serviceType) {
      'vehicle_rental' =>
        'Veículos revisados, tarifas claras e retirada conforme o horário escolhido.',
      'sports_field' =>
        'Campos e quadras com agenda, valores e disponibilidade em tempo real.',
      'tourism_company' =>
        'Passeios e experiências com datas disponíveis e informações de embarque.',
      'tour_guide' =>
        'Experiências guiadas, roteiros locais e atendimento personalizado.',
      'car_wash' =>
        'Lavagem e cuidados para o seu veículo, com horário agendado.',
      _ => 'Serviços, horários e condições disponíveis para sua reserva.',
    };
  }

  String _imageFor(String type) => switch (type) {
    'vehicle_rental' =>
      'https://images.unsplash.com/photo-1492144534655-ae79c964c9d7?w=900',
    'sports_field' =>
      'https://images.unsplash.com/photo-1459865264687-595d652de67e?w=900',
    'tourism_company' || 'tour_guide' =>
      'https://images.unsplash.com/photo-1507525428034-b723cf961d3e?w=900',
    'car_wash' =>
      'https://images.unsplash.com/photo-1607860108855-64acf2078ed9?w=900',
    _ => 'https://images.unsplash.com/photo-1506521781263-d8422e82f27a?w=900',
  };

  void _showServiceDetails(BuildContext context, MapServiceModel item) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.name,
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(_descriptionFor(item)),
            const SizedBox(height: 12),
            Text(
              'Condições e horários',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            Text(
              item.operatingHours?.trim().isNotEmpty == true
                  ? item.operatingHours!
                  : 'Consulte a disponibilidade ao iniciar a reserva.',
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  Navigator.pop(context);
                  _openService(context, item);
                },
                child: Text(actionLabelFor(item)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String actionLabelFor(MapServiceModel item) =>
      item.serviceType == 'vehicle_rental'
      ? 'Ver veículos disponíveis'
      : 'Ver serviços';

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
