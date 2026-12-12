import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';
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
    try {
      final id = widget.reservation['id'];
      final data = await _api.getAuthorized(
        '/sports/reservations/$id/participants',
        await _token(),
      );
      if (!mounted) return;
      setState(() {
        _participants = data.whereType<Map<String, dynamic>>().toList();
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = '${widget.reservation['id'] ?? ''}';
    final status = '${widget.reservation['status'] ?? 'pending'}';
    final paid = widget.reservation['payment_status'] == 'paid';
    return Scaffold(
      appBar: AppBar(title: const Text('Detalhes da reserva')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.confirmation_number_outlined),
              title: Text(id),
              subtitle: Text('Status: $status'),
            ),
          ),
          Card(
            child: Column(
              children: [
                ListTile(
                  title: const Text('Início'),
                  subtitle: Text(
                    '${widget.reservation['starts_at'] ?? 'Não informado'}',
                  ),
                ),
                ListTile(
                  title: const Text('Fim'),
                  subtitle: Text(
                    '${widget.reservation['ends_at'] ?? 'Não informado'}',
                  ),
                ),
                ListTile(
                  title: const Text('Valor total'),
                  trailing: Text(
                    'R\$ ${(widget.reservation['total_amount'] as num? ?? 0).toStringAsFixed(2)}',
                  ),
                ),
                ListTile(
                  title: const Text('Pagamento'),
                  trailing: Chip(label: Text(paid ? 'Pago' : 'Pendente')),
                ),
              ],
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
              ),
              icon: const Icon(Icons.payment),
              label: const Text('Registrar pagamento'),
            ),
          OutlinedButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => SportsTeamsPage(reservationId: id),
              ),
            ),
            icon: const Icon(Icons.groups_outlined),
            label: const Text('Ver escalação'),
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
          const SizedBox(height: 16),
          Text('Participantes', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          if (_loading) const LinearProgressIndicator(),
          ..._participants.map(
            (participant) => Card(
              child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.person)),
                title: Text('${participant['name'] ?? 'Participante'}'),
                subtitle: Text(_statusLabel(participant)),
                trailing: Wrap(
                  spacing: 2,
                  children: [
                    if (participant['payment_status'] != 'paid')
                      IconButton(
                        tooltip: 'Pagar participante',
                        icon: const Icon(Icons.payment_outlined),
                        onPressed: () => _payParticipant(participant),
                      ),
                    if (participant['status'] == 'pending_registration')
                      PopupMenuButton<String>(
                        tooltip: 'Reenviar ativação',
                        onSelected: (value) {
                          if (value == 'email') _resendActivation(participant);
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
          ),
        ],
      ),
    );
  }
}
