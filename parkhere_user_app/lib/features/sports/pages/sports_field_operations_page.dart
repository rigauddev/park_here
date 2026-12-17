import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';
import 'sports_partner_reservations_page.dart';
import 'sports_field_booking_page.dart';
import 'sports_reservation_details_page.dart';

class SportsFieldOperationsPage extends StatefulWidget {
  final String unitId;
  final String unitName;
  const SportsFieldOperationsPage({
    super.key,
    required this.unitId,
    required this.unitName,
  });
  @override
  State<SportsFieldOperationsPage> createState() =>
      _SportsFieldOperationsPageState();
}

class _SportsFieldOperationsPageState extends State<SportsFieldOperationsPage> {
  final _api = ApiService();
  final _search = TextEditingController();
  List<Map<String, dynamic>> _fields = [];
  List<Map<String, dynamic>> _reservations = [];
  final Map<String, List<Map<String, dynamic>>> _reservationsByDay = {};
  DateTime _day = DateTime.now();
  String _status = 'Todos';
  String _type = 'Todos';
  bool _loading = true;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _load();
    // MVP realtime: refresh the operational board without interrupting the
    // operator. This can later be replaced by WebSocket/SSE events.
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) _load(showLoading: false);
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<String> _token() async {
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null) throw Exception('Sessão expirada.');
    return token;
  }

  String _dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  DateTime _parse(dynamic value) =>
      DateTime.tryParse('$value')?.toLocal() ?? _day;
  String _time(dynamic value) {
    final d = _parse(value);
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  String _money(dynamic value) =>
      'R\$ ${(value as num? ?? 0).toStringAsFixed(2).replaceAll('.', ',')}';
  void _message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _copyPublicUrl() async {
    final url =
        'https://servicehub.servehttp.com/sports/units/${widget.unitId}';
    await Clipboard.setData(ClipboardData(text: url));
    _message('URL pública copiada: $url');
  }

  Future<void> _load({bool showLoading = true}) async {
    if (showLoading) setState(() => _loading = true);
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
        _reservationsByDay[_dateKey(_day)] = _reservations;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      _message('Não foi possível carregar a operação: $error');
    }
  }

  List<Map<String, dynamic>> get _active =>
      _reservations.where((r) {
          final now = DateTime.now();
          return {
                'pending',
                'confirmed',
                'checked_in',
              }.contains('${r['status']}') &&
              _parse(r['starts_at']).isBefore(now) &&
              _parse(r['ends_at']).isAfter(now);
        }).toList()
        ..sort((a, b) => _parse(a['ends_at']).compareTo(_parse(b['ends_at'])));

  Duration? get _nextEnding {
    final now = DateTime.now();
    final dates =
        _reservations
            .where(
              (r) =>
                  {
                    'pending',
                    'confirmed',
                    'checked_in',
                  }.contains('${r['status']}') &&
                  _parse(r['ends_at']).isAfter(now),
            )
            .map((r) => _parse(r['ends_at']))
            .toList()
          ..sort();
    return dates.isEmpty ? null : dates.first.difference(now);
  }

  String _fieldName(dynamic id) =>
      _fields.firstWhere(
            (f) => f['id'] == id,
            orElse: () => const {'name': 'Campo/quadra'},
          )['name']
          as String? ??
      'Campo/quadra';

  List<Map<String, dynamic>> get _filteredFields {
    final q = _search.text.trim().toLowerCase();
    return _fields.where((f) {
      final blocked = f['is_blocked'] == true;
      final type = '${f['field_type'] ?? ''}';
      return (_status == 'Todos' ||
              (_status == 'Indisponível' ? blocked : !blocked)) &&
          (_type == 'Todos' || type == _type) &&
          (q.isEmpty || '${f['name']} $type'.toLowerCase().contains(q));
    }).toList();
  }

  Future<void> _transition(String id, String action) async {
    try {
      await _api.postAuthorized(
        '/sports/reservations/$id/$action',
        {},
        await _token(),
      );
      _message(
        action == 'checkin' ? 'Check-in confirmado.' : 'Checkout confirmado.',
      );
      _load();
    } catch (error) {
      _message('$error');
    }
  }

  Future<void> _openNewReservation({Map<String, dynamic>? slot}) async {
    final start = slot == null ? null : _parse(slot['starts_at']);
    final end = slot == null ? null : _parse(slot['ends_at']);
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SportsFieldBookingPage(
          unitId: widget.unitId,
          unitName: widget.unitName,
          operatorMode: true,
          initialFieldId: slot?['field_id']?.toString(),
          initialDay: start,
          initialStart: start == null ? null : TimeOfDay.fromDateTime(start),
          initialEnd: end == null ? null : TimeOfDay.fromDateTime(end),
        ),
      ),
    );
    if (mounted) await _load();
  }

  void _showReservationDetails(Map<String, dynamic> reservation) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SportsReservationDetailsPage(reservation: reservation),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final next = _nextEnding;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Operação de campos e quadras'),
        actions: [
          IconButton(
            tooltip: 'Abrir reservas',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => SportsPartnerReservationsPage(
                  unitId: widget.unitId,
                  unitName: widget.unitName,
                ),
              ),
            ),
            icon: const Icon(Icons.calendar_month_outlined),
          ),
          IconButton(
            tooltip: 'Copiar URL pública do serviço',
            onPressed: _copyPublicUrl,
            icon: const Icon(Icons.link),
          ),
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  Text(
                    widget.unitName,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const Text(
                    'Disponibilidade, reservas e encerramento em tempo real',
                  ),
                  const SizedBox(height: 16),
                  _summary(next),
                  const SizedBox(height: 12),
                  _filters(),
                  const SizedBox(height: 12),
                  if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 5, child: _calendar()),
                        const SizedBox(width: 12),
                        Expanded(flex: 5, child: _timeline()),
                      ],
                    )
                  else ...[
                    _calendar(),
                    const SizedBox(height: 12),
                    _timeline(),
                  ],
                  const SizedBox(height: 16),
                  _fieldsCard(),
                  const SizedBox(height: 16),
                  if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _activeCard()),
                        const SizedBox(width: 12),
                        Expanded(child: _reservationsTable()),
                      ],
                    )
                  else ...[
                    _activeCard(),
                    const SizedBox(height: 16),
                    _reservationsTable(),
                  ],
                  const SizedBox(height: 16),
                  _pendingCard(),
                ],
              ),
            ),
    );
  }

  Widget _summary(Duration? next) {
    final available = _fields
        .where((f) => f['is_active'] != false && f['is_blocked'] != true)
        .length;
    Widget metric(String label, Object value, IconData icon, Color color) =>
        Container(
          width: 190,
          margin: const EdgeInsets.only(right: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: color.withValues(alpha: .08),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withValues(alpha: .18)),
          ),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: .14),
                foregroundColor: color,
                child: Icon(icon),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
                    Text(
                      '$value',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
    return SizedBox(
      height: 108,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          metric('Campos ativos', available, Icons.sports_soccer, Colors.green),
          metric('Em uso agora', _active.length, Icons.groups, Colors.blue),
          metric(
            'Próximo encerramento',
            next == null ? '—' : '${next.inMinutes.clamp(0, 999)} min',
            Icons.schedule,
            Colors.orange,
          ),
          metric(
            'Reservas hoje',
            _reservations.length,
            Icons.event,
            Colors.indigo,
          ),
        ],
      ),
    );
  }

  Widget _filters() => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          DropdownButton<String>(
            value: _status,
            items: const [
              'Todos',
              'Disponível',
              'Indisponível',
            ].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
            onChanged: (v) => setState(() => _status = v ?? 'Todos'),
          ),
          DropdownButton<String>(
            value: _type,
            items: <String>{
              'Todos',
              ..._fields.map((f) => '${f['field_type']}'),
            }.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
            onChanged: (v) => setState(() => _type = v ?? 'Todos'),
          ),
          SizedBox(
            width: 240,
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Campo, quadra ou cliente',
                isDense: true,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _calendar() {
    final first = DateTime(_day.year, _day.month, 1);
    final days = DateTime(_day.year, _day.month + 1, 0).day;
    final offset = first.weekday % 7;
    final booked = _reservationsByDay.values
        .expand((rows) => rows)
        .where(
          (r) =>
              _parse(r['starts_at']).month == _day.month &&
              _parse(r['starts_at']).year == _day.year,
        )
        .map((r) => _parse(r['starts_at']).day)
        .toSet();
    final weekdays = ['Dom', 'Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb']
        .map<Widget>(
          (d) => Expanded(
            child: Center(
              child: Text(
                d,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        )
        .toList();
    final cells = List<Widget>.generate(offset + days, (i) {
      if (i < offset) return const SizedBox.shrink();
      final day = i - offset + 1;
      final selected = day == _day.day;
      final has = booked.contains(day);
      return InkWell(
        onTap: () {
          setState(() => _day = DateTime(_day.year, _day.month, day));
          _load();
        },
        borderRadius: BorderRadius.circular(8),
        child: Container(
          decoration: BoxDecoration(
            color: selected
                ? Colors.blue
                : has
                ? Colors.green.withValues(alpha: .12)
                : null,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '$day',
                style: TextStyle(
                  color: selected ? Colors.white : null,
                  fontWeight: has || selected ? FontWeight.bold : null,
                ),
              ),
              if (has)
                Icon(
                  Icons.circle,
                  size: 6,
                  color: selected ? Colors.white : Colors.green,
                ),
            ],
          ),
        ),
      );
    });
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: () {
                    setState(
                      () => _day = DateTime(_day.year, _day.month - 1, 1),
                    );
                    _load();
                  },
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      '${_month(_day.month)} ${_day.year}',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () {
                    setState(
                      () => _day = DateTime(_day.year, _day.month + 1, 1),
                    );
                    _load();
                  },
                  icon: const Icon(Icons.chevron_right),
                ),
                const Text('Mês'),
              ],
            ),
            const SizedBox(height: 8),
            Row(children: weekdays),
            const SizedBox(height: 6),
            GridView.count(
              crossAxisCount: 7,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
              children: cells,
            ),
            const SizedBox(height: 10),
            const Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                Text('🟢 Confirmada'),
                Text('🔵 Pendente'),
                Text('⚪ Disponível'),
                Text('🔴 Indisponível'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _timeline() {
    final slots = List.generate(17, (i) => 7 + i);
    return Card(
      child: SizedBox(
        height: 520,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${_weekday(_day.weekday)}, ${_day.day} de ${_month(_day.month)}',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: ListView(
                  children: slots.map((hour) {
                    final reservations = _reservations
                        .where(
                          (r) =>
                              _parse(r['starts_at']).hour <= hour &&
                              _parse(r['ends_at']).hour > hour,
                        )
                        .toList();
                    final reservation = reservations.firstOrNull;
                    final label = reservations.isEmpty
                        ? '+ Criar reserva'
                        : reservations
                              .map(
                                (r) =>
                                    '${r['status'] == 'confirmed' ? 'Confirmada' : 'Pendente'} · ${_fieldName(r['field_id'])}',
                              )
                              .join(' | ');
                    return InkWell(
                      onTap: reservation == null
                          ? () => _openNewReservation(
                              slot: {
                                'field_id': _fields.isEmpty
                                    ? null
                                    : _fields.first['id'],
                                'starts_at': DateTime(
                                  _day.year,
                                  _day.month,
                                  _day.day,
                                  hour,
                                ).toIso8601String(),
                                'ends_at': DateTime(
                                  _day.year,
                                  _day.month,
                                  _day.day,
                                  hour + 1,
                                ).toIso8601String(),
                              },
                            )
                          : null,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 5),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: reservation == null
                              ? null
                              : reservation['status'] == 'confirmed'
                              ? Colors.green.withValues(alpha: .15)
                              : Colors.blue.withValues(alpha: .12),
                          border: Border.all(
                            color: reservation == null
                                ? Colors.blue.withValues(alpha: .4)
                                : Colors.transparent,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 44,
                              child: Text(
                                '${hour.toString().padLeft(2, '0')}:00',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                label,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: reservation == null
                                      ? Colors.blue
                                      : null,
                                  fontWeight: reservation != null
                                      ? FontWeight.w600
                                      : null,
                                ),
                              ),
                            ),
                            if (reservations.any(
                              (r) => r['status'] == 'confirmed',
                            ))
                              const Icon(
                                Icons.check_circle,
                                color: Colors.green,
                                size: 18,
                              ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fieldsCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Campos e quadras ativos',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
          ),
          const SizedBox(height: 10),
          if (_filteredFields.isEmpty) const Text('Nenhum espaço encontrado.'),
          ..._filteredFields.map<Widget>(
            (field) => ListTile(
              onTap: () => _openNewReservation(slot: {'field_id': field['id']}),
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                field['is_blocked'] == true ? Icons.block : Icons.sports_soccer,
                color: field['is_blocked'] == true ? Colors.red : Colors.green,
              ),
              title: Text(field['name'] as String? ?? 'Campo'),
              subtitle: Text(
                '${field['field_type']} · ${_money(field['price_per_hour'])}/h',
              ),
              trailing: Chip(
                label: Text(
                  field['is_blocked'] == true ? 'Indisponível' : 'Disponível',
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _activeCard() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Reservas ativas (em uso agora)',
        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
      ),
      const SizedBox(height: 8),
      if (_active.isEmpty)
        const Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text('Nenhum campo em uso neste momento.'),
          ),
        ),
      ..._active.map<Widget>((r) {
        final remaining = _parse(r['ends_at']).difference(DateTime.now());
        return Card(
          child: ListTile(
            onTap: () => _showReservationDetails(r),
            leading: const Icon(Icons.sports_soccer, color: Colors.green),
            title: Text(_fieldName(r['field_id'])),
            subtitle: Text(
              '${_time(r['starts_at'])} – ${_time(r['ends_at'])} · faltam ${remaining.inMinutes.clamp(0, 999)} min',
            ),
            trailing: Wrap(
              spacing: 4,
              children: [
                TextButton(
                  onPressed: () => _showReservationDetails(r),
                  child: const Text('Detalhes'),
                ),
                TextButton(
                  onPressed: () => _transition(r['id'] as String, 'checkout'),
                  child: const Text('Checkout'),
                ),
              ],
            ),
          ),
        );
      }),
    ],
  );

  Widget _reservationsTable() {
    final rows = [
      ..._reservations,
    ]..sort((a, b) => _parse(a['starts_at']).compareTo(_parse(b['starts_at'])));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Reservas na sequência',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
            ),
            const SizedBox(height: 8),
            if (rows.isEmpty)
              const Text('Nenhuma reserva para o dia selecionado.'),
            ...rows.map(
              (r) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  child: Text(_time(r['starts_at']).substring(0, 2)),
                ),
                title: Text(
                  '${_fieldName(r['field_id'])} · ${_time(r['starts_at'])}–${_time(r['ends_at'])}',
                ),
                subtitle: Text(
                  'Titular: ${r['customer_name'] ?? r['customer_user_id'] ?? 'não informado'} · ${r['payment_status'] ?? 'pagamento pendente'}',
                ),
                trailing: OutlinedButton(
                  onPressed: () => _showReservationDetails(r),
                  child: const Text('Ver reserva'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pendingCard() {
    final pending = _reservations
        .where(
          (r) => r['status'] == 'pending' && r['recurrence_group_id'] != null,
        )
        .toList();
    if (pending.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Aguardando aprovação',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
        ),
        const SizedBox(height: 8),
        ...pending.map(
          (r) => Card(
            child: ListTile(
              leading: const Icon(Icons.schedule, color: Colors.orange),
              title: Text(_fieldName(r['field_id'])),
              subtitle: Text(
                '${_time(r['starts_at'])}–${_time(r['ends_at'])} · ${r['recurrence_group_id'] != null ? 'Recorrente' : 'Solicitação'}',
              ),
              trailing: FilledButton(
                onPressed: () async {
                  try {
                    await _api.postAuthorized(
                      '/sports/reservations/${r['id']}/approve',
                      {},
                      await _token(),
                    );
                    _message('Reserva aprovada.');
                    _load();
                  } catch (error) {
                    _message('$error');
                  }
                },
                child: const Text('Aprovar'),
              ),
            ),
          ),
        ),
      ],
    );
  }

  String _month(int m) => const [
    'Janeiro',
    'Fevereiro',
    'Março',
    'Abril',
    'Maio',
    'Junho',
    'Julho',
    'Agosto',
    'Setembro',
    'Outubro',
    'Novembro',
    'Dezembro',
  ][m - 1];
  String _weekday(int d) => const [
    'segunda',
    'terça',
    'quarta',
    'quinta',
    'sexta',
    'sábado',
    'domingo',
  ][d - 1];
}
