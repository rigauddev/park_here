import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';
import '../../../core/widgets/form_input_formatters.dart';
import 'sports_evaluation_page.dart';
import 'sports_payment_page.dart';
import 'sports_teams_page.dart';

class SportsReservationDetailsPage extends StatefulWidget {
  final Map<String, dynamic> reservation;
  const SportsReservationDetailsPage({super.key, required this.reservation});

  @override
  State<SportsReservationDetailsPage> createState() =>
      _SportsReservationDetailsPageState();
}

class _SportsReservationDetailsPageState
    extends State<SportsReservationDetailsPage> {
  final _api = ApiService();
  List<Map<String, dynamic>> _participants = const [];
  bool _loading = true;

  Future<String> _token() async {
    final access = (await LocalStorageService().getTokens())['access'];
    if (access == null) throw Exception('Sessão expirada.');
    return access;
  }

  String _statusLabel(Map<String, dynamic> participant) {
    if (participant['payment_status'] == 'paid') return 'Pago';
    switch (participant['status']) {
      case 'pending_registration':
        return 'Cadastro pendente';
      case 'invite_sent':
        return 'Convocação enviada';
      default:
        return 'Pagamento pendente';
    }
  }

  Future<void> _sharePreRegistration(Map<String, dynamic> participant) async {
    final name = participant['name'] ?? 'participante';
    final activation = await _resendActivation(participant, notify: false);
    final uri = Uri.parse(
      'https://wa.me/?text=${Uri.encodeComponent('Olá $name! Seu pré-cadastro está pronto. Ative sua conta e conclua o pagamento: $activation')}',
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<String> _resendActivation(
    Map<String, dynamic> participant, {
    bool notify = true,
  }) async {
    try {
      final result = await _api.postAuthorized(
        '/sports/reservations/${widget.reservation['id']}/participants/${participant['id']}/resend-activation',
        {},
        await _token(),
      );
      if (notify && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result['email_sent'] == true
                  ? 'Link de ativação reenviado por e-mail.'
                  : 'Link de ativação gerado.',
            ),
          ),
        );
      }
      return '${result['activation_url'] ?? ''}';
    } catch (error) {
      if (notify && mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      rethrow;
    }
  }

  void _payParticipant(Map<String, dynamic> participant) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SportsPaymentPage(
          reservation: widget.reservation,
          participant: participant,
        ),
      ),
    ).then((_) => _loadParticipants());
  }

  @override
  void initState() {
    super.initState();
    _loadParticipants();
  }

  Future<void> _loadParticipants() async {
    if (mounted) setState(() => _loading = true);
    try {
      final id = widget.reservation['id'];
      final data = await _api.getAuthorized(
        '/sports/reservations/$id/participants',
        await _token(),
      );
      if (!mounted) return;
      setState(() {
        _participants = data.whereType<Map<String, dynamic>>().toList();
        if (_participants.isNotEmpty &&
            _participants.every((item) => item['payment_status'] == 'paid')) {
          widget.reservation['payment_status'] = 'paid';
          widget.reservation['status'] = 'confirmed';
        }
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addParticipant() async {
    final cpf = TextEditingController();
    final name = TextEditingController();
    final email = TextEditingController();
    final phone = TextEditingController();
    var searching = false;
    try {
      final submitted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Adicionar participante'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: cpf,
                    keyboardType: TextInputType.number,
                    inputFormatters: [BrazilianInputFormatters.cpf],
                    decoration: InputDecoration(
                      labelText: 'CPF *',
                      suffixIcon: IconButton(
                        tooltip: 'Buscar cliente',
                        onPressed: searching
                            ? null
                            : () async {
                                final digits = cpf.text.replaceAll(
                                  RegExp(r'\D'),
                                  '',
                                );
                                if (digits.length != 11) return;
                                setDialogState(() => searching = true);
                                try {
                                  final result = await _api.getAuthorizedMap(
                                    '/sports/customers/lookup?cpf=$digits',
                                    await _token(),
                                  );
                                  final customer = (result['customer'] as Map?)
                                      ?.cast<String, dynamic>();
                                  if (customer != null) {
                                    name.text = '${customer['name'] ?? ''}';
                                    email.text = '${customer['email'] ?? ''}';
                                    phone.text = '${customer['phone'] ?? ''}';
                                  }
                                } finally {
                                  if (context.mounted) {
                                    setDialogState(() => searching = false);
                                  }
                                }
                              },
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
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: name,
                    decoration: const InputDecoration(
                      labelText: 'Nome completo *',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'E-mail *'),
                  ),
                  const SizedBox(height: 8),
                  CountryPhoneField(controller: phone, labelText: 'Contato'),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Adicionar'),
              ),
            ],
          ),
        ),
      );
      if (submitted != true || !mounted) return;
      final digits = cpf.text.replaceAll(RegExp(r'\D'), '');
      if (digits.length != 11 ||
          name.text.trim().isEmpty ||
          email.text.trim().isEmpty) {
        throw Exception('Informe CPF, nome e e-mail do participante.');
      }
      await _api.postAuthorized(
        '/sports/reservations/${widget.reservation['id']}/participants',
        {
          'cpf': digits,
          'name': name.text.trim(),
          'email': email.text.trim(),
          if (phone.text.trim().isNotEmpty) 'phone': phone.text.trim(),
        },
        await _token(),
      );
      await _loadParticipants();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      cpf.dispose();
      name.dispose();
      email.dispose();
      phone.dispose();
    }
  }

  String _dateTimeLabel(dynamic value) {
    final parsed = DateTime.tryParse('$value')?.toLocal();
    if (parsed == null) return 'Não informado';
    final date =
        '${parsed.day.toString().padLeft(2, '0')}/${parsed.month.toString().padLeft(2, '0')}/${parsed.year}';
    final time =
        '${parsed.hour.toString().padLeft(2, '0')}:${parsed.minute.toString().padLeft(2, '0')}';
    return '$date · $time';
  }

  Widget _statusPill(
    BuildContext context,
    String label, {
    bool warning = false,
  }) {
    final color = warning ? Colors.orange.shade800 : Colors.green.shade700;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget _detailRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final id = '${widget.reservation['id'] ?? ''}';
    final displayNumber =
        widget.reservation['reservation_number']?.toString() ??
        (id.isEmpty
            ? 'Reserva'
            : 'RES-${id.substring(0, id.length > 8 ? 8 : id.length).toUpperCase()}');
    final status = '${widget.reservation['status'] ?? 'pending'}';
    final paid = widget.reservation['payment_status'] == 'paid';
    final fieldName =
        widget.reservation['field_name']?.toString() ??
        widget.reservation['service_name']?.toString() ??
        'Campo ou quadra';
    final partnerName =
        widget.reservation['partner_name']?.toString() ??
        widget.reservation['unit_name']?.toString() ??
        'Estabelecimento';
    final total = (widget.reservation['total_amount'] as num?)?.toDouble() ?? 0;
    return Scaffold(
      appBar: AppBar(title: const Text('Detalhes da reserva')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 36),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$displayNumber · Titular da reserva',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Detalhes da reserva',
                          style: Theme.of(context).textTheme.headlineMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$fieldName · $partnerName',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ],
                    ),
                  ),
                  _statusPill(
                    context,
                    status == 'completed'
                        ? 'Finalizada'
                        : paid
                        ? 'Confirmada'
                        : 'Pendente de pagamento',
                    warning: !paid,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Partida',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _detailRow(
                        'Data e início',
                        _dateTimeLabel(widget.reservation['starts_at']),
                      ),
                      _detailRow(
                        'Término',
                        _dateTimeLabel(widget.reservation['ends_at']),
                      ),
                      _detailRow(
                        'Status',
                        status == 'completed' ? 'Finalizada' : status,
                      ),
                      _detailRow(
                        'Pagamento',
                        paid ? 'Pago' : 'Pendente de pagamento',
                      ),
                      _detailRow(
                        'Valor total',
                        'R\$ ${total.toStringAsFixed(2).replaceAll('.', ',')}',
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    SportsTeamsPage(reservationId: id),
                              ),
                            ),
                            icon: const Icon(Icons.groups_outlined),
                            label: const Text('Times e posições'),
                          ),
                          if (status == 'completed')
                            OutlinedButton.icon(
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => SportsEvaluationPage(
                                    reservationId: id,
                                    participants: _participants,
                                  ),
                                ),
                              ),
                              icon: const Icon(Icons.star_outline),
                              label: const Text('Avaliar participantes'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Participantes',
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                          ),
                          if (status != 'completed' && status != 'cancelled')
                            TextButton.icon(
                              onPressed: _addParticipant,
                              icon: const Icon(Icons.person_add_alt_1),
                              label: const Text('Adicionar'),
                            ),
                        ],
                      ),
                      if (_loading) const LinearProgressIndicator(),
                      ..._participants.map(
                        (participant) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const CircleAvatar(
                            child: Icon(Icons.person_outline),
                          ),
                          title: Text(
                            '${participant['name'] ?? 'Participante'}',
                          ),
                          subtitle: Text(_statusLabel(participant)),
                          trailing: Wrap(
                            spacing: 2,
                            children: [
                              _statusPill(
                                context,
                                participant['payment_status'] == 'paid'
                                    ? 'Pago'
                                    : 'Pendente',
                                warning:
                                    participant['payment_status'] != 'paid',
                              ),
                              if (participant['payment_status'] != 'paid')
                                IconButton(
                                  tooltip: 'Pagar participante',
                                  icon: const Icon(Icons.payment_outlined),
                                  onPressed: () => _payParticipant(participant),
                                ),
                              if (participant['status'] ==
                                  'pending_registration')
                                PopupMenuButton<String>(
                                  tooltip: 'Reenviar ativação',
                                  onSelected: (value) {
                                    if (value == 'email')
                                      _resendActivation(participant);
                                    if (value == 'whatsapp')
                                      _sharePreRegistration(participant);
                                  },
                                  itemBuilder: (_) => const [
                                    PopupMenuItem(
                                      value: 'email',
                                      child: Text('Reenviar por e-mail'),
                                    ),
                                    PopupMenuItem(
                                      value: 'whatsapp',
                                      child: Text('Enviar por WhatsApp'),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (!_loading && _participants.isEmpty)
                        const Text('Nenhum participante informado.'),
                    ],
                  ),
                ),
              ),
              if (!paid && status != 'cancelled')
                FilledButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          SportsPaymentPage(reservation: widget.reservation),
                    ),
                  ).then((_) => _loadParticipants()),
                  icon: const Icon(Icons.payment),
                  label: const Text('Registrar pagamento'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
