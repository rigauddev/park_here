import 'package:flutter/material.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';
import '../../../core/widgets/form_input_formatters.dart';
import 'sports_field_reservations_page.dart';

class _ParticipantDraft {
  final cpf = TextEditingController();
  final name = TextEditingController();
  final email = TextEditingController();
  final phone = TextEditingController();
  bool found = false;

  void dispose() {
    cpf.dispose();
    name.dispose();
    email.dispose();
    phone.dispose();
  }
}

class SportsFieldBookingPage extends StatefulWidget {
  final String unitId;
  final String unitName;
  final bool operatorMode;
  final String? initialFieldId;
  final DateTime? initialDay;
  final TimeOfDay? initialStart;
  final TimeOfDay? initialEnd;
  const SportsFieldBookingPage({
    super.key,
    required this.unitId,
    required this.unitName,
    this.operatorMode = false,
    this.initialFieldId,
    this.initialDay,
    this.initialStart,
    this.initialEnd,
  });

  @override
  State<SportsFieldBookingPage> createState() => _SportsFieldBookingPageState();
}

class _SportsFieldBookingPageState extends State<SportsFieldBookingPage> {
  final _api = ApiService();
  List<Map<String, dynamic>> _fields = [];
  String? _selectedField;
  late DateTime _day;
  late TimeOfDay _start;
  late TimeOfDay _end;
  bool _loading = true;
  bool _saving = false;
  int _activeStep = 1;
  List<Map<String, dynamic>> _busySlots = [];
  String _paymentSplit = 'split';
  bool _recurring = false;
  final _holderCpf = TextEditingController();
  final _holderName = TextEditingController();
  final _holderEmail = TextEditingController();
  final _holderPhone = TextEditingController();
  final List<_ParticipantDraft> _participants = [];
  bool _holderFound = false;
  bool _lookingUpHolder = false;
  final Set<_ParticipantDraft> _lookingUpParticipants = <_ParticipantDraft>{};

  @override
  void initState() {
    _day = widget.initialDay ?? DateTime.now();
    _start = widget.initialStart ?? const TimeOfDay(hour: 18, minute: 0);
    _end = widget.initialEnd ?? const TimeOfDay(hour: 19, minute: 0);
    super.initState();
    _load();
  }

