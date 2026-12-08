import 'package:flutter/material.dart';

import 'tourism_services_page.dart';

/// Management entry point for creating, editing and publishing tourism offers.
class TourismOffersManagementPage extends StatelessWidget {
  final String? initialUnitId;

  const TourismOffersManagementPage({super.key, this.initialUnitId});

  @override
  Widget build(BuildContext context) =>
      TourismServicesPage(managementMode: true, initialUnitId: initialUnitId);
}
