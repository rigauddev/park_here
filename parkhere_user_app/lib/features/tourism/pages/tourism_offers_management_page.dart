import 'package:flutter/material.dart';

import 'tourism_services_page.dart';

/// Gestão dos passeios publicados pela unidade turística.
/// O editor existente é a fonte de verdade para cadastro, edição, clonagem,
/// itinerário, frota, taxas e comissões; não duplicamos esse formulário.
class TourismOffersManagementPage extends StatelessWidget {
  final String? initialUnitId;

  const TourismOffersManagementPage({super.key, this.initialUnitId});

  @override
  Widget build(BuildContext context) =>
      TourismServicesPage(managementMode: true, initialUnitId: initialUnitId);
}
