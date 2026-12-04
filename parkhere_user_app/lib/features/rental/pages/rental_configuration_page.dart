import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../core/services/local_storage_service.dart';
import '../services/rental_service.dart';

/// Configuração comercial da locadora. Esta página complementa o cadastro
/// comum do parceiro: não cria outra empresa nem altera o fluxo de aprovação.
class RentalConfigurationPage extends StatefulWidget {
  final Map<String, dynamic> company;
  const RentalConfigurationPage({super.key, required this.company});

  @override
  State<RentalConfigurationPage> createState() =>
      _RentalConfigurationPageState();
}

class _RentalConfigurationPageState extends State<RentalConfigurationPage> {
  final _service = RentalService();
  final _fee = TextEditingController();
  final _basic = TextEditingController(text: '0');
  final _intermediate = TextEditingController(text: '19,90');
  final _premium = TextEditingController(text: '34,90');
  final _opening = TextEditingController(text: '08:00');
  final _closing = TextEditingController(text: '18:00');
  String? _token;
  int _step = 0;
  bool _busy = true;
  bool _saving = false;
  String _feeMode = 'percentage';
  String _approvalMode = 'automatic';
  String _refundDeadline = '72';
  String _afterDeadline = 'credit_70';
  List<Map<String, dynamic>> _items = [];
  String? _termsUrl;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in [
      _fee,
      _basic,
      _intermediate,
      _premium,
      _opening,
      _closing,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  double _number(TextEditingController controller) =>
      double.tryParse(
        controller.text.replaceAll('.', '').replaceAll(',', '.'),
      ) ??
      0;

  Future<void> _load() async {
    try {
      _token = (await LocalStorageService().getTokens())['access'];
      if (_token == null) throw Exception('Sessão expirada.');
      final companyId = widget.company['id']?.toString();
      if (companyId == null || companyId.isEmpty || companyId == 'null') {
        throw Exception('A unidade da locadora não foi identificada.');
      }
      // Recarrega a unidade antes de editar. A tela de gestão pode ter sido
      // aberta com um snapshot antigo, especialmente após criar a locadora.
      final companies = await _service.companies(_token!);
      final current = companies.cast<Map<String, dynamic>>().firstWhere(
        (item) => item['id']?.toString() == widget.company['id']?.toString(),
        orElse: () => widget.company,
      );
      // O preço é definido por veículo. Planos antigos não participam mais
      // desta configuração comercial para não conflitar com a diária.
      final items = await _service
          .items(companyId, _token!)
          .timeout(const Duration(seconds: 15));
      final settings = _mapValue(current['settings']);
      final operatingHours = _mapValue(current['operating_hours']);
      final weekdayHours = _mapValue(operatingHours['monday']);
      final protections = (settings['protection_options'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      _items = items
          .where((item) => item['id'] != null && item['name'] != null)
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      _feeMode = settings['reservation_fee_mode'] == 'fixed'
          ? 'fixed'
          : 'percentage';
      _approvalMode = settings['reservation_approval_mode'] == 'manual'
          ? 'manual'
          : 'automatic';
      _fee.text = (settings['reservation_fee_value'] ?? 50).toString();
      final configuredDeadline = settings['refund_deadline_hours']?.toString();
      _refundDeadline = const {'24', '48', '72'}.contains(configuredDeadline)
          ? configuredDeadline!
          : '72';
      _afterDeadline =
          const {
            'credit_70',
            'retain_fee',
            'no_refund',
          }.contains(settings['after_deadline_policy']?.toString())
          ? settings['after_deadline_policy'].toString()
          : 'credit_70';
      _opening.text = weekdayHours['open']?.toString() ?? _opening.text;
      _closing.text = weekdayHours['close']?.toString() ?? _closing.text;
      _setProtectionPrice(_basic, protections, 'basic');
      _setProtectionPrice(_intermediate, protections, 'intermediate');
      _setProtectionPrice(_premium, protections, 'premium');
      _termsUrl = current['terms_file_url']?.toString();
    } catch (error) {
      if (mounted) {
        _notice('Não foi possível carregar as configurações: $error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Map<String, dynamic> _mapValue(Object? value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    return <String, dynamic>{};
  }

  void _setProtectionPrice(
    TextEditingController controller,
    List<Map<String, dynamic>> protections,
    String code,
  ) {
    final protection = protections.where((item) => item['code'] == code);
    if (protection.isNotEmpty) {
      controller.text = (protection.first['price_per_day'] ?? 0).toString();
    }
  }

  Future<void> _save() async {
    if (_token == null) return;
    setState(() => _saving = true);
    try {
      final hours = <String, dynamic>{
        for (final day in [
          'monday',
          'tuesday',
          'wednesday',
          'thursday',
          'friday',
          'saturday',
          'sunday',
        ])
          day: {
            'open': _opening.text.trim(),
            'close': _closing.text.trim(),
            'enabled': true,
          },
      };
      final settings = {
        'reservation_fee_mode': _feeMode,
        'reservation_approval_mode': _approvalMode,
        'reservation_fee_value': _number(_fee),
        'refund_deadline_hours': int.tryParse(_refundDeadline) ?? 72,
        'after_deadline_policy': _afterDeadline,
        'basic_protection_required': true,
        'protection_options': _protections(),
      };
      await _service.updateCompany(
        companyId: widget.company['id'].toString(),
        token: _token!,
        operatingHours: hours,
        settings: settings,
      );
      if (mounted) {
        _notice('Configurações salvas. A locadora está pronta para publicar.');
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      if (mounted) _notice('Não foi possível salvar: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  List<Map<String, dynamic>> _protections() => [
    {
      'code': 'basic',
      'name': 'Proteção básica',
      'description': 'Cobertura essencial (colisão, roubo e furto)',
      'price_per_day': _number(_basic),
      'mandatory': true,
    },
    {
      'code': 'intermediate',
      'name': 'Proteção intermediária',
      'description': 'Cobertura ampliada para vidros, pneus e terceiros',
      'price_per_day': _number(_intermediate),
      'mandatory': false,
    },
    {
      'code': 'premium',
      'name': 'Proteção premium',
      'description': 'Cobertura completa e franquia reduzida',
      'price_per_day': _number(_premium),
      'mandatory': false,
    },
  ];

  Future<void> _uploadTerms() async {
    if (_token == null) return;
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
      withData: true,
    );
    final file = picked?.files.single;
    if (file?.bytes == null || file?.name == null) return;
    try {
      final result = await _service.uploadCompanyTerms(
        companyId: widget.company['id'].toString(),
        token: _token!,
        fileName: file!.name,
        bytes: file.bytes!,
      );
      if (mounted) {
        setState(() => _termsUrl = result['terms_file_url']?.toString());
      }
    } catch (error) {
      if (mounted) _notice('Não foi possível anexar os termos: $error');
    }
  }

  Future<void> _addAccessory() async {
    final name = TextEditingController();
    final price = TextEditingController();
    final created = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Adicionar acessório'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Nome do acessório'),
            ),
            TextField(
              controller: price,
              decoration: const InputDecoration(
                labelText: 'Valor por dia (R\$)',
              ),
              keyboardType: TextInputType.number,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Adicionar'),
          ),
        ],
      ),
    );
    if (created != true || name.text.trim().isEmpty || _token == null) return;
    try {
      await _service.createItem(
        companyId: widget.company['id'].toString(),
        token: _token!,
        name: name.text.trim(),
        pricePerDay: _number(price),
      );
      await _load();
    } catch (error) {
      if (mounted) _notice('Não foi possível adicionar o acessório: $error');
    }
  }

  void _notice(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    if (_busy) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final compact = MediaQuery.sizeOf(context).width < 760;
    return Scaffold(
      appBar: AppBar(
        title: Text('Configurar ${widget.company['name'] ?? 'locadora'}'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: ListView(
              padding: EdgeInsets.all(compact ? 16 : 28),
              children: [
                Text(
                  'Configuração da locadora',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Regras, frota e política de reservas',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 22),
                Stepper(
                  currentStep: _step,
                  type: compact ? StepperType.vertical : StepperType.horizontal,
                  onStepTapped: (value) => setState(() => _step = value),
                  controlsBuilder: (_, details) => const SizedBox.shrink(),
                  steps: const [
                    Step(
                      title: Text('Dados do serviço'),
                      content: SizedBox.shrink(),
                    ),
                    Step(
                      title: Text('Horários e disponibilidade'),
                      content: SizedBox.shrink(),
                    ),
                    Step(
                      title: Text('Reserva e cancelamento'),
                      content: SizedBox.shrink(),
                    ),
                    Step(
                      title: Text('Proteções e acessórios'),
                      content: SizedBox.shrink(),
                    ),
                    Step(
                      title: Text('Termos e publicação'),
                      content: SizedBox.shrink(),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_step == 0) _serviceDataCard(),
                if (_step == 1) _availabilityCard(),
                if (_step == 2) _reservationCard(),
                if (_step == 3) _protectionCard(),
                if (_step == 4) _termsCard(),
                const SizedBox(height: 20),
                Row(
                  children: [
                    if (_step > 0)
                      OutlinedButton(
                        onPressed: () => setState(() => _step--),
                        child: const Text('Voltar'),
                      ),
                    const Spacer(),
                    if (_step < 4)
                      FilledButton.icon(
                        onPressed: () => setState(() => _step++),
                        icon: const Icon(Icons.arrow_forward),
                        label: const Text('Salvar e continuar'),
                      )
                    else
                      FilledButton.icon(
                        onPressed: _saving ? null : _save,
                        icon: _saving
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.check),
                        label: const Text('Salvar e publicar'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _card({required String title, required Widget child}) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    ),
  );

  Widget _serviceDataCard() => _card(
    title: 'Dados do serviço',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.company['name']?.toString() ?? 'Locadora',
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          widget.company['address']?.toString() ??
              'Endereço definido no cadastro do parceiro',
        ),
        const SizedBox(height: 12),
        const Text(
          'Os dados cadastrais e a logo são definidos no fluxo de cadastro do parceiro. Aqui ficam somente as regras comerciais da locadora.',
        ),
      ],
    ),
  );

  Widget _availabilityCard() => _card(
    title: 'Horários e disponibilidade',
    child: Wrap(
      spacing: 16,
      runSpacing: 16,
      children: [
        SizedBox(
          width: 230,
          child: TextField(
            controller: _opening,
            decoration: const InputDecoration(
              labelText: 'Abertura',
              prefixIcon: Icon(Icons.schedule),
            ),
          ),
        ),
        SizedBox(
          width: 230,
          child: TextField(
            controller: _closing,
            decoration: const InputDecoration(
              labelText: 'Encerramento',
              prefixIcon: Icon(Icons.schedule),
            ),
          ),
        ),
        const SizedBox(
          width: 450,
          child: Text(
            'A disponibilidade de cada veículo é calculada pela agenda de reservas e pela janela de 3 horas para revisão e limpeza antes da próxima retirada.',
          ),
        ),
      ],
    ),
  );

  Widget _reservationCard() => Column(
    children: [
      _card(
        title: 'Aceite de reserva',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: 'automatic',
                  icon: Icon(Icons.auto_awesome_outlined),
                  label: Text('Automático'),
                ),
                ButtonSegment(
                  value: 'manual',
                  icon: Icon(Icons.fact_check_outlined),
                  label: Text('Lista de aceite'),
                ),
              ],
              selected: {_approvalMode},
              onSelectionChanged: (value) =>
                  setState(() => _approvalMode = value.first),
            ),
            const SizedBox(height: 10),
            Text(
              _approvalMode == 'automatic'
                  ? 'A pré-reserva é aceita automaticamente quando o veículo está livre no período escolhido. O pagamento continua em etapa própria.'
                  : 'A pré-reserva entra na fila operacional. A equipe aceita ou recusa após revisar a disponibilidade do veículo.',
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      _card(
        title: 'Taxa de reserva',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'percentage', label: Text('Porcentagem')),
                ButtonSegment(value: 'fixed', label: Text('Valor fixo')),
              ],
              selected: {_feeMode},
              onSelectionChanged: (value) =>
                  setState(() => _feeMode = value.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _fee,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: _feeMode == 'percentage'
                    ? 'Percentual da reserva'
                    : 'Valor da taxa (R\$)',
                suffixText: _feeMode == 'percentage' ? '%' : null,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'O valor pago fica retido até a retirada do veículo. A confirmação de pagamento será integrada ao provedor de pagamentos.',
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      _card(
        title: 'Cancelamento e reembolso',
        child: Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            SizedBox(
              width: 300,
              child: DropdownButtonFormField<String>(
                initialValue: _refundDeadline,
                decoration: const InputDecoration(
                  labelText: 'Prazo para reembolso total',
                ),
                items: const [
                  DropdownMenuItem(value: '24', child: Text('24 horas')),
                  DropdownMenuItem(value: '48', child: Text('48 horas')),
                  DropdownMenuItem(value: '72', child: Text('72 horas')),
                ],
                onChanged: (value) =>
                    setState(() => _refundDeadline = value ?? '72'),
              ),
            ),
            SizedBox(
              width: 340,
              child: DropdownButtonFormField<String>(
                initialValue: _afterDeadline,
                decoration: const InputDecoration(labelText: 'Após o prazo'),
                items: const [
                  DropdownMenuItem(
                    value: 'credit_70',
                    child: Text('70% de crédito na plataforma'),
                  ),
                  DropdownMenuItem(
                    value: 'retain_fee',
                    child: Text('Reter somente a taxa de reserva'),
                  ),
                  DropdownMenuItem(
                    value: 'no_refund',
                    child: Text('Sem reembolso'),
                  ),
                ],
                onChanged: (value) =>
                    setState(() => _afterDeadline = value ?? 'credit_70'),
              ),
            ),
            const SizedBox(
              width: 700,
              child: _InfoBox(
                text:
                    'As regras informadas precisam respeitar o Código de Defesa do Consumidor. A taxa administrativa global da plataforma é aplicada separadamente e registrada no comprovante.',
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _protectionCard() => Column(
    children: [
      _card(
        title: 'Proteções',
        child: Column(
          children: [
            _protectionRow(
              Icons.health_and_safety_outlined,
              'Proteção Básica',
              'Cobertura essencial (colisão, roubo e furto)',
              _basic,
              mandatory: true,
            ),
            _protectionRow(
              Icons.shield_outlined,
              'Proteção Intermediária',
              'Cobertura ampliada (vidros, pneus e terceiros)',
              _intermediate,
            ),
            _protectionRow(
              Icons.workspace_premium_outlined,
              'Proteção Premium',
              'Cobertura completa e franquia reduzida',
              _premium,
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      _card(
        title: 'Acessórios disponíveis',
        child: Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            ..._items.map(
              (item) => Chip(
                avatar: const Icon(Icons.extension_outlined, size: 18),
                label: Text(
                  '${item['name']?.toString() ?? 'Acessório'} · R\$ ${_itemPrice(item).toStringAsFixed(2)}/dia',
                ),
              ),
            ),
            OutlinedButton.icon(
              onPressed: _addAccessory,
              icon: const Icon(Icons.add),
              label: const Text('Adicionar acessório'),
            ),
          ],
        ),
      ),
    ],
  );

  double _itemPrice(Map<String, dynamic> item) {
    final value = item['price_per_day'];
    return value is num
        ? value.toDouble()
        : double.tryParse(value?.toString() ?? '') ?? 0;
  }

  Widget _protectionRow(
    IconData icon,
    String title,
    String subtitle,
    TextEditingController controller, {
    bool mandatory = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Icon(icon, color: Colors.green),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(subtitle),
            ],
          ),
        ),
        SizedBox(
          width: 110,
          child: TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              prefixText: 'R\$ ',
              suffixText: '/dia',
            ),
          ),
        ),
        if (mandatory)
          const Padding(
            padding: EdgeInsets.only(left: 10),
            child: Chip(label: Text('Obrigatória')),
          ),
      ],
    ),
  );

  Widget _termsCard() => _card(
    title: 'Termos e publicação',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_termsUrl == null)
          const Text(
            'Anexe o PDF de termos e condições da locadora para disponibilizá-lo ao cliente antes da reserva.',
          )
        else
          const ListTile(
            leading: Icon(Icons.picture_as_pdf, color: Colors.red),
            title: Text('termos-locadora.pdf'),
            subtitle: Text('Arquivo anexado e disponível para o cliente'),
          ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _uploadTerms,
          icon: const Icon(Icons.upload_file),
          label: Text(
            _termsUrl == null ? 'Anexar termos em PDF' : 'Substituir termos',
          ),
        ),
        const SizedBox(height: 22),
        const _InfoBox(
          text:
              'Antes de publicar, confirme horários, frota, regras de reserva, proteções e termos. A frota e os planos podem ser cadastrados e revisados na Gestão da frota.',
        ),
      ],
    ),
  );
}

class _InfoBox extends StatelessWidget {
  final String text;
  const _InfoBox({required this.text});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.primaryContainer,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline),
        const SizedBox(width: 8),
        Expanded(child: Text(text)),
      ],
    ),
  );
}
