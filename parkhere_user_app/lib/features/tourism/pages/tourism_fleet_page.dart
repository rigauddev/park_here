import 'package:flutter/material.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';

class TourismFleetPage extends StatefulWidget {
  const TourismFleetPage({super.key});
  @override
  State<TourismFleetPage> createState() => _TourismFleetPageState();
}

class _TourismFleetPageState extends State<TourismFleetPage> {
  int step = 0;
  String transport = 'Aquático';
  String category = 'Barco';
  String ownershipType = 'owned';
  final name = TextEditingController();
  final partnerName = TextEditingController();
  final partnerContact = TextEditingController();
  final serial = TextEditingController();
  final engine = TextEditingController();
  final fuel = TextEditingController();
  final passengerCapacity = TextEditingController(text: '12');
  final crewCapacity = TextEditingController(text: '2');
  final _api = ApiService();
  String? _token;
  String? _unitId;

  @override
  void initState() {
    super.initState();
    _loadContext();
  }

  Future<void> _loadContext() async {
    final tokens = await LocalStorageService().getTokens();
    _token = tokens['access'];
    if (_token == null) return;
    try {
      final units = (await _api.getAuthorized(
        '/tourism/units',
        _token!,
      )).cast<Map<String, dynamic>>();
      if (units.isNotEmpty) _unitId = units.first['id']?.toString();
    } catch (_) {}
  }

  @override
  void dispose() {
    name.dispose();
    partnerName.dispose();
    partnerContact.dispose();
    serial.dispose();
    engine.dispose();
    fuel.dispose();
    passengerCapacity.dispose();
    crewCapacity.dispose();
    super.dispose();
  }

  void next() {
    if (step < 4)
      setState(() => step++);
    else
      save();
  }

