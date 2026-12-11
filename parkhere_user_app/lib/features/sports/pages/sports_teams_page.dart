import 'package:flutter/material.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';

/// Escalação 2D da reserva. A visualização 3D pode substituir o campo central
/// futuramente sem alterar o contrato: a escalação continua sendo por posição.
class SportsTeamsPage extends StatefulWidget {
  final String reservationId;

  const SportsTeamsPage({super.key, required this.reservationId});

  @override
  State<SportsTeamsPage> createState() => _SportsTeamsPageState();
}

class _SportsTeamsPageState extends State<SportsTeamsPage> {
  final _api = ApiService();
  Map<String, dynamic>? _data;
  bool _loading = true;
  String? _error;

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
    try {
      final data = await _api.getMapAuthorized(
        '/sports/reservations/${widget.reservationId}/teams',
        await _token(),
      );
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Future<void> _assign(Map<String, dynamic> participant) async {
    var team = 'blue';
    var position = '';
    var reserve = false;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Escalar ${participant['name'] ?? 'participante'}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: team,
                decoration: const InputDecoration(labelText: 'Time'),
                items: const [
                  DropdownMenuItem(value: 'blue', child: Text('Time azul')),
                  DropdownMenuItem(value: 'red', child: Text('Time vermelho')),
                ],
                onChanged: (value) =>
                    setDialogState(() => team = value ?? 'blue'),
              ),
              TextField(
                decoration: const InputDecoration(labelText: 'Posição'),
                onChanged: (value) => position = value,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Reserva'),
                value: reserve,
                onChanged: (value) => setDialogState(() => reserve = value),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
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
    if (result != true || !mounted) return;
    try {
      await _api.postAuthorized(
        '/sports/reservations/${widget.reservationId}/teams',
        {
          'participant_id': participant['id'],
          'team': team,
          'role': 'player',
          'position': position.trim().isEmpty ? null : position.trim(),
          'is_reserve': reserve,
        },
        await _token(),
      );
      await _load();
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final participants = (_data?['participants'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final assignments = (_data?['assignments'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Times e escalação')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _field(participants, assignments),
                  const SizedBox(height: 20),
                  Text(
                    'Jogadores',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  ...participants.map((participant) {
                    final assignment = assignments
                        .where(
                          (item) => item['participant_id'] == participant['id'],
                        )
                        .firstOrNull;
                    return Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          child: Text(
                            '${participant['name'] ?? '?'}'
                                .substring(0, 1)
                                .toUpperCase(),
                          ),
                        ),
                        title: Text('${participant['name'] ?? 'Participante'}'),
                        subtitle: Text(
                          assignment == null
                              ? 'Ainda não escalado'
                              : '${assignment['team']} · ${assignment['position'] ?? 'posição não definida'}${assignment['is_reserve'] == true ? ' · reserva' : ''}',
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => _assign(participant),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
    );
  }

  Widget _field(
    List<Map<String, dynamic>> participants,
    List<Map<String, dynamic>> assignments,
  ) {
    final blue = assignments
        .where((a) => a['team'] == 'blue' && a['is_reserve'] != true)
        .toList();
    final red = assignments
        .where((a) => a['team'] == 'red' && a['is_reserve'] != true)
        .toList();
    return Container(
      height: 230,
      decoration: BoxDecoration(
        color: Colors.green.shade700,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: Colors.white.withValues(alpha: .55),
          width: 3,
        ),
      ),
      child: Stack(
        children: [
          Center(
            child: Container(
              width: 2,
              color: Colors.white.withValues(alpha: .55),
            ),
          ),
          Center(
            child: Container(
              width: 90,
              height: 90,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withValues(alpha: .55),
                  width: 2,
                ),
              ),
            ),
          ),
          Positioned(
            left: 12,
            top: 12,
            child: Text(
              'Azul ${blue.length}',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          Positioned(
            right: 12,
            top: 12,
            child: Text(
              'Vermelho ${red.length}',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          ..._chips(blue, Alignment.centerLeft),
          ..._chips(red, Alignment.centerRight),
        ],
      ),
    );
  }

  List<Widget> _chips(List<Map<String, dynamic>> players, Alignment alignment) {
    return players.take(6).toList().asMap().entries.map((entry) {
      final index = entry.key;
      final name = '${entry.value['participant_id'] ?? ''}'.substring(0, 4);
      return Align(
        alignment: alignment,
        child: Padding(
          padding: EdgeInsets.only(
            top: 48.0 + index * 27,
            left: alignment == Alignment.centerLeft ? 18 : 0,
            right: alignment == Alignment.centerRight ? 18 : 0,
          ),
          child: Chip(label: Text(name), visualDensity: VisualDensity.compact),
        ),
      );
    }).toList();
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
