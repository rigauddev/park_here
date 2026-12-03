import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';
import '../../../core/services/location_service.dart';
import '../../../core/widgets/form_input_formatters.dart';
import '../../partner_management/pages/barcode_scanner_page.dart';

class TourismOperationsPage extends StatefulWidget {
  final String? unitId;

  const TourismOperationsPage({super.key, this.unitId});
  @override
  State<TourismOperationsPage> createState() => _TourismOperationsPageState();
}

class _TourismOperationsPageState extends State<TourismOperationsPage> {
  String? _selectedDepartureId;
  final _api = ApiService();
  Future<List<Map<String, dynamic>>>? _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null) throw Exception('Sessão expirada.');
    final reservations = (await _api.getAuthorized(
      '/tourism/reservations',
      token,
    )).cast<Map<String, dynamic>>();
    if (widget.unitId == null) return reservations;
    return reservations
        .where(
          (reservation) => reservation['unit_id']?.toString() == widget.unitId,
        )
        .toList();
  }

  void _refresh() => setState(() => _future = _load());

  void _showPassengers(Map<String, dynamic> reservation) {
    final passengers = reservation['passengers'] as List<dynamic>? ?? const [];
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: ListView(
            shrinkWrap: true,
            children: [
              Text(
                'Passageiros · ${reservation['reservation_number'] ?? ''}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              if (passengers.isEmpty)
                const Text('Nenhum passageiro cadastrado.')
              else
                ...passengers.asMap().entries.map((entry) {
                  final passenger = entry.value is Map
                      ? Map<String, dynamic>.from(entry.value as Map)
                      : <String, dynamic>{'name': entry.value};
                  final state =
                      passenger['payment_status']?.toString() ??
                      reservation['payment_status']?.toString() ??
                      'pending';
                  final paid = state == 'paid';
                  return ListTile(
                    leading: Icon(
                      paid ? Icons.check_circle : Icons.schedule,
                      color: paid ? Colors.green : Colors.orange,
                    ),
                    title: Text(
                      passenger['name']?.toString() ??
                          'Passageiro ${entry.key + 1}',
                    ),
                    subtitle: Text(
                      'CPF: ${passenger['cpf'] ?? 'não informado'} · ${paid
                          ? 'Pagamento total'
                          : state == 'partial'
                          ? 'Pagamento parcial'
                          : 'Pagamento pendente'}',
                    ),
                  );
                }),
              const SizedBox(height: 12),
              if (!{
                'checked_in',
                'completed',
                'cancelled',
              }.contains(reservation['status']))
                OutlinedButton.icon(
                  onPressed: () async {
                    Navigator.pop(sheetContext);
                    await _addParticipants(reservation);
                  },
                  icon: const Icon(Icons.person_add_alt_1_outlined),
                  label: const Text('Incluir passageiros nesta reserva'),
                ),
              FilledButton(
                onPressed: () => Navigator.pop(sheetContext),
                child: const Text('Fechar'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _addParticipants(Map<String, dynamic> reservation) async {
    final fields = <List<TextEditingController>>[
      [
        TextEditingController(),
        TextEditingController(),
        TextEditingController(),
      ],
    ];
    final result = await showDialog<List<Map<String, String>>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            'Incluir passageiros · ${reservation['reservation_number'] ?? ''}',
          ),
          content: SizedBox(
            width: 620,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Os novos passageiros ficam aguardando pagamento até a confirmação do provedor.',
                  ),
                  const SizedBox(height: 12),
                  ...fields.asMap().entries.map((entry) {
                    final item = entry.value;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          SizedBox(
                            width: 210,
                            child: TextField(
                              controller: item[0],
                              decoration: InputDecoration(
                                labelText: 'Passageiro ${entry.key + 1}',
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 150,
                            child: TextField(
                              controller: item[1],
                              keyboardType: TextInputType.datetime,
                              decoration: const InputDecoration(
                                labelText: 'Nascimento',
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 140,
                            child: TextField(
                              controller: item[2],
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'CPF',
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setDialogState(
                        () => fields.add([
                          TextEditingController(),
                          TextEditingController(),
                          TextEditingController(),
                        ]),
                      ),
                      icon: const Icon(Icons.add),
                      label: const Text('Adicionar passageiro'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                final values = fields
                    .map(
                      (item) => {
                        'name': item[0].text.trim(),
                        'birth_date': item[1].text.trim(),
                        'cpf': item[2].text.trim(),
                      },
                    )
                    .toList();
                if (values.any(
                  (item) => item.values.any((value) => value.isEmpty),
                )) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Preencha nome, nascimento e CPF de todos os passageiros.',
                      ),
                    ),
                  );
                  return;
                }
                Navigator.pop(dialogContext, values);
              },
              child: const Text('Gerar pagamento'),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null) return;
    try {
      final response = await _api.postAuthorized(
        '/tourism/reservations/${reservation['id']}/participants',
        {'passengers': result},
        token,
      );
      if (!mounted) return;
      final intent = Map<String, dynamic>.from(
        response['payment_intent'] as Map? ?? {},
      );
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Pagamento aguardando confirmação'),
          content: Text(
            'Valor dos novos passageiros: R\$ ${((intent['amount'] as num?) ?? 0).toStringAsFixed(2)}. PIX e cartão serão processados pela integração de pagamento.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Entendi'),
            ),
          ],
        ),
      );
      _refresh();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível incluir passageiros: $error')),
      );
    }
  }

  Future<void> _checkin(Map<String, dynamic> reservation) async {
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null) return;
    final liters = TextEditingController(text: '0');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Confirmar embarque'),
        content: TextField(
          controller: liters,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Combustível usado (L)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Confirmar check-in'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _api.postAuthorized(
        '/tourism/reservations/${reservation['id']}/checkin',
        {
          'fuel_liters_used':
              double.tryParse(liters.text.replaceAll(',', '.')) ?? 0,
        },
        token,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Check-in do passeio registrado.')),
        );
        _refresh();
      }
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível registrar o check-in: $error'),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Operação do passeio'),
        actions: [
          IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting)
            return const Center(child: CircularProgressIndicator());
          if (snapshot.hasError)
            return Center(
              child: Text(
                'Não foi possível carregar a operação.\n${snapshot.error}',
              ),
            );
          final reservations = snapshot.data ?? const <Map<String, dynamic>>[];
          final now = DateTime.now();
          final today = reservations.where((item) {
            final date = DateTime.tryParse(
              item['scheduled_date']?.toString() ?? '',
            );
            return date != null &&
                date.year == now.year &&
                date.month == now.month &&
                date.day == now.day;
          }).toList();
          final departures = {
            for (final row in today)
              if (row['departure_id'] is String)
                row['departure_id'] as String:
                    '${row['offer_name'] ?? 'Passeio'} · '
                    '${row['departure_number'] ?? 'saída'} · '
                    '${row['fleet_name'] ?? 'embarcação a definir'}',
          };
          final selected = departures.containsKey(_selectedDepartureId)
              ? _selectedDepartureId
              : departures.keys.firstOrNull;
          final manifest = today
              .where((row) => row['departure_id'] == selected)
              .toList();
          final people = today.fold<int>(
            0,
            (sum, item) => sum + ((item['party_size'] as num?)?.toInt() ?? 0),
          );
          return RefreshIndicator(
            onRefresh: () async => _refresh(),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Turismo  ›  Operações',
                  style: theme.textTheme.labelMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Operação do passeio',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  'Acompanhe a rota, participantes e o andamento em tempo real.',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _MetricCard(
                      icon: Icons.event_available,
                      label: 'Reservas hoje',
                      value: '${today.length}',
                      color: Colors.blue,
                    ),
                    _MetricCard(
                      icon: Icons.groups_2_outlined,
                      label: 'Participantes',
                      value: '$people',
                      color: Colors.indigo,
                    ),
                    _MetricCard(
                      icon: Icons.directions_boat_outlined,
                      label: 'Passeios ativos',
                      value:
                          '${today.where((e) => e['status'] == 'confirmed').length}',
                      color: Colors.green,
                    ),
                    _MetricCard(
                      icon: Icons.schedule,
                      label: 'Próximo embarque',
                      value: today.isEmpty
                          ? '--:--'
                          : _time(today.first['scheduled_date']),
                      color: Colors.orange,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (departures.isNotEmpty)
                  DropdownButtonFormField<String>(
                    key: ValueKey(selected),
                    initialValue: selected,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Saída do passeio',
                    ),
                    items: [
                      for (final e in departures.entries)
                        DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (id) =>
                        setState(() => _selectedDepartureId = id),
                  ),
                if (departures.isNotEmpty) const _RouteCard(),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth > 650;
                    final itinerary = _ItineraryCard(
                      key: ValueKey((selected, now.year, now.month, now.day)),
                      reservations: manifest,
                    );
                    final participants = _ParticipantsCard(
                      reservations: manifest,
                    );
                    return wide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: itinerary),
                              const SizedBox(width: 12),
                              Expanded(child: participants),
                            ],
                          )
                        : Column(
                            children: [
                              itinerary,
                              const SizedBox(height: 12),
                              participants,
                            ],
                          );
                  },
                ),
                const SizedBox(height: 16),
                Text(
                  'Reservas do dia',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                if (today.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('Nenhum passeio agendado para hoje.'),
                    ),
                  )
                else
                  ...manifest.map(
                    (item) => _ReservationCard(
                      item: item,
                      onPassengers: () => _showPassengers(item),
                      onOperation: item['departure_id'] == null
                          ? null
                          : () async {
                              await Navigator.push<void>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => TourismDepartureOperationPage(
                                    departureId: item['departure_id']
                                        .toString(),
                                  ),
                                ),
                              );
                              _refresh();
                            },
                      onCheckin: item['status'] == 'confirmed'
                          ? () => _checkin(item)
                          : null,
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  static String _time(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    return date == null
        ? '--:--'
        : '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }
}

