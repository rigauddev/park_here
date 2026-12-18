import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../../auth/providers/auth_provider.dart';

class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage> {
  late Future<List<Map<String, dynamic>>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) return const [];
    final result = await ApiService().getAuthorized('/notifications', token);
    return result.whereType<Map<String, dynamic>>().toList();
  }

  Future<void> _markRead(String id) async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) return;
    await ApiService().postAuthorized('/notifications/$id/read', {}, token);
    if (mounted) setState(() => _future = _load());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notificações'),
        actions: [
          IconButton(
            tooltip: 'Atualizar',
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() => _future = _load()),
          ),
        ],
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Text(
                'Não foi possível carregar notificações: ${snapshot.error}',
              ),
            );
          }
          final items = snapshot.data ?? const [];
          if (items.isEmpty) {
            return const Center(
              child: Text('Você não tem novas notificações.'),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final item = items[index];
              final read = item['read'] == true;
              return Card(
                color: read
                    ? null
                    : Theme.of(context).colorScheme.primaryContainer,
                child: ListTile(
                  leading: Icon(
                    read
                        ? Icons.notifications_none
                        : Icons.notifications_active,
                  ),
                  title: Text(
                    item['title']?.toString() ?? 'Notificação',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    '${item['body'] ?? ''}\n${item['created_at'] ?? ''}',
                  ),
                  isThreeLine: true,
                  onTap: read ? null : () => _markRead(item['id'].toString()),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
