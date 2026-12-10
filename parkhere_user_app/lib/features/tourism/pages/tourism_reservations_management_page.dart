import 'package:flutter/material.dart';
import 'tourism_operator_reservation_page.dart';

class TourismReservationsManagementPage extends StatelessWidget {
  final String? initialUnitId;
  const TourismReservationsManagementPage({super.key, this.initialUnitId});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff4f8fd),
      appBar: AppBar(title: const Text('Reservas de turismo')),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 850;
          return SingleChildScrollView(
            padding: EdgeInsets.all(narrow ? 14 : 26),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Turismo / Reservas',
                            style: TextStyle(color: Colors.blueGrey),
                          ),
                          Text(
                            'Reservas de passeios',
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Calendário, saídas e gestão de reservas da unidade turística.',
                          ),
                        ],
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => TourismOperatorReservationPage(
                            unitId: initialUnitId,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.add),
                      label: const Text('Criar nova reserva'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  children: const [
                    Chip(label: Text('Calendário')),
                    Chip(label: Text('Gestão de reservas')),
                  ],
                ),
                const SizedBox(height: 12),
                Flex(
                  direction: narrow ? Axis.vertical : Axis.horizontal,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _calendarCard()),
                    if (!narrow) const SizedBox(width: 16, height: 16),
                    Expanded(child: _summaryCard(context)),
                  ],
                ),
                const SizedBox(height: 16),
                _tableCard(),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _calendarCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Calendário de passeios',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 7,
            mainAxisExtent: 52,
            children: [
              for (int day = 1; day <= 31; day++)
                Container(
                  margin: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: day == DateTime.now().day
                        ? const Color(0xff132b61)
                        : const Color(0xffe9f8ee),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Center(
                    child: Text(
                      '$day',
                      style: TextStyle(
                        color: day == DateTime.now().day
                            ? Colors.white
                            : Colors.green.shade900,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            'Passeios na data selecionada',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const ListTile(
            leading: Icon(Icons.directions_boat),
            title: Text('Volta à Ilha · Lancha Luz do Mar'),
            subtitle: Text('08:00 · passageiros e pagamento'),
          ),
          const ListTile(
            leading: Icon(Icons.directions_car),
            title: Text('Passeio de 4x4 · Rota da Ilha'),
            subtitle: Text('09:30 · saída disponível'),
          ),
        ],
      ),
    ),
  );

  Widget _summaryCard(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Resumo do dia',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          const Text(
            '3 saídas',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w900,
              color: Colors.blue,
            ),
          ),
          const Divider(),
          const Text('Acompanhe passageiros, pagamento, transporte e status.'),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    TourismOperatorReservationPage(unitId: initialUnitId),
              ),
            ),
            child: const Text('Nova reserva'),
          ),
        ],
      ),
    ),
  );

  Widget _tableCard() => Card(
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columns: const [
          DataColumn(label: Text('Reserva')),
          DataColumn(label: Text('Passeio / transporte')),
          DataColumn(label: Text('Cliente')),
          DataColumn(label: Text('Data')),
          DataColumn(label: Text('Pagamento')),
          DataColumn(label: Text('')),
        ],
        rows: const [
          DataRow(
            cells: [
              DataCell(Text('RES-102984')),
              DataCell(Text('Volta à Ilha · Luz do Mar')),
              DataCell(Text('Mariana Alves')),
              DataCell(Text('15/03/2025')),
              DataCell(Text('Pago')),
              DataCell(Text('Ver detalhes')),
            ],
          ),
          DataRow(
            cells: [
              DataCell(Text('RES-102985')),
              DataCell(Text('Rota da Ilha · 4x4')),
              DataCell(Text('João Pereira')),
              DataCell(Text('15/03/2025')),
              DataCell(Text('Parcial')),
              DataCell(Text('Ver detalhes')),
            ],
          ),
        ],
      ),
    ),
  );
}
