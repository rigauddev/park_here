import 'package:flutter/material.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';
import '../../../core/widgets/form_input_formatters.dart';

/// Wizard da nova reserva assistida do parceiro turístico.
/// Cada etapa permanece na mesma rota para que o operador possa voltar e
/// corrigir os dados antes de concluir o pagamento/registro.
class TourismOperatorReservationPage extends StatefulWidget {
  final String? unitId;
  final DateTime? initialDate;
  final String? initialOfferId;

  const TourismOperatorReservationPage({
    super.key,
    this.unitId,
    this.initialDate,
    this.initialOfferId,
  });

  @override
  State<TourismOperatorReservationPage> createState() =>
      _TourismOperatorReservationPageState();
}

class _TourismOperatorReservationPageState
    extends State<TourismOperatorReservationPage> {
  final _api = ApiService();
  String? _token;
  bool _loading = true;
  bool _saving = false;
  int _step = 0;
  DateTime _date = DateTime.now().add(const Duration(days: 1));
  String? _offerId;
  String? _departureId;
  String _bookingMode = 'reservation';
  String _paymentMethod = 'pix';
  String _paymentStatus = 'paid';
  List<Map<String, dynamic>> _offers = [];
  List<Map<String, dynamic>> _departures = [];
  final _passengers = <_PassengerForm>[_PassengerForm()];

  @override
  void initState() {
    super.initState();
    _date = widget.initialDate ?? _date;
    _offerId = widget.initialOfferId;
    _load();
  }

  Future<void> _load() async {
    try {
      _token = (await LocalStorageService().getTokens())['access'];
      if (_token == null) throw Exception('Sessão expirada.');
      if (widget.unitId != null) {
        _offers = (await _api.getAuthorized(
          '/tourism/units/${widget.unitId}/offers',
          _token!,
        )).cast<Map<String, dynamic>>();
      }
      _offerId ??= _offers.isEmpty ? null : _offers.first['id']?.toString();
      await _loadDepartures();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível carregar os passeios: $error'),
          ),
        );
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadDepartures() async {
    if (_token == null || _offerId == null) return;
    try {
      _departures = (await _api.getAuthorized(
        '/tourism/offers/$_offerId/departures?start=${_dayKey(_date)}&end=${_dayKey(_date)}',
        _token!,
      )).cast<Map<String, dynamic>>();
      _departureId = _departures.isEmpty
          ? null
          : (_departureId ?? _departures.first['id']?.toString());
    } catch (_) {
      _departures = [];
      _departureId = null;
    }
  }

  String _dayKey(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

  Map<String, dynamic>? get _offer =>
      _offers.cast<Map<String, dynamic>?>().firstWhere(
        (item) => item?['id']?.toString() == _offerId,
        orElse: () => null,
      );

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 730)),
      initialDate: _date.isBefore(DateTime.now()) ? DateTime.now() : _date,
    );
    if (date == null) return;
    setState(() {
      _date = date;
      _departureId = null;
    });
    await _loadDepartures();
    if (mounted) setState(() {});
  }

  bool _validateStep() {
    if (_step == 0) return _offerId != null;
    if (_step == 1) {
      final first = _passengers.first;
      return first.name.text.trim().split(RegExp(r'\s+')).length >= 2 &&
          first.cpf.text.trim().isNotEmpty;
    }
    return true;
  }

  void _next() {
    if (!_validateStep()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Preencha os campos obrigatórios desta etapa.'),
        ),
      );
      return;
    }
    if (_step < 3)
      setState(() => _step++);
    else
      _save();
  }

  Future<void> _save() async {
    if (_token == null || _offerId == null || _saving) return;
    setState(() => _saving = true);
    try {
      await _api.postAuthorized('/tourism/reservations', {
        'offer_id': _offerId,
        'scheduled_date': DateTime(
          _date.year,
          _date.month,
          _date.day,
          12,
        ).toIso8601String(),
        'party_size': _passengers.length,
        'booking_mode': _bookingMode,
        'payment_method': _paymentMethod,
        'payment_status': _paymentStatus,
        if (_departureId != null) 'departure_id': _departureId,
        'passengers': _passengers
            .map(
              (passenger) => {
                'name': passenger.name.text.trim(),
                'cpf': passenger.cpf.text.trim(),
                'birth_date': passenger.birthDate.text.trim(),
                'email': passenger.email.text.trim(),
                'phone': passenger.phone.text.trim(),
              },
            )
            .toList(),
      }, _token!);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Reserva criada'),
          content: const Text(
            'A reserva foi registrada e já está disponível no calendário e na gestão de reservas.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Fechar'),
            ),
          ],
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível criar a reserva: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = _loading
        ? const Center(child: CircularProgressIndicator())
        : _buildBody(context);
    return Scaffold(
      backgroundColor: const Color(0xfff4f8fd),
      appBar: AppBar(
        title: const Text('Nova reserva assistida'),
        leading: IconButton(
          tooltip: 'Fechar',
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: body,
    );
  }

  Widget _buildBody(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      padding: EdgeInsets.all(constraints.maxWidth < 700 ? 14 : 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _stepper(context),
          const SizedBox(height: 16),
          _stepContent(context),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (_step > 0)
                OutlinedButton(
                  onPressed: () => setState(() => _step--),
                  child: const Text('Voltar'),
                ),
              const SizedBox(width: 10),
              FilledButton.icon(
                onPressed: _saving ? null : _next,
                icon: Icon(_step == 3 ? Icons.check : Icons.arrow_forward),
                label: Text(_step == 3 ? 'Confirmar reserva' : 'Continuar'),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _stepper(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Wrap(
        spacing: 18,
        runSpacing: 8,
        children: [
          for (var i = 0; i < 4; i++)
            Chip(
              avatar: CircleAvatar(
                backgroundColor: i <= _step
                    ? Theme.of(context).colorScheme.primary
                    : Colors.blueGrey.shade200,
                child: Text(
                  '${i + 1}',
                  style: const TextStyle(color: Colors.white),
                ),
              ),
              label: Text(
                ['Período e passeio', 'Passageiros', 'Pagamento', 'Resumo'][i],
              ),
            ),
        ],
      ),
    ),
  );

  Widget _stepContent(BuildContext context) => switch (_step) {
    0 => _periodStep(context),
    1 => _passengersStep(context),
    2 => _paymentStep(context),
    _ => _summaryStep(context),
  };

  Widget _card(String title, Widget child) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    ),
  );

  Widget _periodStep(BuildContext context) => _card(
    '1. Período, passeio e transporte',
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.calendar_month),
          title: Text(
            'Data: ${_date.day.toString().padLeft(2, '0')}/${_date.month.toString().padLeft(2, '0')}/${_date.year}',
          ),
          subtitle: const Text('Selecione uma data futura disponível.'),
          trailing: OutlinedButton(
            onPressed: _pickDate,
            child: const Text('Alterar'),
          ),
        ),
        DropdownButtonFormField<String>(
          value: _offerId,
          decoration: const InputDecoration(
            labelText: 'Passeio',
            border: OutlineInputBorder(),
          ),
          items: _offers
              .map(
                (offer) => DropdownMenuItem(
                  value: offer['id']?.toString(),
                  child: Text(offer['name']?.toString() ?? 'Passeio'),
                ),
              )
              .toList(),
          onChanged: (value) async {
            setState(() {
              _offerId = value;
              _departureId = null;
            });
            await _loadDepartures();
            if (mounted) setState(() {});
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: _departureId,
          decoration: const InputDecoration(
            labelText: 'Transporte / saída (opcional)',
            border: OutlineInputBorder(),
          ),
          items: [
            const DropdownMenuItem<String>(
              value: null,
              child: Text('Definir depois'),
            ),
            ..._departures.map(
              (departure) => DropdownMenuItem(
                value: departure['id']?.toString(),
                child: Text(
                  '${departure['fleet_name'] ?? 'Transporte'} · ${departure['departure_at'] ?? ''}',
                ),
              ),
            ),
          ],
          onChanged: (value) => setState(() => _departureId = value),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: _bookingMode,
          decoration: const InputDecoration(
            labelText: 'Tipo de registro',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: 'reservation', child: Text('Reserva')),
            DropdownMenuItem(
              value: 'pre_reservation',
              child: Text('Pré-reserva'),
            ),
          ],
          onChanged: (value) =>
              setState(() => _bookingMode = value ?? 'reservation'),
        ),
      ],
    ),
  );

  Widget _passengersStep(BuildContext context) => _card(
    '2. Passageiros e cadastro',
    Column(
      children: [
        for (var index = 0; index < _passengers.length; index++) ...[
          _passengerFields(index),
          if (index < _passengers.length - 1) const Divider(height: 28),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => setState(() => _passengers.add(_PassengerForm())),
            icon: const Icon(Icons.person_add_alt_1),
            label: const Text('Adicionar passageiro'),
          ),
        ),
      ],
    ),
  );

  Widget _passengerFields(int index) {
    final passenger = _passengers[index];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Passageiro ${index + 1}',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: passenger.cpf,
          decoration: const InputDecoration(
            labelText: 'CPF',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: passenger.name,
          decoration: const InputDecoration(
            labelText: 'Nome completo',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: passenger.birthDate,
          readOnly: true,
          decoration: const InputDecoration(
            labelText: 'Data de nascimento',
            border: OutlineInputBorder(),
          ),
          onTap: () async {
            final date = await showDatePicker(
              context: context,
              firstDate: DateTime(1900),
              lastDate: DateTime.now(),
              initialDate: DateTime(1990),
            );
            if (date != null)
              passenger.birthDate.text =
                  '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
          },
        ),
        const SizedBox(height: 10),
        TextField(
          controller: passenger.email,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'E-mail (opcional)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        CountryPhoneField(
          controller: passenger.phone,
          labelText: index == 0 ? 'Contato do titular *' : 'Contato (opcional)',
          required: index == 0,
        ),
      ],
    );
  }

  Widget _paymentStep(BuildContext context) => _card(
    '3. Pagamento',
    Column(
      children: [
        DropdownButtonFormField<String>(
          value: _paymentMethod,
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
            DropdownMenuItem(
              value: 'debit_card',
              child: Text('Cartão de débito'),
            ),
            DropdownMenuItem(
              value: 'in_person',
              child: Text('Presencial / maquininha'),
            ),
          ],
          onChanged: (value) => setState(() => _paymentMethod = value ?? 'pix'),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: _paymentStatus,
          decoration: const InputDecoration(
            labelText: 'Status do pagamento',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: 'paid', child: Text('Pago')),
            DropdownMenuItem(
              value: 'partial',
              child: Text('Pagamento parcial'),
            ),
            DropdownMenuItem(value: 'pending', child: Text('Pendente')),
          ],
          onChanged: (value) =>
              setState(() => _paymentStatus = value ?? 'paid'),
        ),
        const SizedBox(height: 12),
        const Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'O operador registra a forma e o status do pagamento antes de concluir.',
            style: TextStyle(color: Colors.blueGrey),
          ),
        ),
      ],
    ),
  );

  Widget _summaryStep(BuildContext context) {
    final offer = _offer;
    final price = (offer?['price'] as num?)?.toDouble() ?? 0;
    final total = price * _passengers.length;
    return _card(
      '4. Resumo da reserva',
      Column(
        children: [
          _summaryRow('Passeio', offer?['name']?.toString() ?? '—'),
          _summaryRow(
            'Data',
            '${_date.day.toString().padLeft(2, '0')}/${_date.month.toString().padLeft(2, '0')}/${_date.year}',
          ),
          _summaryRow('Passageiros', '${_passengers.length}'),
          _summaryRow('Forma de pagamento', _paymentMethod),
          _summaryRow('Status', _paymentStatus),
          _summaryRow(
            'Total estimado',
            'R\$ ${total.toStringAsFixed(2).replaceAll('.', ',')}',
          ),
        ],
      ),
    );
  }

  Widget _summaryRow(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label),
        Flexible(
          child: Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w700),
            textAlign: TextAlign.right,
          ),
        ),
      ],
    ),
  );
}

class _PassengerForm {
  final name = TextEditingController();
  final cpf = TextEditingController();
  final birthDate = TextEditingController();
  final email = TextEditingController();
  final phone = TextEditingController();
}
