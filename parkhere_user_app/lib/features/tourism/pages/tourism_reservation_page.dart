import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';
import '../../../core/widgets/form_input_formatters.dart';

class TourismReservationPage extends StatefulWidget {
  final Map<String, dynamic> offer;
  final Map<String, dynamic> unit;
  const TourismReservationPage({
    super.key,
    required this.offer,
    required this.unit,
  });
  @override
  State<TourismReservationPage> createState() => _TourismReservationPageState();
}

class _TourismReservationPageState extends State<TourismReservationPage> {
  final api = ApiService();
  final passengers = <List<TextEditingController>>[
    [
      TextEditingController(),
      TextEditingController(),
      TextEditingController(),
      TextEditingController(),
      TextEditingController(),
    ],
  ];
  DateTime? date;
  List<Map<String, dynamic>> departures = [];
  String? departureId;
  int peopleCount = 1;
  // A regular customer flow starts with a paid reservation. The agent mode
  // is an explicit private-tour request and is the only customer path that
  // creates a pre-reservation.
  String mode = 'pay';
  String paymentMethod = 'pix';
  bool loading = false;
  Map<String, int> availability = {};
  bool accepted = false;
  final lifeVestRequested = <bool>[false];
  final phoneCountryCodes = <String>['+55'];

  @override
  void initState() {
    super.initState();
    _loadLoggedCustomer();
  }