class _MetricCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;
  const _MetricCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 190,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: color.withAlpha(25),
                foregroundColor: color,
                child: Icon(icon),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(
                      value,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RouteCard extends StatelessWidget {
  const _RouteCard();
  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Container(
        height: 190,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xff0d7fb8), Color(0xff063b73)],
          ),
        ),
        child: Stack(
          children: [
            Positioned.fill(child: CustomPaint(painter: _RoutePainter())),
            const Positioned(
              left: 18,
              top: 16,
              child: Text(
                'Rota do passeio',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
            ),
            const Positioned(
              left: 20,
              bottom: 22,
              child: _RoutePin(label: 'Embarque'),
            ),
            const Positioned(
              right: 28,
              top: 54,
              child: _RoutePin(label: 'Parada'),
            ),
            const Positioned(
              right: 16,
              top: 14,
              child: Chip(
                avatar: Icon(Icons.circle, size: 10, color: Colors.green),
                label: Text('Trajeto ilustrativo'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoutePin extends StatelessWidget {
  final String label;
  const _RoutePin({required this.label});
  @override
  Widget build(BuildContext context) => Column(
    children: [
      const Icon(Icons.location_on, color: Colors.white, size: 30),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(label, style: const TextStyle(fontSize: 11)),
      ),
    ],
  );
}

class _RoutePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withAlpha(180)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final path = Path()
      ..moveTo(30, size.height - 34)
      ..cubicTo(
        size.width * .25,
        size.height * .7,
        size.width * .35,
        size.height * .2,
        size.width * .55,
        size.height * .48,
      )
      ..cubicTo(
        size.width * .75,
        size.height * .75,
        size.width * .72,
        size.height * .3,
        size.width - 30,
        size.height - 70,
      );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ItineraryCard extends StatefulWidget {
  final List<Map<String, dynamic>> reservations;
  const _ItineraryCard({super.key, required this.reservations});
  @override
  State<_ItineraryCard> createState() => _ItineraryCardState();
}

class _ItineraryCardState extends State<_ItineraryCard> {
  final controller = TextEditingController();
  bool saving = false;
  String get path {
    final r = widget.reservations.first;
    return '/tourism/offers/${r["offer_id"]}/departures/${r["scheduled_date"]}/stops';
  }

  Future<String> token() async =>
      (await LocalStorageService().getTokens())['access'] ??
      (throw Exception('Sessão expirada'));
  Future<List<dynamic>> load() async => widget.reservations.isEmpty
      ? []
      : ApiService().getAuthorized(path, await token());
  late var request = load();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> record() async {
    if (saving || controller.text.trim().isEmpty) return;
    setState(() => saving = true);
    try {
      await ApiService().postAuthorized(path, {
        'label': controller.text.trim(),
      }, await token());
      if (mounted)
        setState(() {
          controller.clear();
          request = load();
        });
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Itinerário do passeio',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          FutureBuilder(
            future: request,
            builder: (context, s) {
              if (s.hasError)
                return TextButton(
                  onPressed: () => setState(() => request = load()),
                  child: Text('Tentar novamente · ${s.error}'),
                );
              if (!s.hasData) return const LinearProgressIndicator();
              final stops = s.data!;
              return Column(
                children: [
                  if (stops.isEmpty) const Text('Nenhuma etapa registrada.'),
                  for (final (i, stop) in stops.indexed)
                    ListTile(
                      leading: Icon(
                        i == stops.length - 1
                            ? Icons.location_on
                            : Icons.check_circle_outline,
                      ),
                      title: Text(stop['label']),
                      subtitle: Text(
                        i == stops.length - 1
                            ? 'Última posição informada'
                            : 'Etapa anterior',
                      ),
                    ),
                ],
              );
            },
          ),
          if (widget.reservations.any((r) => r['status'] == 'checked_in')) ...[
            TextField(
              controller: controller,
              maxLength: 160,
              decoration: const InputDecoration(
                labelText: 'Ponto atual do itinerário',
              ),
            ),
            OutlinedButton.icon(
              onPressed: saving ? null : record,
              icon: const Icon(Icons.add_location_alt),
              label: const Text('Registrar posição'),
            ),
          ],
        ],
      ),
    ),
  );
}

class _ParticipantsCard extends StatelessWidget {
  final List<Map<String, dynamic>> reservations;
  const _ParticipantsCard({required this.reservations});
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Participantes', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text('Check-in e pagamento da saída selecionada'),
          for (final row in reservations)
            for (final person
                in (row['passengers'] as List? ?? []).whereType<Map>())
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  person['checked_in_at'] == null
                      ? Icons.pending_outlined
                      : Icons.verified_outlined,
                  color: person['checked_in_at'] == null
                      ? Colors.orange
                      : Colors.green,
                ),
                title: Text(person['name']?.toString() ?? 'Passageiro'),
                subtitle: Text(
                  '${row['reservation_number'] ?? ''} · '
                  '${person['checked_in_at'] == null ? 'Check-in pendente' : 'Check-in realizado'}',
                ),
                trailing: Chip(
                  label: Text(
                    person['payment_status'] == 'paid'
                        ? 'Pago'
                        : person['payment_status'] == 'partial'
                        ? 'Parcial'
                        : 'Pendente',
                  ),
                  backgroundColor: person['payment_status'] == 'paid'
                      ? Colors.green.shade50
                      : Colors.orange.shade50,
                ),
              ),
        ],
      ),
    ),
  );
}

