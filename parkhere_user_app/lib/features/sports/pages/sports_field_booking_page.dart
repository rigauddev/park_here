import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:qr_flutter/qr_flutter.dart';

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
  List<Map<String, dynamic>> _extras = [];
  final Set<String> _selectedExtras = <String>{};
  String? _selectedField;
  late DateTime _day;
  late TimeOfDay _start;
  late TimeOfDay _end;
  bool _loading = true;
  bool _saving = false;
  bool _slotSelected = false;
  int _activeStep = 1;
  List<Map<String, dynamic>> _busySlots = [];
  // A single holder pays the total by default. Splitting is an explicit
  // choice that becomes available only after a second participant is added.
  String _paymentSplit = 'holder';
  bool _recurring = false;
  final _holderCpf = TextEditingController();
  final _holderName = TextEditingController();
  final _holderEmail = TextEditingController();
  final _holderPhone = TextEditingController();
  final List<_ParticipantDraft> _participants = [];
  bool _holderFound = false;
  bool _lookingUpHolder = false;
  bool _participantsConfirmed = false;
  int _minDurationMinutes = 60;
  int _timeIncrementMinutes = 10;
  final Set<_ParticipantDraft> _lookingUpParticipants = <_ParticipantDraft>{};

  @override
  void initState() {
    _day = widget.initialDay ?? DateTime.now();
    _start = widget.initialStart ?? const TimeOfDay(hour: 18, minute: 0);
    _end = widget.initialEnd ?? const TimeOfDay(hour: 19, minute: 0);
    _slotSelected = widget.initialStart != null;
    super.initState();
    _load();
    if (!widget.operatorMode) _loadCurrentCustomer();
  }

  Future<void> _loadCurrentCustomer() async {
    try {
      final token = (await LocalStorageService().getTokens())['access'];
      if (token == null) return;
      final customer = await _api.getAuthorizedMap(
        '/sports/customers/me',
        token,
      );
      if (!mounted) return;
      setState(() {
        _holderFound = true;
        _holderCpf.text = '${customer['cpf'] ?? ''}';
        _holderName.text = '${customer['name'] ?? ''}';
        _holderEmail.text = '${customer['email'] ?? ''}';
        _holderPhone.text = '${customer['phone'] ?? ''}';
      });
    } catch (_) {
      // The form remains usable; the API validates the authenticated titular.
    }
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
                    setState(() {
                      _day = date;
                      _slotSelected = false;
                    });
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
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                SizedBox(
                  width: 260,
                  child: DropdownButtonFormField<int>(
                    initialValue: _slotSelected
                        ? _start.hour * 60 + _start.minute
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'Hora de início',
                      prefixIcon: Icon(Icons.login),
                      helperText:
                          'Horários livres em intervalos de $_timeIncrementMinutes minutos.',
                    ),
                    items: _startTimes().map((minutes) {
                      final start = DateTime(
                        _day.year,
                        _day.month,
                        _day.day,
                        minutes ~/ 60,
                        minutes % 60,
                      );
                      final available = _rangeAvailable(
                        start,
                        start.add(const Duration(hours: 1)),
                      );
                      return DropdownMenuItem<int>(
                        value: minutes,
                        enabled: available,
                        child: Text(
                          '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}${available ? '' : ' · indisponível'}',
                        ),
                      );
                    }).toList(),
                    onChanged: (value) {
                      if (value == null) return;
                      final start = DateTime(
                        _day.year,
                        _day.month,
                        _day.day,
                        value ~/ 60,
                        value % 60,
                      );
                      final end = start.add(const Duration(hours: 1));
                      setState(() {
                        _start = TimeOfDay(
                          hour: start.hour,
                          minute: start.minute,
                        );
                        _end = TimeOfDay(hour: end.hour, minute: end.minute);
                        _slotSelected = true;
                      });
                    },
                  ),
                ),
                if (_slotSelected)
                  SizedBox(
                    width: 260,
                    child: DropdownButtonFormField<int>(
                      initialValue: _end.hour * 60 + _end.minute,
                      decoration: const InputDecoration(
                        labelText: 'Horário de término',
                        prefixIcon: Icon(Icons.logout),
                        helperText:
                            'Mínimo de $_minDurationMinutes min; acréscimos de $_timeIncrementMinutes min.',
                      ),
                      items: _endTimes().map((minutes) {
                        final available = _rangeAvailable(
                          _dateTime(_start),
                          DateTime(
                            _day.year,
                            _day.month,
                            _day.day,
                            minutes ~/ 60,
                            minutes % 60,
                          ),
                        );
                        return DropdownMenuItem<int>(
                          value: minutes,
                          enabled: available,
                          child: Text(
                            '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}${available ? '' : ' · indisponível'}',
                          ),
                        );
                      }).toList(),
                      onChanged: (value) {
                        if (value == null) return;
                        setState(
                          () => _end = TimeOfDay(
                            hour: value ~/ 60,
                            minute: value % 60,
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<int> _endTimes() {
    final start = _start.hour * 60 + _start.minute;
    final minimum = _minDurationMinutes.clamp(60, 1440).toInt();
    return List.generate(
      ((24 * 60 - start - minimum) ~/ _timeIncrementMinutes) + 1,
      (index) => start + minimum + index * _timeIncrementMinutes,
    ).where((minutes) => minutes < 24 * 60).toList();
  }

  List<int> _startTimes() => List.generate(
    ((23 * 60 - 7 * 60) ~/ _timeIncrementMinutes) + 1,
    (index) => 7 * 60 + index * _timeIncrementMinutes,
  ).where((minutes) => minutes < 23 * 60).toList();

  bool _rangeAvailable(DateTime start, DateTime end) {
    if (!end.isAfter(start)) return false;
    final now = DateTime.now();
    if (start.year == now.year &&
        start.month == now.month &&
        start.day == now.day &&
        !start.isAfter(now)) {
      return false;
    }
    final field = _fields.firstWhere(
      (item) => item['id'] == _selectedField,
      orElse: () => const <String, dynamic>{},
    );
    final quantity = (field['quantity'] as num?)?.toInt() ?? 1;
    final overlapping = _busySlots.where((slot) {
      if (slot['field_id'] != _selectedField) return false;
      final from = DateTime.tryParse('${slot['starts_at']}')?.toLocal();
      final to = DateTime.tryParse('${slot['ends_at']}')?.toLocal();
      return from != null &&
          to != null &&
          start.isBefore(to) &&
          end.isAfter(from);
    }).length;
    return overlapping < quantity;
  }

  Widget _summaryPanel(Map<String, dynamic> field, double price) {
    final hours =
        (_end.hour * 60 + _end.minute - _start.hour * 60 - _start.minute) / 60;
    final extraTotal = _extras
        .where((e) => _selectedExtras.contains('${e['id']}'))
        .fold<double>(
          0,
          (sum, e) =>
              sum +
              (((e['price'] as num?)?.toDouble() ?? 0) *
                  (e['pricing_mode'] == 'hourly' ? hours : 1)),
        );
    return Card(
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
              'R\$ ${(price * hours + extraTotal).toStringAsFixed(2).replaceAll('.', ',')}',
            ),
            if (_extras.isNotEmpty) ...[
              const Divider(height: 24),
              const Text(
                'Serviços opcionais',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              ..._extras.map(
                (extra) => CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _selectedExtras.contains('${extra['id']}'),
                  onChanged: (value) => setState(() {
                    if (value == true) {
                      _selectedExtras.add('${extra['id']}');
                    } else {
                      _selectedExtras.remove('${extra['id']}');
                    }
                  }),
                  title: Text('${extra['name']}'),
                  subtitle: Text(
                    '${extra['pricing_mode'] == 'hourly' ? 'Por hora' : 'Valor fixo'} · R\$ ${extra['price']}',
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _saving || _holderCpf.text.trim().isEmpty
                    ? null
                    : () async {
                        if (!_slotSelected) {
                          _message(
                            'Selecione um horário disponível para continuar.',
                          );
                          return;
                        }
                        if (_participantsConfirmed &&
                            _participants.isNotEmpty) {
                          await _reserve();
                        } else {
                          setState(() => _activeStep = 2);
                          if (await _showParticipantStep()) {
                            _participantsConfirmed = true;
                            await _reserve();
                          }
                        }
                      },
                child: const Text('Continuar'),
              ),
            ),
          ],
        ),
      ),
    );
  }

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
          if (_participants.length > 1)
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
                  setState(() => _paymentSplit = value ?? 'holder'),
            )
          else
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.payments_outlined),
              title: Text('Pagamento pelo titular'),
              subtitle: Text('Adicione outro participante para dividir.'),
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
          if (_holderName.text.trim().isNotEmpty ||
              _participants.isNotEmpty) ...[
            const Divider(height: 22),
            const Text(
              'Participantes da reserva',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            if (_holderName.text.trim().isNotEmpty)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.person),
                title: Text(_holderName.text.trim()),
                subtitle: const Text('Titular'),
              ),
            ..._participants.map((participant) {
              final name = participant.name.text.trim().isEmpty
                  ? 'Participante pendente'
                  : participant.name.text.trim();
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.person_outline),
                title: Text(name),
                subtitle: Text(
                  participant.found
                      ? 'Convocação enviada'
                      : 'Pré-cadastro pendente',
                ),
                trailing: participant.email.text.trim().isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Enviar por WhatsApp',
                        icon: const Icon(Icons.chat_outlined),
                        onPressed: () async {
                          final uri = Uri.parse(
                            'https://wa.me/?text=${Uri.encodeComponent('Olá $name! Você foi convidado para esta reserva no ServiceHub.')}',
                          );
                          await launchUrl(
                            uri,
                            mode: LaunchMode.externalApplication,
                          );
                        },
                      ),
              );
            }),
          ],
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () async {
              _participantsConfirmed = false;
              setState(() => _activeStep = 2);
              if (await _showParticipantStep()) {
                _participantsConfirmed = true;
                if (mounted) setState(() {});
              }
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
      final extras = await _api.getMap(
        '/sports/units/${widget.unitId}/extras/public',
      );
      if (!mounted) return;
      final data = result['fields'];
      setState(() {
        _fields = (data as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList();
        _extras = (extras['items'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList();
        _selectedField =
            widget.initialFieldId != null &&
                _fields.any((field) => field['id'] == widget.initialFieldId)
            ? widget.initialFieldId
            : _fields.isEmpty
            ? null
            : _fields.first['id'] as String?;
        _minDurationMinutes =
            (result['min_duration_minutes'] as num?)?.toInt() ?? 60;
        _timeIncrementMinutes =
            (result['time_increment_minutes'] as num?)?.toInt() ?? 10;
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
    final field = _fields.firstWhere(
      (item) => item['id'] == _selectedField,
      orElse: () => <String, dynamic>{},
    );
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
        'extra_service_ids': _selectedExtras.toList(),
      }, token);
      if (!mounted) return;
      final reservationId = created['id']?.toString();
      if (reservationId != null && reservationId.isNotEmpty) {
        await _saveParticipants(reservationId, token);
        final participantRecords = (await _api.getAuthorized(
          '/sports/reservations/$reservationId/participants',
          token,
        )).whereType<Map<String, dynamic>>().toList();
        if (!mounted) return;
        if (mounted) setState(() => _activeStep = 3);
        await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => SportsPaymentPage(
              reservationId: reservationId,
              token: token,
              fieldName: '${field['name'] ?? 'Campo'}',
              startsAt: start,
              endsAt: end,
              totalAmount: (created['total_amount'] as num?)?.toDouble() ?? 0,
              operatorMode: widget.operatorMode,
              participantRecords: participantRecords,
              fieldDescription: '${field['description'] ?? ''}',
            ),
          ),
        );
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
      if (widget.operatorMode && mounted) {
        Navigator.of(context).pop(true);
      }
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
      if (widget.operatorMode)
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

  Future<Map<String, dynamic>?> _lookupCustomer(
    String cpf, {
    String? email,
  }) async {
    final digits = cpf.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 11) {
      throw Exception('Informe um CPF válido para pesquisar.');
    }
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null) throw Exception('Sessão expirada.');
    final response = await _api.getAuthorizedMap(
      '/sports/customers/lookup?cpf=$digits',
      token,
    );
    if (response['found'] != true) return null;
    return (response['customer'] as Map?)?.cast<String, dynamic>();
  }

  Future<void> _lookupHolderCustomer() async {
    if (_lookingUpHolder) return;
    setState(() => _lookingUpHolder = true);
    try {
      final customer = await _lookupCustomer(
        _holderCpf.text,
        email: _holderEmail.text,
      );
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
      final customer = await _lookupCustomer(
        draft.cpf.text,
        email: draft.email.text,
      );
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

  Future<void> _preRegisterDraft({
    required String cpf,
    required String name,
    required String email,
    String? phone,
  }) async {
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null) throw Exception('Sessão expirada.');
    final result = await _api.postAuthorized('/sports/customers/pre-register', {
      'cpf': cpf,
      'name': name,
      'email': email,
      if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
    }, token);
    final customer = (result['customer'] as Map?)?.cast<String, dynamic>();
    if (customer == null)
      throw Exception('Não foi possível validar o cliente.');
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
                              suffixIcon: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Buscar cliente',
                                    onPressed: searching
                                        ? null
                                        : () => _lookupParticipantCustomer(
                                            participant,
                                          ),
                                    icon: searching
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(Icons.search),
                                  ),
                                  IconButton(
                                    tooltip: 'Remover participante',
                                    icon: const Icon(Icons.close),
                                    onPressed: () => setSheetState(() {
                                      final removed = _participants.removeAt(
                                        index,
                                      );
                                      removed.dispose();
                                    }),
                                  ),
                                ],
                              ),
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
                if (_participants.length > 1)
                  DropdownButtonFormField<String>(
                    initialValue: _paymentSplit,
                    decoration: const InputDecoration(
                      labelText: 'Pagamento dividido',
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
                        setSheetState(() => _paymentSplit = value ?? 'holder'),
                  )
                else
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.payments_outlined),
                    title: Text('Pagamento pelo titular'),
                    subtitle: Text(
                      'Adicione outro participante para habilitar o pagamento dividido.',
                    ),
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
                    onPressed: () => setSheetState(() {
                      _participantsConfirmed = false;
                      _participants.add(_ParticipantDraft());
                    }),
                    icon: const Icon(Icons.person_add_alt_1),
                    label: const Text('Adicionar participante'),
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: () async {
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
                      final participantCpf = participant.cpf.text.replaceAll(
                        RegExp(r'\D'),
                        '',
                      );
                      final holderCpf = _holderCpf.text.replaceAll(
                        RegExp(r'\D'),
                        '',
                      );
                      if (participantCpf.isNotEmpty &&
                          (participantCpf == holderCpf ||
                              _participants
                                      .where(
                                        (other) =>
                                            other.cpf.text.replaceAll(
                                              RegExp(r'\D'),
                                              '',
                                            ) ==
                                            participantCpf,
                                      )
                                      .length >
                                  1)) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Este CPF já foi adicionado a esta reserva.',
                            ),
                          ),
                        );
                        return;
                      }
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
                    // Do this before creating the reservation. A duplicate
                    // phone/e-mail or an invalid pre-registration must never
                    // leave an orphan reservation behind.
                    try {
                      setSheetState(() => _saving = true);
                      if (widget.operatorMode) {
                        await _preRegisterDraft(
                          cpf: _holderCpf.text.trim(),
                          name: _holderName.text.trim(),
                          email: _holderEmail.text.trim(),
                          phone: _holderPhone.text.trim(),
                        );
                      }
                      for (final participant in _participants) {
                        await _preRegisterDraft(
                          cpf: participant.cpf.text.trim(),
                          name: participant.name.text.trim(),
                          email: participant.email.text.trim(),
                          phone: participant.phone.text.trim(),
                        );
                      }
                      if (sheetContext.mounted) {
                        Navigator.pop(sheetContext, true);
                      }
                    } catch (error) {
                      if (sheetContext.mounted) {
                        ScaffoldMessenger.of(
                          sheetContext,
                        ).showSnackBar(SnackBar(content: Text('$error')));
                      }
                    } finally {
                      if (sheetContext.mounted)
                        setSheetState(() => _saving = false);
                    }
                  },
                  child: const Text('Continuar para pagamento'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (confirmed == true && mounted) setState(() {});
    return confirmed == true;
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

/// Etapa de pagamento compartilhada por cliente, gestor e operador.
/// O provedor ainda é simulado no MVP; a tela já mantém o contrato de método.
class SportsPaymentPage extends StatefulWidget {
  final String reservationId;
  final String token;
  final String fieldName;
  final DateTime startsAt;
  final DateTime endsAt;
  final double totalAmount;
  final bool operatorMode;
  final List<Map<String, dynamic>> participantRecords;
  final String fieldDescription;

  const SportsPaymentPage({
    super.key,
    required this.reservationId,
    required this.token,
    required this.fieldName,
    required this.startsAt,
    required this.endsAt,
    required this.totalAmount,
    required this.operatorMode,
    required this.participantRecords,
    required this.fieldDescription,
  });

  @override
  State<SportsPaymentPage> createState() => _SportsPaymentPageState();
}

class _SportsPaymentPageState extends State<SportsPaymentPage> {
  final _api = ApiService();
  String _method = 'pix';
  String _split = 'holder';
  bool _submitting = false;
  final _transaction = TextEditingController();

  @override
  void dispose() {
    _transaction.dispose();
    super.dispose();
  }

  String _money(double value) =>
      'R\$ ${value.toStringAsFixed(2).replaceAll('.', ',')}';

  String _dateTime(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')} · ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  String get _bookingNumber =>
      'RES-${widget.reservationId.replaceAll('-', '').substring(0, 8).toUpperCase()}';

  Future<void> _confirmPayment() async {
    if (_submitting) return;
    if (_split == 'split' && widget.participantRecords.length > 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No pagamento dividido, use “Pagar” em cada participante.',
          ),
        ),
      );
      return;
    }
    setState(() => _submitting = true);
    try {
      await _api
          .postAuthorized('/sports/reservations/${widget.reservationId}/pay', {
            'method': _method,
            if (_transaction.text.trim().isNotEmpty)
              'transaction_number': _transaction.text.trim(),
          }, widget.token);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() => _submitting = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Future<void> _payParticipant(Map<String, dynamic> participant) async {
    final id = participant['id']?.toString();
    if (id == null || id.isEmpty || _submitting) return;
    setState(() => _submitting = true);
    try {
      await _api
          .postAuthorized('/sports/reservations/${widget.reservationId}/pay', {
            'method': _method,
            'participant_id': id,
            if (_transaction.text.trim().isNotEmpty)
              'transaction_number': _transaction.text.trim(),
          }, widget.token);
      if (!mounted) return;
      setState(() {
        participant['payment_status'] = 'paid';
        participant['payment_method'] = _method;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pagamento do participante registrado.')),
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _shareParticipant(Map<String, dynamic> participant) async {
    final name = participant['name'] ?? 'participante';
    final amount = (participant['payment_amount'] as num? ?? 0).toDouble();
    final uri = Uri.parse(
      'https://wa.me/?text=${Uri.encodeComponent('Olá $name! Sua participação na reserva ${widget.reservationId} ficou em ${_money(amount)}. Acesse o ServiceHub para pagar e confirmar sua presença.')}',
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Widget _step(String number, String label, bool active) => Expanded(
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
        const SizedBox(height: 4),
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

  @override
  Widget build(BuildContext context) {
    final perPerson = widget.participantRecords.isEmpty
        ? widget.totalAmount
        : widget.totalAmount / widget.participantRecords.length;
    final wide = MediaQuery.sizeOf(context).width >= 820;
    final payment = Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Forma de pagamento',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Card(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Resumo da reserva ${_bookingNumber}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    Text('Campo: ${widget.fieldName}'),
                    Text(
                      'Data: ${_dateTime(widget.startsAt)} até ${_dateTime(widget.endsAt)}',
                    ),
                    if (widget.fieldDescription.trim().isNotEmpty)
                      Text(widget.fieldDescription),
                    Text('Participantes: ${widget.participantRecords.length}'),
                    const Divider(),
                    Text(
                      'Total da reserva: ${_money(widget.totalAmount)}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in const [
                  ('pix', 'PIX'),
                  ('credit_card', 'Cartão de crédito'),
                  ('debit_card', 'Cartão de débito'),
                  ('cash', 'No estabelecimento'),
                ])
                  ChoiceChip(
                    label: Text(item.$2),
                    selected: _method == item.$1,
                    onSelected: (_) => setState(() => _method = item.$1),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (widget.participantRecords.length > 1)
              DropdownButtonFormField<String>(
                initialValue: _split,
                decoration: const InputDecoration(
                  labelText: 'Pagamento dividido',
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
                    setState(() => _split = value ?? 'holder'),
              )
            else
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.person_outline),
                title: Text('Pagamento pelo titular'),
              ),
            if (_method == 'credit_card' ||
                _method == 'debit_card' ||
                _method == 'cash') ...[
              const SizedBox(height: 10),
              TextField(
                controller: _transaction,
                decoration: const InputDecoration(
                  labelText: 'Número da transação (opcional)',
                  prefixIcon: Icon(Icons.receipt_long_outlined),
                ),
              ),
            ],
            if (_method == 'pix') ...[
              const SizedBox(height: 10),
              Center(
                child: QrImageView(
                  data: 'servicehub://sports/${widget.reservationId}',
                  size: 132,
                ),
              ),
              const Center(
                child: Text(
                  'PIX simulado — copie o código ou envie o QR pelo WhatsApp.',
                ),
              ),
            ],
            const SizedBox(height: 16),
            if (widget.participantRecords.isNotEmpty)
              ...widget.participantRecords.map(
                (participant) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.person_outline),
                  title: Text('${participant['name'] ?? 'Participante'}'),
                  subtitle: Text(
                    _split == 'holder'
                        ? 'Incluído no pagamento do titular'
                        : _money(
                            (participant['payment_amount'] as num? ?? perPerson)
                                .toDouble(),
                          ),
                  ),
                  trailing: Wrap(
                    spacing: 4,
                    children: [
                      if (participant['payment_status'] != 'paid')
                        IconButton(
                          tooltip: 'Pagar participante',
                          onPressed: _submitting
                              ? null
                              : () => _payParticipant(participant),
                          icon: const Icon(Icons.payment_outlined),
                        ),
                      if ((participant['email'] ?? '').toString().isNotEmpty)
                        IconButton(
                          tooltip: 'Enviar por WhatsApp',
                          onPressed: () => _shareParticipant(participant),
                          icon: const Icon(Icons.chat_outlined),
                        ),
                      Chip(
                        label: Text(
                          participant['payment_status'] == 'paid'
                              ? 'Pago'
                              : (participant['status'] == 'pending_registration'
                                    ? 'Cadastro pendente'
                                    : participant['status'] == 'invite_sent'
                                    ? 'Convocação enviada'
                                    : 'Pagamento pendente'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
              ),
              onPressed: _submitting ? null : _confirmPayment,
              icon: _submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check_circle_outline),
              label: Text(
                _submitting ? 'Registrando...' : 'Confirmar pagamento',
              ),
            ),
          ],
        ),
      ),
    );
    final summary = Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Resumo da reserva',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const Divider(height: 24),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.sports_soccer),
              title: Text(widget.fieldName),
              subtitle: Text(
                '${_dateTime(widget.startsAt)} → ${_dateTime(widget.endsAt)}',
              ),
            ),
            if (widget.fieldDescription.trim().isNotEmpty) ...[
              const Divider(height: 20),
              Text(widget.fieldDescription),
            ],
            const Divider(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Total da reserva'),
                Text(
                  _money(widget.totalAmount),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text('O pagamento é simulado neste ambiente.'),
          ],
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Pagamento da reserva'),
        leading: BackButton(onPressed: () => Navigator.pop(context, false)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
        children: [
          Text(
            'Reserva $_bookingNumber',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          Text('Pagamento', style: Theme.of(context).textTheme.headlineMedium),
          const Text(
            'Escolha quem paga e acompanhe o status dos participantes.',
          ),
          const SizedBox(height: 18),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  _step('1', 'Data e horário', true),
                  _stepLine(),
                  _step('2', 'Participantes', true),
                  _stepLine(),
                  _step('3', 'Pagamento', true),
                  _stepLine(),
                  _step('4', 'Confirmação', false),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: payment),
                const SizedBox(width: 16),
                SizedBox(width: 340, child: summary),
              ],
            )
          else ...[
            summary,
            const SizedBox(height: 12),
            payment,
          ],
        ],
      ),
    );
  }
}
