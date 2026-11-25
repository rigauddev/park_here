part of 'tourism_services_page.dart';

class _PassengerSale extends StatefulWidget {
  const _PassengerSale({
    super.key,
    required this.available,
    required this.submit,
  });
  final int available;
  final Future<void> Function(List<Map<String, String>>, String, String) submit;
  @override
  State<_PassengerSale> createState() => _PassengerSaleState();
}

class _PassengerSaleState extends State<_PassengerSale> {
  final form = GlobalKey<FormState>();
  final passengers = [<String, String>{}];
  String affiliate = '';
  bool busy = false;
  Future<void> send(String action) async {
    if (busy || !form.currentState!.validate()) return;
    form.currentState!.save();
    setState(() => busy = true);
    try {
      await widget.submit(passengers, affiliate, action);
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Form(
    key: form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(child: Text('Número de participantes')),
            IconButton(
              onPressed: busy || passengers.length <= 1
                  ? null
                  : () => setState(passengers.removeLast),
              icon: const Icon(Icons.remove),
            ),
            Text('${passengers.length}'),
            IconButton(
              onPressed: busy || passengers.length >= widget.available
                  ? null
                  : () => setState(() => passengers.add({})),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        for (final (index, p) in passengers.indexed) ...[
          Text(
            'Passageiro ${index + 1}',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (field, label, width) in [
                  ('name', 'Nome completo', 195.0),
                  ('birth_date', 'Nascimento (dd/mm/aaaa)', 165.0),
                  ('cpf', 'CPF', 135.0),
                  (
                    'phone',
                    index == 0 ? 'Contato do titular *' : 'Contato (opcional)',
                    165.0,
                  ),
                ])
                  SizedBox(
                    width: width,
                    child: TextFormField(
                      enabled: !busy,
                      decoration: InputDecoration(labelText: label),
                      onSaved: (v) => p[field] = v!.trim(),
                      validator: (v) {
                        final text = v?.trim() ?? '';
                        if (text.isEmpty && field != 'phone')
                          return 'Obrigatório';
                        if (field == 'phone' && index == 0 && text.isEmpty) {
                          return 'Contato obrigatório';
                        }
                        if (field == 'cpf' &&
                            text.replaceAll(RegExp(r'\D'), '').length != 11)
                          return 'Informe 11 dígitos';
                        if (field == 'birth_date' &&
                            !RegExp(r'^\d{2}/\d{2}/\d{4}$').hasMatch(text))
                          return 'Use dd/mm/aaaa';
                        return null;
                      },
                    ),
                  ),
              ],
            ),
          ),
        ],
        TextFormField(
          enabled: !busy,
          decoration: const InputDecoration(
            labelText: 'Código do afiliado (opcional)',
          ),
          onSaved: (v) => affiliate = v!.trim().toUpperCase(),
        ),
        const SizedBox(height: 12),
        if (busy) const LinearProgressIndicator(),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (action, label, icon) in [
              ('pix', 'Gerar QR Code PIX', Icons.qr_code),
              ('card', 'Gerar link de pagamento', Icons.link),
              ('agent', 'Pré-reserva', Icons.schedule),
              ('pay', 'Reserva', Icons.event_available),
            ])
              OutlinedButton.icon(
                onPressed: busy || passengers.length > widget.available
                    ? null
                    : () => send(action),
                icon: Icon(icon),
                label: Text(label),
              ),
          ],
        ),
      ],
    ),
  );
}

class _TourSalesReport extends StatefulWidget {
  const _TourSalesReport(this.token, this.manager);
  final String token;
  final bool manager;
  @override
  State<_TourSalesReport> createState() => _TourSalesReportState();
}

class _TourSalesReportState extends State<_TourSalesReport> {
  late var future = ApiService().getAuthorized('/tourism/sales', widget.token);
  String offer = '', seller = '';
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.hasError)
        return Center(
          child: TextButton(
            onPressed: () => setState(
              () => future = ApiService().getAuthorized(
                '/tourism/sales',
                widget.token,
              ),
            ),
            child: Text('Tentar novamente · ${snapshot.error}'),
          ),
        );
      if (!snapshot.hasData)
        return const Center(child: CircularProgressIndicator());
      final rows = snapshot.data!
          .whereType<Map>()
          .where(
            (r) =>
                '${r['offer']}'.toLowerCase().contains(offer) &&
                '${r['seller']}'.toLowerCase().contains(seller),
          )
          .toList();
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            decoration: const InputDecoration(labelText: 'Filtrar por passeio'),
            onChanged: (v) => setState(() => offer = v.toLowerCase()),
          ),
          if (widget.manager)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextField(
                decoration: const InputDecoration(
                  labelText: 'Filtrar por operador',
                ),
                onChanged: (v) => setState(() => seller = v.toLowerCase()),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              '${rows.length} reservas · ${rows.fold<int>(0, (n, r) => n + (r['passengers'] as int))} passageiros',
            ),
          ),
          for (final r in rows)
            ListTile(
              title: Text('${r['offer']} · ${r['number'] ?? ''}'),
              subtitle: Text(
                '${r['date']} · ${r['seller'] ?? 'Sem vendedor registrado'}',
              ),
              trailing: Text('R\$ ${(r['amount'] as num).toStringAsFixed(2)}'),
            ),
        ],
      );
    },
  );
}
