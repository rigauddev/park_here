import 'package:flutter/material.dart';

import 'tourism_services_page.dart';

/// Entrada única para reservas do parceiro turístico.
/// O calendário e o fluxo real permanecem em TourismServicesPage.
class TourismReservationsManagementPage extends StatelessWidget {
  final String? initialUnitId;

  const TourismReservationsManagementPage({super.key, this.initialUnitId});

  @override
  Widget build(BuildContext context) => TourismServicesPage(
    managementMode: true,
    salesMode: true,
    initialUnitId: initialUnitId,
  );
}
