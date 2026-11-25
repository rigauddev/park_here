import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/location_service.dart';
import '../../auth/providers/auth_provider.dart';
import 'partner_shifts_page.dart';

/// Hub de Departamento Pessoal. A escala permanece a fonte de verdade dos
/// turnos; férias e ponto são registros complementares do parceiro.
class PartnerHrPage extends ConsumerStatefulWidget {
  const PartnerHrPage({super.key});

  @override
  ConsumerState<PartnerHrPage> createState() => _PartnerHrPageState();
}

class _PartnerHrPageState extends ConsumerState<PartnerHrPage> {
  final _api = ApiService();
  List<Map<String, dynamic>> _plans = [];
  List<Map<String, dynamic>> _attendance = [];
  List<Map<String, dynamic>> _operators = [];
  bool _loading = true;

  String? get _token => ref.read(authProvider).accessToken;
  bool get _isManager =>
      ref.read(authProvider).isPartnerOwner ||
      ref.read(authProvider).role == 'super_admin';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final token = _token;
    if (token == null) return;
    try {
      final results = await Future.wait([
        _isManager
            ? _api.getAuthorized('/partners/hr/vacation-plans', token)
            : Future.value(<dynamic>[]),
        _api.getAuthorized('/partners/hr/attendance', token),
        _isManager
            ? _api.getAuthorized('/partners/operators', token)
            : Future.value(<dynamic>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _plans = results[0].cast<Map<String, dynamic>>();
        _attendance = results[1].cast<Map<String, dynamic>>();
        _operators = results[2].cast<Map<String, dynamic>>();
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _newVacationPlan() async {
    if (_operators.isEmpty || _token == null) {
      _message('Cadastre um operador antes de criar férias.');
      return;
    }
    String operatorId = _operators.first['id'].toString();
    final start = TextEditingController();
    final end = TextEditingController();
    final notes = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Plano de férias'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: operatorId,
                  decoration: const InputDecoration(labelText: 'Operador'),
                  items: _operators
                      .map(
                        (item) => DropdownMenuItem(
                          value: item['id'].toString(),
                          child: Text(
                            item['name']?.toString() ??
                                item['email'].toString(),
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) =>
                      setDialogState(() => operatorId = value!),
                ),
                TextField(
                  controller: start,
                  decoration: const InputDecoration(
                    labelText: 'Início (AAAA-MM-DD)',
                  ),
                ),
                TextField(
                  controller: end,
                  decoration: const InputDecoration(
                    labelText: 'Fim (AAAA-MM-DD)',
                  ),
                ),
                TextField(
                  controller: notes,
                  decoration: const InputDecoration(
                    labelText: 'Observações (opcional)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
    if (result != true || _token == null) return;
    try {
      await _api.postAuthorized('/partners/hr/vacation-plans', {
        'operator_id': operatorId,
        'start_date': start.text.trim(),
        'end_date': end.text.trim(),
        'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
      }, _token!);
      _message('Plano de férias criado.');
      await _load();
    } catch (error) {
      _message('Não foi possível criar férias: $error');
    }
  }

  Future<void> _registerPoint() async {
    if (_token == null) return;
    try {
      final position = await LocationService().getCurrentLocation();
      final last = _attendance.isEmpty
          ? null
          : _attendance.first['action']?.toString();
      await _api.postAuthorized('/partners/hr/attendance', {
        'action': last == 'checkin' ? 'checkout' : 'checkin',
        'service_type': 'parking',
        'latitude': position.latitude,
        'longitude': position.longitude,
      }, _token!);
      _message(last == 'checkin' ? 'Saída registrada.' : 'Entrada registrada.');
      await _load();
    } catch (error) {
      _message('Não foi possível registrar o ponto: $error');
    }
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_isManager ? 'Departamento pessoal' : 'Meu ponto'),
      actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: Theme.of(
                            context,
                          ).colorScheme.primary,
                          foregroundColor: Theme.of(
                            context,
                          ).colorScheme.onPrimary,
                          child: Icon(
                            _isManager
                                ? Icons.groups_2_outlined
                                : Icons.badge_outlined,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            _isManager
                                ? 'Gestão de pessoas e jornada'
                                : 'Seu ponto e banco de horas',
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (_isManager)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.calendar_month_outlined),
                      title: const Text('Escalas'),
                      subtitle: const Text('Gerencie turnos por serviço.'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const PartnerShiftsPage(),
                        ),
                      ),
                    ),
                  ),
                if (_isManager)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.beach_access_outlined),
                      title: const Text('Planos de férias'),
                      subtitle: Text('${_plans.length} plano(s) cadastrado(s)'),
                      trailing: IconButton(
                        onPressed: _newVacationPlan,
                        icon: const Icon(Icons.add),
                      ),
                    ),
                  ),
                if (_isManager)
                  ..._plans.map(
                    (plan) => Card(
                      child: ListTile(
                        title: Text(
                          plan['operator_id']?.toString() ?? 'Operador',
                        ),
                        subtitle: Text(
                          '${plan['start_date']} → ${plan['end_date']}',
                        ),
                        trailing: Text(plan['status']?.toString() ?? 'planned'),
                      ),
                    ),
                  ),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.access_time_outlined),
                    title: const Text('Registro de ponto'),
                    subtitle: Text(
                      _isManager
                          ? '${_attendance.length} registro(s) dos operadores'
                          : '${_attendance.length} registro(s) · seu histórico',
                    ),
                    trailing: FilledButton.tonal(
                      onPressed: _registerPoint,
                      child: Text(
                        _attendance.isNotEmpty &&
                                _attendance.first['action']?.toString() ==
                                    'checkin'
                            ? 'Registrar saída'
                            : 'Registrar entrada',
                      ),
                    ),
                  ),
                ),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.account_balance_wallet_outlined),
                    title: const Text('Banco de horas'),
                    subtitle: const Text(
                      'Acompanhe horas trabalhadas e excedentes.',
                    ),
                    trailing: Text('${_attendance.length} registros'),
                  ),
                ),
                if (_attendance.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.only(top: 12, bottom: 4),
                    child: Text(
                      'Histórico de registros',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  ..._attendance
                      .take(20)
                      .map(
                        (item) => ListTile(
                          dense: true,
                          leading: Icon(
                            item['action'] == 'checkout'
                                ? Icons.logout
                                : Icons.login,
                          ),
                          title: Text(
                            item['action'] == 'checkout' ? 'Saída' : 'Entrada',
                          ),
                          subtitle: Text(item['occurred_at']?.toString() ?? ''),
                        ),
                      ),
                ],
              ],
            ),
          ),
  );
}
