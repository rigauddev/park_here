part of 'tourism_services_page.dart';

class _PassengerSale extends StatefulWidget {
  const _PassengerSale({
    super.key,
    required this.available,
    required this.submit,
    this.lookupCustomer,
  });
  final int available;
  final Future<void> Function(List<Map<String, String>>, String, String) submit;
  final Future<Map<String, String>?> Function(String cpf)? lookupCustomer;
  @override
  State<_PassengerSale> createState() => _PassengerSaleState();
}

class _PassengerSaleState extends State<_PassengerSale> {
  final form = GlobalKey<FormState>();
  final passengers = [<String, String>{}];
  String affiliate = '';
  String bookingMode = 'reservation';
  bool busy = false;
  final controllers = <String, TextEditingController>{};

  TextEditingController _controller(int index, String field, String value) {
    final key = '$index:$field';
    return controllers.putIfAbsent(key, () {
      final controller = TextEditingController(text: value);
      controller.addListener(() {
        if (index < passengers.length) {
          passengers[index][field] = controller.text.trim();
        }
      });
      return controller;
    });
  }

  Future<void> _lookup(int index) async {
    final cpf = passengers[index]['cpf'] ?? '';
    if (widget.lookupCustomer == null) return;
    final digits = cpf.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 11 || !_isValidCpf(digits)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Informe um CPF válido para buscar.')),
        );
      }
      return;
    }
    setState(() => busy = true);
    try {
      final customer = await widget.lookupCustomer!(digits);
      if (!mounted) return;
      if (customer == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Cliente não encontrado. Preencha os dados para cadastrá-lo ao concluir.',
            ),
          ),
        );
        return;
      }
      for (final field in ['name', 'birth_date', 'phone', 'email']) {
        final value = customer[field] ?? '';
        passengers[index][field] = value;
        _controller(index, field, value).value = TextEditingValue(
          text: value,
          selection: TextSelection.collapsed(offset: value.length),
        );
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Cliente encontrado: ${customer['name'] ?? ''}'),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível consultar o CPF: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _pickBirthDate(int index) async {
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      initialDate: DateTime(1990),
      helpText: 'Selecione a data de nascimento',
    );
    if (picked == null || !mounted) return;
    final value =
        '${picked.day.toString().padLeft(2, '0')}/${picked.month.toString().padLeft(2, '0')}/${picked.year}';
    final controller = _controller(index, 'birth_date', value);
    controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    setState(() => passengers[index]['birth_date'] = value);
  }

  @override
  void dispose() {
    for (final controller in controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> send(String action) async {
    if (busy || !form.currentState!.validate()) return;
    final cpfs = <String>{};
    for (final passenger in passengers) {
      final cpf = (passenger['cpf'] ?? '').replaceAll(RegExp(r'\D'), '');
      if (cpf.isNotEmpty && !cpfs.add(cpf)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'O mesmo CPF só pode aparecer uma vez nesta reserva.',
            ),
          ),
        );
        return;
      }
    }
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
        const Text(
          'Informe o CPF primeiro para localizar um cliente já cadastrado. Se não houver cadastro, preencha os dados para o pré-cadastro.',
        ),
        const SizedBox(height: 8),
        if (passengers.length > 1)
          Row(
            children: [
              const Expanded(child: Text('Número de participantes')),
              IconButton(
                onPressed: busy ? null : () => setState(passengers.removeLast),
                icon: const Icon(Icons.remove),
                tooltip: 'Remover passageiro',
              ),
              Text('${passengers.length}'),
            ],
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: busy || passengers.length >= widget.available
                ? null
                : () => setState(() => passengers.add({})),
            icon: const Icon(Icons.person_add_alt_1_outlined),
            label: Text(
              passengers.length == 1
                  ? 'Adicionar passageiro'
                  : 'Adicionar outro passageiro',
            ),
          ),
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
                  ('cpf', 'CPF *', 155.0),
                  ('name', 'Nome completo *', 195.0),
                  ('birth_date', 'Nascimento (dd/mm/aaaa) *', 165.0),
                  (
                    'phone',
                    index == 0 ? 'Contato do titular *' : 'Contato (opcional)',
                    165.0,
                  ),
                  ('email', 'E-mail (opcional)', 220.0),
                ])
                  SizedBox(
                    width: width,
                    child: field == 'phone'
                        ? CountryPhoneField(
                            enabled: !busy,
                            controller: _controller(
                              index,
                              field,
                              p[field] ?? '',
                            ),
                            labelText: label,
                            required: index == 0,
                            onChanged: (value) => p[field] = value.trim(),
                            validator: (v) {
                              final text = v?.trim() ?? '';
                              if (index == 0 && text.isEmpty) {
                                return 'Contato obrigatório';
                              }
                              if (text.isNotEmpty) {
                                final digits = text.replaceAll(
                                  RegExp(r'\D'),
                                  '',
                                );
                                if (digits.length < 10 || digits.length > 13) {
                                  return 'Telefone inválido';
                                }
                              }
                              return null;
                            },
                          )
                        : TextFormField(
                            enabled: !busy,
                            controller: _controller(
                              index,
                              field,
                              p[field] ?? '',
                            ),
                            decoration: InputDecoration(
                              labelText: label,
                              suffixIcon:
                                  field == 'cpf' &&
                                      widget.lookupCustomer != null
                                  ? IconButton(
                                      tooltip: 'Buscar cliente pelo CPF',
                                      onPressed: busy
                                          ? null
                                          : () => _lookup(index),
                                      icon: const Icon(Icons.search),
                                    )
                                  : null,
                            ),
                            readOnly: field == 'birth_date',
                            onTap: field == 'birth_date'
                                ? () => _pickBirthDate(index)
                                : null,
                            onSaved: (v) => p[field] = v!.trim(),
                            validator: (v) {
                              final text = v?.trim() ?? '';
                              if (text.isEmpty &&
                                  field != 'phone' &&
                                  field != 'email')
                                return 'Obrigatório';
                              if (field == 'phone' &&
                                  index == 0 &&
                                  text.isEmpty) {
                                return 'Contato obrigatório';
                              }
                              if (field == 'name' &&
                                  (!RegExp(
                                        r"^[A-Za-zÀ-ÖØ-öø-ÿ' -]{3,160}$",
                                      ).hasMatch(text) ||
                                      text.split(RegExp(r'\s+')).length < 2)) {
                                return 'Informe o nome completo';
                              }
                              if (field == 'cpf' && !_isValidCpf(text)) {
                                return 'CPF inválido';
                              }
                              if (field == 'birth_date' &&
                                  !RegExp(
                                    r'^\d{2}/\d{2}/\d{4}$',
                                  ).hasMatch(text))
                                return 'Use dd/mm/aaaa';
                              if (field == 'phone' && text.isNotEmpty) {
                                final digits = text.replaceAll(
                                  RegExp(r'\D'),
                                  '',
                                );
                                if (digits.length < 10 || digits.length > 13)
                                  return 'Telefone inválido';
                              }
                              if (field == 'email' &&
                                  text.isNotEmpty &&
                                  !RegExp(
                                    r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                                  ).hasMatch(text)) {
                                return 'E-mail inválido';
                              }
                              return null;
                            },
                          ),
                  ),
              ],
            ),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Solicitar colete salva-vidas no embarque'),
            value: p['life_vest_requested'] == 'true',
            onChanged: busy
                ? null
                : (value) => setState(
                    () => p['life_vest_requested'] = '${value ?? false}',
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
        const SizedBox(height: 8),
        const Text('Tipo de atendimento'),
        const Text(
          'Pré-reserva: nenhum valor pago e vaga ainda não garantida. Reserva: taxa configurada ou valor total pago.',
        ),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'reservation', label: Text('Reserva')),
            ButtonSegment(value: 'pre_reservation', label: Text('Pré-reserva')),
          ],
          selected: {bookingMode},
          onSelectionChanged: busy
              ? null
              : (selection) => setState(() => bookingMode = selection.first),
        ),
        const SizedBox(height: 12),
        if (busy) const LinearProgressIndicator(),
        FilledButton.icon(
          onPressed: busy || passengers.length > widget.available
              ? null
              : () => send(bookingMode),
          icon: const Icon(Icons.event_available),
          label: Text(
            bookingMode == 'reservation'
                ? 'Criar reserva'
                : 'Criar pré-reserva',
          ),
        ),
      ],
    ),
  );
}

bool _isValidCpf(String value) {
  final digits = value.replaceAll(RegExp(r'\D'), '');
  if (digits.length != 11 || RegExp(r'^(\d)\1{10}$').hasMatch(digits))
    return false;
  for (final length in [9, 10]) {
    var sum = 0;
    for (var index = 0; index < length; index++) {
      sum += int.parse(digits[index]) * (length + 1 - index);
    }
    var check = (sum * 10) % 11;
    if (check == 10) check = 0;
    if (check != int.parse(digits[length])) return false;
  }
  return true;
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
