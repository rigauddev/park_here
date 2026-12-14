import 'package:flutter/material.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';
import 'sports_teams_page.dart';
import 'sports_reservation_details_page.dart';

class SportsFieldReservationsPage extends StatefulWidget {
  const SportsFieldReservationsPage({super.key});

  @override
  State<SportsFieldReservationsPage> createState() =>
      _SportsFieldReservationsPageState();
}

class _SportsFieldReservationsPageState
    extends State<SportsFieldReservationsPage> {
  final _api = ApiService();
  List<Map<String, dynamic>> _items = const [];
  bool _loading = true;
  String? _busyId;

  Future<String> _token() async {
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null) throw Exception('Sessão expirada.');
    return token;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final rows = await _api.getAuthorized(
        '/sports/reservations/me',
        await _token(),
      );
      if (!mounted) return;
      setState(() {
        _items = rows.whereType<Map<String, dynamic>>().toList();
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _transition(String id, String action) async {
    setState(() => _busyId = id);
    try {
      await _api.postAuthorized(
        '/sports/reservations/$id/$action',
        {},
        await _token(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              action == 'checkin'
                  ? 'Check-in confirmado.'
                  : 'Checkout confirmado.',
            ),
          ),
        );
      }
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _cancel(String id) async {
    setState(() => _busyId = id);
    try {
      await _api.postAuthorized(
        '/sports/reservations/$id/cancel',
        {},
        await _token(),
      );
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _pay(String id) async {
    setState(() => _busyId = id);
    try {
      await _api.postAuthorized('/sports/reservations/$id/pay', {
        'method': 'pix',
      }, await _token());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pagamento simulado aprovado.')),
        );
      }
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _review(Map<String, dynamic> item) async {
    final id = item['id'] as String? ?? '';
    var serviceRating = 5;
    var spaceRating = 5;
    final commentController = TextEditingController();
    final submitted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Avaliar experiência'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ratingRow(
                  'Atendimento',
                  serviceRating,
                  (value) => setDialogState(() => serviceRating = value),
                ),
                _ratingRow(
                  'Espaço',
                  spaceRating,
                  (value) => setDialogState(() => spaceRating = value),
                ),
                TextField(
                  controller: commentController,
                  maxLength: 500,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Comentário (opcional)',
                    hintText: 'Conte como foi sua experiência',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Agora não'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Enviar avaliação'),
            ),
          ],
        ),
      ),
    );
    if (submitted != true || !mounted) {
      commentController.dispose();
      return;
    }
    setState(() => _busyId = id);
    try {
      await _api.postAuthorized('/sports/reservations/$id/review', {
        'service_rating': serviceRating,
        'space_rating': spaceRating,
        'comment': commentController.text.trim().isEmpty
            ? null
            : commentController.text.trim(),
      }, await _token());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Avaliação enviada com sucesso.')),
        );
      }
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      commentController.dispose();
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _addParticipant(String reservationId) async {
    final cpf = TextEditingController();
    final name = TextEditingController();
    final email = TextEditingController();
    final phone = TextEditingController();
    final submitted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Adicionar participante'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: cpf,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'CPF *'),
              ),
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Nome completo'),
              ),
              TextField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'E-mail *'),
              ),
              TextField(
                controller: phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Telefone (opcional)',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'O CPF é consultado antes do pré-cadastro. O valor será dividido igualmente entre os participantes.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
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
    );
    if (submitted != true || !mounted) {
      cpf.dispose();
      name.dispose();
      email.dispose();
      phone.dispose();
      return;
    }
    setState(() => _busyId = reservationId);
    try {
      await _api
          .postAuthorized('/sports/reservations/$reservationId/participants', {
            'cpf': cpf.text.trim(),
            'name': name.text.trim().isEmpty ? null : name.text.trim(),
            'email': email.text.trim().isEmpty ? null : email.text.trim(),
            'phone': phone.text.trim().isEmpty ? null : phone.text.trim(),
          }, await _token());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Participante adicionado.')),
        );
      }
      await _load();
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
      if (mounted) setState(() => _busyId = null);
    }
  }

  Widget _ratingRow(String label, int value, ValueChanged<int> onChanged) {
    return Row(
      children: [
        Expanded(child: Text(label)),
        ...List.generate(5, (index) {
          final rating = index + 1;
          return IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: '$rating estrelas',
            onPressed: () => onChanged(rating),
            icon: Icon(
              rating <= value ? Icons.star : Icons.star_border,
              color: Colors.amber.shade700,
            ),
          );
        }),
      ],
    );
  }

  String _date(String? value) {
    final parsed = DateTime.tryParse(value ?? '')?.toLocal();
    if (parsed == null) return 'Horário não informado';
    final day =
        '${parsed.day.toString().padLeft(2, '0')}/${parsed.month.toString().padLeft(2, '0')}/${parsed.year}';
    final time =
        '${parsed.hour.toString().padLeft(2, '0')}:${parsed.minute.toString().padLeft(2, '0')}';
    return '$day às $time';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Minhas reservas de campos')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: _items.isEmpty
                  ? ListView(
                      children: const [
                        SizedBox(height: 160),
                        Center(
                          child: Text('Você ainda não tem reservas de campos.'),
                        ),
                      ],
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: _items.length,
                      itemBuilder: (_, index) => _card(_items[index]),
                    ),
            ),
    );
  }

  Widget _card(Map<String, dynamic> item) {
    final id = item['id'] as String? ?? '';
    final status = item['status'] as String? ?? 'pending';
    final busy = _busyId == id;
    final action = status == 'checked_in' ? 'checkout' : 'checkin';
    final canAct =
        status == 'pending' || status == 'confirmed' || status == 'checked_in';
    final review = item['review'];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.sports_soccer, color: Colors.green),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Reserva ${id.substring(0, id.length > 8 ? 8 : id.length)}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Chip(
                  label: Text(
                    status == 'checked_in'
                        ? 'Em uso'
                        : status == 'completed'
                        ? 'Finalizada'
                        : status == 'cancelled'
                        ? 'Cancelada'
                        : 'Agendada',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text('Início: ${_date(item['starts_at'] as String?)}'),
            Text('Fim: ${_date(item['ends_at'] as String?)}'),
            Text(
              'Total: R\$ ${(item['total_amount'] as num? ?? 0).toStringAsFixed(2)}',
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            SportsReservationDetailsPage(reservation: item),
                      ),
                    ),
                    icon: const Icon(Icons.visibility_outlined),
                    label: const Text('Ver detalhes'),
                  ),
                  TextButton.icon(
                    onPressed: () => _addParticipant(id),
                    icon: const Icon(Icons.person_add_alt_1),
                    label: const Text('Adicionar'),
                  ),
                  TextButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => SportsTeamsPage(reservationId: id),
                      ),
                    ),
                    icon: const Icon(Icons.groups_outlined),
                    label: const Text('Ver escalação'),
                  ),
                ],
              ),
            ),
            if (item['payment_status'] == 'paid')
              Text('Pagamento: ${item['payment_method'] ?? 'confirmado'}'),
            if (status == 'pending' && item['payment_status'] != 'paid')
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: busy ? null : () => _pay(id),
                    icon: const Icon(Icons.payments_outlined),
                    label: const Text('Pagar reserva (simulação)'),
                  ),
                ),
              ),
            if (canAct) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: busy ? null : () => _transition(id, action),
                  icon: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(action == 'checkin' ? Icons.login : Icons.logout),
                  label: Text(
                    action == 'checkin'
                        ? 'Confirmar chegada'
                        : 'Confirmar saída',
                  ),
                ),
              ),
            ],
            if (status == 'completed' && review == null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: busy ? null : () => _review(item),
                  icon: const Icon(Icons.star_outline),
                  label: const Text('Avaliar atendimento e espaço'),
                ),
              ),
            if (status == 'completed' && review is Map<String, dynamic>)
              Text(
                'Avaliado: atendimento ${review['service_rating']}/5 · espaço ${review['space_rating']}/5',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (status == 'pending' || status == 'confirmed')
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: busy ? null : () => _cancel(id),
                  icon: const Icon(Icons.cancel_outlined),
                  label: const Text('Cancelar reserva'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