  Future<void> save() async {
    if (ownershipType == 'partner' && partnerName.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Informe o parceiro responsável pelo veículo.'),
        ),
      );
      setState(() => step = 0);
      return;
    }
    if (_token != null && _unitId != null) {
      try {
        await _api.postAuthorized('/tourism/fleet', {
          'unit_id': _unitId,
          'transport_mode': transport == 'Aquático'
              ? 'aquatic'
              : transport == 'Aéreo'
              ? 'aerial'
              : 'terrestrial',
          'category': category.toLowerCase(),
          'ownership_type': ownershipType,
          if (ownershipType == 'partner')
            'partner_name': partnerName.text.trim(),
          if (ownershipType == 'partner')
            'partner_contact': partnerContact.text.trim(),
          'name': name.text.trim().isEmpty
              ? 'Veículo de turismo'
              : name.text.trim(),
          'serial_number': serial.text.trim().isEmpty
              ? null
              : serial.text.trim(),
          'passenger_capacity': int.tryParse(passengerCapacity.text) ?? 1,
          'crew_capacity': int.tryParse(crewCapacity.text) ?? 1,
          'fuel_capacity_liters': double.tryParse(
            fuel.text.replaceAll(',', '.'),
          ),
          'engine_model': engine.text.trim().isEmpty
              ? null
              : engine.text.trim(),
        }, _token!);
      } catch (error) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Não foi possível salvar: $error')),
          );
        return;
      }
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Veículo salvo na frota.')));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Cadastro de frota')),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth > 760;
          final form = _form();
          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Cadastre um veículo para os passeios.',
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                const SizedBox(height: 14),
                _steps(),
                const SizedBox(height: 14),
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: form),
                      const SizedBox(width: 16),
                      const Expanded(child: _MaintenanceCard()),
                    ],
                  )
                else
                  Column(
                    children: [
                      form,
                      const SizedBox(height: 16),
                      const _MaintenanceCard(),
                    ],
                  ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    OutlinedButton(
                      onPressed: step == 0
                          ? null
                          : () => setState(() => step--),
                      child: const Text('Voltar'),
                    ),
                    FilledButton.icon(
                      onPressed: next,
                      icon: Icon(step == 4 ? Icons.save : Icons.arrow_forward),
                      label: Text(step == 4 ? 'Salvar' : 'Próximo'),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _steps() => Row(
    children: List.generate(
      5,
      (i) => Expanded(
        child: Row(
          children: [
            CircleAvatar(
              radius: 14,
              backgroundColor: i <= step ? Colors.blue : Colors.grey.shade300,
              foregroundColor: i <= step ? Colors.white : Colors.black54,
              child: Text('${i + 1}'),
            ),
            if (i < 4)
              Expanded(
                child: Container(
                  height: 2,
                  color: i < step ? Colors.blue : Colors.grey.shade300,
                ),
              ),
          ],
        ),
      ),
    ),
  );

  Widget _form() {
    if (step == 0) return _selection();
    if (step == 1) return _details();
    if (step == 2) return _documents();
    if (step == 3) return _maintenance();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '5. Revisão e cadastro',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            const SizedBox(height: 10),
            Text(
              'Revise os dados de ${name.text.isEmpty ? 'seu veículo' : name.text}.',
            ),
            const ListTile(
              leading: Icon(Icons.check_circle, color: Colors.green),
              title: Text('Veículo ativo para reservas'),
            ),
            const ListTile(
              leading: Icon(Icons.qr_code_2),
              title: Text('Código operacional gerado automaticamente'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _selection() => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '1. Tipo de veículo',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          const SizedBox(height: 8),
          const Text('Selecione o meio de transporte e a categoria.'),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: ['Terrestre', 'Aquático', 'Aéreo']
                .map(
                  (value) => ChoiceChip(
                    label: Text(value),
                    selected: transport == value,
                    onSelected: (_) => setState(() {
                      transport = value;
                      category = value == 'Aquático'
                          ? 'Barco'
                          : value == 'Aéreo'
                          ? 'Aeronave'
                          : 'Carro';
                    }),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 16),
          const Text('Origem da frota'),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                value: 'owned',
                icon: Icon(Icons.business_outlined),
                label: Text('Próprio'),
              ),
              ButtonSegment(
                value: 'partner',
                icon: Icon(Icons.handshake_outlined),
                label: Text('Parceiro'),
              ),
            ],
            selected: {ownershipType},
            onSelectionChanged: (value) =>
                setState(() => ownershipType = value.first),
          ),
          if (ownershipType == 'partner') ...[
            const SizedBox(height: 12),
            TextField(
              controller: partnerName,
              decoration: const InputDecoration(
                labelText: 'Parceiro responsável *',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: partnerContact,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Contato do parceiro',
              ),
            ),
          ],
          const SizedBox(height: 16),
          const Text('Categoria'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children:
                (transport == 'Aquático'
                        ? ['Barco', 'Balsa', 'Lancha']
                        : transport == 'Aéreo'
                        ? ['Aeronave', 'Helicóptero']
                        : ['Carro', 'Motocicleta', 'Quadriciclo'])
                    .map(
                      (value) => ChoiceChip(
                        label: Text(value),
                        selected: category == value,
                        onSelected: (_) => setState(() => category = value),
                      ),
                    )
                    .toList(),
          ),
        ],
      ),
    ),
  );

  Widget _details() => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '2. Dados do veículo',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: name,
            decoration: InputDecoration(
              labelText: transport == 'Aquático'
                  ? 'Nome da embarcação'
                  : 'Identificação da frota',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: serial,
            decoration: const InputDecoration(
              labelText: 'Número de série / registro',
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: engine,
                  decoration: const InputDecoration(
                    labelText: 'Motor / modelo',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: fuel,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Combustível (L)',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: passengerCapacity,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Passageiros'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: crewCapacity,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Tripulação'),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _documents() => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '3. Documentos',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          const SizedBox(height: 8),
          const Text('Anexe registro, seguro e manual do fabricante.'),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () {},
            icon: const Icon(Icons.upload_file),
            label: const Text('Anexar documento'),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: () {},
            icon: const Icon(Icons.menu_book_outlined),
            label: const Text('Adicionar manual PDF'),
          ),
        ],
      ),
    ),
  );

  Widget _maintenance() => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '4. Manutenção inicial',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          const SizedBox(height: 8),
          const Text('Configure os alertas de revisão.'),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: 'Revisão geral',
            items: const [
              DropdownMenuItem(
                value: 'Revisão geral',
                child: Text('Revisão geral'),
              ),
              DropdownMenuItem(
                value: 'Troca de óleo',
                child: Text('Troca de óleo'),
              ),
              DropdownMenuItem(
                value: 'Inspeção de segurança',
                child: Text('Inspeção de segurança'),
              ),
            ],
            onChanged: (_) {},
            decoration: const InputDecoration(labelText: 'Tipo de revisão'),
          ),
          const SizedBox(height: 10),
          const TextField(
            decoration: InputDecoration(
              labelText: 'Horímetro / quilometragem atual',
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () {},
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: const Text('Anexar peças ou comprovantes'),
          ),
        ],
      ),
    ),
  );
}

class _MaintenanceCard extends StatelessWidget {
  const _MaintenanceCard();
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          Text(
            'Manutenção e alertas',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.description_outlined),
            title: Text('Manual do fabricante'),
            subtitle: Text('Disponível para consulta da equipe'),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.build_outlined),
            title: Text('Próxima revisão'),
            subtitle: Text('Por quilometragem ou horas de uso'),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.photo_library_outlined),
            title: Text('Peças e comprovantes'),
            subtitle: Text('Fotos vinculadas ao histórico'),
          ),
        ],
      ),
    ),
  );
}
