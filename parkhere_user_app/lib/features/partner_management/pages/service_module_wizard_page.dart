import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../../auth/providers/auth_provider.dart';
import '../../rental/pages/rental_management_page.dart';
import '../../tourism/pages/tourism_services_page.dart';

/// Cadastro comum de uma nova unidade/módulo. As particularidades são abertas
/// somente depois que os dados cadastrais comuns foram persistidos.
class ServiceModuleWizardPage extends ConsumerStatefulWidget {
  final String serviceType;
  const ServiceModuleWizardPage({super.key, required this.serviceType});

  @override
  ConsumerState<ServiceModuleWizardPage> createState() =>
      _ServiceModuleWizardPageState();
}

class _ServiceModuleWizardPageState
    extends ConsumerState<ServiceModuleWizardPage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _responsible = TextEditingController();
  final _document = TextEditingController();
  final _address = TextEditingController();
  final _city = TextEditingController();
  bool _saving = false;
  final _hours = <String, String>{};

  String get _title => switch (widget.serviceType) {
    'rental' => 'Nova locadora de veículos',
    'tourism' => 'Novo serviço turístico',
    _ => 'Novo serviço',
  };

  @override
  void dispose() {
    _name.dispose();
    _responsible.dispose();
    _document.dispose();
    _address.dispose();
    _city.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final token = ref.read(authProvider).accessToken;
    if (token == null) return;
    setState(() => _saving = true);
    try {
      final api = ApiService();
      if (widget.serviceType == 'rental') {
        await api.postAuthorized('/rentals/companies', {
          'name': _name.text.trim(),
          'responsible_name': _responsible.text.trim(),
          'document_type':
              _document.text.replaceAll(RegExp(r'\D'), '').length > 11
              ? 'cnpj'
              : 'cpf',
          'document_number': _document.text.trim(),
          'address': _address.text.trim(),
          'city': _city.text.trim(),
          'operating_hours': _hours,
        }, token);
      } else {
        await api.postAuthorized('/tourism/units', {
          'name': _name.text.trim(),
          'responsible_name': _responsible.text.trim(),
          'document_type':
              _document.text.replaceAll(RegExp(r'\D'), '').length > 11
              ? 'cnpj'
              : 'cpf',
          'document_number': _document.text.trim(),
          'address': _address.text.trim(),
          'city': _city.text.trim(),
          'operating_hours': _hours,
        }, token);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Serviço cadastrado com sucesso.')),
      );
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) {
            if (widget.serviceType == 'rental')
              return const RentalManagementPage(managementMode: true);
            return const TourismServicesPage(managementMode: true);
          },
        ),
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível cadastrar o serviço: $error'),
          ),
        );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_title)),
    body: Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            '1. Dados do serviço',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Nome do serviço *'),
            validator: (v) =>
                v == null || v.trim().length < 2 ? 'Informe o nome' : null,
          ),
          TextFormField(
            controller: _responsible,
            decoration: const InputDecoration(labelText: 'Responsável *'),
            validator: (v) =>
                v == null || v.trim().isEmpty ? 'Informe o responsável' : null,
          ),
          TextFormField(
            controller: _document,
            decoration: const InputDecoration(labelText: 'CPF ou CNPJ'),
            keyboardType: TextInputType.number,
          ),
          TextFormField(
            controller: _address,
            decoration: const InputDecoration(labelText: 'Endereço completo *'),
            validator: (v) =>
                v == null || v.trim().isEmpty ? 'Informe o endereço' : null,
          ),
          TextFormField(
            controller: _city,
            decoration: const InputDecoration(labelText: 'Cidade *'),
            validator: (v) =>
                v == null || v.trim().isEmpty ? 'Informe a cidade' : null,
          ),
          const SizedBox(height: 20),
          Text(
            '2. Horário de funcionamento',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          const Text(
            'Defina os horários agora; a configuração específica do módulo será aberta após salvar.',
          ),
          for (final day in const [
            'segunda',
            'terça',
            'quarta',
            'quinta',
            'sexta',
            'sábado',
            'domingo',
          ])
            TextFormField(
              decoration: InputDecoration(
                labelText: day[0].toUpperCase() + day.substring(1),
                hintText: '08:00–18:00 ou fechado',
              ),
              onChanged: (value) => _hours[day] = value,
            ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.arrow_forward),
            label: Text(_saving ? 'Salvando…' : 'Avançar para configurações'),
          ),
        ],
      ),
    ),
  );
}
