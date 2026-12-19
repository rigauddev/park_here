import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';
import '../../../core/widgets/api_feedback.dart';
import '../../../core/widgets/form_input_formatters.dart';
import 'tourism_operations_page.dart';
import 'tourism_fleet_page.dart';
import 'tourism_reservation_page.dart';
import 'tourism_operator_reservation_page.dart';

part 'tourism_sales_widgets.dart';

/// Catálogo e operação do módulo de serviços turísticos.
/// O catálogo é separado do módulo de guia/afiliados: o parceiro publica
/// passeios, recebe uma pré-reserva e confirma o valor antes do pagamento.
class TourismServicesPage extends StatefulWidget {
  final bool managementMode;
  final bool salesMode;
  final String? initialUnitId;
  const TourismServicesPage({
    super.key,
    this.managementMode = false,
    this.salesMode = false,
    this.initialUnitId,
  });

  @override
  State<TourismServicesPage> createState() => _TourismServicesPageState();
}

class _TourismServicesPageState extends State<TourismServicesPage> {
  final _api = ApiService();
  String? _token;
  bool _loading = true;
  bool _isManager = false;
  bool _canGenerateAffiliateLink = false;
  String? _error;
  List<Map<String, dynamic>> _units = [];
  Map<String, dynamic>? _selected;
  List<Map<String, dynamic>> _offers = [];
  List<Map<String, dynamic>> _reservations = [];
  List<Map<String, dynamic>> _fleet = [];
  List<Map<String, dynamic>> _inventory = [];
  DateTime _calendarMonth = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime? _selectedDate = DateTime.now();
  Map<String, int> _calendarAvailability = {};
  final Map<String, Map<String, int>> _offerAvailability = {};
  Map<String, dynamic>? _selectedOffer;

  /// Public customers see whether a date is bookable, not inventory counts.
  bool get _isPublicCatalog => !widget.managementMode && !widget.salesMode;

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _token = (await LocalStorageService().getTokens())['access'];
      if (_token == null) throw Exception('Sessão expirada.');
      if (widget.managementMode) {
        final profile = await _api.getAuthorizedMap('/partners/me', _token!);
        _isManager =
            profile['role'] == 'partner_manager' ||
            profile['role'] == 'super_admin';
        _canGenerateAffiliateLink =
            profile['service_type'] == 'tour_guide' ||
            (profile['service_types'] as List<dynamic>? ?? []).contains(
              'tour_guide',
            );
      } else {
        _isManager = false;
        try {
          final profile = await _api.getAuthorizedMap('/partners/me', _token!);
          _canGenerateAffiliateLink =
              profile['service_type'] == 'tour_guide' ||
              (profile['service_types'] as List<dynamic>? ?? []).contains(
                'tour_guide',
              );
        } catch (_) {
          _canGenerateAffiliateLink = false;
        }
      }
      _units = (await _api.getAuthorized(
        widget.managementMode ? '/tourism/units?mine=true' : '/tourism/units',
        _token!,
      )).cast<Map<String, dynamic>>();
      _selected = _units.isEmpty
          ? null
          : _selected == null
          ? (_units.isEmpty
                ? null
                : _units.firstWhere(
                    (u) => u['id']?.toString() == widget.initialUnitId,
                    orElse: () => _units.first,
                  ))
          : _units.firstWhere(
              (u) => u['id'] == _selected!['id'],
              orElse: () => _units.first,
            );
      if (_selected != null) {
        _offers = (await _api.getAuthorized(
          '/tourism/units/${_selected!['id']}/offers',
          _token!,
        )).cast<Map<String, dynamic>>();
        _selectedOffer = _offers.isEmpty ? null : _offers.first;
        await _loadCalendarAvailability();
        if (!widget.salesMode) {
          _fleet = (await _api.getAuthorized(
            '/tourism/units/${_selected!['id']}/fleet',
            _token!,
          )).cast<Map<String, dynamic>>();
          if (widget.managementMode) {
            _inventory = (await _api.getAuthorized(
              '/tourism/units/${_selected!['id']}/inventory',
              _token!,
            )).cast<Map<String, dynamic>>();
          }
        }
      }
      if (widget.managementMode || !widget.salesMode)
        _reservations = (await _api.getAuthorized(
          '/tourism/reservations',
          _token!,
        )).cast<Map<String, dynamic>>();
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadCalendarAvailability() async {
    try {
      _offerAvailability.clear();
      for (final offer in _offers) {
        final id = offer['id']?.toString();
        if (id == null) continue;
        _offerAvailability[id] = await _availability(offer, _calendarMonth);
      }
      final selectedId = _selectedOffer?['id']?.toString();
      _calendarAvailability = selectedId == null
          ? {}
          : (_offerAvailability[selectedId] ?? {});
    } catch (_) {
      _calendarAvailability = {};
      _offerAvailability.clear();
    }
  }

