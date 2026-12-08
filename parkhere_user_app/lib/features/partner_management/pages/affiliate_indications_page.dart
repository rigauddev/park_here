import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/services/api_service.dart';
import '../../auth/providers/auth_provider.dart';

/// Affiliate-only workspace. Unlike a tour guide, this account never creates
/// tours, shifts or operational reservations: it only promotes services that
/// were explicitly approved by the corresponding partner.
enum AffiliateWorkspaceSection { indications, marketplace, publicPage }

class AffiliateIndicationsPage extends ConsumerStatefulWidget {
  final AffiliateWorkspaceSection initialSection;
  const AffiliateIndicationsPage({
    super.key,
    this.initialSection = AffiliateWorkspaceSection.indications,
  });

  @override
  ConsumerState<AffiliateIndicationsPage> createState() =>
      _AffiliateIndicationsPageState();
}

class _AffiliateIndicationsPageState
    extends ConsumerState<AffiliateIndicationsPage> {
  final _api = ApiService();
  bool _loading = true;
  late AffiliateWorkspaceSection _section;
  List<Map<String, dynamic>> _links = const [];
  Map<String, dynamic> _metrics = const {};

  @override
  void initState() {
    super.initState();
    _section = widget.initialSection;
    _load();
  }

  Future<void> _load() async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) return;
    try {
      final results = await Future.wait([
        _api.getAuthorized('/partners/affiliate/links', token),
        _api.getAuthorizedMap('/partners/affiliate/dashboard', token),
      ]);
      if (!mounted) return;
      setState(() {
        _links = (results[0] as List).cast<Map<String, dynamic>>();
        _metrics = results[1] as Map<String, dynamic>;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showLink(Map<String, dynamic> item) {
    final link = _absoluteLink(item['reservation_url']?.toString() ?? '');
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Link de indicação'),
        content: SelectableText(
          '$link\n\n'
          'O link abre a página inicial do parceiro e mantém sua indicação até a reserva.',
        ),
        actions: [
          TextButton.icon(
            onPressed: () => _copyText(link),
            icon: const Icon(Icons.copy_outlined),
            label: const Text('Copiar link'),
          ),
          TextButton.icon(
            onPressed: () => _shareText(link),
            icon: const Icon(Icons.share_outlined),
            label: const Text('Compartilhar'),
          ),
          TextButton.icon(
            onPressed: () {
              Navigator.pop(context);
              ScaffoldMessenger.of(this.context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Serviço adicionado à sua página de divulgação.',
                  ),
                ),
              );
            },
            icon: const Icon(Icons.add_circle_outline),
            label: const Text('Adicionar à minha página'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  String _absoluteLink(String path) =>
      path.startsWith('http') ? path : 'https://app.servicehub.com.br$path';

  Future<void> _copyText(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Link copiado para compartilhar.')),
      );
    }
  }

  Future<void> _shareText(String value) async {
    final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(value)}');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  String _publicPageLink() {
    final code = _metrics['affiliate_code']?.toString() ?? '';
    return 'https://app.servicehub.com.br/affiliate/$code';
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 800;
    final approved = _links
        .where((item) => item['status'] == 'approved')
        .toList();
    return Scaffold(
      backgroundColor: const Color(0xFFF5F8FD),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: EdgeInsets.all(compact ? 16 : 28),
                children: [
                  Text(
                    switch (_section) {
                      AffiliateWorkspaceSection.indications =>
                        'Minhas indicações',
                      AffiliateWorkspaceSection.marketplace =>
                        'Empresas parceiras',
                      AffiliateWorkspaceSection.publicPage =>
                        'Minha página pública',
                    },
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      color: const Color(0xFF061B42),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Divulgue serviços aprovados e acompanhe suas comissões.',
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 20),
                  _AffiliateHeader(
                    code: _metrics['affiliate_code']?.toString() ?? '—',
                    onMarketplace: () => setState(
                      () => _section = AffiliateWorkspaceSection.marketplace,
                    ),
                    section: _section,
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      _MetricCard(
                        Icons.event_available_outlined,
                        'Reservas confirmadas',
                        '${_metrics['confirmed_reservations'] ?? 0}',
                      ),
                      _MetricCard(
                        Icons.savings_outlined,
                        'Comissão a receber',
                        'R\$ ${(_metrics['commission_to_receive'] as num? ?? 0).toStringAsFixed(2)}',
                      ),
                      _MetricCard(
                        Icons.link_outlined,
                        'Serviços aprovados',
                        '${_metrics['approved_services'] ?? approved.length}',
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  Text(
                    _section == AffiliateWorkspaceSection.indications
                        ? 'Serviços que você pode indicar'
                        : _section == AffiliateWorkspaceSection.marketplace
                        ? 'Marketplace de parceiros aprovados'
                        : 'Prévia da minha página pública',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF061B42),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Somente parceiros que aceitaram sua afiliação aparecem aqui.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 14),
                  if (_section == AffiliateWorkspaceSection.publicPage)
                    _AffiliatePublicPage(
                      items: approved,
                      code: _metrics['affiliate_code']?.toString() ?? '—',
                      onCopy: () => _copyText(_publicPageLink()),
                      onShare: () => _shareText(_publicPageLink()),
                    )
                  else if (approved.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Você ainda não possui serviços aprovados para indicar.',
                        ),
                      ),
                    )
                  else
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final columns = constraints.maxWidth >= 1040
                            ? 3
                            : constraints.maxWidth >= 660
                            ? 2
                            : 1;
                        final itemWidth =
                            (constraints.maxWidth - (columns - 1) * 14) /
                            columns;
                        return Wrap(
                          spacing: 14,
                          runSpacing: 14,
                          children: [
                            for (final item in approved)
                              SizedBox(
                                width: itemWidth,
                                child: _AffiliateServiceCard(
                                  item: item,
                                  onGenerate: () => _showLink(item),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                ],
              ),
            ),
    );
  }
}

class _AffiliateHeader extends StatelessWidget {
  const _AffiliateHeader({
    required this.code,
    required this.onMarketplace,
    required this.section,
  });
  final String code;
  final VoidCallback onMarketplace;
  final AffiliateWorkspaceSection section;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          const CircleAvatar(
            radius: 28,
            backgroundColor: Color(0xFF0E6BFF),
            child: Icon(Icons.handshake_outlined, color: Colors.white),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Meu perfil de afiliado',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text('Código $code · Afiliado ServiceHub'),
              ],
            ),
          ),
          if (section == AffiliateWorkspaceSection.indications)
            OutlinedButton.icon(
              onPressed: onMarketplace,
              icon: const Icon(Icons.storefront_outlined),
              label: const Text('Ver parceiros'),
            ),
        ],
      ),
    ),
  );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard(this.icon, this.label, this.value);
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minWidth: 210),
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(icon, color: const Color(0xFF0E6BFF), size: 30),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: Theme.of(context).textTheme.bodySmall),
                  Text(
                    value,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _AffiliateServiceCard extends StatelessWidget {
  const _AffiliateServiceCard({required this.item, required this.onGenerate});
  final Map<String, dynamic> item;
  final VoidCallback onGenerate;

  @override
  Widget build(BuildContext context) {
    final image = item['image_url']?.toString();
    final commission = item['commission_value'] as num? ?? 0;
    final isPercent = item['commission_type'] == 'percentage';
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 104,
            width: double.infinity,
            color: const Color(0xFF0B3C73),
            child: image == null || image.isEmpty
                ? Icon(
                    _serviceIcon(item['service_type']?.toString()),
                    color: Colors.white,
                    size: 44,
                  )
                : Image.network(
                    image,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Icon(
                      _serviceIcon(item['service_type']?.toString()),
                      color: Colors.white,
                      size: 44,
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item['name']?.toString() ?? 'Serviço parceiro',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  item['description']?.toString() ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Chip(
                        label: Text(
                          'Comissão: ${isPercent ? '${commission.toStringAsFixed(0)}%' : 'R\$ ${commission.toStringAsFixed(2)}'}',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: onGenerate,
                      icon: const Icon(Icons.link, size: 17),
                      label: const Text('Gerar link'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  IconData _serviceIcon(String? type) => switch (type) {
    'tourism_company' => Icons.directions_boat_outlined,
    'vehicle_rental' => Icons.directions_car_outlined,
    'parking' => Icons.local_parking_outlined,
    _ => Icons.storefront_outlined,
  };
}

/// Visualização pública compacta. Só exibe serviços que já foram aprovados
/// pelo respectivo parceiro; links individuais preservam o código do afiliado.
class _AffiliatePublicPage extends StatelessWidget {
  final List<Map<String, dynamic>> items;
  final String code;
  final VoidCallback onCopy;
  final VoidCallback onShare;
  const _AffiliatePublicPage({
    required this.items,
    required this.code,
    required this.onCopy,
    required this.onShare,
  });

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          height: 138,
          width: double.infinity,
          color: const Color(0xFF073267),
          alignment: Alignment.bottomLeft,
          padding: const EdgeInsets.all(20),
          child: const Text(
            'Serviços recomendados',
            style: TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Indicações do afiliado $code',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              const Text(
                'Empresas parceiras e serviços selecionados para seus indicados.',
              ),
              const SizedBox(height: 14),
              if (items.isEmpty)
                const Text('Nenhum serviço aprovado para exibir ainda.')
              else
                ...items.map(
                  (item) => ListTile(
                    leading: const CircleAvatar(
                      child: Icon(Icons.storefront_outlined),
                    ),
                    title: Text(item['name']?.toString() ?? 'Parceiro'),
                    subtitle: Text(item['description']?.toString() ?? ''),
                    trailing: const Icon(Icons.chevron_right),
                  ),
                ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: onCopy,
                    icon: const Icon(Icons.copy_outlined),
                    label: const Text('Copiar minha página'),
                  ),
                  FilledButton.icon(
                    onPressed: onShare,
                    icon: const Icon(Icons.share_outlined),
                    label: const Text('Compartilhar minha página'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