class _ReservationCard extends StatelessWidget {
  final Map<String, dynamic> item;
  final VoidCallback? onCheckin;
  final VoidCallback? onPassengers;
  final VoidCallback? onOperation;
  const _ReservationCard({
    required this.item,
    this.onCheckin,
    this.onPassengers,
    this.onOperation,
  });
  @override
  Widget build(BuildContext context) {
    final paymentStatus = item['payment_status']?.toString() ?? 'pending';
    final paymentLabel = paymentStatus == 'paid'
        ? 'Pagamento total'
        : paymentStatus == 'partial'
        ? 'Pagamento parcial'
        : 'Pagamento pendente';
    final paymentColor = paymentStatus == 'paid' ? Colors.green : Colors.orange;
    return Card(
      child: ListTile(
        leading: const CircleAvatar(child: Icon(Icons.tour_outlined)),
        title: Text(item['offer_name']?.toString() ?? 'Passeio'),
        subtitle: Text(
          '${item['reservation_number'] ?? item['id']} · ${item['party_size'] ?? 0} pessoa(s)\n${item['scheduled_date'] ?? ''}',
        ),
        isThreeLine: true,
        trailing: Wrap(
          spacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Chip(
              avatar: Icon(Icons.circle, size: 10, color: paymentColor),
              label: Text(paymentLabel),
            ),
            if (onPassengers != null)
              IconButton(
                tooltip: 'Ver passageiros',
                onPressed: onPassengers,
                icon: const Icon(Icons.groups_outlined),
              ),
            if (onOperation != null)
              IconButton(
                tooltip: 'Abrir operação',
                onPressed: onOperation,
                icon: const Icon(Icons.map_outlined),
              ),
            if (onCheckin != null)
              FilledButton.tonal(
                onPressed: onCheckin,
                child: const Text('Check-in'),
              ),
          ],
        ),
      ),
    );
  }
}

