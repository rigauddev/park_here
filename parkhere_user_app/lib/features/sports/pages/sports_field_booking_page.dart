import 'package:flutter/material.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';
import 'sports_field_reservations_page.dart';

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
  bool _gridView = true;
  List<Map<String, dynamic>> _busySlots = [];
  final _holderCpf = TextEditingController();
  final _holderName = TextEditingController();
  final _holderEmail = TextEditingController();
  final _holderPhone = TextEditingController();
  final List<TextEditingController> _participantCpfs = [];

  @override
  void initState() {
    _day = widget.initialDay ?? DateTime.now();
    _start = widget.initialStart ?? const TimeOfDay(hour: 18, minute: 0);
    _end = widget.initialEnd ?? const TimeOfDay(hour: 19, minute: 0);
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _holderCpf.dispose();
    _holderName.dispose();
    _holderEmail.dispose();
    _holderPhone.dispose();
    for (final controller in _participantCpfs) {
      controller.dispose();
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
      final data = result['reservations'];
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

  Future<void> _selectDate() async {
    final value = await showDatePicker(
      context: context,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 180)),
      initialDate: _day,
    );
    if (value != null && mounted) {
      setState(() => _day = value);
      await _loadAvailability();
    }
  }

  Future<void> _selectTime({required bool start}) async {
    final value = await showTimePicker(
      context: context,
      initialTime: start ? _start : _end,
    );
    if (value != null && mounted) {
      setState(() => start ? _start = value : _end = value);
    }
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
        await _showPaymentStep(reservationId, token);
        if (!mounted) return;
      }
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Solicitação enviada'),
          content: const Text(
            'O horário foi reservado e aguarda confirmação do pagamento.',
          ),
          actions: [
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
    final cpfs = <String>{
      _holderCpf.text.trim(),
      ..._participantCpfs.map((controller) => controller.text.trim()),
    }..removeWhere((cpf) => cpf.isEmpty);
    for (final cpf in cpfs) {
      await _api
          .postAuthorized('/sports/reservations/$reservationId/participants', {
            'cpf': cpf,
            if (cpf == _holderCpf.text.trim() &&
                _holderName.text.trim().isNotEmpty)
              'name': _holderName.text.trim(),
            if (cpf == _holderCpf.text.trim() &&
                _holderEmail.text.trim().isNotEmpty)
              'email': _holderEmail.text.trim(),
            if (cpf == _holderCpf.text.trim() &&
                _holderPhone.text.trim().isNotEmpty)
              'phone': _holderPhone.text.trim(),
          }, token);
    }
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
                  decoration: const InputDecoration(
                    labelText: 'CPF do titular *',
                  ),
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
                  TextField(
                    controller: _holderPhone,
                    decoration: const InputDecoration(labelText: 'Contato'),
                  ),
                ],
                const SizedBox(height: 12),
                ..._participantCpfs.asMap().entries.map(
                  (entry) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: TextField(
                      controller: entry.value,
                      decoration: InputDecoration(
                        labelText: 'Participante ${entry.key + 1} · CPF',
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => setSheetState(() {
                            final removed = _participantCpfs.removeAt(
                              entry.key,
                            );
                            removed.dispose();
                          }),
                        ),
                      ),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setSheetState(
                      () => _participantCpfs.add(TextEditingController()),
                    ),
                    icon: const Icon(Icons.person_add_alt_1),
                    label: const Text('Adicionar participante'),
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: () {
                    if (_holderCpf.text.trim().isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Informe o CPF do titular.'),
                        ),
                      );
                      return;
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
          : LayoutBuilder(
              builder: (context, constraints) {
                final grouped = <String, List<Map<String, dynamic>>>{};
                for (final field in _fields) {
                  final category =
                      (field['category'] ??
                              field['field_type'] ??
                              field['type'] ??
                              'Outros')
                          .toString();
                  grouped.putIfAbsent(category, () => []).add(field);
                }
                final wide = constraints.maxWidth >= 760;
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(
                      'Campos e quadras disponíveis',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Escolha a categoria, veja as informações e reserve um horário disponível.',
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerRight,
                      child: SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(
                            value: true,
                            icon: Icon(Icons.grid_view),
                            label: Text('Cards'),
                          ),
                          ButtonSegment(
                            value: false,
                            icon: Icon(Icons.view_list),
                            label: Text('Lista'),
                          ),
                        ],
                        selected: {_gridView},
                        onSelectionChanged: (value) =>
                            setState(() => _gridView = value.first),
                      ),
                    ),
                    const SizedBox(height: 16),
                    ...grouped.entries.expand(
                      (entry) => [
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            entry.key,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                        if (_gridView && wide)
                          GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate:
                                const SliverGridDelegateWithMaxCrossAxisExtent(
                                  maxCrossAxisExtent: 360,
                                  mainAxisExtent: 410,
                                  crossAxisSpacing: 14,
                                  mainAxisSpacing: 14,
                                ),
                            itemCount: entry.value.length,
                            itemBuilder: (_, index) =>
                                _fieldCard(entry.value[index]),
                          )
                        else
                          ...entry.value.map(
                            (field) => Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _fieldCard(field),
                            ),
                          ),
                        const SizedBox(height: 14),
                      ],
                    ),
                  ],
                );
              },
            ),
    );
  }

  Widget _fieldCard(Map<String, dynamic> field) {
    final id = field['id']?.toString();
    final image =
        field['image_url']?.toString() ?? field['photo_url']?.toString();
    final price = (field['price_per_hour'] as num?)?.toDouble() ?? 0;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 140,
            child: image != null && image.isNotEmpty
                ? Image.network(
                    image,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        const Icon(Icons.sports_soccer, size: 56),
                  )
                : const ColoredBox(
                    color: Color(0xffe5f4ec),
                    child: Icon(Icons.sports_soccer, size: 56),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 5),
            child: Text(
              field['name']?.toString() ?? 'Campo',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              field['description']?.toString() ??
                  'Espaço esportivo disponível para reserva.',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Text(
              'R\$ ${price.toStringAsFixed(2)}/hora',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: FilledButton(
              onPressed: () {
                setState(() => _selectedField = id);
                _showScheduleSheet();
              },
              child: const Text('Reservar'),
            ),
          ),
          TextButton(
            onPressed: () {
              setState(() => _selectedField = id);
              _showScheduleSheet();
            },
            child: const Text('Ver detalhes'),
          ),
        ],
      ),
    );
  }

  Future<void> _showScheduleSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.viewInsetsOf(context).bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Escolha data e horário',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              ListTile(
                leading: const Icon(Icons.calendar_month),
                title: const Text('Data'),
                subtitle: Text(
                  '${_day.day.toString().padLeft(2, '0')}/${_day.month.toString().padLeft(2, '0')}/${_day.year}',
                ),
                onTap: () async {
                  await _selectDate();
                  setSheetState(() {});
                },
              ),
              Row(
                children: [
                  Expanded(
                    child: _timeTile('Início', _start, () async {
                      await _selectTime(start: true);
                      setSheetState(() {});
                    }),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _timeTile('Fim', _end, () async {
                      await _selectTime(start: false);
                      setSheetState(() {});
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _saving
                    ? null
                    : () async {
                        Navigator.pop(context);
                        if (await _showParticipantStep()) {
                          await _reserve();
                        }
                      },
                icon: const Icon(Icons.payment),
                label: const Text('Continuar para pagamento'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _timeTile(String title, TimeOfDay time, VoidCallback onTap) => Card(
    child: ListTile(
      title: Text(title),
      subtitle: Text(time.format(context)),
      trailing: const Icon(Icons.schedule),
      onTap: onTap,
    ),
  );
}
