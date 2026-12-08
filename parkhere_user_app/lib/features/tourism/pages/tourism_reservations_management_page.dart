import 'package:flutter/material.dart';

import 'tourism_services_page.dart';

/// Entry point used by the partner navigation for the tourism reservations
/// workspace. Keeping this route explicit prevents the public catalog and the
/// legacy generic calendar from being selected accidentally.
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