  Future<void> _loadLoggedCustomer() async {
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null) return;
    try {
      final profile = await api.getAuthorizedMap('/auth/me', token);
      if (!mounted) return;
      final values = Map<String, dynamic>.from(profile);
      final fields = passengers.first;
      fields[0].text = values['name']?.toString() ?? '';
      fields[2].text = values['cpf']?.toString() ?? '';
      final phone = values['phone']?.toString() ?? '';
      fields[3].text = phone.startsWith('+55') ? phone.substring(3) : phone;
      fields[4].text = values['email']?.toString() ?? '';
      setState(() {});
    } catch (_) {
      // O formulário continua disponível mesmo quando o perfil não puder ser
      // carregado; a API valida os dados no envio.
    }
  }

  @override
  void dispose() {
    for (final passenger in passengers) {
      for (final controller in passenger) {
        controller.dispose();
      }
    }
    super.dispose();
  }

  Future<void> chooseDate() async {
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDate: date ?? DateTime.now().add(const Duration(days: 1)),
    );
    if (picked == null) return;
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null) return;
    setState(() {
      loading = true;
      date = picked;
    });
    try {
      final response = await api.getAuthorized(
        '/tourism/offers/${widget.offer['id']}/availability?month=${picked.month}&year=${picked.year}',
        token,
      );
      availability = Map<String, int>.from(
        (response as Map).map(
          (key, value) => MapEntry(key.toString(), (value as num).toInt()),
        ),
      );
      final result = await api.getAuthorized(
        '/tourism/offers/${widget.offer['id']}/departures?start=${_dateKey(picked)}&end=${_dateKey(picked)}',
        token,
      );
      departures = result.cast<Map<String, dynamic>>();
      departureId = departures.isEmpty
          ? null
          : departures.first['id']?.toString();
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Não foi possível consultar a disponibilidade: $error',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String _dateKey(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
  int get remaining {
    Map<String, dynamic>? departure;
    for (final item in departures) {
      if (item['id']?.toString() == departureId) {
        departure = item;
        break;
      }
    }
    if (departure?['remaining'] is num)
      return (departure!['remaining'] as num).toInt();
    return date == null
        ? -1
        : availability[_dateKey(date!)] ??
              ((widget.offer['capacity_per_day'] as num?)?.toInt() ?? 0);
  }

  double get total =>
      ((widget.offer['price'] as num?)?.toDouble() ?? 0) * peopleCount;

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

  String? _passengerValidationError() {
    final fullName = RegExp(r"^[A-Za-zÀ-ÖØ-öø-ÿ' -]{3,160}$");
    final email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
    final datePattern = RegExp(r'^\d{2}/\d{2}/\d{4}$');
    for (var index = 0; index < passengers.length; index++) {
      final fields = passengers[index];
      final name = fields[0].text.trim();
      if (!fullName.hasMatch(name) || name.split(RegExp(r'\s+')).length < 2) {
        return 'Informe o nome completo válido do passageiro ${index + 1}.';
      }
      final rawDate = fields[1].text.trim();
      if (rawDate.isNotEmpty &&
          (!datePattern.hasMatch(rawDate) ||
              DateTime.tryParse(
                    '${rawDate.substring(6)}-${rawDate.substring(3, 5)}-${rawDate.substring(0, 2)}',
                  ) ==
                  null)) {
        return 'Informe uma data de nascimento válida (dd/mm/aaaa).';
      }
      if (!_isValidCpf(fields[2].text))
        return 'Informe um CPF válido para $name.';
      final phoneDigits = fields[3].text.replaceAll(RegExp(r'\D'), '');
      if (index == 0 && phoneDigits.length < 10)
        return 'Informe o telefone do titular.';
      if (phoneDigits.isNotEmpty &&
          (phoneDigits.length < 10 || phoneDigits.length > 13)) {
        return 'Informe um telefone válido para $name.';
      }
      final emailValue = fields[4].text.trim();
      if (emailValue.isNotEmpty && !email.hasMatch(emailValue))
        return 'Informe um e-mail válido para $name.';
    }
    return null;
  }

  Future<void> submit() async {
    if (date == null || !accepted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Escolha a data e aceite os termos para continuar.'),
        ),
      );
      return;
    }
    if (mode == 'pay' && remaining == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Esta data está lotada. Escolha a lista de espera.'),
        ),
      );
      return;
    }
    final passengerError = _passengerValidationError();
    if (passengerError != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(passengerError)));
      return;
    }
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null) return;
    setState(() => loading = true);
    try {
      final result = await api.postAuthorized('/tourism/reservations', {
        'offer_id': widget.offer['id'],
        'scheduled_date': date!.toIso8601String(),
        if (departureId != null) 'departure_id': departureId,
        'party_size': peopleCount,
        'booking_mode': mode,
        if (mode == 'pay') 'payment_method': paymentMethod,
        'answers': const <String, dynamic>{},
        'passengers': passengers
            .map(
              (item) => {
                'name': item[0].text.trim(),
                'birth_date': item[1].text.trim(),
                'cpf': item[2].text.trim(),
                'phone':
                    '${phoneCountryCodes[passengers.indexOf(item)]}${item[3].text.trim()}',
                'email': item[4].text.trim(),
                'life_vest_requested':
                    lifeVestRequested[passengers.indexOf(item)],
              },
            )
            .toList(),
      }, token);
      final reservation = Map<String, dynamic>.from(
        result['reservation'] as Map,
      );
      final paymentIntent = Map<String, dynamic>.from(
        result['payment_intent'] as Map? ?? const {},
      );
      if (!mounted) return;
      if (mode == 'agent' && result['whatsapp_url'] != null)
        await launchUrl(
          Uri.parse(result['whatsapp_url'].toString()),
          mode: LaunchMode.externalApplication,
        );
      final shouldReturn = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            mode == 'waitlist'
                ? 'Lista de espera registrada'
                : mode == 'pay'
                ? 'Pagamento aguardando confirmação'
                : 'Pré-reserva criada',
          ),
          content: Text(
            mode == 'pay'
                ? 'Reserva ${reservation['reservation_number'] ?? reservation['id']} criada.\n\n'
                      'PIX: ${paymentIntent['qr_code'] ?? 'será gerado pelo provedor'}\n'
                      'Link de cartão: ${paymentIntent['checkout_url'] ?? 'será gerado pelo provedor'}\n\n'
                      'O pagamento ficará aguardando confirmação autenticada.'
                : 'Reserva ${reservation['reservation_number'] ?? reservation['id']} registrada para $peopleCount pessoa(s).',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      if (mounted && shouldReturn == true) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      final shouldReturn = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Não foi possível criar a reserva'),
          content: Text(
            'Confira os dados e tente novamente.\n\nMotivo: $error',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      if (mounted && shouldReturn == true) Navigator.of(context).pop(false);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final photos =
        (widget.offer['photos'] as List?)?.map((e) => e.toString()).toList() ??
        [];
    final children = <Widget>[];
    if (photos.isNotEmpty) {
      children.add(
        SizedBox(
          height: 210,
          child: PageView(
            children: photos
                .map(
                  (url) => ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Image.network(
                      url,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.image_not_supported_outlined,
                        size: 48,
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ),
      );
    }
    children.addAll([
      const SizedBox(height: 14),
      Text(
        widget.offer['name']?.toString() ?? 'Passeio',
        style: Theme.of(
          context,
        ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
      ),
      Text(
        widget.unit['name']?.toString() ?? 'Parceiro',
        style: Theme.of(context).textTheme.titleMedium,
      ),
    ]);
    if ((widget.offer['description'] ?? '').toString().isNotEmpty)
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(widget.offer['description'].toString()),
        ),
      );
    children.addAll([
      const SizedBox(height: 16),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.calendar_month),
                title: Text(
                  date == null
                      ? 'Escolher data'
                      : '${date!.day.toString().padLeft(2, '0')}/${date!.month.toString().padLeft(2, '0')}/${date!.year}',
                ),
                subtitle: Text(
                  date == null
                      ? 'Consulte as datas disponíveis'
                      : remaining == 0
                      ? 'Data lotada · lista de espera'
                      : 'Data disponível para reserva',
                ),
                trailing: TextButton(
                  onPressed: loading ? null : chooseDate,
                  child: const Text('Selecionar'),
                ),
              ),
              if (departures.isNotEmpty)
                DropdownButtonFormField<String>(
                  initialValue: departureId,
                  decoration: const InputDecoration(
                    labelText: 'Saída / embarcação',
                  ),
                  items: departures
                      .map(
                        (item) => DropdownMenuItem(
                          value: item['id']?.toString(),
                          child: Text(
                            '${DateTime.tryParse(item['departure_at']?.toString() ?? '')?.hour.toString().padLeft(2, '0') ?? '--'}:${DateTime.tryParse(item['departure_at']?.toString() ?? '')?.minute.toString().padLeft(2, '0') ?? '--'} · ${item['fleet_name'] ?? 'Transporte a definir'}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setState(() {
                    departureId = value;
                    while (peopleCount > remaining && peopleCount > 1) {
                      peopleCount--;
                      final removed = passengers.removeLast();
                      for (final controller in removed) {
                        controller.dispose();
                      }
                      lifeVestRequested.removeLast();
                      phoneCountryCodes.removeLast();
                    }
                  }),
                ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Expanded(child: Text('Quantidade de passageiros')),
                  IconButton(
                    onPressed: peopleCount <= 1
                        ? null
                        : () => setState(() {
                            peopleCount--;
                            final removed = passengers.removeLast();
                            for (final controller in removed) {
                              controller.dispose();
                            }
                            lifeVestRequested.removeLast();
                            phoneCountryCodes.removeLast();
                          }),
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  Text(
                    '$peopleCount',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ],
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed:
                      loading || remaining == 0 || peopleCount >= remaining
                      ? null
                      : () => setState(() {
                          peopleCount++;
                          passengers.add([
                            TextEditingController(),
                            TextEditingController(),
                            TextEditingController(),
                            TextEditingController(),
                            TextEditingController(),
                          ]);
                          lifeVestRequested.add(false);
                          phoneCountryCodes.add('+55');
                        }),
                  icon: const Icon(Icons.person_add_alt_1_outlined),
                  label: Text(
                    peopleCount == 1
                        ? 'Adicionar passageiro'
                        : 'Adicionar outro passageiro',
                  ),
                ),
              ),
              ...passengers.asMap().entries.map((entry) {
                final fields = entry.value;
                return Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Passageiro ${entry.key + 1}',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      TextField(
                        controller: fields[0],
                        readOnly: entry.key == 0,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                            RegExp(r"[A-Za-zÀ-ÖØ-öø-ÿ' -]"),
                          ),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Nome completo',
                        ),
                      ),
                      if (entry.key != 0) ...[
                        TextField(
                          controller: fields[1],
                          keyboardType: TextInputType.datetime,
                          inputFormatters: [BrazilianInputFormatters.date],
                          decoration: const InputDecoration(
                            labelText: 'Data de nascimento',
                          ),
                        ),
                        TextField(
                          controller: fields[2],
                          keyboardType: TextInputType.number,
                          inputFormatters: [BrazilianInputFormatters.cpf],
                          decoration: const InputDecoration(labelText: 'CPF'),
                        ),
                      ],
                      CountryPhoneField(
                        controller: fields[3],
                        labelText: entry.key == 0
                            ? 'Contato do titular *'
                            : 'Contato (opcional)',
                        required: entry.key == 0,
                        enabled: entry.key != 0,
                        onCountryCodeChanged: (code) {
                          phoneCountryCodes[entry.key] = code;
                        },
                      ),
                      if (entry.key != 0)
                        TextField(
                          controller: fields[4],
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(
                            labelText: 'E-mail (opcional)',
                          ),
                        ),
                      CheckboxListTile(
                        value: lifeVestRequested[entry.key],
                        onChanged: (value) => setState(
                          () => lifeVestRequested[entry.key] = value ?? false,
                        ),
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Solicitar colete salva-vidas no embarque',
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      Text(
        'Como deseja continuar?',
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
      ),
      RadioListTile(
        value: 'agent',
        groupValue: mode,
        onChanged: (value) => setState(() => mode = value.toString()),
        title: const Text('Passeio particular · falar com um agente'),
        subtitle: const Text(
          'Enviaremos os dados da pré-reserva pelo WhatsApp.',
        ),
      ),
      RadioListTile(
        value: 'pay',
        groupValue: mode,
        onChanged: remaining == 0
            ? null
            : (value) => setState(() => mode = value.toString()),
        title: const Text('Gerar pagamento'),
        subtitle: Text(
          total > 0
              ? 'Valor estimado: R\$ ${total.toStringAsFixed(2)}. A confirmação virá do provedor.'
              : 'Valor será confirmado pelo parceiro.',
        ),
      ),
      if (mode == 'pay')
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: DropdownButtonFormField<String>(
            initialValue: paymentMethod,
            decoration: const InputDecoration(labelText: 'Forma de pagamento'),
            items: const [
              DropdownMenuItem(value: 'pix', child: Text('PIX')),
              DropdownMenuItem(
                value: 'credit_card',
                child: Text('Cartão de crédito'),
              ),
              DropdownMenuItem(
                value: 'debit_card',
                child: Text('Cartão de débito'),
              ),
            ],
            onChanged: (value) =>
                setState(() => paymentMethod = value ?? 'pix'),
          ),
        ),
    ]);
    if (remaining == 0)
      children.add(
        RadioListTile(
          value: 'waitlist',
          groupValue: mode,
          onChanged: (value) => setState(() => mode = value.toString()),
          title: const Text('Entrar na lista de espera'),
          subtitle: const Text('Avisaremos se surgir uma vaga.'),
        ),
      );
    children.addAll([
      CheckboxListTile(
        value: accepted,
        onChanged: (value) => setState(() => accepted = value ?? false),
        title: const Text('Aceito os termos da reserva'),
        subtitle: TextButton(
          onPressed: () => showDialog(
            context: context,
            builder: (_) => const AlertDialog(
              title: Text('Termos do passeio'),
              content: Text(
                'A reserva está sujeita à disponibilidade, regras de cancelamento e condições do parceiro.',
              ),
            ),
          ),
          child: const Text('Ler termos completos'),
        ),
      ),
      const SizedBox(height: 12),
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: loading ? null : submit,
          icon: loading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(
                  mode == 'agent'
                      ? Icons.chat
                      : mode == 'waitlist'
                      ? Icons.hourglass_empty
                      : Icons.payment,
                ),
          label: Text(
            mode == 'agent'
                ? 'Falar com um agente'
                : mode == 'waitlist'
                ? 'Entrar na lista de espera'
                : 'Confirmar e pagar',
          ),
        ),
      ),
    ]);
    return Scaffold(
      appBar: AppBar(title: const Text('Reservar passeio')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }
}
