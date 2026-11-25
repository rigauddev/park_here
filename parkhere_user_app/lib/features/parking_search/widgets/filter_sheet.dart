import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/parking_provider.dart';

class ParkingFilterSheet extends ConsumerWidget {
  const ParkingFilterSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedServiceTypeProvider);
    final radius = ref.watch(selectedRadiusKmProvider);
    final services = ref.watch(mapServicesProvider).asData?.value ?? const [];
    final rawTypes = <String>{
      for (final service in services) service.serviceType,
    };
    // Guia afiliado and agência de turismo belong to the same discovery
    // category for customers; the selected filter still returns both modules.
    final types = <String>{
      ...rawTypes.difference({'tour_guide', 'tourism_company'}),
      if (rawTypes.any(
        (type) => type == 'tour_guide' || type == 'tourism_company',
      ))
        'tourism',
    };

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            "Filtro de serviços",
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),

          ListTile(
            leading: const Icon(Icons.apps_outlined),
            title: const Text('Todos os serviços'),
            selected: selected == null,
            onTap: () {
              ref.read(selectedServiceTypeProvider.notifier).state = null;
              Navigator.pop(context);
            },
          ),
          for (final type in types)
            ListTile(
              leading: Icon(_iconFor(type)),
              title: Text(_labelFor(type)),
              selected: selected == type,
              onTap: () {
                ref.read(selectedServiceTypeProvider.notifier).state = type;
                Navigator.pop(context);
              },
            ),
          const Divider(),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Raio de busca',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              for (final value in [5.0, 10.0, 25.0, 50.0])
                ChoiceChip(
                  label: Text('${value.toInt()} km'),
                  selected: radius == value,
                  onSelected: (_) =>
                      ref.read(selectedRadiusKmProvider.notifier).state = value,
                ),
            ],
          ),
          const SizedBox(height: 8),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'O raio é aplicado quando a busca usa sua localização atual.',
            ),
          ),
        ],
      ),
    );
  }

  static String _labelFor(String type) => switch (type) {
    'parking' => 'Estacionamento',
    'vehicle_rental' => 'Locação de veículos',
    'sports_field' => 'Campos e quadras',
    'tour_guide' => 'Guia turístico',
    'tourism_company' => 'Agência de turismo',
    'tourism' => 'Turismo',
    'car_wash' => 'Lava-jato',
    _ => type,
  };

  static IconData _iconFor(String type) => switch (type) {
    'parking' => Icons.local_parking_outlined,
    'vehicle_rental' => Icons.directions_car_outlined,
    'sports_field' => Icons.sports_soccer_outlined,
    'tour_guide' => Icons.tour_outlined,
    'tourism_company' => Icons.explore_outlined,
    'tourism' => Icons.explore_outlined,
    'car_wash' => Icons.local_car_wash_outlined,
    _ => Icons.miscellaneous_services_outlined,
  };
}
