import 'package:flutter/material.dart';

import '../models/map_service_model.dart';

/// Visão pública de um parceiro do módulo Guia turístico/afiliados.
/// Guias não publicam passeios próprios nesta etapa; eles indicam serviços
/// parceiros e atendem o cliente diretamente.
class GuidePartnerPage extends StatelessWidget {
  final MapServiceModel service;

  const GuidePartnerPage({super.key, required this.service});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Guia turístico')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Card(
            clipBehavior: Clip.antiAlias,
            child: Container(
              padding: const EdgeInsets.all(22),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF172B65), Color(0xFF0D9FB2)],
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const CircleAvatar(
                    radius: 28,
                    backgroundColor: Colors.white24,
                    child: Icon(Icons.tour_rounded, color: Colors.white, size: 30),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          service.name,
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text('${service.city} · parceiro afiliado',
                            style: const TextStyle(color: Colors.white70)),
                        const SizedBox(height: 12),
                        const Text(
                          'Encontre experiências e serviços recomendados por este guia dentro do ServiceHub.',
                          style: TextStyle(color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Como funciona', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 8),
                  const Text(
                    'O guia pode indicar estacionamentos, locadoras, agências de turismo e outros parceiros. A reserva é concluída na página do serviço escolhido.',
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.explore_outlined),
                    label: const Text('Explorar serviços próximos'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
