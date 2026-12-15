import 'package:flutter/material.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';

/// Configuração comum da unidade. As telas de gestão e operação continuam
/// específicas do módulo; esta página só cuida de identidade, localização,
/// funcionamento, afiliados e publicação no mapa.
class ServiceUnitSettingsPage extends StatefulWidget {
  final String serviceType;
  final String unitId;
  final String unitName;

  const ServiceUnitSettingsPage({
    super.key,
    required this.serviceType,
    required this.unitId,
    required this.unitName,
  });

  @override
  State<ServiceUnitSettingsPage> createState() =>
      _ServiceUnitSettingsPageState();
}

class _ServiceUnitSettingsPageState extends State<ServiceUnitSettingsPage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _city = TextEditingController();
  final _latitude = TextEditingController();
  final _longitude = TextEditingController();
  final _hours = <String, TextEditingController>{};
  bool _acceptsAffiliates = false;
  bool _mapVisible = true;
  String _checkinMethod = 'manual';
  bool _loading = true;
  bool _saving = false;
  String? _token;

  static const _days = <MapEntry<String, String>>[
    MapEntry('monday', 'Segunda-feira'),
    MapEntry('tuesday', 'Terça-feira'),
    MapEntry('wednesday', 'Quarta-feira'),
    MapEntry('thursday', 'Quinta-feira'),
    MapEntry('friday', 'Sexta-feira'),
    MapEntry('saturday', 'Sábado'),
    MapEntry('sunday', 'Domingo'),
  ];

  @override
  void initState() {
    super.initState();
    for (final day in _days) _hours[day.key] = TextEditingController();
    _load();
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _address,
      _city,
      _latitude,
      _longitude,
      ..._hours.values,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  String get _typePath =>
      widget.serviceType == 'tourism' ? 'tourism_company' : widget.serviceType;

  Future<void> _load() async {
    try {
      _token = (await LocalStorageService().getTokens())['access'];
      if (_token == null) throw Exception('Sessão expirada.');
      final data = await ApiService().getMapAuthorized(
        '/partners/service-units/$_typePath/${widget.unitId}/settings',
        _token!,
      );
      _name.text = data['name']?.toString() ?? widget.unitName;
      _address.text = data['address']?.toString() ?? '';
      _city.text = data['city']?.toString() ?? '';
      _latitude.text = data['latitude']?.toString() ?? '';
      _longitude.text = data['longitude']?.toString() ?? '';
      _acceptsAffiliates = data['accepts_affiliates'] == true;
      _mapVisible = data['is_map_visible'] != false;
      _checkinMethod = switch (data['checkin_method']?.toString()) {
        'qr' => 'qr',
        'geolocation' => 'geolocation',
        _ => 'manual',
      };
      final hours = data['operating_hours'] is Map
          ? Map<String, dynamic>.from(data['operating_hours'] as Map)
          : <String, dynamic>{};
      for (final day in _days) {
        final value = hours[day.key];
        _hours[day.key]!.text = value is Map
            ? '${value['open'] ?? ''}–${value['close'] ?? ''}'
            : value?.toString() ?? '';
      }
    } catch (error) {
      if (mounted) _notice('Não foi possível carregar a configuração: $error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<String, dynamic> _hoursPayload() {
    final result = <String, dynamic>{};
    for (final day in _days) {
      final value = _hours[day.key]!.text.trim();
      if (value.isEmpty) {
        result[day.key] = null;
        continue;
      }
      final parts = value.split(RegExp(r'\s*[–-]\s*'));
      result[day.key] = {
        'open': parts.first.trim(),
        'close': parts.length > 1 ? parts[1].trim() : parts.first.trim(),
        'enabled': true,
      };
    }
    return result;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _token == null) return;
    setState(() => _saving = true);
    try {
      await ApiService().putAuthorized(
        '/partners/service-units/$_typePath/${widget.unitId}/settings',
        {
          'name': _name.text.trim(),
          'address': _address.text.trim(),
          'city': _city.text.trim(),
          'latitude': double.tryParse(_latitude.text.replaceAll(',', '.')),
          'longitude': double.tryParse(_longitude.text.replaceAll(',', '.')),
          'operating_hours': _hoursPayload(),
          'accepts_affiliates': _acceptsAffiliates,
          'is_map_visible': _mapVisible,
          'checkin_method': _checkinMethod,
        },
        _token!,
      );
      if (mounted) {
        _notice('Configuração da unidade salva.');
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      if (mounted) _notice('Não foi possível salvar: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Configuração da unidade')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    widget.unitName,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 6),
                  const Text('Dados comuns a todos os módulos do parceiro.'),
                  const SizedBox(height: 20),
                  TextFormField(
                    controller: _name,
                    decoration: const InputDecoration(
                      labelText: 'Nome da unidade *',
                    ),
                    validator: (v) => v == null || v.trim().length < 2
                        ? 'Informe o nome'
                        : null,
                  ),
                  TextFormField(
                    controller: _address,
                    decoration: const InputDecoration(
                      labelText: 'Endereço completo *',
                    ),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Informe o endereço'
                        : null,
                  ),
                  TextFormField(
                    controller: _city,
                    decoration: const InputDecoration(labelText: 'Cidade *'),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Informe a cidade'
                        : null,
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _latitude,
                          decoration: const InputDecoration(
                            labelText: 'Latitude',
                          ),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _longitude,
                          decoration: const InputDecoration(
                            labelText: 'Longitude',
                          ),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Horário de funcionamento',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const Text(
                    'Use o formato 08:00–18:00. Deixe vazio quando a unidade não funcionar.',
                  ),
                  ..._days.map(
                    (day) => TextFormField(
                      controller: _hours[day.key],
                      decoration: InputDecoration(
                        labelText: day.value,
                        hintText: '08:00–18:00',
                      ),
                    ),
                  ),
                  SwitchListTile(
                    value: _acceptsAffiliates,
                    onChanged: (value) =>
                        setState(() => _acceptsAffiliates = value),
                    title: const Text('Aceita afiliados e guias'),
                    contentPadding: EdgeInsets.zero,
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _checkinMethod,
                    decoration: const InputDecoration(
                      labelText: 'Validação de embarque/check-in',
                      helperText: 'Escolha como a presença será confirmada.',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'qr',
                        child: Text('QR Code do cartão de embarque'),
                      ),
                      DropdownMenuItem(
                        value: 'geolocation',
                        child: Text('Geolocalização no local'),
                      ),
                      DropdownMenuItem(
                        value: 'manual',
                        child: Text('Validação manual pelo operador'),
                      ),
                    ],
                    onChanged: (value) => setState(() {
                      _checkinMethod = value ?? 'manual';
                    }),
                  ),
                  SwitchListTile(
                    value: _mapVisible,
                    onChanged: (value) => setState(() => _mapVisible = value),
                    title: const Text('Exibir esta unidade no mapa'),
                    contentPadding: EdgeInsets.zero,
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_outlined),
                    label: Text(_saving ? 'Salvando…' : 'Salvar configuração'),
                  ),
                ],
              ),
            ),
    );
  }
}
