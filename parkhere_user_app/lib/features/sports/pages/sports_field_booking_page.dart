import 'package:flutter/material.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';
import 'sports_field_reservations_page.dart';

class SportsFieldBookingPage extends StatefulWidget {
  final String unitId;
  final String unitName;
  const SportsFieldBookingPage({
    super.key,
    required this.unitId,
    required this.unitName,
  });

  @override
  State<SportsFieldBookingPage> createState() => _SportsFieldBookingPageState();
}

class _SportsFieldBookingPageState extends State<SportsFieldBookingPage> {
  final _api = ApiService();
  List<Map<String, dynamic>> _fields = [];
  String? _selectedField;
  DateTime _day = DateTime.now();
  TimeOfDay _start = const TimeOfDay(hour: 18, minute: 0);
  TimeOfDay _end = const TimeOfDay(hour: 19, minute: 0);
  bool _loading = true;
  bool _saving = false;
  List<Map<String, dynamic>> _busySlots = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final result = await _api.getMap(
        '/sports/units/${widget.unitId}/fields/public',
      );
      if (!mounted) return;
      final data = result is Map ? result['fields'] : result;
      setState(() {
        _fields = (data as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList();
        _selectedField = _fields.isEmpty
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
      final data = result is Map ? result['reservations'] : result;
      setState(() => _busySlots = (data as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList());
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
    if (value != null && mounted)
      setState(() => start ? _start = value : _end = value);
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
      return busyStart != null && busyEnd != null &&
          start.isBefore(busyEnd) && end.isAfter(busyStart);
    });
    if (conflict) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Esse horário não está disponível para o campo selecionado.')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final token = (await LocalStorageService().getTokens())['access'];
      if (token == null) throw Exception('Sessão expirada.');
      await _api.postAuthorized('/sports/reservations', {
        'field_id': _selectedField,
        'starts_at': start.toUtc().toIso8601String(),
        'ends_at': end.toUtc().toIso8601String(),
      }, token);
      if (!mounted) return;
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
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _requestRecurring() async {
    if (_selectedField == null) return;
    final until = await showDatePicker(
      context: context,
      firstDate: _day.add(const Duration(days: 7)),
      lastDate: _day.add(const Duration(days: 366)),
      initialDate: _day.add(const Duration(days: 30)),
    );
    if (until == null) return;
    final start = _dateTime(_start);
    final end = _dateTime(_end);
    if (!end.isAfter(start)) return;
    try {
      final token = (await LocalStorageService().getTokens())['access'];
      if (token == null) throw Exception('Sessão expirada.');
      await _api.postAuthorized('/sports/reservations/recurring', {
        'field_id': _selectedField,
        'starts_at': start.toUtc().toIso8601String(),
        'ends_at': end.toUtc().toIso8601String(),
        'recurrence_until': _dateKey(until),
      }, token);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Solicitação recorrente enviada para aprovação do gestor.')),
        );
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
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
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Reserve seu horário',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _selectedField,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Campo',
                    border: OutlineInputBorder(),
                  ),
                  items: _fields
                      .map(
                        (field) => DropdownMenuItem(
                          value: field['id'] as String,
                          child: Text(
                            '${field['name']} · R\$ ${(field['price_per_hour'] as num? ?? 0).toStringAsFixed(2)}/h',
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setState(() => _selectedField = value),
                ),
                const SizedBox(height: 16),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.calendar_month_outlined),
                    title: const Text('Data'),
                    subtitle: Text(
                      '${_day.day.toString().padLeft(2, '0')}/${_day.month.toString().padLeft(2, '0')}/${_day.year}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _selectDate,
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: _timeTile(
                        'Início',
                        _start,
                        () => _selectTime(start: true),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _timeTile(
                        'Fim',
                        _end,
                        () => _selectTime(start: false),
                      ),
                    ),
                  ],
                ),
                if (_busySlots.any((slot) => slot['field_id'] == _selectedField))
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: Text(
                      'Alguns horários deste campo já estão reservados. Escolha outro horário disponível.',
                      style: TextStyle(color: Colors.orange, fontWeight: FontWeight.w600),
                    ),
                  ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _saving ? null : _reserve,
                  icon: const Icon(Icons.event_available),
                  label: Text(_saving ? 'Enviando...' : 'Reservar campo'),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _saving ? null : _requestRecurring,
                  icon: const Icon(Icons.repeat),
                  label: const Text('Reservar este horário toda semana'),
                ),
              ],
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
