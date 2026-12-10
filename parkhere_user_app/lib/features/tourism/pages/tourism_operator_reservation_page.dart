import 'package:flutter/material.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';

class TourismOperatorReservationPage extends StatefulWidget {
  final String? unitId;
  const TourismOperatorReservationPage({super.key, this.unitId});
  @override
  State<TourismOperatorReservationPage> createState() =>
      _TourismOperatorReservationPageState();
}

class _TourismOperatorReservationPageState
    extends State<TourismOperatorReservationPage> {
  final api = ApiService();
  final cpf = TextEditingController();
  final name = TextEditingController();
  final email = TextEditingController();
  String? token, offerId;
  List<Map<String, dynamic>> offers = [];
  DateTime date = DateTime.now();
  String payment = 'pix';
  bool saving = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    token = (await LocalStorageService().getTokens())['access'];
    if (widget.unitId != null)
      offers = (await api.getAuthorized(
        '/tourism/units/${widget.unitId}/offers',
        token!,
      )).cast<Map<String, dynamic>>();
    if (mounted) setState(() {});
  }

  Future<void> _save() async {
    if (token == null || offerId == null || name.text.trim().isEmpty) return;
    setState(() => saving = true);
    try {
      await api.postAuthorized('/tourism/reservations', {
        'offer_id': offerId,
        'scheduled_date': date.toIso8601String(),
        'party_size': 1,
        'booking_mode': 'reservation',
        'payment_method': payment,
        'passengers': [
          {
            'name': name.text.trim(),
            'cpf': cpf.text.trim(),
            'email': email.text.trim(),
          },
        ],
      }, token!);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Reserva criada com sucesso')),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível criar a reserva: $e')),
        );
    }
    if (mounted) setState(() => saving = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff4f8fd),
      appBar: AppBar(title: const Text('Nova reserva assistida')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Wrap(
                  spacing: 18,
                  children: [
                    Text('✓ 1. Período'),
                    Text('2. Passeio e transporte'),
                    Text('3. Passageiros'),
                    Text('4. Pagamento'),
                    Text('5. Resumo'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, c) => Flex(
                direction: c.maxWidth < 800 ? Axis.vertical : Axis.horizontal,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _periodCard()),
                  const SizedBox(width: 16, height: 16),
                  Expanded(child: _passengerCard()),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _periodCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '1. Período do passeio',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          ListTile(
            leading: const Icon(Icons.calendar_month),
            title: Text('Data selecionada'),
            subtitle: Text('Escolha a data da saída'),
            trailing: TextButton(
              onPressed: () async {
                final d = await showDatePicker(
                  context: context,
                  firstDate: DateTime.now(),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                  initialDate: date,
                );
                if (d != null) setState(() => date = d);
              },
              child: const Text('Alterar'),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            '2. Passeio e transporte',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          DropdownButtonFormField<String>(
            value: offerId,
            decoration: const InputDecoration(
              labelText: 'Passeio',
              border: OutlineInputBorder(),
            ),
            items: offers
                .map(
                  (o) => DropdownMenuItem(
                    value: o['id']?.toString(),
                    child: Text(o['name']?.toString() ?? 'Passeio'),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => offerId = v),
          ),
        ],
      ),
    ),
  );
  Widget _passengerCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '3. Passageiros e cadastro',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          TextField(
            controller: cpf,
            decoration: const InputDecoration(
              labelText: 'CPF do passageiro',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: name,
            decoration: const InputDecoration(
              labelText: 'Nome completo',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: email,
            decoration: const InputDecoration(
              labelText: 'E-mail',
              border: OutlineInputBorder(),
            ),
          ),
          const Divider(),
          const Text(
            '4. Pagamento',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          DropdownButtonFormField<String>(
            value: payment,
            decoration: const InputDecoration(
              labelText: 'Forma de pagamento',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: 'pix', child: Text('PIX')),
              DropdownMenuItem(
                value: 'credit_card',
                child: Text('Cartão de crédito'),
              ),
              DropdownMenuItem(value: 'in_person', child: Text('Presencial')),
            ],
            onChanged: (v) => setState(() => payment = v ?? 'pix'),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: saving ? null : _save,
              icon: const Icon(Icons.check),
              label: Text(saving ? 'Salvando...' : 'Confirmar reserva'),
            ),
          ),
        ],
      ),
    ),
  );
}
