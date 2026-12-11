import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';
import 'sports_field_booking_page.dart';

/// Tela oficial de Reservas do parceiro. O protótipo HTML é apenas referência;
/// este widget é o layout responsivo usado no app.
class SportsPartnerReservationsPage extends StatefulWidget {
  final String unitId;
  final String unitName;

  const SportsPartnerReservationsPage({
    super.key,
    required this.unitId,
    required this.unitName,
  });

  @override
  State<SportsPartnerReservationsPage> createState() =>
      _SportsPartnerReservationsPageState();
}

class _SportsPartnerReservationsPageState
    extends State<SportsPartnerReservationsPage> {
  final _api = ApiService();
  DateTime _day = DateTime.now();
  bool _loading = true;
  List<Map<String, dynamic>> _fields = const [];
  List<Map<String, dynamic>> _reservations = const [];
  String? _fieldFilter;

  Future<String> _token() async {
    final access = (await LocalStorageService().getTokens())['access'];
    if (access == null) throw Exception('Sessão expirada.');
    return access;
  }

  String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  String _dateLabel(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final token = await _token();
      final fields = await _api.getAuthorized(
        '/sports/units/${widget.unitId}/fields',
        token,
      );
      final reservations = await _api.getAuthorized(
        '/sports/units/${widget.unitId}/calendar?day=${_dateKey(_day)}',
        token,
      );
      if (!mounted) return;
      setState(() {
        _fields = fields.whereType<Map<String, dynamic>>().toList();
        _reservations = reservations.whereType<Map<String, dynamic>>().toList();
        _loading = false;
        if (_fieldFilter != null &&
            !_fields.any((field) => field['id'] == _fieldFilter)) {
          _fieldFilter = null;
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDate: _day,
    );
    if (picked == null) return;
    setState(() => _day = picked);
    await _load();
  }

  Future<void> _export() async {
    final lines = <String>['Reserva,Campo,Início,Fim,Status,Pagamento'];
    for (final row in _filteredReservations) {
      lines.add(
        [
          row['id'] ?? '',
          _fieldName(row['field_id']),
          row['starts_at'] ?? '',
          row['ends_at'] ?? '',
          row['status'] ?? '',
          row['payment_status'] ?? '',
        ].map((value) => '"${'$value'.replaceAll('"', '""')}"').join(','),
      );
    }
    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Relatório copiado. Cole em uma planilha para exportar.',
          ),
        ),
      );
    }
  }

  List<Map<String, dynamic>> get _filteredReservations => _fieldFilter == null
      ? _reservations
      : _reservations.where((row) => row['field_id'] == _fieldFilter).toList();

  String _fieldName(dynamic fieldId) =>
      _fields
          .where((field) => field['id'] == fieldId)
          .map((field) => '${field['name']}')
          .firstOrNull ??
      'Campo';

  String _time(dynamic value) {
    final parsed = DateTime.tryParse('$value')?.toLocal();
    return parsed == null
        ? '--:--'
        : '${parsed.hour.toString().padLeft(2, '0')}:${parsed.minute.toString().padLeft(2, '0')}';
  }

  Color _statusColor(String? status) => switch (status) {
    'confirmed' => Colors.green,
    'checked_in' => Colors.blue,
    'completed' => Colors.grey,
    _ => Colors.orange,
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Reservas'),
        actions: [
          IconButton(
            tooltip: 'Exportar',
            onPressed: _export,
            icon: const Icon(Icons.download_outlined),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SportsFieldBookingPage(
                    unitId: widget.unitId,
                    unitName: widget.unitName,
                  ),
                ),
              ),
              icon: const Icon(Icons.add),
              label: const Text('Nova reserva'),
            ),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    widget.unitName,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  Text(
                    'Calendário e reservas do dia',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Selecione uma data para consultar horários, pagamentos e participantes.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 18),
                  _calendarHeader(),
                  const SizedBox(height: 16),
                  _daySummary(),
                  const SizedBox(height: 16),
                  _reservationSection(),
                ],
              ),
            ),
    );
  }

  Widget _calendarHeader() => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 12,
        children: [
          Text('Calendário', style: Theme.of(context).textTheme.titleLarge),
          OutlinedButton.icon(
            onPressed: _pickDay,
            icon: const Icon(Icons.calendar_month),
            label: Text(_dateLabel(_day)),
          ),
        ],
      ),
    ),
  );

  Widget _daySummary() => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= 900
          ? 3
          : constraints.maxWidth >= 560
          ? 2
          : 1;
      return GridView.count(
        crossAxisCount: columns,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 3.3,
        children: [
          _metric(
            'Reservas do dia',
            '${_filteredReservations.length}',
            Icons.event_available_outlined,
          ),
          _metric(
            'Confirmadas',
            '${_filteredReservations.where((row) => row['status'] == 'confirmed').length}',
            Icons.check_circle_outline,
          ),
          _metric(
            'Pendentes',
            '${_filteredReservations.where((row) => row['payment_status'] != 'paid').length}',
            Icons.schedule_outlined,
          ),
        ],
      );
    },
  );

  Widget _metric(String label, String value, IconData icon) => Card(
    child: ListTile(
      leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
      title: Text(label),
      subtitle: Text(value, style: Theme.of(context).textTheme.titleLarge),
    ),
  );

  Widget _reservationSection() {
    final rows = _filteredReservations;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 12,
              children: [
                Text(
                  'Reservas de ${_dateLabel(_day)}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                DropdownButton<String?>(
                  value: _fieldFilter,
                  hint: const Text('Todos os campos'),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Todos os campos'),
                    ),
                    ..._fields.map(
                      (field) => DropdownMenuItem<String?>(
                        value: field['id'] as String?,
                        child: Text('${field['name']}'),
                      ),
                    ),
                  ],
                  onChanged: (value) => setState(() => _fieldFilter = value),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (rows.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('Nenhuma reserva para esta data.')),
              ),
            ...rows.map(_reservationTile),
          ],
        ),
      ),
    );
  }

  Widget _reservationTile(Map<String, dynamic> row) {
    final color = _statusColor(row['status'] as String?);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: color.withValues(alpha: .06),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: .16),
          child: Icon(Icons.event, color: color),
        ),
        title: Text(
          '${row['id'] ?? 'Reserva'} · ${_fieldName(row['field_id'])}',
        ),
        subtitle: Text(
          '${_time(row['starts_at'])}–${_time(row['ends_at'])} · ${row['payment_status'] == 'paid' ? 'Pago' : 'Pagamento pendente'}',
        ),
        trailing: Wrap(
          spacing: 6,
          children: [
            Chip(label: Text('${row['status'] ?? 'pending'}')),
            IconButton(
              tooltip: 'Ver detalhes',
              onPressed: () => _showDetails(row),
              icon: const Icon(Icons.visibility_outlined),
            ),
          ],
        ),
      ),
    );
  }

  void _showDetails(Map<String, dynamic> row) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => Padding(
        padding: const EdgeInsets.all(24),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Detalhes da reserva',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              Text('Número: ${row['id']}'),
              Text('Campo: ${_fieldName(row['field_id'])}'),
              Text(
                'Horário: ${_time(row['starts_at'])}–${_time(row['ends_at'])}',
              ),
              Text('Pagamento: ${row['payment_status'] ?? 'pendente'}'),
              Text('Status: ${row['status'] ?? 'pending'}'),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Fechar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