  String _dayKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  double _money(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString().replaceAll(',', '.') ?? '') ?? 0;
  }

  Future<void> _changeCalendarMonth(int delta) async {
    setState(() {
      _calendarMonth = DateTime(
        _calendarMonth.year,
        _calendarMonth.month + delta,
      );
    });
    await _loadCalendarAvailability();
    if (mounted) setState(() {});
  }

  Widget _buildAvailabilityCalendar(BuildContext context) {
    final first = DateTime(_calendarMonth.year, _calendarMonth.month, 1);
    final daysInMonth = DateTime(
      _calendarMonth.year,
      _calendarMonth.month + 1,
      0,
    ).day;
    final leading = (first.weekday - 1) % 7;
    final cells = <Widget>[];
    const labels = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
    for (final label in labels) {
      cells.add(
        Center(
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      );
    }
    for (var i = 0; i < leading; i++) {
      cells.add(const SizedBox.shrink());
    }
    for (var day = 1; day <= daysInMonth; day++) {
      final date = DateTime(_calendarMonth.year, _calendarMonth.month, day);
      final available = _calendarAvailability[_dayKey(date)];
      final selected =
          _selectedDate != null && _dayKey(_selectedDate!) == _dayKey(date);
      cells.add(
        InkWell(
          onTap:
              date.isBefore(
                DateTime.now().copyWith(
                  hour: 0,
                  minute: 0,
                  second: 0,
                  millisecond: 0,
                  microsecond: 0,
                ),
              )
              ? null
              : () => setState(() => _selectedDate = date),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            margin: const EdgeInsets.all(2),
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
            decoration: BoxDecoration(
              color: selected
                  ? Theme.of(context).colorScheme.primary
                  : (available == null
                        ? null
                        : (available > 0
                              ? Colors.green.withValues(alpha: .12)
                              : Colors.orange.withValues(alpha: .16))),
              borderRadius: BorderRadius.circular(10),
              border: selected
                  ? Border.all(
                      color: Theme.of(context).colorScheme.primary,
                      width: 2,
                    )
                  : null,
            ),
            child: Column(
              children: [
                Text(
                  '$day',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : null,
                  ),
                ),
                if (available != null)
                  Text(
                    _isPublicCatalog
                        ? (available > 0 ? 'Disponível' : 'Indisponível')
                        : (available > 0 ? 'Disp. ($available)' : 'Lotado'),
                    style: TextStyle(
                      fontSize: 9,
                      color: selected
                          ? Colors.white
                          : (available > 0
                                ? Colors.green.shade800
                                : Colors.orange.shade900),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.calendar_month, color: Color(0xFF1265E8)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Calendário de passeios',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  onPressed: () => _changeCalendarMonth(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Text(
                  '${_calendarMonth.month.toString().padLeft(2, '0')}/${_calendarMonth.year}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                IconButton(
                  onPressed: () => _changeCalendarMonth(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            const SizedBox(height: 8),
            GridView.count(
              crossAxisCount: 7,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisExtent: 55,
              children: cells,
            ),
            if (_selectedDate != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  'Passeios em ${_selectedDate!.day.toString().padLeft(2, '0')}/${_selectedDate!.month.toString().padLeft(2, '0')}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            if (!widget.salesMode && !_isPublicCatalog && _selectedDate != null)
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: _offers.map((offer) {
                  final values =
                      _offerAvailability[offer['id']?.toString()] ??
                      const <String, int>{};
                  final available = values[_dayKey(_selectedDate!)];
                  return Chip(
                    label: Text('${offer['name']}: ${available ?? '—'}'),
                    backgroundColor: available == null
                        ? null
                        : (available > 0
                              ? Colors.green.withValues(alpha: .12)
                              : Colors.orange.withValues(alpha: .15)),
                  );
                }).toList(),
              ),
          ],
        ),
      ),
    );
  }

  Future<Map<String, int>> _availability(
    Map<String, dynamic> offer,
    DateTime month,
  ) async {
    if (_token == null) return {};
    final response = await _api.getAuthorizedMap(
      '/tourism/offers/${offer['id']}/availability?month=${month.month}&year=${month.year}',
      _token!,
    );
    final days = DateTime(month.year, month.month + 1, 0).day;
    return {
      for (var day = 1; day <= days; day++)
        _dayKey(DateTime(month.year, month.month, day)):
            ((response[_dayKey(DateTime(month.year, month.month, day))] ??
                        offer['capacity_per_day'])
                    as num)
                .toInt(),
    };
  }

  Future<void> _createReservation(
    Map<String, dynamic> offer, {
    bool staff = false,
  }) async {
    if (_token == null) return;
    final date =
        (staff ? _selectedDate : null) ??
        await showDatePicker(
          context: context,
          firstDate: DateTime.now(),
          lastDate: DateTime.now().add(const Duration(days: 365)),
          initialDate: DateTime.now().add(const Duration(days: 1)),
        );
    if (date == null || !mounted) return;
    final availability = await _availability(offer, date);
    final remaining =
        availability['${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}'];
    List<Map<String, dynamic>> departures = [];
    try {
      departures = (await _api.getAuthorized(
        '/tourism/offers/${offer['id']}/departures?start=${_dayKey(date)}&end=${_dayKey(date)}',
        _token!,
      )).cast<Map<String, dynamic>>();
    } catch (_) {
      // Offers created before departures keep the date-only availability flow.
    }
    final price = _money(offer['price'] ?? offer['price_per_person']);
    // Links compartilhados por afiliados chegam à página do serviço com o
    // código na URL. O cliente pode ver e manter o código, mas não precisa
    // digitá-lo novamente para que a reserva seja atribuída corretamente.
    final affiliateCode = TextEditingController(
      text: Uri.base.queryParameters['affiliate']?.trim().toUpperCase() ?? '',
    );
    final referralLink = Uri.base.queryParameters['ref_link']?.trim() ?? '';
    final promotionCode = TextEditingController();
    final passengerFields = <List<TextEditingController>>[
      [
        TextEditingController(),
        TextEditingController(),
        TextEditingController(),
        TextEditingController(),
      ],
    ];
    var peopleCount = 1;
    String? departureId = departures.isEmpty
        ? null
        : departures.first['id']?.toString();
    var effectiveRemaining = departures.isEmpty
        ? (remaining ?? 0)
        : ((departures.first['remaining'] as num?)?.toInt() ?? 0);
    String mode = staff ? 'reservation' : 'agent';
    String paymentMethod = 'pix';
    if (!mounted) return;
    final values =
        await showDialog<
          (
            int,
            String,
            List<Map<String, String>>,
            String,
            String,
            String?,
            String,
          )
        >(
          context: context,
          builder: (dialogContext) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
              title: Text('Reservar · ${offer['name']}'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Data: ${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}',
                    ),
                    if (remaining != null)
                      Text(
                        remaining == 0
                            ? 'Data lotada: entre na lista de espera.'
                            : '$remaining vaga(s) disponível(is)',
                        style: TextStyle(
                          color: remaining == 0 ? Colors.red : Colors.green,
                        ),
                      ),
                    if (departures.isNotEmpty)
                      DropdownButtonFormField<String>(
                        initialValue: departureId,
                        decoration: const InputDecoration(
                          labelText: 'Saída / embarcação',
                        ),
                        items: departures.map((departure) {
                          final departureAt = DateTime.tryParse(
                            departure['departure_at']?.toString() ?? '',
                          );
                          final time = departureAt == null
                              ? '--:--'
                              : '${departureAt.hour.toString().padLeft(2, '0')}:${departureAt.minute.toString().padLeft(2, '0')}';
                          return DropdownMenuItem(
                            value: departure['id']?.toString(),
                            child: Text(
                              '$time · ${departure['fleet_name'] ?? 'Transporte a definir'} · ${departure['remaining'] ?? 0} vaga(s)',
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }).toList(),
                        onChanged: (value) => setDialogState(() {
                          departureId = value;
                          final selected = departures.firstWhere(
                            (departure) => departure['id']?.toString() == value,
                          );
                          effectiveRemaining =
                              (selected['remaining'] as num?)?.toInt() ?? 0;
                          while (peopleCount > effectiveRemaining &&
                              peopleCount > 1) {
                            peopleCount--;
                            passengerFields.removeLast();
                          }
                        }),
                      ),
                    Row(
                      children: [
                        const Expanded(
                          child: Text('Quantidade de passageiros'),
                        ),
                        IconButton(
                          onPressed: peopleCount <= 1
                              ? null
                              : () => setDialogState(() {
                                  peopleCount--;
                                  passengerFields.removeLast();
                                }),
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                        Text(
                          '$peopleCount',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        IconButton(
                          onPressed:
                              effectiveRemaining >= 0 &&
                                  peopleCount >= effectiveRemaining
                              ? null
                              : () => setDialogState(() {
                                  peopleCount++;
                                  passengerFields.add([
                                    TextEditingController(),
                                    TextEditingController(),
                                    TextEditingController(),
                                    TextEditingController(),
                                  ]);
                                }),
                          icon: const Icon(Icons.add_circle_outline),
                        ),
                      ],
                    ),
                    ...List.generate(passengerFields.length, (index) {
                      final fields = passengerFields[index];
                      return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Column(
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'Passageiro ${index + 1}',
                                style: Theme.of(context).textTheme.labelLarge,
                              ),
                            ),
                            TextField(
                              controller: fields[0],
                              decoration: const InputDecoration(
                                labelText: 'Nome completo',
                              ),
                            ),
                            TextField(
                              controller: fields[1],
                              readOnly: true,
                              decoration: const InputDecoration(
                                labelText: 'Data de nascimento',
                              ),
                              onTap: () async {
                                final picked = await showDatePicker(
                                  context: context,
                                  firstDate: DateTime(1900),
                                  lastDate: DateTime.now(),
                                  initialDate: DateTime(1990),
                                );
                                if (picked != null) {
                                  fields[1].text =
                                      '${picked.day.toString().padLeft(2, '0')}/${picked.month.toString().padLeft(2, '0')}/${picked.year}';
                                }
                              },
                            ),
                            TextField(
                              controller: fields[2],
                              decoration: const InputDecoration(
                                labelText: 'CPF',
                              ),
                              keyboardType: TextInputType.number,
                            ),
                            CountryPhoneField(
                              controller: fields[3],
                              labelText: index == 0
                                  ? 'Contato do titular *'
                                  : 'Contato (opcional)',
                              required: index == 0,
                            ),
                          ],
                        ),
                      );
                    }),
                    TextField(
                      controller: affiliateCode,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: 'Código do afiliado (opcional)',
                      ),
                    ),
                    TextField(
                      controller: promotionCode,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: 'Código promocional (opcional)',
                      ),
                    ),
                    if (price > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Valor estimado: R\$ ${(price * peopleCount).toStringAsFixed(2)}',
                        ),
                      ),
                    const SizedBox(height: 12),
                    if (!staff)
                      RadioListTile(
                        value: 'agent',
                        groupValue: mode,
                        onChanged: (v) =>
                            setDialogState(() => mode = v.toString()),
                        title: const Text('Falar com um agente'),
                        subtitle: const Text('Pré-reserva pelo WhatsApp'),
                      )
                    else ...[
                      RadioListTile(
                        value: 'reservation',
                        groupValue: mode,
                        onChanged: (v) =>
                            setDialogState(() => mode = v.toString()),
                        title: const Text('Reserva'),
                        subtitle: const Text(
                          'Conclua o registro e o pagamento sem aprovação adicional.',
                        ),
                      ),
                      RadioListTile(
                        value: 'pre_reservation',
                        groupValue: mode,
                        onChanged: (v) =>
                            setDialogState(() => mode = v.toString()),
                        title: const Text('Pré-reserva'),
                        subtitle: const Text(
                          'Não garante vaga até que o pagamento seja confirmado.',
                        ),
                      ),
                    ],
                    if (!staff)
                      RadioListTile(
                        value: 'pay',
                        groupValue: mode,
                        onChanged: effectiveRemaining == 0
                            ? null
                            : (v) => setDialogState(() => mode = v.toString()),
                        title: const Text('Gerar pagamento'),
                        subtitle: const Text(
                          'Cria a intenção; a confirmação depende do provedor.',
                        ),
                      ),
                    if (!staff && mode == 'pay')
                      DropdownButtonFormField<String>(
                        initialValue: paymentMethod,
                        decoration: const InputDecoration(
                          labelText: 'Forma de pagamento',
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
                        onChanged: (value) => setDialogState(
                          () => paymentMethod = value ?? 'pix',
                        ),
                      ),
                    if (!staff && effectiveRemaining == 0)
                      RadioListTile(
                        value: 'waitlist',
                        groupValue: mode,
                        onChanged: (v) =>
                            setDialogState(() => mode = v.toString()),
                        title: const Text('Entrar na lista de espera'),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, (
                    peopleCount,
                    mode,
                    passengerFields
                        .map(
                          (fields) => {
                            'name': fields[0].text.trim(),
                            'birth_date': fields[1].text.trim(),
                            'cpf': fields[2].text.trim(),
                            'phone': fields[3].text.trim(),
                          },
                        )
                        .toList(),
                    affiliateCode.text.trim().toUpperCase(),
                    promotionCode.text.trim().toUpperCase(),
                    departureId,
                    paymentMethod,
                  )),
                  child: Text(staff ? 'Continuar para pagamento' : 'Continuar'),
                ),
              ],
            ),
          ),
        );
    if (values == null) return;
    final scheduledAt = DateTime(date.year, date.month, date.day, 12);
    final invalidPassenger = values.$3.indexed.any((entry) {
      final index = entry.$1;
      final passenger = entry.$2;
      final name = passenger['name']?.trim() ?? '';
      final phone = passenger['phone']?.trim() ?? '';
      return name.split(RegExp(r'\s+')).length < 2 ||
          (staff && index == 0 && phone.isEmpty);
    });
    if (invalidPassenger) {
      _message('Informe o nome completo e o contato do primeiro passageiro.');
      return;
    }
    try {
      final result = await _api.postAuthorized('/tourism/reservations', {
        'offer_id': offer['id'],
        'scheduled_date': scheduledAt.toIso8601String(),
        'party_size': values.$1,
        'answers': const <String, dynamic>{},
        'passengers': values.$3,
        if (values.$4.isNotEmpty) 'affiliate_code': values.$4,
        if (referralLink.isNotEmpty) 'ref_link': referralLink,
        if (values.$5.isNotEmpty) 'promotion_code': values.$5,
        if (values.$6 != null) 'departure_id': values.$6,
        if (!staff && values.$2 == 'pay') 'payment_method': values.$7,
        'booking_mode': values.$2,
      }, _token!);
      if (!mounted) return;
      final url = result['whatsapp_url']?.toString();
      if (staff && result['reservation'] is Map<String, dynamic>) {
        await _openTourismPaymentDialog(
          Map<String, dynamic>.from(result['reservation'] as Map),
        );
        await _load();
        return;
      }
      if (values.$2 == 'pay' && result['reservation']?['id'] != null) {
        final payment = Map<String, dynamic>.from(
          result['payment_intent'] as Map? ?? {},
        );
        await showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Forma de pagamento registrada'),
            content: Text(
              'Valor previsto: R\$ ${((payment['amount'] as num?) ?? 0).toStringAsFixed(2)}\n'
              'Forma selecionada: ${values.$7}\n\n'
              'Nesta fase não há cobrança no app. A reserva ficará aguardando a confirmação manual da agência ou a futura integração de pagamentos.',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Fechar'),
              ),
            ],
          ),
        );
        _load();
        return;
      }
      await showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            values.$2 == 'waitlist'
                ? 'Você entrou na lista de espera'
                : 'Pré-reserva criada',
          ),
          content: Text(
            values.$2 == 'waitlist'
                ? 'Avisaremos quando surgir uma vaga.'
                : 'Envie os detalhes ao parceiro pelo WhatsApp para confirmar disponibilidade e valor.',
          ),
          actions: [
            if (url != null)
              TextButton(
                onPressed: () => launchUrl(
                  Uri.parse(url),
                  mode: LaunchMode.externalApplication,
                ),
                child: const Text('Abrir WhatsApp'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Fechar'),
            ),
          ],
        ),
      );
      _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível criar a pré-reserva: $e')),
        );
      }
    }
  }

  Future<void> _openAssistedReservation(Map<String, dynamic> offer) async {
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => TourismOperatorReservationPage(
          unitId: _selected?['id']?.toString(),
          initialDate: _selectedDate,
          initialOfferId: offer['id']?.toString(),
        ),
      ),
    );
    if (created == true && mounted) await _load();
  }

  /// Payment is intentionally a second step. Creating the pre-reservation
  /// reserves the passenger data and capacity; only then can staff select a
  /// collection method and produce a provider request.
  Future<void> _openTourismPaymentDialog(
    Map<String, dynamic> reservation,
  ) async {
    if (_token == null || !mounted) return;
    final total = (reservation['agreed_amount'] as num?)?.toDouble() ?? 0;
    final paid = (reservation['amount_paid'] as num?)?.toDouble() ?? 0;
    final remaining = (total - paid).clamp(0, double.infinity).toDouble();
    if (remaining <= 0) {
      await ApiFeedback.show(
        context,
        'Esta reserva não possui saldo pendente.',
      );
      return;
    }
    final entry = TextEditingController(text: remaining.toStringAsFixed(2));
    var mode = 'full';
    var method = 'pix';
    final request = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final entered = double.tryParse(entry.text.replaceAll(',', '.')) ?? 0;
          final amount = mode == 'full' ? remaining : entered;
          final balance = (remaining - amount).clamp(0, double.infinity);
          return AlertDialog(
            title: Text(
              'Pagamento · ${reservation['reservation_number'] ?? ''}',
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Valor da reserva: R\$ ${total.toStringAsFixed(2)}'),
                  Text('Saldo pendente: R\$ ${remaining.toStringAsFixed(2)}'),
                  const SizedBox(height: 12),
                  RadioListTile<String>(
                    contentPadding: EdgeInsets.zero,
                    value: 'full',
                    groupValue: mode,
                    title: const Text('Pagamento total'),
                    onChanged: (value) => setDialogState(() => mode = value!),
                  ),
                  RadioListTile<String>(
                    contentPadding: EdgeInsets.zero,
                    value: 'partial',
                    groupValue: mode,
                    title: const Text('Pagamento parcial'),
                    onChanged: (value) => setDialogState(() => mode = value!),
                  ),
                  if (mode == 'partial') ...[
                    TextField(
                      controller: entry,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Valor da entrada (R\$)',
                      ),
                      onChanged: (_) => setDialogState(() {}),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Restante após esta entrada: R\$ ${balance.toStringAsFixed(2)}',
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: method,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Forma de pagamento',
                    ),
                    items: const [
                      DropdownMenuItem(value: 'pix', child: Text('PIX')),
                      DropdownMenuItem(
                        value: 'credit_card',
                        child: Text('Gerar link · crédito'),
                      ),
                      DropdownMenuItem(
                        value: 'debit_card',
                        child: Text('Gerar link · débito'),
                      ),
                      DropdownMenuItem(
                        value: 'in_person',
                        child: Text('Presencial · maquininha'),
                      ),
                    ],
                    onChanged: (value) =>
                        setDialogState(() => method = value ?? 'pix'),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Nesta fase, a forma de pagamento será apenas registrada. Nenhum PIX, cartão ou débito será cobrado pelo app.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Depois'),
              ),
              FilledButton(
                onPressed: amount <= 0 || amount > remaining
                    ? null
                    : () => Navigator.pop(dialogContext, {
                        'method': method,
                        'amount': amount,
                      }),
                child: const Text('Registrar forma de pagamento'),
              ),
            ],
          );
        },
      ),
    );
    if (request == null || !mounted) return;
    try {
      final result = await _api.postAuthorized(
        '/tourism/reservations/${reservation['id']}/payment-confirmation',
        request,
        _token!,
      );
      if (!mounted) return;
      final payment = Map<String, dynamic>.from(
        result['payment'] as Map? ?? const <String, dynamic>{},
      );
      final amount = (payment['amount'] as num?)?.toDouble() ?? 0;
      final method = payment['method']?.toString() ?? 'pix';
      final status = result['payment_status']?.toString() ?? 'pending';
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            status == 'paid'
                ? 'Reserva confirmada'
                : 'Pagamento parcial registrado',
          ),
          content: SelectableText(
            'Valor registrado: R\$ ${amount.toStringAsFixed(2)}\n\n'
            'Forma: $method\n'
            '${status == 'paid' ? 'A reserva está garantida.' : 'A reserva permanece como pré-reserva até o pagamento do saldo.'}',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Fechar'),
            ),
          ],
        ),
      );
      await _load();
    } catch (error) {
      if (mounted) await ApiFeedback.show(context, error.toString());
    }
  }

  Future<void> _openReservation(Map<String, dynamic> offer) async {
    if (_selected == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TourismReservationPage(offer: offer, unit: _selected!),
      ),
    );
    if (mounted) _load();
  }

  Future<void> _cloneOffer(Map<String, dynamic> offer) async {
    if (_token == null || _selected == null || _fleet.isEmpty) return;
    final name = TextEditingController(
      text: '${offer['name'] ?? 'Passeio'} (cópia)',
    );
    final sourceIds = ((offer['fleet_ids'] as List?) ?? const [])
        .map((value) => value.toString())
        .toSet();
    final selectedFleet = <String>{};
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocalState) => AlertDialog(
          title: const Text('Clonar passeio'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: name,
                    decoration: const InputDecoration(
                      labelText: 'Nome do passeio',
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Selecione outro meio de transporte. A capacidade será recalculada automaticamente.',
                  ),
                  ..._fleet.map((fleet) {
                    final id = fleet['id']?.toString() ?? '';
                    final isSource = sourceIds.contains(id);
                    return CheckboxListTile(
                      dense: true,
                      value: selectedFleet.contains(id),
                      title: Text(fleet['name']?.toString() ?? 'Transporte'),
                      subtitle: Text(
                        '${fleet['passenger_capacity'] ?? 0} passageiros',
                      ),
                      onChanged: isSource
                          ? null
                          : (value) => setLocalState(() {
                              if (value == true) {
                                selectedFleet.add(id);
                              } else {
                                selectedFleet.remove(id);
                              }
                            }),
                    );
                  }),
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
              onPressed: selectedFleet.isEmpty
                  ? null
                  : () => Navigator.pop(dialogContext, true),
              child: const Text('Clonar'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await _api.postAuthorized('/tourism/offers/${offer['id']}/clone', {
        'name': name.text.trim(),
        'fleet_ids': selectedFleet.toList(),
      }, _token!);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Passeio clonado com sucesso.')),
        );
      }
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível clonar o passeio: $error')),
        );
      }
    }
  }

  Future<void> _createOffer() async {
    if (_token == null || _selected == null) return;
    final name = TextEditingController();
    final description = TextEditingController();
    final offerTypes = <String>[
      'Passeio',
      'Passagem',
      'Transfer',
      'Atração',
      'Passeio náutico',
      'Passeio terrestre',
      'Trilha',
      'Ingresso',
    ];
    final selectedType = ValueNotifier<String>('Passeio');
    final price = TextEditingController(text: '0');
    final pricingMode = ValueNotifier<String>('per_person');
    final providerName = TextEditingController();
    final agencyCommission = TextEditingController();
    final affiliateCommission = TextEditingController(text: '0');
    final affiliateType = ValueNotifier<String>('percentage');
    final partnerCost = TextEditingController();
    final passagePrice = TextEditingController();
    final transferPrice = TextEditingController();
    final attractionPrice = TextEditingController();
    final duration = TextEditingController(text: '00:30');
    final providerType = ValueNotifier<String>('own');
    final capacity = TextEditingController(text: '1');
    final fuel = TextEditingController(text: '0');
    final crew = TextEditingController(text: '1');
    final itineraryRows = <Map<String, TextEditingController>>[];
    final fleetIds = <String>{};
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Novo passeio'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: name,
                    decoration: const InputDecoration(
                      labelText: 'Nome do passeio',
                    ),
                  ),
                  TextField(
                    controller: description,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Descrição'),
                  ),
                  ValueListenableBuilder<String>(
                    valueListenable: selectedType,
                    builder: (context, value, _) => Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: value,
                            decoration: const InputDecoration(
                              labelText: 'Tipo de passeio',
                            ),
                            items: [
                              for (final item in offerTypes)
                                DropdownMenuItem(
                                  value: item,
                                  child: Text(item),
                                ),
                            ],
                            onChanged: (next) =>
                                selectedType.value = next ?? value,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Adicionar tipo de passeio',
                          icon: const Icon(Icons.add_circle_outline),
                          onPressed: () async {
                            final controller = TextEditingController();
                            final added = await showDialog<String>(
                              context: context,
                              builder: (dialogContext) => AlertDialog(
                                title: const Text('Novo tipo de passeio'),
                                content: TextField(
                                  controller: controller,
                                  autofocus: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Nome',
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(dialogContext),
                                    child: const Text('Cancelar'),
                                  ),
                                  FilledButton(
                                    onPressed: () => Navigator.pop(
                                      dialogContext,
                                      controller.text.trim(),
                                    ),
                                    child: const Text('Adicionar'),
                                  ),
                                ],
                              ),
                            );
                            if (added != null &&
                                added.isNotEmpty &&
                                !offerTypes.contains(added)) {
                              offerTypes.add(added);
                              selectedType.value = added;
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                  TextField(
                    controller: price,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Valor do passeio (opcional)',
                    ),
                  ),
                  ValueListenableBuilder<String>(
                    valueListenable: pricingMode,
                    builder: (context, value, _) => DropdownButtonFormField<String>(
                      value: value,
                      decoration: const InputDecoration(
                        labelText: 'Forma de cobrança',
                        helperText:
                            'Escolha se o valor é por passageiro ou pela reserva inteira.',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'per_person',
                          child: Text('Por pessoa'),
                        ),
                        DropdownMenuItem(
                          value: 'per_reservation',
                          child: Text('Por reserva'),
                        ),
                      ],
                      onChanged: (next) => pricingMode.value = next ?? value,
                    ),
                  ),
                  ValueListenableBuilder<String>(
                    valueListenable: providerType,
                    builder: (context, selectedProvider, _) => Column(
                      children: [
                        DropdownButtonFormField<String>(
                          value: selectedProvider,
                          decoration: const InputDecoration(
                            labelText: 'Execução do passeio',
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'own',
                              child: Text('Passeio próprio'),
                            ),
                            DropdownMenuItem(
                              value: 'partner',
                              child: Text('Passeio de parceiro'),
                            ),
                          ],
                          onChanged: (value) =>
                              providerType.value = value ?? 'own',
                        ),
                        if (selectedProvider == 'partner') ...[
                          TextField(
                            controller: agencyCommission,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Comissão da agência por pessoa',
                              prefixText: 'R\$ ',
                              helperText:
                                  'Margem da agência na venda do passeio do parceiro.',
                            ),
                          ),
                          TextField(
                            controller: providerName,
                            decoration: const InputDecoration(
                              labelText: 'Parceiro executor',
                            ),
                          ),
                          TextField(
                            controller: partnerCost,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Custo do parceiro por pessoa',
                              prefixText: 'R\$ ',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Comissão do afiliado',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  ValueListenableBuilder<String>(
                    valueListenable: affiliateType,
                    builder: (context, type, _) => Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: type,
                            decoration: const InputDecoration(
                              labelText: 'Tipo',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'percentage',
                                child: Text('Porcentagem'),
                              ),
                              DropdownMenuItem(
                                value: 'fixed',
                                child: Text('Valor fixo'),
                              ),
                            ],
                            onChanged: (value) =>
                                affiliateType.value = value ?? type,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: affiliateCommission,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: type == 'fixed'
                                  ? 'Valor (R\$)'
                                  : 'Valor (%)',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Text(
                    'Regra aplicada somente quando a indicação virar reserva.',
                    style: TextStyle(fontSize: 12),
                  ),
                  TextField(
                    controller: duration,
                    decoration: const InputDecoration(
                      labelText: 'Duração / embarque (HH:MM)',
                      hintText: '00:30',
                    ),
                  ),
                  ValueListenableBuilder<String>(
                    valueListenable: selectedType,
                    builder: (context, type, _) => Column(
                      children: [
                        if (type == 'Passagem')
                          TextField(
                            controller: passagePrice,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Valor da passagem (opcional)',
                              prefixText: 'R\$ ',
                            ),
                          ),
                        if (type == 'Transfer')
                          TextField(
                            controller: transferPrice,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Valor do transfer (opcional)',
                              prefixText: 'R\$ ',
                            ),
                          ),
                        if (type == 'Atração')
                          TextField(
                            controller: attractionPrice,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Valor da atração (opcional)',
                              prefixText: 'R\$ ',
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (_fleet.isEmpty)
                    TextField(
                      controller: capacity,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Vagas por dia',
                        helperText: 'Para passeios sem transporte cadastrado.',
                      ),
                    ),
                  if (_fleet.isNotEmpty)
                    StatefulBuilder(
                      builder: (context, setLocalState) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 8),
                          const Text('Transportes autorizados para o passeio'),
                          const Text(
                            'Selecione os veículos próprios e/ou de parceiros que podem operar esta oferta.',
                            style: TextStyle(fontSize: 12),
                          ),
                          ..._fleet.map((item) {
                            final id = item['id']?.toString() ?? '';
                            final origin = item['ownership_type'] == 'partner'
                                ? 'Parceiro: ${item['partner_name'] ?? 'não informado'}'
                                : 'Próprio';
                            return CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              value: fleetIds.contains(id),
                              title: Text(
                                item['name']?.toString() ?? 'Veículo',
                              ),
                              subtitle: Text(
                                '$origin · ${item['passenger_capacity'] ?? 0} passageiros',
                              ),
                              onChanged: (checked) => setLocalState(() {
                                if (checked ?? false) {
                                  fleetIds.add(id);
                                } else {
                                  fleetIds.remove(id);
                                }
                                final total = _fleet
                                    .where(
                                      (fleet) => fleetIds.contains(
                                        fleet['id']?.toString(),
                                      ),
                                    )
                                    .fold<int>(
                                      0,
                                      (sum, fleet) =>
                                          sum +
                                          ((fleet['passenger_capacity'] as num?)
                                                  ?.toInt() ??
                                              0),
                                    );
                                capacity.text = '${total > 0 ? total : 1}';
                              }),
                            );
                          }),
                          if (fleetIds.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Text(
                                'Vagas disponíveis por dia: ${capacity.text}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          if (fleetIds.isEmpty)
                            TextField(
                              controller: capacity,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Vagas por dia',
                                helperText:
                                    'Informe a capacidade quando o passeio não usar transporte.',
                              ),
                            ),
                        ],
                      ),
                    ),
                  TextField(
                    controller: fuel,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Combustível estimado por passeio (L)',
                    ),
                  ),
                  TextField(
                    controller: crew,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Tripulação necessária',
                    ),
                  ),
                  StatefulBuilder(
                    builder: (context, setItineraryState) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Itinerário',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                            TextButton.icon(
                              onPressed: () => setItineraryState(
                                () => itineraryRows.add({
                                  'name': TextEditingController(),
                                  'address': TextEditingController(),
                                  'minutes': TextEditingController(text: '0'),
                                }),
                              ),
                              icon: const Icon(Icons.add),
                              label: const Text('Adicionar ponto'),
                            ),
                          ],
                        ),
                        if (itineraryRows.isEmpty)
                          const Text(
                            'Adicione os pontos turísticos e endereços do roteiro.',
                          ),
                        for (
                          var index = 0;
                          index < itineraryRows.length;
                          index++
                        )
                          Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Column(
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          controller:
                                              itineraryRows[index]['name'],
                                          decoration: InputDecoration(
                                            labelText: 'Ponto ${index + 1}',
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        onPressed: () => setItineraryState(
                                          () => itineraryRows.removeAt(index),
                                        ),
                                        icon: const Icon(Icons.delete_outline),
                                      ),
                                    ],
                                  ),
                                  TextField(
                                    controller: itineraryRows[index]['address'],
                                    decoration: const InputDecoration(
                                      labelText: 'Endereço do ponto turístico',
                                    ),
                                  ),
                                  TextField(
                                    controller: itineraryRows[index]['minutes'],
                                    decoration: const InputDecoration(
                                      labelText: 'Tempo desde o início (HH:MM)',
                                      hintText: '00:30',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    int parseDuration(String raw) {
      final value = raw.trim();
      final parts = value.split(':');
      if (parts.length == 2) {
        final hours = int.tryParse(parts[0]) ?? 0;
        final minutes = int.tryParse(parts[1]) ?? 0;
        return (hours * 60) + minutes;
      }
      return int.tryParse(value) ?? 0;
    }

    await _api.postAuthorized('/tourism/offers', {
      'unit_id': _selected!['id'],
      'name': name.text.trim(),
      'offer_type': selectedType.value,
      'description': description.text.trim(),
      'price': double.tryParse(price.text.replaceAll(',', '.')) ?? 0,
      'pricing_mode': pricingMode.value,
      'provider_type': providerType.value,
      'provider_name': providerName.text.trim().isEmpty
          ? null
          : providerName.text.trim(),
      'agency_commission_per_person': providerType.value == 'partner'
          ? double.tryParse(agencyCommission.text.replaceAll(',', '.'))
          : null,
      'affiliate_commission_type': affiliateType.value,
      'affiliate_commission_value':
          double.tryParse(affiliateCommission.text.replaceAll(',', '.')) ?? 0,
      'partner_cost_per_person': providerType.value == 'partner'
          ? double.tryParse(partnerCost.text.replaceAll(',', '.'))
          : null,
      'passage_price': double.tryParse(passagePrice.text.replaceAll(',', '.')),
      'transfer_price': double.tryParse(
        transferPrice.text.replaceAll(',', '.'),
      ),
      'attraction_price': double.tryParse(
        attractionPrice.text.replaceAll(',', '.'),
      ),
      'duration_minutes': parseDuration(duration.text),
      'capacity_per_day': fleetIds.isEmpty
          ? (int.tryParse(capacity.text) ?? 1)
          : null,
      'fleet_ids': fleetIds.toList(),
      'fuel_liters_per_trip':
          double.tryParse(fuel.text.replaceAll(',', '.')) ?? 0,
      'crew_capacity': int.tryParse(crew.text) ?? 1,
      'itinerary': itineraryRows
          .map(
            (row) => <String, dynamic>{
              'label': row['name']!.text.trim(),
              'name': row['name']!.text.trim(),
              'address': row['address']!.text.trim(),
              'estimated_minutes': parseDuration(row['minutes']!.text),
            },
          )
          .where((item) => (item['label'] as String).isNotEmpty)
          .toList(),
      'photos': [],
      'questionnaire': [],
    }, _token!);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Passeio criado com sucesso.')),
      );
      await _load();
    }
  }

  List<Map<String, dynamic>> _fleetForOffer(Map<String, dynamic> offer) {
    final rawIds = offer['fleet_ids'];
    final ids = rawIds is List
        ? rawIds.map((value) => value.toString()).toSet()
        : <String>{};
    final legacyId = offer['fleet_id']?.toString();
    if (ids.isEmpty && legacyId != null && legacyId.isNotEmpty) {
      ids.add(legacyId);
    }
    // Sem vínculo explícito, mantém compatibilidade com passeios a pé ou
    // cadastros antigos que ainda não selecionaram frota.
    if (ids.isEmpty) return List<Map<String, dynamic>>.from(_fleet);
    return _fleet
        .where((fleet) => ids.contains(fleet['id']?.toString()))
        .toList();
  }

  Future<void> _createDeparture() async {
    if (_token == null || _offers.isEmpty) return;
    List<Map<String, dynamic>> operators = [];
    try {
      operators = (await _api.getAuthorized(
        '/partners/operators',
        _token!,
      )).cast<Map<String, dynamic>>();
    } catch (_) {
      // The backend will still validate the selected operator. A manager can
      // create a draft departure when the staff list is temporarily offline.
    }
    Map<String, dynamic> selectedOffer = _selectedOffer ?? _offers.first;
    final initialFleet = _fleetForOffer(selectedOffer);
    String? fleetId = initialFleet.isEmpty
        ? null
        : initialFleet.first['id']?.toString();
    String? operatorId = operators.isEmpty
        ? null
        : operators.first['id']?.toString();
    var departureDate = DateTime.now().add(const Duration(days: 1));
    var departureTime = const TimeOfDay(hour: 8, minute: 0);
    final capacity = TextEditingController(
      text: '${selectedOffer['capacity_per_day'] ?? 1}',
    );
    final notes = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final selectableFleet = _fleetForOffer(selectedOffer);
          return AlertDialog(
            title: const Text('Nova saída do passeio'),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: selectedOffer['id']?.toString(),
                      decoration: const InputDecoration(labelText: 'Passeio'),
                      items: _offers
                          .map(
                            (offer) => DropdownMenuItem(
                              value: offer['id']?.toString(),
                              child: Text(
                                offer['name']?.toString() ?? 'Passeio',
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (id) => setDialogState(() {
                        selectedOffer = _offers.firstWhere(
                          (offer) => offer['id'] == id,
                        );
                        final allowedFleet = _fleetForOffer(selectedOffer);
                        fleetId = allowedFleet.isEmpty
                            ? null
                            : allowedFleet.first['id']?.toString();
                        final firstFleet = _fleetForOffer(selectedOffer);
                        capacity.text = firstFleet.isNotEmpty
                            ? '${firstFleet.first['passenger_capacity'] ?? selectedOffer['capacity_per_day'] ?? 1}'
                            : '${selectedOffer['capacity_per_day'] ?? 1}';
                      }),
                    ),
                    if (selectableFleet.isNotEmpty)
                      DropdownButtonFormField<String>(
                        initialValue: fleetId,
                        decoration: const InputDecoration(
                          labelText: 'Veículo ou embarcação',
                        ),
                        items: selectableFleet
                            .map(
                              (fleet) => DropdownMenuItem(
                                value: fleet['id']?.toString(),
                                child: Text(
                                  '${fleet['name']} · ${fleet['passenger_capacity']} passageiros',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (value) => setDialogState(() {
                          fleetId = value;
                          final selectedFleet = selectableFleet.firstWhere(
                            (fleet) => fleet['id']?.toString() == value,
                            orElse: () => <String, dynamic>{},
                          );
                          final passengerCapacity =
                              selectedFleet['passenger_capacity'];
                          if (passengerCapacity is num &&
                              passengerCapacity > 0) {
                            capacity.text = passengerCapacity
                                .toInt()
                                .toString();
                          }
                        }),
                      ),
                    if (operators.isNotEmpty)
                      DropdownButtonFormField<String>(
                        initialValue: operatorId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Operador responsável pela saída',
                          helperText:
                              'Somente este operador poderá realizar check-in e finalizar o passeio.',
                        ),
                        items: operators
                            .map(
                              (operator) => DropdownMenuItem(
                                value: operator['id']?.toString(),
                                child: Text(
                                  operator['name']?.toString() ?? 'Operador',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (value) =>
                            setDialogState(() => operatorId = value),
                      ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Data da saída'),
                      subtitle: Text(
                        '${departureDate.day.toString().padLeft(2, '0')}/${departureDate.month.toString().padLeft(2, '0')}/${departureDate.year}',
                      ),
                      trailing: const Icon(Icons.calendar_today_outlined),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          firstDate: DateTime.now(),
                          lastDate: DateTime.now().add(
                            const Duration(days: 730),
                          ),
                          initialDate: departureDate,
                        );
                        if (picked != null)
                          setDialogState(() => departureDate = picked);
                      },
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Horário da saída'),
                      subtitle: Text(departureTime.format(context)),
                      trailing: const Icon(Icons.schedule_outlined),
                      onTap: () async {
                        final picked = await showTimePicker(
                          context: context,
                          initialTime: departureTime,
                        );
                        if (picked != null)
                          setDialogState(() => departureTime = picked);
                      },
                    ),
                    TextField(
                      controller: capacity,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Capacidade de passageiros',
                        helperText:
                            'Quantidade de passageiros do transporte; não inclui a tripulação.',
                      ),
                    ),
                    TextField(
                      controller: notes,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Observações (opcional)',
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
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Criar saída'),
              ),
            ],
          );
        },
      ),
    );
    if (saved != true) return;
    try {
      final timestamp = DateTime(
        departureDate.year,
        departureDate.month,
        departureDate.day,
        departureTime.hour,
        departureTime.minute,
      );
      await _api.postAuthorized('/tourism/departures', {
        'offer_id': selectedOffer['id'],
        'fleet_id': fleetId,
        if (operatorId != null) 'operator_id': operatorId,
        'departure_at': timestamp.toIso8601String(),
        'capacity': int.tryParse(capacity.text) ?? 1,
        'notes': notes.text.trim(),
      }, _token!);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Saída criada com sucesso.')),
        );
        await _load();
      }
    } catch (error) {
      if (mounted) await ApiFeedback.show(context, error.toString());
    }
  }

  Future<void> _createInventoryItem() async {
    if (_token == null || _selected == null) return;
    final name = TextEditingController(text: 'Gasolina');
    final quantity = TextEditingController(text: '0');
    final minimum = TextEditingController(text: '0');
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Novo item de estoque'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Produto'),
              ),
              TextField(
                controller: quantity,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Quantidade'),
              ),
              TextField(
                controller: minimum,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Estoque mínimo'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    try {
      await _api.postAuthorized('/tourism/inventory', {
        'unit_id': _selected!['id'],
        'name': name.text.trim(),
        'unit': 'litro',
        'quantity': double.tryParse(quantity.text.replaceAll(',', '.')) ?? 0,
        'minimum_quantity':
            double.tryParse(minimum.text.replaceAll(',', '.')) ?? 0,
      }, _token!);
      await _load();
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível salvar o estoque: $error')),
        );
    }
  }

  Widget _referenceOfferPanel(BuildContext context) {
    final offer = _selectedOffer;
    if (offer == null) return const SizedBox.shrink();
    final photos = (offer['photos'] as List<dynamic>? ?? const []);
    final price = _money(offer['price'] ?? offer['price_per_person']);
    final available = _selectedDate == null
        ? null
        : _calendarAvailability[_dayKey(_selectedDate!)];
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 170,
            width: double.infinity,
            child: photos.isEmpty
                ? const ColoredBox(
                    color: Color(0xffdbeafe),
                    child: Icon(Icons.landscape_outlined, size: 64),
                  )
                : PageView.builder(
                    itemCount: photos.length,
                    itemBuilder: (_, index) => Image.network(
                      photos[index].toString(),
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const ColoredBox(
                        color: Color(0xffdbeafe),
                        child: Icon(Icons.image_not_supported_outlined),
                      ),
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  offer['name']?.toString() ?? 'Passeio',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(offer['offer_type']?.toString() ?? 'Passeio turístico'),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _InfoPill(
                      icon: Icons.calendar_today_outlined,
                      text: _selectedDate == null
                          ? 'Selecione uma data'
                          : _dayKey(_selectedDate!),
                    ),
                    if (!_isPublicCatalog && offer['capacity_per_day'] != null)
                      _InfoPill(
                        icon: Icons.groups_outlined,
                        text: 'Capacidade ${offer['capacity_per_day']}',
                      ),
                    _InfoPill(
                      icon: Icons.sell_outlined,
                      text: price == 0
                          ? 'Realize a cotação'
                          : 'R\$ ${price.toStringAsFixed(2)} / pessoa',
                    ),
                  ],
                ),
                if (available != null && !_isPublicCatalog) ...[
                  const SizedBox(height: 12),
                  Chip(
                    avatar: Icon(
                      available > 0 ? Icons.check_circle : Icons.warning_amber,
                      color: available > 0 ? Colors.green : Colors.orange,
                    ),
                    label: Text(
                      available > 0
                          ? 'Disponíveis: $available'
                          : 'Data lotada · lista de espera',
                    ),
                  ),
                ],
                if ((offer['description'] ?? '').toString().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(offer['description'].toString()),
                ],
                const SizedBox(height: 14),
                if (widget.salesMode)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      onPressed: available == null || available <= 0
                          ? null
                          : () => _openAssistedReservation(offer),
                      icon: const Icon(Icons.add_circle_outline),
                      label: const Text('Criar nova reserva'),
                    ),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () => widget.managementMode
                            ? _openAssistedReservation(offer)
                            : _openReservation(offer),
                        icon: const Icon(Icons.calendar_month),
                        label: const Text('Criar reserva'),
                      ),
                      if (_canGenerateAffiliateLink)
                        OutlinedButton.icon(
                          onPressed: () => _generateAffiliateLink(offer),
                          icon: const Icon(Icons.share_outlined),
                          label: const Text('Link de afiliado'),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedDayReservations(BuildContext context) {
    if ((!widget.salesMode && !widget.managementMode) ||
        _selectedDate == null) {
      return const SizedBox.shrink();
    }
    final day = _dayKey(_selectedDate!);
    final reservations = _reservations
        .where((reservation) {
          final scheduled =
              reservation['scheduled_date']?.toString() ??
              reservation['date']?.toString();
          return scheduled != null && scheduled.startsWith(day);
        })
        .toList(growable: false);
    final pending = reservations
        .where((reservation) {
          final status = reservation['status']?.toString();
          return status == 'pending_whatsapp' || status == 'pending_payment';
        })
        .toList(growable: false);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Reservas do dia',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              'A lista acompanha o passeio selecionado e a data marcada no calendário.',
              style: TextStyle(color: Colors.blueGrey.shade700),
            ),
            const SizedBox(height: 10),
            if (reservations.isEmpty)
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.event_available_outlined),
                title: Text('Nenhuma reserva para este passeio nesta data.'),
              )
            else
              ...reservations.map(
                (reservation) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.confirmation_number_outlined),
                  title: Text(
                    reservation['reservation_number']?.toString() ??
                        reservation['id']?.toString() ??
                        'Reserva',
                  ),
                  subtitle: Text(
                    '${reservation['customer_name'] ?? 'Cliente'} · '
                    '${reservation['party_size'] ?? 1} participante(s)',
                  ),
                  trailing: Wrap(
                    spacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _PaymentStatusChip(reservation: reservation),
                      IconButton(
                        tooltip: 'Ver detalhes e gerenciar',
                        onPressed: () => _openReservationDetails(reservation),
                        icon: const Icon(Icons.open_in_new),
                      ),
                    ],
                  ),
                  onTap: () => _openReservationDetails(reservation),
                ),
              ),
            if (pending.isNotEmpty) ...[
              const Divider(height: 24),
              const Text(
                'Solicitações pendentes',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              for (final reservation in pending)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.pending_actions_outlined),
                  title: Text(
                    reservation['customer_name']?.toString() ?? 'Cliente',
                  ),
                  subtitle: Text(
                    reservation['status'] == 'pending_payment'
                        ? 'Aguardando pagamento'
                        : 'Aguardando tratativa',
                  ),
                  onTap: () => _openReservationDetails(reservation),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _openReservationDetails(Map<String, dynamic> reservation) async {
    final id = reservation['id']?.toString();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          reservation['reservation_number']?.toString() ??
              'Detalhes da reserva',
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Passeio: ${reservation['offer_name'] ?? '—'}'),
              Text('Cliente: ${reservation['customer_name'] ?? '—'}'),
              Text('Data: ${reservation['scheduled_date'] ?? '—'}'),
              Text('Passageiros: ${reservation['party_size'] ?? 1}'),
              Text(
                'Pagamento: ${reservation['payment_status'] ?? reservation['status'] ?? 'pendente'}',
              ),
              Text('Transporte: ${reservation['fleet_name'] ?? 'A definir'}'),
            ],
          ),
        ),
        actions: [
          if (id != null && reservation['status'] == 'pending_whatsapp')
            TextButton(
              onPressed: () async {
                Navigator.pop(dialogContext);
                await _confirmReservation(reservation);
              },
              child: const Text('Definir valor'),
            ),
          if (id != null && reservation['status'] == 'pending_payment')
            FilledButton(
              onPressed: () async {
                Navigator.pop(dialogContext);
                await _payReservation(reservation);
              },
              child: const Text('Registrar pagamento'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  Future<void> _configureCommissions() async {
    if (_token == null || _selected == null || !_isManager) return;
    final affiliate = TextEditingController(
      text: (_selected!['affiliate_commission_value'] ?? 0).toString(),
    );
    final operator = TextEditingController(
      text: (_selected!['operator_commission_value'] ?? 0).toString(),
    );
    String affiliateType =
        _selected!['affiliate_commission_type']?.toString() ?? 'percentage';
    String operatorType =
        _selected!['operator_commission_type']?.toString() ?? 'percentage';
    bool accepts = _selected!['accepts_affiliates'] == true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Comissões do serviço'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  value: accepts,
                  onChanged: (v) => setState(() => accepts = v),
                  title: const Text('Aceitar afiliados'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: affiliateType,
                  items: const [
                    DropdownMenuItem(
                      value: 'percentage',
                      child: Text('Afiliado: porcentagem'),
                    ),
                    DropdownMenuItem(
                      value: 'fixed',
                      child: Text('Afiliado: valor fixo'),
                    ),
                  ],
                  onChanged: (v) =>
                      setState(() => affiliateType = v ?? 'percentage'),
                ),
                TextField(
                  controller: affiliate,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Comissão do afiliado',
                  ),
                ),
                DropdownButtonFormField<String>(
                  initialValue: operatorType,
                  items: const [
                    DropdownMenuItem(
                      value: 'percentage',
                      child: Text('Operador: porcentagem'),
                    ),
                    DropdownMenuItem(
                      value: 'fixed',
                      child: Text('Operador: valor fixo'),
                    ),
                  ],
                  onChanged: (v) =>
                      setState(() => operatorType = v ?? 'percentage'),
                ),
                TextField(
                  controller: operator,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Comissão do operador',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await _api.putAuthorized('/tourism/units/${_selected!['id']}/commissions', {
      'accepts_affiliates': accepts,
      'affiliate_commission_type': affiliateType,
      'affiliate_commission_value':
          double.tryParse(affiliate.text.replaceAll(',', '.')) ?? 0,
      'operator_commission_type': operatorType,
      'operator_commission_value':
          double.tryParse(operator.text.replaceAll(',', '.')) ?? 0,
    }, _token!);
    await _load();
  }

  Future<void> _configureService() async {
    if (_token == null || _selected == null || !_isManager) return;
    final unit = _selected!;
    final name = TextEditingController(text: unit['name']?.toString() ?? '');
    final responsible = TextEditingController(
      text: unit['responsible_name']?.toString() ?? '',
    );
    final address = TextEditingController(
      text: unit['address']?.toString() ?? '',
    );
    final city = TextEditingController(text: unit['city']?.toString() ?? '');
    final phone = TextEditingController(
      text: unit['whatsapp_phone']?.toString() ?? '',
    );
    final description = TextEditingController(
      text: unit['description']?.toString() ?? '',
    );
    var accepts = unit['accepts_affiliates'] == true;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Configurações do serviço turístico'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                children: [
                  TextField(
                    controller: name,
                    decoration: const InputDecoration(
                      labelText: 'Nome do serviço',
                    ),
                  ),
                  TextField(
                    controller: responsible,
                    decoration: const InputDecoration(labelText: 'Responsável'),
                  ),
                  TextField(
                    controller: address,
                    decoration: const InputDecoration(labelText: 'Endereço'),
                  ),
                  TextField(
                    controller: city,
                    decoration: const InputDecoration(labelText: 'Cidade'),
                  ),
                  TextField(
                    controller: phone,
                    decoration: const InputDecoration(labelText: 'WhatsApp'),
                  ),
                  TextField(
                    controller: description,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Descrição pública',
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: accepts,
                    onChanged: (value) => setState(() => accepts = value),
                    title: const Text('Aceitar afiliados neste serviço'),
                  ),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Horário de funcionamento é mantido na configuração da unidade.',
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
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
    if (saved != true || !mounted) return;
    await _api.putAuthorized('/tourism/units/${unit['id']}', {
      'name': name.text.trim(),
      'responsible_name': responsible.text.trim().isEmpty
          ? null
          : responsible.text.trim(),
      'address': address.text.trim().isEmpty ? null : address.text.trim(),
      'city': city.text.trim().isEmpty ? null : city.text.trim(),
      'whatsapp_phone': phone.text.trim().isEmpty ? null : phone.text.trim(),
      'description': description.text.trim().isEmpty
          ? null
          : description.text.trim(),
      'accepts_affiliates': accepts,
    }, _token!);
    await _load();
  }

  Future<void> _showCommissionReport() async {
    if (_token == null || _selected == null) return;
    try {
      final report = await _api.getAuthorizedMap(
        '/tourism/commissions/report?unit_id=${_selected!['id']}',
        _token!,
      );
      if (!mounted) return;
      final totalReservations = report['total_reservations'] ?? 0;
      final companyTotal = report['company_total'] ?? 0;
      final operatorTotal = report['operator_total'] ?? 0;
      final affiliateTotal = report['affiliate_total'] ?? 0;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Relatório de comissões'),
          content: Text(
            'Reservas: $totalReservations\n'
            'Empresa: R\$ $companyTotal\n'
            'Operadores: R\$ $operatorTotal\n'
            'Afiliados: R\$ $affiliateTotal',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Fechar'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) await ApiFeedback.show(context, error.toString());
    }
  }

  Future<void> _generateAffiliateLink(Map<String, dynamic> offer) async {
    if (_token == null) return;
    final codeController = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Link de indicação'),
        content: TextField(
          controller: codeController,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'Código do afiliado'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, codeController.text.trim()),
            child: const Text('Gerar link'),
          ),
        ],
      ),
    );
    if (code == null || code.isEmpty || !mounted) return;
    try {
      final result = await _api.getAuthorizedMap(
        '/tourism/offers/${offer['id']}/affiliate-link?affiliate_code=${Uri.encodeQueryComponent(code)}',
        _token!,
      );
      if (!mounted) return;
      final whatsapp = result['whatsapp_url']?.toString();
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Indicação pronta'),
          content: SelectableText(
            result['message']?.toString() ?? result['link'].toString(),
          ),
          actions: [
            if (whatsapp != null)
              TextButton(
                onPressed: () => launchUrl(
                  Uri.parse(whatsapp),
                  mode: LaunchMode.externalApplication,
                ),
                child: const Text('Enviar pelo WhatsApp'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Fechar'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) await ApiFeedback.show(context, error.toString());
    }
  }

  Future<void> _confirmReservation(Map<String, dynamic> reservation) async {
    if (_token == null) return;
    final amount = TextEditingController(text: '0');
    final mode = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Confirmar solicitação'),
        content: TextField(
          controller: amount,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Valor combinado (R\$)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'partial'),
            child: const Text('Pagamento parcial'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, 'full'),
            child: const Text('Pagamento total'),
          ),
        ],
      ),
    );
    if (mode == null) return;
    try {
      await _api.postAuthorized(
        '/tourism/reservations/${reservation['id']}/confirm',
        {
          'amount': double.tryParse(amount.text.replaceAll(',', '.')) ?? 0,
          'payment_mode': mode,
        },
        _token!,
      );
      _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível confirmar: $e')),
        );
      }
    }
  }

  Future<void> _payReservation(Map<String, dynamic> reservation) async {
    await _openTourismPaymentDialog(reservation);
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    if (_units.isEmpty) {
      children.add(
        const Card(
          child: Padding(
            padding: EdgeInsets.all(20),
            child: Text('Nenhum serviço turístico disponível.'),
          ),
        ),
      );
    } else {
      if (widget.managementMode) {
        children.add(
          Card(
            color: const Color(0xffe5f0ff),
            child: const ListTile(
              leading: Icon(Icons.info_outline, color: Color(0xff1264d8)),
              title: Text('Visão do operador'),
              subtitle: Text(
                'Você pode criar pré-reservas e reservas para os passeios. A edição dos passeios, preços e capacidades é restrita aos administradores.',
              ),
            ),
          ),
        );
        children.add(const SizedBox(height: 8));
      }
      // A map marker already identifies the unit. Public customers must not
      // be asked to choose the partner/module a second time.
      if (widget.managementMode || widget.initialUnitId == null) {
        children.add(
          DropdownButtonFormField<String>(
            initialValue: _selected?['id']?.toString(),
            decoration: const InputDecoration(labelText: 'Serviço'),
            items: _units
                .map(
                  (u) => DropdownMenuItem(
                    value: u['id'].toString(),
                    child: Text(
                      u['name'].toString(),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: (id) {
              if (id == null) return;
              setState(
                () => _selected = _units.firstWhere((u) => u['id'] == id),
              );
              _load();
            },
          ),
        );
      }
    }
    if (widget.managementMode && !widget.salesMode && _selected != null) {
      children.add(
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const Icon(
                  Icons.inventory_2_outlined,
                  color: Color(0xFF169FC4),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Estoque de combustível: ${_inventory.isEmpty ? 'não cadastrado' : _inventory.map((i) => '${i['name']}: ${i['quantity']} ${i['unit']}').join(' · ')}',
                  ),
                ),
                IconButton(
                  onPressed: _createInventoryItem,
                  icon: const Icon(Icons.add),
                  tooltip: 'Adicionar item',
                ),
              ],
            ),
          ),
        ),
      );
      children.add(const SizedBox(height: 8));
    }
    if (_offers.isNotEmpty) {
      children.add(
        LayoutBuilder(
          builder: (context, constraints) {
            final calendar = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildAvailabilityCalendar(context),
                if (widget.salesMode || widget.managementMode)
                  Card(
                    child: Column(
                      children: [
                        ListTile(
                          title: Text('Passeios do dia'),
                          trailing: Text('${_offers.length} passeios'),
                        ),
                        for (final offer in _offers)
                          ListTile(
                            selected: _selectedOffer?['id'] == offer['id'],
                            selectedTileColor: Theme.of(
                              context,
                            ).colorScheme.primaryContainer,
                            leading: (offer['photos'] as List? ?? []).isEmpty
                                ? const Icon(Icons.tour)
                                : SizedBox(
                                    width: 64,
                                    height: 48,
                                    child: Image.network(
                                      offer['photos'][0],
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) =>
                                          const Icon(Icons.landscape),
                                    ),
                                  ),
                            title: Text(offer['name']),
                            subtitle: Text(
                              'R\$ ${_money(offer['price'] ?? offer['price_per_person']).toStringAsFixed(2)}',
                            ),
                            trailing: IconButton(
                              tooltip: 'Criar reserva para este passeio',
                              icon: const Icon(Icons.add_circle_outline),
                              onPressed: () => _openAssistedReservation(offer),
                            ),
                            onTap: () => setState(() {
                              _selectedOffer = offer;
                              _calendarAvailability =
                                  _offerAvailability[offer['id']] ?? {};
                            }),
                          ),
                      ],
                    ),
                  ),
              ],
            );
            final detail = _referenceOfferPanel(context);
            // Keep the two-pane layout on wide desktop screens. When Flutter
            // reports a hinge/fold obstruction, use a single scrollable
            // column so no card crosses the physical hinge on foldables.
            final hasFoldObstruction = MediaQuery.displayFeaturesOf(context)
                .any(
                  (feature) =>
                      feature.bounds.width > 0 || feature.bounds.height > 0,
                );
            if (constraints.maxWidth >= 1100 && !hasFoldObstruction) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: calendar),
                  const SizedBox(width: 14),
                  Expanded(child: detail),
                ],
              );
            }
            return Column(
              children: [calendar, const SizedBox(height: 12), detail],
            );
          },
        ),
      );
      children.add(const SizedBox(height: 12));
      if (widget.salesMode || widget.managementMode) {
        children.add(_buildSelectedDayReservations(context));
        children.add(const SizedBox(height: 12));
      }
    }
    children.add(const SizedBox(height: 16));
    for (final offer in widget.salesMode ? <Map<String, dynamic>>[] : _offers) {
      final price = _money(offer['price'] ?? offer['price_per_person']);
      final selectedAvailable =
          _selectedDate == null || _selectedOffer?['id'] != offer['id']
          ? null
          : _calendarAvailability[_dayKey(_selectedDate!)];
      final fuelLiters =
          (offer['fuel_liters_per_trip'] as num?)?.toDouble() ?? 0;
      children.add(
        Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if ((offer['photos'] as List?)?.isNotEmpty == true)
                  SizedBox(
                    height: 150,
                    child: PageView(
                      children: (offer['photos'] as List)
                          .map(
                            (url) => ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.network(
                                url.toString(),
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => const Icon(
                                  Icons.image_not_supported_outlined,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        offer['name'].toString(),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    if (widget.managementMode && _isManager)
                      IconButton(
                        tooltip: 'Clonar passeio',
                        onPressed: () => _cloneOffer(offer),
                        icon: const Icon(Icons.copy_outlined),
                      ),
                  ],
                ),
                if (!_isPublicCatalog)
                  TextButton.icon(
                    onPressed: () async {
                      setState(() => _selectedOffer = offer);
                      await _loadCalendarAvailability();
                      if (mounted) setState(() {});
                    },
                    icon: const Icon(Icons.event_available_outlined, size: 18),
                    label: const Text('Ver disponibilidade deste passeio'),
                  ),
                if (selectedAvailable != null && !_isPublicCatalog)
                  Align(
                    alignment: Alignment.centerRight,
                    child: Chip(
                      label: Text(
                        selectedAvailable > 0
                            ? 'Disponíveis: $selectedAvailable'
                            : 'Data lotada',
                      ),
                      backgroundColor: selectedAvailable > 0
                          ? Colors.green.withValues(alpha: .14)
                          : Colors.orange.withValues(alpha: .16),
                    ),
                  ),
                if (offer['offer_type'] != null)
                  Chip(label: Text(offer['offer_type'].toString())),
                if ((offer['description'] ?? '').toString().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(offer['description'].toString()),
                  ),
                const SizedBox(height: 8),
                if (!_isPublicCatalog && offer['capacity_per_day'] != null)
                  Text('Capacidade: ${offer['capacity_per_day']} pessoas/dia'),
                if (offer['fleet_id'] != null)
                  Text(
                    'Frota: ${_fleet.firstWhere((v) => v['id'] == offer['fleet_id'], orElse: () => {'name': 'veículo vinculado'})['name']}',
                  ),
                if (!_isPublicCatalog && fuelLiters > 0)
                  Text(
                    'Combustível estimado: ${fuelLiters.toStringAsFixed(0)} L/passeio',
                  ),
                Text(
                  price == 0
                      ? 'Realize a cotação com o parceiro'
                      : 'A partir de R\$ ${price.toStringAsFixed(2)}',
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    onPressed: () => widget.managementMode
                        ? _openAssistedReservation(offer)
                        : _openReservation(offer),
                    icon: const Icon(Icons.calendar_month),
                    label: Text(
                      widget.managementMode || widget.salesMode
                          ? 'Criar reserva'
                          : 'Reservar',
                    ),
                  ),
                ),
                if (_canGenerateAffiliateLink)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () => _generateAffiliateLink(offer),
                      icon: const Icon(Icons.share_outlined),
                      label: const Text('Gerar link de afiliado'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    if (_reservations.isNotEmpty && !widget.salesMode) {
      children.add(const Divider(height: 32));
      children.add(
        Text(
          widget.managementMode ? 'Solicitações recebidas' : 'Minhas reservas',
          style: Theme.of(context).textTheme.titleLarge,
        ),
      );
      children.addAll(
        _reservations.map(
          (r) => ListTile(
            title: Text(r['offer_name']?.toString() ?? 'Passeio'),
            subtitle: Text(
              '${r['reservation_number'] ?? r['id']} · ${r['customer_name'] ?? 'Cliente'}\n'
              '${r['scheduled_date']} · ${r['party_size']} pessoa(s)\n'
              'Pagamento: ${r['payment_status'] == 'paid'
                  ? 'pago'
                  : r['payment_mode'] == 'partial'
                  ? 'parcial'
                  : 'pendente'} · '
              'Saldo: R\$ ${(((r['agreed_amount'] as num?) ?? 0) - ((r['amount_paid'] as num?) ?? 0)).toStringAsFixed(2)}',
            ),
            isThreeLine: true,
            trailing: r['status'] == 'pending_whatsapp'
                ? widget.managementMode
                      ? TextButton(
                          onPressed: () => _confirmReservation(r),
                          child: const Text('Definir valor'),
                        )
                      : null
                : r['status'] == 'pending_payment'
                ? FilledButton(
                    onPressed: () => _payReservation(r),
                    child: const Text('Pagar'),
                  )
                : null,
          ),
        ),
      );
    }
    if (widget.salesMode && !_loading && _error == null) {
      return DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Turismo · Reservas'),
            bottom: TabBar(
              tabs: [
                const Tab(text: 'Calendário de passeios'),
                Tab(text: _isManager ? 'Gestão de reservas' : 'Minhas vendas'),
              ],
            ),
          ),
          body: TabBarView(
            children: [
              ListView(padding: const EdgeInsets.all(16), children: children),
              _TourSalesReport(_token!, _isManager),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.salesMode
              ? 'Reservas de passeios'
              : widget.managementMode
              ? 'Gestão de serviços turísticos'
              : (_selected?['name']?.toString() ?? 'Serviços do parceiro'),
        ),
        actions: [
          if (widget.managementMode && _isManager)
            IconButton(
              onPressed: _createOffer,
              icon: const Icon(Icons.add_business),
              tooltip: 'Novo passeio',
            ),
          if (widget.managementMode && _isManager)
            IconButton(
              onPressed: _createDeparture,
              icon: const Icon(Icons.directions_boat_outlined),
              tooltip: 'Nova saída',
            ),
          if (widget.managementMode && _isManager)
            IconButton(
              onPressed: _configureCommissions,
              icon: const Icon(Icons.percent),
              tooltip: 'Comissões',
            ),
          if (widget.managementMode && _isManager)
            IconButton(
              onPressed: _configureService,
              icon: const Icon(Icons.settings_outlined),
              tooltip: 'Configurações do serviço',
            ),
          if (widget.managementMode && _isManager)
            IconButton(
              onPressed: _showCommissionReport,
              icon: const Icon(Icons.bar_chart),
              tooltip: 'Relatório de comissões',
            ),
          if (widget.managementMode && _isManager)
            IconButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => TourismOperationsPage(
                    unitId: _selected?['id']?.toString(),
                  ),
                ),
              ),
              icon: const Icon(Icons.event_note_outlined),
              tooltip: 'Operação diária',
            ),
          if (widget.managementMode && _isManager)
            IconButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const TourismFleetPage()),
              ),
              icon: const Icon(Icons.directions_boat_outlined),
              tooltip: 'Frota e manutenção',
            ),
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: children,
              ),
            ),
    );
  }
}

class _InfoPill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _InfoPill({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Chip(
    avatar: Icon(icon, size: 16),
    label: Text(text, overflow: TextOverflow.ellipsis),
  );
}

class _PaymentStatusChip extends StatelessWidget {
  final Map<String, dynamic> reservation;

  const _PaymentStatusChip({required this.reservation});

  @override
  Widget build(BuildContext context) {
    final status =
        reservation['payment_status']?.toString() ??
        reservation['status']?.toString() ??
        'pending';
    final paid = status == 'paid' || status == 'confirmed';
    final partial = status == 'partial' || status == 'pending_payment';
    return Chip(
      label: Text(
        paid
            ? 'Pago'
            : partial
            ? 'Parcial'
            : 'Pendente',
      ),
      backgroundColor: paid
          ? Colors.green.withValues(alpha: .14)
          : partial
          ? Colors.orange.withValues(alpha: .16)
          : Colors.blueGrey.withValues(alpha: .12),
    );
  }
}
