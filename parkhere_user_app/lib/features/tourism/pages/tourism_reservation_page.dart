import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';

class TourismReservationPage extends StatefulWidget {
  final Map<String, dynamic> offer;
  final Map<String, dynamic> unit;
  const TourismReservationPage({
    super.key,
    required this.offer,
    required this.unit,
  });
  @override
  State<TourismReservationPage> createState() => _TourismReservationPageState();
}

class _TourismReservationPageState extends State<TourismReservationPage> {
  final api = ApiService();
  final people = TextEditingController(text: '1');
  final notes = TextEditingController();
  DateTime? date;
  String mode = 'agent';
  bool loading = false;
  Map<String, int> availability = {};
  bool accepted = false;

  @override
  void dispose() {
    people.dispose();
    notes.dispose();
    super.dispose();
  }

  Future<void> chooseDate() async {
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDate: date ?? DateTime.now().add(const Duration(days: 1)),
    );
    if (picked == null) return;
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null) return;
    setState(() {
      loading = true;
      date = picked;
    });
    try {
      final response = await api.getAuthorized(
        '/tourism/offers/${widget.offer['id']}/availability?month=${picked.month}&year=${picked.year}',
        token,
      );
      availability = Map<String, int>.from(
        (response as Map).map(
          (key, value) => MapEntry(key.toString(), (value as num).toInt()),
        ),
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Não foi possível consultar a disponibilidade: $error',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String _dateKey(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
  int get remaining => date == null
      ? -1
      : availability[_dateKey(date!)] ??
            ((widget.offer['capacity_per_day'] as num?)?.toInt() ?? 0);
  double get total =>
      ((widget.offer['price'] as num?)?.toDouble() ?? 0) *
      (int.tryParse(people.text) ?? 1);

  Future<void> submit() async {
    if (date == null || !accepted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Escolha a data e aceite os termos para continuar.'),
        ),
      );
      return;
    }
    if (mode == 'pay' && remaining == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Esta data está lotada. Escolha a lista de espera.'),
        ),
      );
      return;
    }
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null) return;
    setState(() => loading = true);
    try {
      final result = await api.postAuthorized('/tourism/reservations', {
        'offer_id': widget.offer['id'],
        'scheduled_date': date!.toIso8601String(),
        'party_size': int.tryParse(people.text) ?? 1,
        'booking_mode': mode,
        'answers': {'observacoes': notes.text},
      }, token);
      final reservation = Map<String, dynamic>.from(
        result['reservation'] as Map,
      );
      if (mode == 'pay') {
        await api.postAuthorized(
          '/tourism/reservations/${reservation['id']}/pay',
          {},
          token,
        );
      }
      if (!mounted) return;
      if (mode == 'agent' && result['whatsapp_url'] != null)
        await launchUrl(
          Uri.parse(result['whatsapp_url'].toString()),
          mode: LaunchMode.externalApplication,
        );
      await showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(
            mode == 'waitlist'
                ? 'Lista de espera registrada'
                : mode == 'pay'
                ? 'Pagamento homologado'
                : 'Pré-reserva criada',
          ),
          content: Text(
            'Reserva ${reservation['reservation_number'] ?? reservation['id']} registrada para ${people.text} pessoa(s).',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Fechar'),
            ),
          ],
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível concluir a reserva: $error'),
          ),
        );
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final photos =
        (widget.offer['photos'] as List?)?.map((e) => e.toString()).toList() ??
        [];
    final children = <Widget>[];
    if (photos.isNotEmpty) {
      children.add(
        SizedBox(
          height: 210,
          child: PageView(
            children: photos
                .map(
                  (url) => ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Image.network(
                      url,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.image_not_supported_outlined,
                        size: 48,
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ),
      );
    }
    children.addAll([
      const SizedBox(height: 14),
      Text(
        widget.offer['name']?.toString() ?? 'Passeio',
        style: Theme.of(
          context,
        ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
      ),
      Text(
        widget.unit['name']?.toString() ?? 'Parceiro',
        style: Theme.of(context).textTheme.titleMedium,
      ),
    ]);
    if ((widget.offer['description'] ?? '').toString().isNotEmpty)
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(widget.offer['description'].toString()),
        ),
      );
    children.addAll([
      const SizedBox(height: 16),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.calendar_month),
                title: Text(
                  date == null
                      ? 'Escolher data'
                      : '${date!.day.toString().padLeft(2, '0')}/${date!.month.toString().padLeft(2, '0')}/${date!.year}',
                ),
                subtitle: Text(
                  date == null
                      ? 'Consulte as datas disponíveis'
                      : remaining == 0
                      ? 'Data lotada · lista de espera'
                      : '$remaining vaga(s) disponível(is)',
                ),
                trailing: TextButton(
                  onPressed: loading ? null : chooseDate,
                  child: const Text('Selecionar'),
                ),
              ),
              TextField(
                controller: people,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Quantidade de pessoas',
                  prefixIcon: Icon(Icons.groups_outlined),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notes,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Observações para o parceiro (opcional)',
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      Text(
        'Como deseja continuar?',
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
      ),
      RadioListTile(
        value: 'agent',
        groupValue: mode,
        onChanged: (value) => setState(() => mode = value.toString()),
        title: const Text('Falar com um agente'),
        subtitle: const Text(
          'Enviaremos os dados da pré-reserva pelo WhatsApp.',
        ),
      ),
      RadioListTile(
        value: 'pay',
        groupValue: mode,
        onChanged: remaining == 0
            ? null
            : (value) => setState(() => mode = value.toString()),
        title: const Text('Pagar e confirmar'),
        subtitle: Text(
          total > 0
              ? 'Valor estimado: R\$ ${total.toStringAsFixed(2)}'
              : 'Valor será confirmado pelo parceiro.',
        ),
      ),
    ]);
    if (remaining == 0)
      children.add(
        RadioListTile(
          value: 'waitlist',
          groupValue: mode,
          onChanged: (value) => setState(() => mode = value.toString()),
          title: const Text('Entrar na lista de espera'),
          subtitle: const Text('Avisaremos se surgir uma vaga.'),
        ),
      );
    children.addAll([
      CheckboxListTile(
        value: accepted,
        onChanged: (value) => setState(() => accepted = value ?? false),
        title: const Text('Aceito os termos da reserva'),
        subtitle: TextButton(
          onPressed: () => showDialog(
            context: context,
            builder: (_) => const AlertDialog(
              title: Text('Termos do passeio'),
              content: Text(
                'A reserva está sujeita à disponibilidade, regras de cancelamento e condições do parceiro.',
              ),
            ),
          ),
          child: const Text('Ler termos completos'),
        ),
      ),
      const SizedBox(height: 12),
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: loading ? null : submit,
          icon: loading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(
                  mode == 'agent'
                      ? Icons.chat
                      : mode == 'waitlist'
                      ? Icons.hourglass_empty
                      : Icons.payment,
                ),
          label: Text(
            mode == 'agent'
                ? 'Falar com um agente'
                : mode == 'waitlist'
                ? 'Entrar na lista de espera'
                : 'Confirmar e pagar',
          ),
        ),
      ),
    ]);
    return Scaffold(
      appBar: AppBar(title: const Text('Reservar passeio')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }
}