  Widget _prototypeLayout() {
    final field = _fields.firstWhere(
      (item) => item['id'] == _selectedField,
      orElse: () => _fields.first,
    );
    final price = (field['price_per_hour'] as num? ?? 0).toDouble();
    final wide = MediaQuery.sizeOf(context).width >= 820;
    final calendar = _calendarPanel();
    final summary = _summaryPanel(field, price);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
      children: [
        Text(
          '${widget.unitName} · ${field['name'] ?? 'Campo'}',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        Text('Nova reserva', style: Theme.of(context).textTheme.headlineMedium),
        const Text(
          'Escolha o horário, convide os participantes e conclua o pagamento.',
        ),
        const SizedBox(height: 18),
        _stepper(),
        const SizedBox(height: 18),
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: calendar),
              const SizedBox(width: 16),
              Expanded(child: summary),
            ],
          )
        else ...[
          calendar,
          const SizedBox(height: 16),
          summary,
        ],
        const SizedBox(height: 16),
        _participantsPreview(),
      ],
    );
  }

  Widget _stepper() => Card(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          _stepChip('1', 'Data e horário', _activeStep == 1),
          _stepLine(),
          _stepChip('2', 'Participantes', _activeStep == 2),
          _stepLine(),
          _stepChip('3', 'Pagamento', _activeStep == 3),
          _stepLine(),
          _stepChip('4', 'Confirmação', _activeStep == 4),
        ],
      ),
    ),
  );

  Widget _stepChip(String number, String label, bool active) => Expanded(
    child: Column(
      children: [
        CircleAvatar(
          radius: 15,
          backgroundColor: active
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Text(
            number,
            style: TextStyle(color: active ? Colors.white : null),
          ),
        ),
        const SizedBox(height: 5),
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 11),
        ),
      ],
    ),
  );

  Widget _stepLine() =>
      Container(width: 24, height: 1, color: Theme.of(context).dividerColor);

  Widget _calendarPanel() {
    final first = DateTime(_day.year, _day.month, 1);
    final days = DateTime(_day.year, _day.month + 1, 0).day;
    final cells = <DateTime?>[...List.filled(first.weekday - 1, null)];
    cells.addAll(
      List.generate(days, (i) => DateTime(_day.year, _day.month, i + 1)),
    );
    final slots = [18, 19, 20, 21];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '1. Escolha a data',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  onPressed: () => _shiftMonth(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Text(
                  '${_day.month.toString().padLeft(2, '0')}/${_day.year}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                IconButton(
                  onPressed: () => _shiftMonth(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            if (_fields.length > 1) ...[
              const SizedBox(height: 4),
              DropdownButtonFormField<String>(
                initialValue: _selectedField,
                decoration: const InputDecoration(
                  labelText: 'Campo ou quadra',
                  prefixIcon: Icon(Icons.sports_soccer),
                ),
                items: _fields
                    .map(
                      (item) => DropdownMenuItem<String>(
                        value: item['id']?.toString(),
                        child: Text(item['name']?.toString() ?? 'Campo'),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() => _selectedField = value),
              ),
            ],
            GridView.builder(
              itemCount: cells.length,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                childAspectRatio: 1.15,
              ),
              itemBuilder: (_, index) {
                final date = cells[index];
                if (date == null) return const SizedBox.shrink();
                final selected =
                    date.year == _day.year &&
                    date.month == _day.month &&
                    date.day == _day.day;
                return InkWell(
                  onTap: () async {
                    setState(() => _day = date);
                    await _loadAvailability();
                  },
                  child: Container(
                    margin: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: selected
                          ? Theme.of(context).colorScheme.primaryContainer
                          : null,
                      border: Border.all(
                        color: selected
                            ? Theme.of(context).colorScheme.primary
                            : Colors.transparent,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Center(child: Text('${date.day}')),
                  ),
                );
              },
            ),
            const SizedBox(height: 14),
            Text(
              'Horários disponíveis em ${_dateKey(_day)}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            ...slots.map((hour) {
              final start = DateTime(_day.year, _day.month, _day.day, hour);
              final end = start.add(const Duration(hours: 1));
              final busy = _busySlots.any((slot) {
                if (slot['field_id'] != _selectedField) return false;
                final from = DateTime.tryParse(
                  '${slot['starts_at']}',
                )?.toLocal();
                final to = DateTime.tryParse('${slot['ends_at']}')?.toLocal();
                return from != null &&
                    to != null &&
                    start.isBefore(to) &&
                    end.isAfter(from);
              });
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => setState(() {
                          _start = TimeOfDay(hour: hour, minute: 0);
                          _end = TimeOfDay(hour: hour + 1, minute: 0);
                        }),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('$hour:00 – ${hour + 1}:00'),
                      Text(busy ? 'Indisponível' : 'Disponível'),
                    ],
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _summaryPanel(Map<String, dynamic> field, double price) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Resumo', style: Theme.of(context).textTheme.titleLarge),
          const Divider(height: 24),
          _summaryRow('Quadra', '${field['name'] ?? 'Campo'}'),
          _summaryRow(
            'Data',
            '${_day.day.toString().padLeft(2, '0')}/${_day.month.toString().padLeft(2, '0')}/${_day.year}',
          ),
          _summaryRow(
            'Horário',
            '${_start.format(context)} – ${_end.format(context)}',
          ),
          _summaryRow(
            'Valor',
            'R\$ ${price.toStringAsFixed(2).replaceAll('.', ',')}',
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _saving
                  ? null
                  : () async {
                      setState(() => _activeStep = 2);
                      if (await _showParticipantStep()) await _reserve();
                    },
              child: const Text('Continuar'),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _summaryRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    ),
  );

  Widget _participantsPreview() => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '2. Participantes',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 5),
          const Text(
            'O titular pode convidar participantes por CPF. O pagamento pode ser dividido igualmente.',
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _paymentSplit,
            decoration: const InputDecoration(
              labelText: 'Forma de divisão do pagamento',
              prefixIcon: Icon(Icons.payments_outlined),
            ),
            items: const [
              DropdownMenuItem(
                value: 'split',
                child: Text('Dividir igualmente entre participantes'),
              ),
              DropdownMenuItem(
                value: 'holder',
                child: Text('Titular paga o total'),
              ),
            ],
            onChanged: (value) =>
                setState(() => _paymentSplit = value ?? 'split'),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _recurring,
            onChanged: (value) => setState(() => _recurring = value ?? false),
            title: const Text('Tornar esta uma reserva recorrente'),
            subtitle: const Text(
              'Reservas recorrentes podem exigir aprovação do parceiro.',
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () async {
              setState(() => _activeStep = 2);
              await _showParticipantStep();
            },
            icon: const Icon(Icons.person_add_alt_1),
            label: const Text('Adicionar participantes'),
          ),
        ],
      ),
    ),
  );

  @override
  void dispose() {
    _holderCpf.dispose();
    _holderName.dispose();
    _holderEmail.dispose();
    _holderPhone.dispose();
    for (final participant in _participants) {
      participant.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final result = await _api.getMap(
        '/sports/units/${widget.unitId}/fields/public',
      );
      if (!mounted) return;
      final data = result['fields'];
      setState(() {
        _fields = (data as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList();
        _selectedField =
            widget.initialFieldId != null &&
                _fields.any((field) => field['id'] == widget.initialFieldId)
            ? widget.initialFieldId
            : _fields.isEmpty
            ? null
            : _fields.first['id'] as String?;
        _loading = false;
      });
      await _loadAvailability();
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _loadAvailability() async {
    try {
      final result = await _api.getMap(
        '/sports/units/${widget.unitId}/calendar/public?day=${_dateKey(_day)}',
      );
      if (!mounted) return;
      final data = result is List ? result : result['reservations'];
      setState(
        () => _busySlots = (data as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList(),
      );
    } catch (_) {
      if (mounted) setState(() => _busySlots = []);
    }
  }

  String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  Future<void> _shiftMonth(int delta) async {
    final targetMonth = DateTime(_day.year, _day.month + delta, 1);
    final lastDay = DateTime(targetMonth.year, targetMonth.month + 1, 0).day;
    setState(
      () => _day = DateTime(
        targetMonth.year,
        targetMonth.month,
        _day.day.clamp(1, lastDay),
      ),
    );
    await _loadAvailability();
  }

  DateTime _dateTime(TimeOfDay time) =>
      DateTime(_day.year, _day.month, _day.day, time.hour, time.minute);

  Future<void> _reserve() async {
    if (_selectedField == null) return;
    final start = _dateTime(_start);
    final end = _dateTime(_end);
    if (!end.isAfter(start)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Informe um horário final posterior ao inicial.'),
        ),
      );
      return;
    }
    final conflict = _busySlots.any((slot) {
      if (slot['field_id'] != _selectedField) return false;
      final busyStart = DateTime.tryParse('${slot['starts_at']}')?.toLocal();
      final busyEnd = DateTime.tryParse('${slot['ends_at']}')?.toLocal();
      return busyStart != null &&
          busyEnd != null &&
          start.isBefore(busyEnd) &&
          end.isAfter(busyStart);
    });
    if (conflict) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Esse horário não está disponível para o campo selecionado.',
          ),
        ),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final token = (await LocalStorageService().getTokens())['access'];
      if (token == null) throw Exception('Sessão expirada.');
      final created = await _api.postAuthorized('/sports/reservations', {
        'field_id': _selectedField,
        'starts_at': start.toUtc().toIso8601String(),
        'ends_at': end.toUtc().toIso8601String(),
      }, token);
      if (!mounted) return;
      final reservationId = created['id']?.toString();
      if (reservationId != null && reservationId.isNotEmpty) {
        await _saveParticipants(reservationId, token);
        if (mounted) setState(() => _activeStep = 3);
        await _showPaymentStep(reservationId, token);
        if (mounted) setState(() => _activeStep = 4);
        if (!mounted) return;
      }
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Solicitação enviada'),
          content: Text(
            widget.operatorMode
                ? 'A reserva foi criada para o titular. Registre o pagamento para confirmar o horário.'
                : 'O horário foi reservado e aguarda confirmação do pagamento.',
          ),
          actions: [
            if (!widget.operatorMode)
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const SportsFieldReservationsPage(),
                    ),
                  );
                },
                child: const Text('Minhas reservas'),
              )
            else
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Voltar às reservas'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveParticipants(String reservationId, String token) async {
    final seen = <String>{};
    final drafts = <({String cpf, String name, String email, String phone})>[
      (
        cpf: _holderCpf.text.trim(),
        name: _holderName.text.trim(),
        email: _holderEmail.text.trim(),
        phone: _holderPhone.text.trim(),
      ),
      ..._participants.map(
        (participant) => (
          cpf: participant.cpf.text.trim(),
          name: participant.name.text.trim(),
          email: participant.email.text.trim(),
          phone: participant.phone.text.trim(),
        ),
      ),
    ];
    for (final draft in drafts) {
      final cpf = draft.cpf.trim();
      if (cpf.isEmpty || !seen.add(cpf.replaceAll(RegExp(r'\D'), ''))) {
        continue;
      }
      await _api
          .postAuthorized('/sports/reservations/$reservationId/participants', {
            'cpf': cpf,
            if (draft.name.trim().isNotEmpty) 'name': draft.name.trim(),
            if (draft.email.trim().isNotEmpty) 'email': draft.email.trim(),
            if (draft.phone.trim().isNotEmpty) 'phone': draft.phone.trim(),
          }, token);
    }
  }

  Future<Map<String, dynamic>?> _lookupCustomer(String cpf) async {
    if (!widget.operatorMode) return null;
    final digits = cpf.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 11) {
      throw Exception('Informe um CPF válido para pesquisar.');
    }
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null) throw Exception('Sessão expirada.');
    final response = await _api.getAuthorizedMap(
      '/tourism/customers/lookup?cpf=$digits',
      token,
    );
    if (response['found'] != true) return null;
    return (response['customer'] as Map?)?.cast<String, dynamic>();
  }

  Future<void> _lookupHolderCustomer() async {
    if (_lookingUpHolder) return;
    setState(() => _lookingUpHolder = true);
    try {
      final customer = await _lookupCustomer(_holderCpf.text);
      if (!mounted) return;
      if (customer == null) {
        setState(() => _holderFound = false);
        _message(
          'Cliente não encontrado. Preencha os dados para o pré-cadastro.',
        );
      } else {
        setState(() {
          _holderFound = true;
          _holderName.text = '${customer['name'] ?? ''}';
          _holderEmail.text = '${customer['email'] ?? ''}';
          _holderPhone.text = '${customer['phone'] ?? ''}';
        });
        _message('Cliente encontrado: ${customer['name'] ?? ''}');
      }
    } catch (error) {
      if (mounted) _message('$error');
    } finally {
      if (mounted) setState(() => _lookingUpHolder = false);
    }
  }

  Future<void> _lookupParticipantCustomer(_ParticipantDraft draft) async {
    if (_lookingUpParticipants.contains(draft)) return;
    setState(() => _lookingUpParticipants.add(draft));
    try {
      final customer = await _lookupCustomer(draft.cpf.text);
      if (!mounted) return;
      if (customer == null) {
        draft.found = false;
        _message(
          'Participante não encontrado. Preencha nome, e-mail e contato.',
        );
      } else {
        setState(() {
          draft.found = true;
          draft.name.text = '${customer['name'] ?? ''}';
          draft.email.text = '${customer['email'] ?? ''}';
          draft.phone.text = '${customer['phone'] ?? ''}';
        });
        _message('Participante encontrado: ${customer['name'] ?? ''}');
      }
    } catch (error) {
      if (mounted) _message('$error');
    } finally {
      if (mounted) setState(() => _lookingUpParticipants.remove(draft));
    }
  }

  void _message(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<bool> _showParticipantStep() async {
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.viewInsetsOf(context).bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '2. Participantes',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  widget.operatorMode
                      ? 'Informe o CPF do titular. O sistema consulta clientes cadastrados ou cria o pré-cadastro ao concluir.'
                      : 'Informe o CPF do titular e convide outros participantes.',
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _holderCpf,
                  keyboardType: TextInputType.number,
                  inputFormatters: [BrazilianInputFormatters.cpf],
                  decoration: InputDecoration(
                    labelText: 'CPF do titular *',
                    suffixIcon: widget.operatorMode
                        ? IconButton(
                            tooltip: 'Buscar cliente',
                            onPressed: _lookingUpHolder
                                ? null
                                : _lookupHolderCustomer,
                            icon: _lookingUpHolder
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.search),
                          )
                        : null,
                  ),
                  onChanged: (_) => _holderFound = false,
                ),
                if (widget.operatorMode) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: _holderName,
                    decoration: const InputDecoration(
                      labelText: 'Nome completo',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _holderEmail,
                    decoration: const InputDecoration(labelText: 'E-mail'),
                  ),
                  const SizedBox(height: 10),
                  CountryPhoneField(
                    controller: _holderPhone,
                    labelText: 'Contato',
                  ),
                ],
                const SizedBox(height: 12),
                ..._participants.asMap().entries.map((entry) {
                  final index = entry.key;
                  final participant = entry.value;
                  final searching = _lookingUpParticipants.contains(
                    participant,
                  );
                  return Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          TextField(
                            controller: participant.cpf,
                            keyboardType: TextInputType.number,
                            inputFormatters: [BrazilianInputFormatters.cpf],
                            decoration: InputDecoration(
                              labelText: 'Participante ${index + 1} · CPF *',
                              suffixIcon: widget.operatorMode
                                  ? Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          tooltip: 'Buscar cliente',
                                          onPressed: searching
                                              ? null
                                              : () =>
                                                    _lookupParticipantCustomer(
                                                      participant,
                                                    ),
                                          icon: searching
                                              ? const SizedBox(
                                                  width: 18,
                                                  height: 18,
                                                  child:
                                                      CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                      ),
                                                )
                                              : const Icon(Icons.search),
                                        ),
                                        IconButton(
                                          tooltip: 'Remover participante',
                                          icon: const Icon(Icons.close),
                                          onPressed: () => setSheetState(() {
                                            final removed = _participants
                                                .removeAt(index);
                                            removed.dispose();
                                          }),
                                        ),
                                      ],
                                    )
                                  : null,
                            ),
                            onChanged: (_) => participant.found = false,
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: participant.name,
                            decoration: InputDecoration(
                              labelText: participant.found
                                  ? 'Nome encontrado'
                                  : 'Nome completo *',
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: participant.email,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'E-mail *',
                            ),
                          ),
                          const SizedBox(height: 8),
                          CountryPhoneField(
                            controller: participant.phone,
                            labelText: 'Contato',
                          ),
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _paymentSplit,
                  decoration: const InputDecoration(
                    labelText: 'Forma de divisão do pagamento',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'split',
                      child: Text('Dividir igualmente entre participantes'),
                    ),
                    DropdownMenuItem(
                      value: 'holder',
                      child: Text('Titular paga o total'),
                    ),
                  ],
                  onChanged: (value) =>
                      setSheetState(() => _paymentSplit = value ?? 'split'),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _recurring,
                  onChanged: (value) =>
                      setSheetState(() => _recurring = value ?? false),
                  title: const Text('Tornar esta uma reserva recorrente'),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setSheetState(
                      () => _participants.add(_ParticipantDraft()),
                    ),
                    icon: const Icon(Icons.person_add_alt_1),
                    label: const Text('Adicionar participante'),
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: () {
                    if (_holderCpf.text.replaceAll(RegExp(r'\D'), '').length !=
                        11) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Informe um CPF válido para o titular.',
                          ),
                        ),
                      );
                      return;
                    }
                    if (widget.operatorMode &&
                        !_holderFound &&
                        (_holderName.text.trim().isEmpty ||
                            _holderEmail.text.trim().isEmpty)) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Para um novo cliente, informe nome e e-mail do titular.',
                          ),
                        ),
                      );
                      return;
                    }
                    for (final participant in _participants) {
                      if (participant.cpf.text
                                  .replaceAll(RegExp(r'\D'), '')
                                  .length !=
                              11 ||
                          participant.name.text.trim().isEmpty ||
                          participant.email.text.trim().isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Preencha CPF, nome e e-mail de cada participante.',
                            ),
                          ),
                        );
                        return;
                      }
                    }
                    Navigator.pop(sheetContext, true);
                  },
                  child: const Text('Continuar para pagamento'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return confirmed == true;
  }

  Future<void> _showPaymentStep(String reservationId, String token) async {
    var method = 'pix';
    final paid = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (_, setDialogState) => AlertDialog(
          title: const Text('Pagamento da reserva'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Escolha a forma de pagamento para confirmar o horário.',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: method,
                decoration: const InputDecoration(
                  labelText: 'Forma de pagamento',
                ),
                items: const [
                  DropdownMenuItem(value: 'pix', child: Text('PIX (simulado)')),
                  DropdownMenuItem(
                    value: 'credit_card',
                    child: Text('Cartão de crédito (simulado)'),
                  ),
                  DropdownMenuItem(
                    value: 'debit_card',
                    child: Text('Cartão de débito (simulado)'),
                  ),
                  DropdownMenuItem(
                    value: 'cash',
                    child: Text('Pagamento no estabelecimento'),
                  ),
                ],
                onChanged: (value) =>
                    setDialogState(() => method = value ?? method),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Pagar depois'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  await _api.postAuthorized(
                    '/sports/reservations/$reservationId/pay',
                    {'method': method},
                    token,
                  );
                  if (dialogContext.mounted) {
                    Navigator.pop(dialogContext, true);
                  }
                } catch (error) {
                  if (dialogContext.mounted) {
                    Navigator.pop(dialogContext, false);
                  }
                  if (!mounted) return;
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text('$error')));
                }
              },
              child: const Text('Confirmar pagamento'),
            ),
          ],
        ),
      ),
    );
    if (paid == false && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Reserva criada. O pagamento pode ser concluído em Minhas reservas.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.unitName),
        actions: [
          if (!widget.operatorMode)
            IconButton(
              tooltip: 'Minhas reservas',
              icon: const Icon(Icons.event_note_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const SportsFieldReservationsPage(),
                ),
              ),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _fields.isEmpty
          ? const Center(child: Text('Nenhum campo disponível nesta unidade.'))
          : _prototypeLayout(),
    );
  }
}
