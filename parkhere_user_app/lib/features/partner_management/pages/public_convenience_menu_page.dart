import 'package:flutter/material.dart';

import '../../../core/services/api_service.dart';

/// Public, read-only menu opened by the unit QR Code.
class PublicConvenienceMenuPage extends StatefulWidget {
  final String parkingId;

  const PublicConvenienceMenuPage({super.key, required this.parkingId});

  @override
  State<PublicConvenienceMenuPage> createState() =>
      _PublicConvenienceMenuPageState();
}

class _PublicConvenienceMenuPageState extends State<PublicConvenienceMenuPage> {
  final _api = ApiService();
  late Future<Map<String, dynamic>> _menu;

  @override
  void initState() {
    super.initState();
    _menu = _api.getMap(
      '/partners/parking-management/public-menu/${widget.parkingId}',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Menu online')),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _menu,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Este menu está indisponível no momento.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            );
          }
          final data = snapshot.data!;
          final parking = data['parking'] as Map<String, dynamic>? ?? {};
          final products = (data['products'] as List<dynamic>? ?? [])
              .whereType<Map<String, dynamic>>()
              .toList();
          final grouped = <String, List<Map<String, dynamic>>>{};
          for (final product in products) {
            final category = (product['category'] as String?)?.trim();
            grouped
                .putIfAbsent(
                  category == null || category.isEmpty ? 'Produtos' : category,
                  () => [],
                )
                .add(product);
          }
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
                children: [
                  Text(
                    parking['name'] as String? ?? 'Menu online',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if ((parking['city'] as String?)?.isNotEmpty == true)
                    Text(parking['city'] as String),
                  const SizedBox(height: 20),
                  Card(
                    child: ListTile(
                      leading: const CircleAvatar(
                        child: Icon(Icons.receipt_long_outlined),
                      ),
                      title: const Text('Resumo da comanda'),
                      subtitle: const Text(
                        'Consulte os itens já registrados nesta reserva ou mesa.',
                      ),
                      trailing: const Text('Somente consulta'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (grouped.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text('Nenhum produto disponível.'),
                      ),
                    ),
                  for (final entry in grouped.entries) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 12, bottom: 8),
                      child: Text(
                        entry.key,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    for (final product in entry.value)
                      Card(
                        child: ListTile(
                          leading:
                              (product['image_url'] as String?)?.isNotEmpty ==
                                  true
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Image.network(
                                    product['image_url'] as String,
                                    width: 64,
                                    height: 64,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) =>
                                        const Icon(Icons.restaurant_menu),
                                  ),
                                )
                              : const CircleAvatar(
                                  child: Icon(Icons.restaurant_menu),
                                ),
                          title: Text(product['name'] as String? ?? ''),
                          subtitle: product['description'] == null
                              ? null
                              : Text(product['description'] as String),
                          trailing: Text(
                            'R\$ ${(product['price'] as num? ?? 0).toStringAsFixed(2)}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
