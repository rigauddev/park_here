import 'package:flutter/material.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';

class SportsEvaluationPage extends StatefulWidget {
  final String reservationId;
  final List<Map<String, dynamic>> participants;
  const SportsEvaluationPage({
    super.key,
    required this.reservationId,
    required this.participants,
  });

  @override
  State<SportsEvaluationPage> createState() => _SportsEvaluationPageState();
}

class _SportsEvaluationPageState extends State<SportsEvaluationPage> {
  final _api = ApiService();
  final _skills = const ['drible', 'corrida', 'recomposição', 'ataque'];
  final Map<String, int> _values = {};
  bool _busy = false;

  Future<void> _submit() async {
    setState(() => _busy = true);
    try {
      final access = (await LocalStorageService().getTokens())['access'];
      if (access == null) throw Exception('Sessão expirada.');
      for (final entry in _values.entries) {
        final parts = entry.key.split('|');
        await _api.postAuthorized(
          '/sports/reservations/${widget.reservationId}/skills',
          {
            'participant_id': parts.first,
            'skill_key': parts.last,
            'rating': entry.value,
          },
          access,
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Avaliações enviadas.')));
        Navigator.pop(context);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Avaliar participantes')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'As avaliações são secretas e não podem ser editadas depois do envio.',
          ),
          const SizedBox(height: 16),
          ...widget.participants.map((participant) {
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${participant['name'] ?? 'Participante'}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    ..._skills.map((skill) {
                      final key = '${participant['id']}|$skill';
                      return Row(
                        children: [
                          Expanded(child: Text(skill)),
                          DropdownButton<int>(
                            value: _values[key],
                            hint: const Text('Nota'),
                            items: List.generate(
                              10,
                              (index) => DropdownMenuItem(
                                value: index + 1,
                                child: Text('${index + 1}'),
                              ),
                            ),
                            onChanged: (value) => setState(() {
                              if (value == null) {
                                _values.remove(key);
                              } else {
                                _values[key] = value;
                              }
                            }),
                          ),
                        ],
                      );
                    }),
                  ],
                ),
              ),
            );
          }),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: Text(_busy ? 'Enviando...' : 'Enviar avaliações'),
          ),
        ],
      ),
    );
  }
}