/// Operational detail of a concrete departure. It uses one column on phones
/// and places itinerary and participants side-by-side on wider screens.
class TourismDepartureOperationPage extends StatefulWidget {
  const TourismDepartureOperationPage({super.key, required this.departureId});
  final String departureId;

  @override
  State<TourismDepartureOperationPage> createState() =>
      _TourismDepartureOperationPageState();
}

class _TourismDepartureOperationPageState
    extends State<TourismDepartureOperationPage> {
  final _api = ApiService();
  final _location = LocationService();
  Future<Map<String, dynamic>>? _future;
  String? _token;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<Map<String, dynamic>> _load() async {
    _token = (await LocalStorageService().getTokens())['access'];
    if (_token == null) throw Exception('Sessão expirada.');
    return _api.getAuthorizedMap(
      '/tourism/departures/${widget.departureId}/operation',
      _token!,
    );
  }

  void _refresh() => setState(() => _future = _load());

  Future<void> _scanParticipant() async {
    final code = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const BarcodeScannerPage()),
    );
    if (code == null || code.isEmpty || _token == null) return;
    try {
      await _api.postAuthorized(
        '/tourism/departures/${widget.departureId}/scan',
        {'participant_code': code},
        _token!,
      );
      _refresh();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível validar o QR Code: $error')),
        );
      }
    }
  }

  Future<void> _checkinParticipant(Map<String, dynamic> participant) async {
    if (_token == null) return;
    try {
      await _api.postAuthorized(
        '/tourism/departures/${widget.departureId}/participants/${participant['id']}/checkin',
        {'participant_code': participant['checkin_code']},
        _token!,
      );
      _refresh();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível confirmar o embarque: $error'),
          ),
        );
      }
    }
  }

  Future<void> _sendBoardingPass(
    Map<String, dynamic> participant, {
    required Map<String, dynamic> departure,
    required Map<String, dynamic> offer,
  }) async {
    if (_token == null) return;
    try {
      final result = await _api.postAuthorized(
        '/tourism/departures/${widget.departureId}/participants/${participant['id']}/boarding-pass',
        const {},
        _token!,
      );
      final whatsapp = result['whatsapp_url']?.toString();
      if (whatsapp != null && whatsapp.isNotEmpty) {
        await launchUrl(
          Uri.parse(whatsapp),
          mode: LaunchMode.externalApplication,
        );
      }
      if (!mounted) return;
      final emailSent = result['email_sent'] == true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            emailSent
                ? 'Cartão emitido e enviado por e-mail. WhatsApp aberto para envio.'
                : 'Cartão emitido. Envie o link pelo WhatsApp.',
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível emitir o cartão: $error')),
        );
      }
    }
  }

  Future<void> _shareBoardingPass(
    Map<String, dynamic> participant, {
    required Map<String, dynamic> departure,
    required Map<String, dynamic> offer,
  }) async {
    if (_token == null) return;
    final result = await _api.postAuthorized(
      '/tourism/departures/${widget.departureId}/participants/${participant['id']}/boarding-pass',
      const {},
      _token!,
    );
    final document = pw.Document();
    document.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a6,
        build: (_) => pw.Container(
          padding: const pw.EdgeInsets.all(18),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.blue900, width: 2),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'ServiceHub',
                style: pw.TextStyle(
                  fontSize: 22,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.blue900,
                ),
              ),
              pw.Text(
                'CARTÃO DE EMBARQUE',
                style: const pw.TextStyle(
                  fontSize: 11,
                  color: PdfColors.grey700,
                ),
              ),
              pw.SizedBox(height: 14),
              pw.Text(
                participant['name']?.toString() ?? 'Passageiro',
                style: pw.TextStyle(
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.Text(offer['name']?.toString() ?? 'Passeio'),
              pw.SizedBox(height: 8),
              pw.Text(
                'Saída: ${departure['departure_number'] ?? widget.departureId}',
              ),
              pw.Text('Embarcação: ${departure['fleet_name'] ?? 'A definir'}'),
              pw.Text('Data/hora: ${departure['departure_at'] ?? ''}'),
              pw.SizedBox(height: 12),
              pw.Center(
                child: pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: result['qr_payload'].toString(),
                  width: 130,
                  height: 130,
                ),
              ),
              pw.SizedBox(height: 10),
              pw.Text(
                'Apresente este QR Code no embarque. Válido por 24 horas.',
                style: const pw.TextStyle(fontSize: 9),
              ),
            ],
          ),
        ),
      ),
    );
    await Printing.sharePdf(
      bytes: Uint8List.fromList(await document.save()),
      filename: 'cartao-embarque-${participant['id']}.pdf',
    );
  }

  Future<void> _addParticipant(Map<String, dynamic> data) async {
    if (_token == null) return;
    final reservations = (data['reservations'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    if (reservations.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Não há reserva aberta para receber um participante nesta saída.',
          ),
        ),
      );
      return;
    }
    String reservationId = reservations.first['id'].toString();
    final name = TextEditingController();
    final birthDate = TextEditingController();
    final cpf = TextEditingController();
    final phone = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Adicionar participante'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: reservationId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Reserva'),
                    items: reservations
                        .map(
                          (reservation) => DropdownMenuItem(
                            value: reservation['id'].toString(),
                            child: Text(
                              '${reservation['reservation_number']} · ${reservation['party_size']} participante(s)',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => setDialogState(
                      () => reservationId = value ?? reservationId,
                    ),
                  ),
                  TextField(
                    controller: name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Nome completo *',
                    ),
                  ),
                  TextField(
                    controller: birthDate,
                    readOnly: true,
                    decoration: const InputDecoration(
                      labelText: 'Data de nascimento (opcional)',
                      hintText: 'dd/mm/aaaa',
                    ),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        firstDate: DateTime(1900),
                        lastDate: DateTime.now(),
                        initialDate: DateTime(1990),
                      );
                      if (picked != null) {
                        birthDate.text =
                            '${picked.day.toString().padLeft(2, '0')}/${picked.month.toString().padLeft(2, '0')}/${picked.year}';
                        setDialogState(() {});
                      }
                    },
                  ),
                  TextField(
                    controller: cpf,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'CPF (opcional)',
                    ),
                  ),
                  CountryPhoneField(
                    controller: phone,
                    labelText: 'Contato (opcional)',
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                if (name.text.trim().isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Informe o nome do participante.'),
                    ),
                  );
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Adicionar'),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    try {
      await _api.postAuthorized(
        '/tourism/reservations/$reservationId/participants',
        {
          'passengers': [
            {
              'name': name.text.trim(),
              'birth_date': birthDate.text.trim(),
              'cpf': cpf.text.trim(),
              'phone': phone.text.trim(),
            },
          ],
        },
        _token!,
      );
      _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Participante incluído; gere a intenção de pagamento para concluir a reserva.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível incluir: $error')),
        );
      }
    }
  }

  Future<void> _updatePosition() async {
    if (_token == null) return;
    final label = TextEditingController(text: 'Posição atual do operador');
    final submitted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Atualizar posição'),
        content: TextField(
          controller: label,
          maxLength: 160,
          decoration: const InputDecoration(labelText: 'Ponto do itinerário'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Usar minha localização'),
          ),
        ],
      ),
    );
    if (submitted != true) return;
    try {
      final position = await _location.getCurrentLocation();
      await _api.postAuthorized(
        '/tourism/departures/${widget.departureId}/position',
        {
          'label': label.text.trim().isEmpty
              ? 'Posição do operador'
              : label.text.trim(),
          'latitude': position.latitude,
          'longitude': position.longitude,
        },
        _token!,
      );
      _refresh();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível atualizar a posição: $error'),
          ),
        );
      }
    }
  }

  Future<void> _vehicleCheckin(Map<String, dynamic> data) async {
    if (_token == null) return;
    final urls = <String>[];
    final checklist = <Map<String, dynamic>>[
      {'label': 'Parte externa do veículo', 'checked': false},
      {'label': 'Motor', 'checked': false},
      {'label': 'Painel / hodômetro', 'checked': false},
      {'label': 'Itens de segurança', 'checked': false},
      {'label': 'Área de passageiros', 'checked': false},
    ];
    final fuelBefore = TextEditingController();
    final refueled = TextEditingController(text: '0');
    final meter = TextEditingController();
    final notes = TextEditingController();
    final picker = ImagePicker();
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Check-in do veículo'),
          content: SizedBox(
            width: 640,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Registro fotográfico (${urls.length}/5)'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: List.generate(5, (index) {
                      final captured = index < urls.length;
                      return OutlinedButton.icon(
                        onPressed: captured
                            ? null
                            : () async {
                                final photo = await picker.pickImage(
                                  source: ImageSource.camera,
                                  maxWidth: 1600,
                                  maxHeight: 1600,
                                  imageQuality: 80,
                                );
                                if (photo == null || _token == null) return;
                                try {
                                  final result = await _api.uploadAuthorizedFile(
                                    '/tourism/departures/${widget.departureId}/photos',
                                    _token!,
                                    photo.name,
                                    await photo.readAsBytes(),
                                  );
                                  if (result['url'] != null) {
                                    setDialogState(
                                      () => urls.add(result['url'].toString()),
                                    );
                                  }
                                } catch (error) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Falha ao enviar foto: $error',
                                        ),
                                      ),
                                    );
                                  }
                                }
                              },
                        icon: Icon(
                          captured
                              ? Icons.check_circle
                              : Icons.camera_alt_outlined,
                        ),
                        label: Text(
                          captured ? 'Foto ${index + 1}' : 'Foto ${index + 1}',
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 12),
                  const Text('Checklist de inspeção'),
                  ...checklist.asMap().entries.map(
                    (entry) => CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(entry.value['label'].toString()),
                      value: entry.value['checked'] as bool,
                      onChanged: (value) => setDialogState(
                        () => entry.value['checked'] = value ?? false,
                      ),
                    ),
                  ),
                  TextField(
                    controller: fuelBefore,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Combustível antes (L)',
                    ),
                  ),
                  TextField(
                    controller: refueled,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Quantidade abastecida (L)',
                    ),
                  ),
                  TextField(
                    controller: meter,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Hodômetro / horímetro',
                    ),
                  ),
                  TextField(
                    controller: notes,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Observações'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed:
                  urls.length != 5 ||
                      checklist.any((item) => item['checked'] != true)
                  ? null
                  : () => Navigator.pop(dialogContext, true),
              child: const Text('Confirmar check-in'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    try {
      await _api.postAuthorized(
        '/tourism/departures/${widget.departureId}/vehicle-checkin',
        {
          'photo_urls': urls,
          'checklist': checklist,
          'fuel_before_liters': double.tryParse(
            fuelBefore.text.replaceAll(',', '.'),
          ),
          'fuel_refueled_liters':
              double.tryParse(refueled.text.replaceAll(',', '.')) ?? 0,
          'meter_reading': double.tryParse(meter.text.replaceAll(',', '.')),
          'notes': notes.text.trim(),
        },
        _token!,
      );
      _refresh();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível registrar o check-in: $error'),
          ),
        );
      }
    }
  }

  Future<void> _incident() async {
    if (_token == null) return;
    final description = TextEditingController();
    final urls = <String>[];
    final picker = ImagePicker();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Registrar ocorrência'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: description,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Descrição da ocorrência',
                ),
              ),
              TextButton.icon(
                onPressed: () async {
                  final photo = await picker.pickImage(
                    source: ImageSource.camera,
                    imageQuality: 80,
                  );
                  if (photo == null || _token == null) return;
                  final upload = await _api.uploadAuthorizedFile(
                    '/tourism/departures/${widget.departureId}/photos',
                    _token!,
                    photo.name,
                    await photo.readAsBytes(),
                  );
                  setDialogState(() => urls.add(upload['url'].toString()));
                },
                icon: const Icon(Icons.camera_alt_outlined),
                label: Text('Anexar foto (${urls.length}/5)'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Registrar'),
            ),
          ],
        ),
      ),
    );
    if (saved != true || description.text.trim().length < 4) return;
    try {
      await _api.postAuthorized(
        '/tourism/departures/${widget.departureId}/incidents',
        {'description': description.text.trim(), 'photo_urls': urls},
        _token!,
      );
      _refresh();
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _finish() async {
    if (_token == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Finalizar passeio'),
        content: const Text(
          'Confirme somente após todos os participantes realizarem o check-in.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Finalizar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _api.postAuthorized(
        '/tourism/departures/${widget.departureId}/finish',
        {},
        _token!,
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Operação do passeio'),
      actions: [
        IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh)),
      ],
    ),
    body: FutureBuilder<Map<String, dynamic>>(
      future: _future,
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          if (snapshot.hasError)
            return Center(
              child: Text('Não foi possível carregar: ${snapshot.error}'),
            );
          return const Center(child: CircularProgressIndicator());
        }
        final data = snapshot.data!;
        final departure = Map<String, dynamic>.from(data['departure'] as Map);
        final offer = Map<String, dynamic>.from(data['offer'] as Map);
        final operation = data['operation'] as Map?;
        final participants = (data['participants'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        final stops = (data['progress_stops'] as List? ?? const []);
        final itinerary = (offer['itinerary'] as List? ?? const []);
        return LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            final itineraryCard = _OperationSection(
              title: 'Itinerário do passeio',
              icon: Icons.route_outlined,
              child: Column(
                children: [
                  if (itinerary.isEmpty)
                    const ListTile(
                      title: Text('Itinerário ainda não configurado.'),
                    ),
                  for (final (index, item) in itinerary.indexed)
                    ListTile(
                      leading: CircleAvatar(child: Text('${index + 1}')),
                      title: Text(
                        (item as Map)['label']?.toString() ?? 'Etapa',
                      ),
                      subtitle: Text(
                        (item['estimated_minutes'] as num? ?? 0) > 0
                            ? 'Previsão: ${item['estimated_minutes']} min'
                            : 'Etapa do roteiro',
                      ),
                      trailing: index < stops.length
                          ? const Icon(Icons.check_circle, color: Colors.green)
                          : null,
                    ),
                  if (stops.isNotEmpty) ...[
                    const Divider(),
                    Text(
                      'Última posição: ${(stops.last as Map)['label']}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ],
              ),
            );
            final participantCard = _OperationSection(
              title:
                  'Participantes (${data['participant_checked_in']}/${data['participant_total']})',
              icon: Icons.groups_outlined,
              action: OutlinedButton.icon(
                onPressed: _scanParticipant,
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Ler QR'),
              ),
              child: Column(
                children: [
                  for (final person in participants)
                    ListTile(
                      dense: true,
                      leading: Icon(
                        person['checked_in_at'] == null
                            ? Icons.qr_code_2
                            : Icons.check_circle,
                        color: person['checked_in_at'] == null
                            ? Colors.blue
                            : Colors.green,
                      ),
                      title: Text(person['name']?.toString() ?? 'Participante'),
                      subtitle: Text(
                        'Pagamento: ${person['payment_status'] == 'paid'
                            ? 'pago'
                            : person['payment_status'] == 'partial'
                            ? 'parcial'
                            : 'pendente'} · ${person['checked_in_at'] == null ? 'Aguardando check-in' : 'Embarcado'}',
                      ),
                      trailing: Wrap(
                        spacing: 2,
                        children: [
                          IconButton(
                            tooltip: 'Reenviar cartão de embarque',
                            onPressed: () => _sendBoardingPass(
                              person,
                              departure: departure,
                              offer: offer,
                            ),
                            icon: const Icon(Icons.send_outlined),
                          ),
                          IconButton(
                            tooltip: 'Gerar cartão em PDF',
                            onPressed: () => _shareBoardingPass(
                              person,
                              departure: departure,
                              offer: offer,
                            ),
                            icon: const Icon(Icons.picture_as_pdf_outlined),
                          ),
                          if (person['checked_in_at'] == null)
                            IconButton(
                              tooltip: 'Confirmar check-in manualmente',
                              onPressed: () => _checkinParticipant(person),
                              icon: const Icon(Icons.how_to_reg),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            );
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  offer['name']?.toString() ?? 'Passeio',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  '${departure['fleet_name'] ?? 'Veículo a definir'} · ${departure['departure_at'] ?? ''}',
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _OperationMetric(
                      label: 'Participantes',
                      value:
                          '${data['participant_checked_in']}/${data['participant_total']}',
                      icon: Icons.groups,
                    ),
                    _OperationMetric(
                      label: 'Veículo',
                      value: operation == null ? 'Pendente' : 'Check-in OK',
                      icon: Icons.directions_boat_outlined,
                    ),
                    _OperationMetric(
                      label: 'Ocorrências',
                      value:
                          '${(data['incidents'] as List? ?? const []).length}',
                      icon: Icons.report_outlined,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Card(
                  child: Container(
                    height: 180,
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xff0575a8), Color(0xff063b73)],
                      ),
                    ),
                    child: const Center(
                      child: Icon(
                        Icons.directions_boat_filled_outlined,
                        size: 72,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: itineraryCard),
                      const SizedBox(width: 12),
                      Expanded(child: participantCard),
                    ],
                  )
                else ...[
                  itineraryCard,
                  const SizedBox(height: 12),
                  participantCard,
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: _updatePosition,
                      icon: const Icon(Icons.my_location),
                      label: const Text('Atualizar posição'),
                    ),
                    OutlinedButton.icon(
                      onPressed: operation == null
                          ? () => _vehicleCheckin(data)
                          : null,
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: Text(
                        operation == null
                            ? 'Check-in do veículo'
                            : 'Check-in registrado',
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _incident,
                      icon: const Icon(Icons.report_outlined),
                      label: const Text('Registrar ocorrência'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _addParticipant(data),
                      icon: const Icon(Icons.person_add_alt_1_outlined),
                      label: const Text('Adicionar participante'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: operation == null ? null : _finish,
                      icon: const Icon(Icons.flag_outlined),
                      label: const Text('Finalizar passeio'),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    ),
  );
}

class _OperationSection extends StatelessWidget {
  const _OperationSection({
    required this.title,
    required this.icon,
    required this.child,
    this.action,
  });

  final String title;
  final IconData icon;
  final Widget child;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (action != null) action!,
              ],
            ),
            const Divider(),
            child,
          ],
        ),
      ),
    );
  }
}

class _OperationMetric extends StatelessWidget {
  const _OperationMetric({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 160,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(
                      value,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
