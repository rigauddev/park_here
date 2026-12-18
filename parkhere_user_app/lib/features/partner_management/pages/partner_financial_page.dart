import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/services/api_service.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/partner_profile_model.dart';
import '../providers/partner_operations_provider.dart';
import '../providers/partner_profile_provider.dart';

String _serviceLabel(String value) => switch (value) {
  'parking' => 'Estacionamento',
  'vehicle_rental' => 'Locação de veículos',
  'sports_field' => 'Campos e quadras',
  'tourism_company' => 'Serviços turísticos',
  'tour_guide' => 'Guia turístico',
  'affiliate' => 'Afiliado',
  _ => value,
};

class PartnerFinancialPage extends ConsumerWidget {
  const PartnerFinancialPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isEnglish = Localizations.localeOf(context).languageCode == 'en';
    final profile = ref.watch(partnerProfileProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          isEnglish ? 'Financial Dashboard' : 'Painel Financeiro Pro',
        ),
      ),
      body: profile.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              '${isEnglish ? 'Could not load access' : 'Não foi possível carregar o acesso'}: $error',
            ),
          ),
        ),
        data: (partner) {
          if (partner.role == 'operator') {
            return Center(
              child: Text(
                isEnglish
                    ? 'This report is available to the partner manager.'
                    : 'Este relatório está disponível para o gestor do parceiro.',
                textAlign: TextAlign.center,
              ),
            );
          }
          if (!partner.hasFeature('financial_management')) {
            return _LockedFeature(partner: partner, isEnglish: isEnglish);
          }
          return _FinancialDashboardView(
            // A unidade is the source of truth for enabled modules. Keep the
            // legacy profile list too, but do not hide a tourism/rental unit
            // when an older profile payload omitted its service type.
            serviceTypes: {
              ...partner.serviceTypes,
              ...partner.serviceUnits.map((unit) => unit.serviceType),
            }.toList(),
            serviceUnits: partner.serviceUnits,
          );
        },
      ),
    );
  }
}

class _LockedFeature extends StatelessWidget {
  const _LockedFeature({required this.partner, required this.isEnglish});

  final PartnerProfileModel partner;
  final bool isEnglish;

  @override
  Widget build(BuildContext context) {
    final details = partner.featureDetails('financial_management');
    final price = (details?['price'] as num? ?? 0).toDouble();
    final isPaid = details?['is_paid'] == true;
    final period = switch (details?['billing_period']) {
      'annual' => isEnglish ? 'year' : 'ano',
      _ => isEnglish ? 'month' : 'mês',
    };

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const CircleAvatar(
                    radius: 28,
                    backgroundColor: AppTheme.softCyan,
                    foregroundColor: AppTheme.primary,
                    child: Icon(Icons.lock_outline),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    isEnglish ? 'Finance Pro add-on' : 'Módulo Financeiro Pro',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    isEnglish
                        ? 'Basic cash operations and the operating dashboard remain included. Pro adds reservation and payment reports by period, including received amounts and administrative fees.'
                        : 'O caixa básico e o dashboard operacional continuam incluídos. O módulo Pro adiciona relatórios completos com separação de receitas de estacionamento e conveniência, estornos e conciliação.',
                    style: const TextStyle(color: AppTheme.textMuted),
                  ),
                  if (isPaid) ...[
                    const SizedBox(height: 16),
                    Text(
                      '${isEnglish ? 'Configured price' : 'Preço configurado'}: R\$ ${price.toStringAsFixed(2)} / $period',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Text(
                    isEnglish
                        ? 'Ask the ParkHere team to activate this add-on.'
                        : 'Solicite a ativação à equipe ParkHere caso queira liberar esta funcionalidade.',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FinancialDashboardView extends ConsumerStatefulWidget {
  final List<String> serviceTypes;
  final List<PartnerServiceUnit> serviceUnits;
  const _FinancialDashboardView({
    required this.serviceTypes,
    required this.serviceUnits,
  });

  @override
  ConsumerState<_FinancialDashboardView> createState() =>
      _FinancialDashboardViewState();
}

class _FinancialDashboardViewState
    extends ConsumerState<_FinancialDashboardView>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  DateTime? _startDate;
  DateTime? _endDate;
  int? _periodDays;
  String _selectedFilter =
      'month'; // 'month', 'today', '7d', '30d', 'all', 'custom'
  String _parkingSubFilter = 'all'; // 'all', 'paid', 'refunded', 'cancelled'
  String? _selectedParkingId;
  String? _selectedServiceUnitId;
  String? _selectedServiceType;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 6, vsync: this);
    final now = DateTime.now();
    _startDate = DateTime(now.year, now.month, 1);
    _endDate = DateTime(now.year, now.month + 1, 0, 23, 59, 59);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  FinancialFilterParams get _filterParams {
    String? sStr;
    String? eStr;
    if (_startDate != null) {
      sStr =
          '${_startDate!.year}-${_startDate!.month.toString().padLeft(2, '0')}-${_startDate!.day.toString().padLeft(2, '0')}';
    }
    if (_endDate != null) {
      eStr =
          '${_endDate!.year}-${_endDate!.month.toString().padLeft(2, '0')}-${_endDate!.day.toString().padLeft(2, '0')}';
    }
    return FinancialFilterParams(
      startDate: sStr,
      endDate: eStr,
      periodDays: _periodDays,
      parkingId: _selectedParkingId,
      serviceUnitId: _selectedServiceUnitId,
      serviceType: _selectedServiceType,
    );
  }

  String get _periodDisplay {
    if (_startDate != null && _endDate != null) {
      return '${_startDate!.day.toString().padLeft(2, '0')}/${_startDate!.month.toString().padLeft(2, '0')} - ${_endDate!.day.toString().padLeft(2, '0')}/${_endDate!.month.toString().padLeft(2, '0')}/${_endDate!.year}';
    }
    if (_periodDays == 1) return 'Hoje';
    if (_periodDays == 7) return 'Últimos 7 dias';
    if (_periodDays == 30) return 'Últimos 30 dias';
    if (_periodDays == 0) return 'Todo o histórico';
    return 'Mês atual';
  }

  Future<void> _selectCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 2),
      initialDateRange: (_startDate != null && _endDate != null)
          ? DateTimeRange(start: _startDate!, end: _endDate!)
          : DateTimeRange(
              start: DateTime(now.year, now.month, 1),
              end: DateTime(now.year, now.month + 1, 0),
            ),
    );
    if (picked != null) {
      setState(() {
        _startDate = picked.start;
        _endDate = DateTime(
          picked.end.year,
          picked.end.month,
          picked.end.day,
          23,
          59,
          59,
        );
        _periodDays = null;
        _selectedFilter = 'custom';
      });
    }
  }

  void _applyQuickFilter(String key) {
    final now = DateTime.now();
    setState(() {
      _selectedFilter = key;
      switch (key) {
        case 'month':
          _startDate = DateTime(now.year, now.month, 1);
          _endDate = DateTime(now.year, now.month + 1, 0, 23, 59, 59);
          _periodDays = null;
          break;
        case 'today':
          _startDate = DateTime(now.year, now.month, now.day, 0, 0, 0);
          _endDate = DateTime(now.year, now.month, now.day, 23, 59, 59);
          _periodDays = null;
          break;
        case '7d':
          _startDate = null;
          _endDate = null;
          _periodDays = 7;
          break;
        case '30d':
          _startDate = null;
          _endDate = null;
          _periodDays = 30;
          break;
        case 'all':
          _startDate = null;
          _endDate = null;
          _periodDays = 0;
          break;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final params = _filterParams;
    final summaryAsync = ref.watch(
      partnerFilteredFinancialSummaryProvider(params),
    );
    final reservationsAsync = ref.watch(
      partnerFinancialReservationsProvider(params),
    );
    final entriesAsync = ref.watch(partnerFinancialEntriesProvider(params));
    final costCentersAsync = ref.watch(partnerCostCentersProvider);
    final accountsAsync = ref.watch(partnerFinancialAccountsProvider);
    final payrollAsync = ref.watch(partnerPayrollProvider(_competence()));
    final commissionsAsync = widget.serviceTypes.contains('tourism_company')
        ? ref.watch(partnerTourismCommissionsProvider(params))
        : const AsyncData<Map<String, dynamic>>({});
    // Finance is shared by every service.  Only query the legacy parking
    // endpoint when this partner actually owns a parking unit; rental,
    // tourism and sports partners use the generic service filters instead.
    return Column(
      children: [
        // Top filter bar with calendar and quick chips
        Container(
          color: Theme.of(context).cardColor,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                    ),
                    onPressed: _selectCustomRange,
                    icon: const Icon(Icons.calendar_month, size: 18),
                    label: Text(
                      _periodDisplay,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.refresh),
                    tooltip: 'Atualizar dados',
                    onPressed: () {
                      ref.invalidate(
                        partnerFilteredFinancialSummaryProvider(params),
                      );
                      ref.invalidate(partnerFinancialReportProvider);
                      ref.invalidate(partnerFinancialEntriesProvider(params));
                      ref.invalidate(partnerCostCentersProvider);
                    },
                  ),
                ],
              ),
              DropdownButtonFormField<String?>(
                initialValue: _selectedServiceUnitId,
                decoration: const InputDecoration(
                  labelText: 'Filtrar unidade/serviço',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.business_outlined),
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Todas as unidades'),
                  ),
                  for (final unit in widget.serviceUnits.where(
                    (u) => u.isActive,
                  ))
                    DropdownMenuItem<String?>(
                      value: unit.id,
                      child: Text(
                        '${unit.name} · ${unit.serviceLabel}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) => setState(() {
                  _selectedServiceUnitId = value;
                  // Keep the legacy parking parameter only for old parking
                  // endpoints; generic reports use service_unit_id.
                  _selectedParkingId = null;
                }),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String?>(
                initialValue: _selectedServiceType,
                decoration: const InputDecoration(
                  labelText: 'Filtrar serviço',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.category_outlined),
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Todos os serviços'),
                  ),
                  for (final serviceType in widget.serviceTypes)
                    DropdownMenuItem<String?>(
                      value: serviceType,
                      child: Text(_serviceLabel(serviceType)),
                    ),
                ],
                onChanged: (value) =>
                    setState(() => _selectedServiceType = value),
              ),
              const SizedBox(height: 8),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _filterChip('Mês Atual', 'month'),
                    const SizedBox(width: 6),
                    _filterChip('Hoje', 'today'),
                    const SizedBox(width: 6),
                    _filterChip('7 dias', '7d'),
                    const SizedBox(width: 6),
                    _filterChip('30 dias', '30d'),
                    const SizedBox(width: 6),
                    _filterChip('Tudo', 'all'),
                    if (_selectedFilter == 'custom') ...[
                      const SizedBox(width: 6),
                      _filterChip('Personalizado', 'custom'),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),

        // Tabs
        TabBar(
          controller: _tabController,
          labelColor: Theme.of(context).primaryColor,
          unselectedLabelColor: AppTheme.textMuted,
          indicatorColor: Theme.of(context).primaryColor,
          isScrollable: true,
          tabs: [
            const Tab(
              icon: Icon(Icons.dashboard_outlined),
              text: 'Consolidado',
            ),
            Tab(
              icon: const Icon(Icons.category_outlined),
              text: widget.serviceTypes.length == 1
                  ? _serviceLabel(widget.serviceTypes.first)
                  : 'Serviços',
            ),
            const Tab(
              icon: Icon(Icons.storefront_outlined),
              text: 'Conveniência',
            ),
            const Tab(
              icon: Icon(Icons.account_balance_wallet_outlined),
              text: 'Lançamentos & Custos',
            ),
            const Tab(icon: Icon(Icons.percent_outlined), text: 'Comissões'),
            const Tab(icon: Icon(Icons.payments_outlined), text: 'Folha'),
          ],
        ),

        // Content
        Expanded(
          child: summaryAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) =>
                Center(child: Text('Erro ao carregar resumo: $err')),
            data: (summary) {
              return TabBarView(
                controller: _tabController,
                children: [
                  _buildConsolidatedTab(summary),
                  _buildServiceReservationsTab(summary, reservationsAsync),
                  _buildConvenienceTab(summary, entriesAsync),
                  _buildEntriesTab(
                    entriesAsync,
                    params,
                    costCentersAsync,
                    accountsAsync,
                  ),
                  _buildCommissionsTab(commissionsAsync),
                  _buildPayrollTab(
                    payrollAsync,
                    accountsAsync,
                    costCentersAsync,
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _filterChip(String label, String key) {
    final selected = _selectedFilter == key;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => _applyQuickFilter(key),
    );
  }

  // --- TAB 1: CONSOLIDADO ---
  Widget _buildConsolidatedTab(Map<String, dynamic> summary) {
    final consolidated = summary['consolidated'] as Map<String, dynamic>? ?? {};
    final parking = summary['parking'] as Map<String, dynamic>? ?? {};
    final convenience = summary['convenience'] as Map<String, dynamic>? ?? {};
    final tourism = summary['tourism'] as Map<String, dynamic>? ?? {};

    final totalGross = (consolidated['total_gross_revenue'] as num? ?? 0)
        .toDouble();
    final totalRefunds = (consolidated['total_refunds'] as num? ?? 0)
        .toDouble();
    final totalFees = (consolidated['total_platform_fees'] as num? ?? 0)
        .toDouble();
    final totalNet = (consolidated['total_net_revenue'] as num? ?? 0)
        .toDouble();
    final totalOps = consolidated['total_operations'] as int? ?? 0;

    final parkingGross = (parking['gross_revenue'] as num? ?? 0).toDouble();
    final convGross = (convenience['gross_revenue'] as num? ?? 0).toDouble();
    final tourismGross = (tourism['gross_revenue'] as num? ?? 0).toDouble();

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(partnerFilteredFinancialSummaryProvider(_filterParams));
        ref.invalidate(partnerFinancialReportProvider);
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Visão Geral Financeira',
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            'Resultados por serviço ativo: ${widget.serviceTypes.map(_serviceLabel).join(', ')}.',
            style: const TextStyle(color: AppTheme.textMuted),
          ),
          const SizedBox(height: 16),

          // Primary Net Revenue Highlight
          Card(
            color: Colors.blue.shade900,
            elevation: 3,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.account_balance_wallet, color: Colors.white70),
                      SizedBox(width: 8),
                      Text(
                        'RECEITA LÍQUIDA REAL',
                        style: TextStyle(
                          color: Colors.white70,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _money(totalNet),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Total de $totalOps operações concluídas no período.',
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Grid of secondary metrics
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _metricBox(
                label: 'Receita Bruta (Entradas)',
                value: _money(totalGross),
                icon: Icons.trending_up,
                color: Colors.green.shade700,
                subtitle: 'Total faturado no período',
              ),
              _metricBox(
                label: 'Estornos & Devoluções',
                value: _money(totalRefunds),
                icon: Icons.trending_down,
                color: Colors.red.shade700,
                subtitle: 'Saídas efetivas de caixa',
              ),
              _metricBox(
                label: 'Taxas da Plataforma',
                value: _money(totalFees),
                icon: Icons.receipt_long,
                color: Colors.purple.shade700,
                subtitle: 'Taxas administrativas app',
              ),
              _metricBox(
                label: 'Ticket Médio Combinado',
                value: _money(totalOps > 0 ? (totalGross / totalOps) : 0),
                icon: Icons.analytics_outlined,
                color: Colors.blue.shade700,
                subtitle: 'Média por operação',
              ),
            ],
          ),

          const SizedBox(height: 20),

          // Breakdown by source
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Distribuição de Faturamento por Origem',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 16),
                  if (widget.serviceTypes.contains('parking'))
                    _breakdownRow(
                      label: 'Estacionamento (Reservas & Vagas)',
                      amount: parkingGross,
                      total: totalGross,
                      color: Colors.indigo,
                      icon: Icons.local_parking,
                    ),
                  const SizedBox(height: 12),
                  _breakdownRow(
                    label: 'Conveniência & Loja (PDV)',
                    amount: convGross,
                    total: totalGross,
                    color: Colors.teal,
                    icon: Icons.storefront,
                  ),
                  if (tourismGross > 0 ||
                      widget.serviceTypes.contains('tourism_company')) ...[
                    const SizedBox(height: 12),
                    _breakdownRow(
                      label: 'Turismo (passeios e reservas)',
                      amount: tourismGross,
                      total: totalGross,
                      color: Colors.cyan.shade700,
                      icon: Icons.travel_explore,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // --- TAB 2: RESERVAS POR SERVIÇO ---
  Widget _buildServiceReservationsTab(
    Map<String, dynamic> summary,
    AsyncValue<List<Map<String, dynamic>>> reservationsAsync,
  ) {
    final serviceType = widget.serviceTypes.length == 1
        ? widget.serviceTypes.first
        : (_selectedServiceType ??
              widget.serviceTypes.firstOrNull ??
              'parking');
    final service =
        summary[serviceType == 'tourism_company' || serviceType == 'tourism'
                ? 'tourism'
                : serviceType]
            as Map<String, dynamic>? ??
        {};
    final gross = (service['gross_revenue'] as num? ?? 0).toDouble();
    final refunds = (service['refunds_amount'] as num? ?? 0).toDouble();
    final fees = (service['platform_fees'] as num? ?? 0).toDouble();
    final net = (service['net_revenue'] as num? ?? 0).toDouble();
    final paidCount = service['paid_count'] as int? ?? 0;
    final refundedCount = service['refunded_count'] as int? ?? 0;
    final cancelledCount = service['cancelled_count'] as int? ?? 0;
    final serviceLabel = _serviceLabel(serviceType);

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(partnerFilteredFinancialSummaryProvider(_filterParams));
        ref.invalidate(partnerFinancialReservationsProvider(_filterParams));
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Icon(
                serviceType == 'parking'
                    ? Icons.local_parking
                    : Icons.travel_explore,
                color: Colors.indigo,
              ),
              const SizedBox(width: 8),
              Text(
                'Financeiro de $serviceLabel',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Reservation metrics for the active service module.
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _metricBox(
                label: 'Receita Bruta (Pagas)',
                value: _money(gross),
                icon: Icons.check_circle_outline,
                color: Colors.green.shade700,
                subtitle: '$paidCount reservas pagas',
              ),
              _metricBox(
                label: 'Estornos Reais (Saídas)',
                value: _money(refunds),
                icon: Icons.undo,
                color: Colors.red.shade700,
                subtitle: '$refundedCount estornos efetuados',
              ),
              _metricBox(
                label: 'Taxas App Retidas',
                value: _money(fees),
                icon: Icons.receipt,
                color: Colors.purple.shade700,
                subtitle: 'Comissão da plataforma',
              ),
              _metricBox(
                label: 'Líquido $serviceLabel',
                value: _money(net),
                icon: Icons.account_balance,
                color: Colors.indigo.shade700,
                subtitle: 'Receita líquida da unidade',
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Informational Alert about Cancelled without Refund
          Card(
            color: Colors.amber.shade50,
            shape: RoundedRectangleBorder(
              side: BorderSide(color: Colors.amber.shade300),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Icon(Icons.info_outline, color: Colors.amber.shade900),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Reservas Canceladas ($cancelledCount no período):'
                      '\nNão afetam o fluxo financeiro diretamente pois não houve cobrança ou estorno.',
                      style: TextStyle(
                        color: Colors.amber.shade900,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 20),

          // Sub-filters for transactions list
          Row(
            children: [
              const Text(
                'Transações:',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(width: 12),
              FilterChip(
                label: const Text('Todas'),
                selected: _parkingSubFilter == 'all',
                onSelected: (v) => setState(() => _parkingSubFilter = 'all'),
              ),
              const SizedBox(width: 6),
              FilterChip(
                label: Text('Pagas ($paidCount)'),
                selected: _parkingSubFilter == 'paid',
                onSelected: (v) => setState(() => _parkingSubFilter = 'paid'),
              ),
              const SizedBox(width: 6),
              FilterChip(
                label: Text('Estornos ($refundedCount)'),
                selected: _parkingSubFilter == 'refunded',
                onSelected: (v) =>
                    setState(() => _parkingSubFilter = 'refunded'),
              ),
              const SizedBox(width: 6),
              FilterChip(
                label: Text('Canceladas ($cancelledCount)'),
                selected: _parkingSubFilter == 'cancelled',
                onSelected: (v) =>
                    setState(() => _parkingSubFilter = 'cancelled'),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Detailed normalized reservation ledger
          reservationsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Text('Erro ao carregar detalhes: $e'),
            data: (items) {
              final list = items.where((item) {
                // The API intentionally returns the consolidated ledger when
                // the partner did not choose a service in the top filter.
                // This tab, however, represents one service at a time.
                // Keep its detailed list aligned with its summary cards.
                final itemService = item['service_type'] as String? ?? '';
                final normalizedService = serviceType == 'tourism'
                    ? 'tourism_company'
                    : serviceType;
                if (itemService != normalizedService) return false;
                final paymentStatus = item['payment_status'] as String? ?? '';
                final status = item['status'] as String? ?? '';
                if (_parkingSubFilter == 'paid') {
                  return paymentStatus == 'paid';
                } else if (_parkingSubFilter == 'refunded') {
                  return paymentStatus == 'refunded' ||
                      paymentStatus == 'refunded_pending';
                } else if (_parkingSubFilter == 'cancelled') {
                  return status == 'cancelled' && paymentStatus != 'refunded';
                }
                return true;
              }).toList();

              if (list.isEmpty) {
                return const Card(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: Text('Nenhuma reserva nesta categoria.'),
                    ),
                  ),
                );
              }

              return Column(
                children: [
                  for (final item in list.take(30))
                    _FinancialReservationRow(item: item),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  // --- TAB 3: CONVENIÊNCIA ---
  Widget _buildConvenienceTab(
    Map<String, dynamic> summary,
    AsyncValue<List<Map<String, dynamic>>> entriesAsync,
  ) {
    final convenience = summary['convenience'] as Map<String, dynamic>? ?? {};
    final gross = (convenience['gross_revenue'] as num? ?? 0).toDouble();
    final discounts = (convenience['discounts_given'] as num? ?? 0).toDouble();
    final cancelledAmount = (convenience['cancelled_amount'] as num? ?? 0)
        .toDouble();
    final net = (convenience['net_revenue'] as num? ?? 0).toDouble();
    final completedCount = convenience['completed_count'] as int? ?? 0;
    final cancelledCount = convenience['cancelled_count'] as int? ?? 0;
    final avgTicket = (convenience['average_ticket'] as num? ?? 0).toDouble();

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(partnerFilteredFinancialSummaryProvider(_filterParams));
        ref.invalidate(partnerFinancialReportProvider);
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              const Icon(Icons.storefront, color: Colors.teal),
              const SizedBox(width: 8),
              Text(
                'Financeiro da Conveniência & Loja',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 16),

          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _metricBox(
                label: 'Receita Bruta Concluída',
                value: _money(gross),
                icon: Icons.point_of_sale,
                color: Colors.teal.shade700,
                subtitle: '$completedCount vendas finalizadas',
              ),
              _metricBox(
                label: 'Vendas Canceladas (Estornos)',
                value: _money(cancelledAmount),
                icon: Icons.cancel_outlined,
                color: Colors.red.shade700,
                subtitle: '$cancelledCount vendas canceladas',
              ),
              _metricBox(
                label: 'Descontos Concedidos',
                value: _money(discounts),
                icon: Icons.percent,
                color: Colors.orange.shade700,
                subtitle: 'Total de desconto no PDV',
              ),
              _metricBox(
                label: 'Líquido Conveniência',
                value: _money(net),
                icon: Icons.account_balance_wallet,
                color: Colors.blueGrey.shade800,
                subtitle: 'Receita líquida da loja',
              ),
            ],
          ),

          const SizedBox(height: 20),

          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Indicadores de Performance da Loja',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 12),
                  ListTile(
                    leading: const Icon(Icons.analytics, color: Colors.teal),
                    title: const Text('Ticket Médio por Venda'),
                    trailing: Text(
                      _money(avgTicket),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  const Divider(),
                  ListTile(
                    leading: const Icon(Icons.verified, color: Colors.green),
                    title: const Text('Taxa de Conclusão'),
                    trailing: Text(
                      completedCount + cancelledCount > 0
                          ? '${((completedCount / (completedCount + cancelledCount)) * 100).toStringAsFixed(1)}%'
                          : '100%',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: entriesAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => Text('Erro ao carregar vendas: $error'),
                data: (entries) {
                  final sales = entries
                      .where((entry) => entry['source'] == 'convenience_sale')
                      .toList();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Vendas da conveniência',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (sales.isEmpty)
                        const Text('Nenhuma venda no período selecionado.')
                      else
                        for (final sale in sales.take(50))
                          ListTile(
                            dense: true,
                            leading: const Icon(Icons.receipt_long_outlined),
                            title: Text(
                              sale['description']?.toString() ?? 'Venda PDV',
                            ),
                            subtitle: Text(
                              '${sale['entry_date'] ?? ''} · ${sale['status'] ?? ''}',
                            ),
                            trailing: Text(
                              _money((sale['amount'] as num? ?? 0).toDouble()),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _metricBox({
    required String label,
    required String value,
    required IconData icon,
    required Color color,
    required String subtitle,
  }) {
    return SizedBox(
      width: 260,
      child: Card(
        elevation: 1.5,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: color.withValues(alpha: 0.12),
                    foregroundColor: color,
                    child: Icon(icon, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppTheme.textMuted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                value,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _breakdownRow({
    required String label,
    required double amount,
    required double total,
    required Color color,
    required IconData icon,
  }) {
    final pct = total > 0 ? (amount / total) : 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 8),
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            const Spacer(),
            Text(
              _money(amount),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(width: 8),
            Text(
              '(${(pct * 100).toStringAsFixed(1)}%)',
              style: const TextStyle(color: AppTheme.textMuted),
            ),
          ],
        ),
        const SizedBox(height: 6),
        LinearProgressIndicator(
          value: pct.clamp(0.0, 1.0),
          backgroundColor: Colors.grey.shade200,
          valueColor: AlwaysStoppedAnimation(color),
          minHeight: 8,
          borderRadius: BorderRadius.circular(4),
        ),
      ],
    );
  }

  // --- TAB 4: LANÇAMENTOS E CENTROS DE CUSTO ---
  Widget _buildCommissionsTab(AsyncValue<Map<String, dynamic>> commissions) {
    if (!widget.serviceTypes.contains('tourism_company')) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Comissões são aplicáveis aos serviços turísticos com afiliados ou operadores comissionados.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return commissions.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Não foi possível carregar comissões: $error'),
        ),
      ),
      data: (report) {
        final items = (report['items'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        double total(String key) => (report[key] as num? ?? 0).toDouble();
        return RefreshIndicator(
          onRefresh: () async =>
              ref.invalidate(partnerTourismCommissionsProvider(_filterParams)),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Relatório de comissões',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              const Text(
                'Valores por reserva paga no período selecionado. Use os filtros de data no topo para exportar conferências separadas.',
                style: TextStyle(color: AppTheme.textMuted),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _metricBox(
                    label: 'Empresa',
                    value: _money(total('company_total')),
                    icon: Icons.business_center_outlined,
                    color: Colors.indigo,
                    subtitle: 'Líquido após comissões',
                  ),
                  _metricBox(
                    label: 'Operadores',
                    value: _money(total('operator_total')),
                    icon: Icons.badge_outlined,
                    color: Colors.orange.shade800,
                    subtitle: 'Comissões a repassar',
                  ),
                  _metricBox(
                    label: 'Afiliados',
                    value: _money(total('affiliate_total')),
                    icon: Icons.group_outlined,
                    color: Colors.teal.shade700,
                    subtitle: 'Indicações concluídas',
                  ),
                ],
              ),
              const SizedBox(height: 20),
              if (items.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: Text('Nenhuma comissão no período selecionado.'),
                    ),
                  ),
                )
              else
                Card(
                  child: Column(
                    children: [
                      for (final item in items)
                        ListTile(
                          leading: const Icon(Icons.receipt_long_outlined),
                          title: Text(
                            item['reservation_number']?.toString() ?? 'Reserva',
                          ),
                          subtitle: Text(
                            '${item['scheduled_date'] ?? ''} · ${item['seller_name'] ?? 'Sem operador'}\n'
                            'Afiliado: ${item['affiliate_code'] ?? '—'}',
                          ),
                          isThreeLine: true,
                          trailing: SizedBox(
                            width: 115,
                            child: Text(
                              'Operador\n${_money((item['operator_commission'] as num? ?? 0).toDouble())}\n'
                              'Afiliado ${_money((item['affiliate_commission'] as num? ?? 0).toDouble())}',
                              textAlign: TextAlign.end,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  String _competence() {
    final reference = _startDate ?? DateTime.now();
    return '${reference.year}-${reference.month.toString().padLeft(2, '0')}';
  }

  Widget _buildPayrollTab(
    AsyncValue<List<Map<String, dynamic>>> payrollAsync,
    AsyncValue<List<Map<String, dynamic>>> accountsAsync,
    AsyncValue<List<Map<String, dynamic>>> costCentersAsync,
  ) {
    return payrollAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) =>
          Center(child: Text('Erro ao carregar folha: $error')),
      data: (records) {
        final pending = records
            .where((row) => row['status']?.toString() == 'pending')
            .fold<double>(
              0,
              (total, row) =>
                  total + ((row['net_amount'] as num?)?.toDouble() ?? 0),
            );
        final paid = records
            .where((row) => row['status']?.toString() == 'paid')
            .fold<double>(
              0,
              (total, row) =>
                  total + ((row['net_amount'] as num?)?.toDouble() ?? 0),
            );
        return RefreshIndicator(
          onRefresh: () async =>
              ref.invalidate(partnerPayrollProvider(_competence())),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 12,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Folha de pagamento',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Competência ${_competence()} · a despesa só entra no livro-caixa ao marcar como paga.',
                        style: const TextStyle(color: AppTheme.textMuted),
                      ),
                    ],
                  ),
                  FilledButton.icon(
                    onPressed: () =>
                        _showNewPayrollDialog(accountsAsync, costCentersAsync),
                    icon: const Icon(Icons.add),
                    label: const Text('Adicionar folha'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _metricBox(
                    label: 'A pagar',
                    value: _money(pending),
                    icon: Icons.schedule_outlined,
                    color: Colors.orange.shade700,
                    subtitle: 'Ainda não lançado no caixa',
                  ),
                  _metricBox(
                    label: 'Pago',
                    value: _money(paid),
                    icon: Icons.check_circle_outline,
                    color: Colors.green.shade700,
                    subtitle: 'Saída registrada no livro-caixa',
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (records.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('Nenhuma folha cadastrada nesta competência.'),
                  ),
                )
              else
                ...records.map(
                  (row) => Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: row['status'] == 'paid'
                            ? Colors.green.shade50
                            : Colors.orange.shade50,
                        foregroundColor: row['status'] == 'paid'
                            ? Colors.green.shade800
                            : Colors.orange.shade800,
                        child: Icon(
                          row['status'] == 'paid'
                              ? Icons.check
                              : Icons.schedule,
                        ),
                      ),
                      title: Text(
                        row['employee_name']?.toString() ?? 'Colaborador',
                      ),
                      subtitle: Text(
                        'Competência ${row['competence']} · Vencimento ${_shortDate(row['due_date'])}\nBruto ${_money((row['gross_amount'] as num? ?? 0).toDouble())} · descontos ${_money((row['discounts_amount'] as num? ?? 0).toDouble())}',
                      ),
                      isThreeLine: true,
                      trailing: Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            _money((row['net_amount'] as num? ?? 0).toDouble()),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          if (row['status'] == 'pending')
                            FilledButton(
                              onPressed: () =>
                                  _payPayroll(row['id']?.toString() ?? ''),
                              child: const Text('Marcar paga'),
                            )
                          else
                            const Chip(label: Text('Paga')),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  String _shortDate(Object? value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return '—';
    return '${parsed.day.toString().padLeft(2, '0')}/${parsed.month.toString().padLeft(2, '0')}/${parsed.year}';
  }

  Future<void> _payPayroll(String payrollId) async {
    if (payrollId.isEmpty) return;
    final token = ref.read(authProvider).accessToken;
    if (token == null) return;
    try {
      await payPartnerPayrollRecord(token: token, payrollId: payrollId);
      ref.invalidate(partnerPayrollProvider(_competence()));
      ref.invalidate(partnerFinancialEntriesProvider(_filterParams));
      ref.invalidate(partnerFilteredFinancialSummaryProvider(_filterParams));
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Folha paga e saída registrada no livro-caixa.'),
          ),
        );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível registrar a folha: $error')),
        );
    }
  }

  Future<void> _showNewPayrollDialog(
    AsyncValue<List<Map<String, dynamic>>> accountsAsync,
    AsyncValue<List<Map<String, dynamic>>> costCentersAsync,
  ) async {
    final List<Map<String, dynamic>> accounts =
        accountsAsync.asData?.value ??
        await ref.read(partnerFinancialAccountsProvider.future);
    final List<Map<String, dynamic>> costCenters =
        costCentersAsync.asData?.value ?? <Map<String, dynamic>>[];
    if (!mounted) return;
    if (accounts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Crie uma conta financeira antes de cadastrar a folha.',
          ),
        ),
      );
      return;
    }
    final name = TextEditingController();
    final gross = TextEditingController();
    final discounts = TextEditingController(text: '0');
    String accountId = accounts.first['id'].toString();
    String? costCenterId;
    for (final center in costCenters) {
      if (center['code'] == 'CC-05') {
        costCenterId = center['id']?.toString();
        break;
      }
    }
    DateTime dueDate = DateTime.now();
    var saving = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Nova folha de pagamento'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Colaborador *',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: gross,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Valor bruto *',
                          prefixText: 'R\$ ',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: discounts,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Descontos',
                          prefixText: 'R\$ ',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: accountId,
                  decoration: const InputDecoration(
                    labelText: 'Conta para pagamento *',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final account in accounts)
                      DropdownMenuItem(
                        value: account['id'].toString(),
                        child: Text(account['name']?.toString() ?? 'Conta'),
                      ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => accountId = value ?? accountId),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  value: costCenterId,
                  decoration: const InputDecoration(
                    labelText: 'Centro de custo',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Sem centro de custo'),
                    ),
                    for (final center in costCenters)
                      DropdownMenuItem<String?>(
                        value: center['id'].toString(),
                        child: Text(center['name']?.toString() ?? 'Centro'),
                      ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => costCenterId = value),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                      initialDate: dueDate,
                    );
                    if (picked != null) setDialogState(() => dueDate = picked);
                  },
                  icon: const Icon(Icons.calendar_month),
                  label: Text(
                    'Vencimento: ${_shortDate(dueDate.toIso8601String())}',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final grossValue = double.tryParse(
                        gross.text.replaceAll(',', '.'),
                      );
                      final discountValue =
                          double.tryParse(
                            discounts.text.replaceAll(',', '.'),
                          ) ??
                          0;
                      if (name.text.trim().length < 2 ||
                          grossValue == null ||
                          grossValue <= 0 ||
                          discountValue >= grossValue) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Confira colaborador, bruto e descontos.',
                            ),
                          ),
                        );
                        return;
                      }
                      final token = ref.read(authProvider).accessToken;
                      if (token == null) return;
                      setDialogState(() => saving = true);
                      try {
                        await createPartnerPayrollRecord(
                          token: token,
                          employeeName: name.text.trim(),
                          competence: _competence(),
                          grossAmount: grossValue,
                          discountsAmount: discountValue,
                          dueDate: dueDate,
                          accountId: accountId,
                          costCenterId: costCenterId,
                        );
                        if (dialogContext.mounted) Navigator.pop(dialogContext);
                        ref.invalidate(partnerPayrollProvider(_competence()));
                      } catch (error) {
                        setDialogState(() => saving = false);
                        if (mounted)
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Erro ao criar folha: $error'),
                            ),
                          );
                      }
                    },
              child: Text(saving ? 'Salvando…' : 'Salvar folha'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEntriesTab(
    AsyncValue<List<Map<String, dynamic>>> entriesAsync,
    FinancialFilterParams params,
    AsyncValue<List<Map<String, dynamic>>> costCentersAsync,
    AsyncValue<List<Map<String, dynamic>>> accountsAsync,
  ) {
    final accountCount = accountsAsync.asData?.value.length ?? 0;
    return entriesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Erro ao carregar lançamentos: $err'),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () =>
                    ref.invalidate(partnerFinancialEntriesProvider(params)),
                icon: const Icon(Icons.refresh),
                label: const Text('Tentar novamente'),
              ),
            ],
          ),
        ),
      ),
      data: (entries) {
        double totalIncomes = 0;
        double totalExpenses = 0;
        for (final entry in entries) {
          final amt = (entry['amount'] as num? ?? 0).toDouble();
          if (entry['entry_type'] == 'income') {
            totalIncomes += amt;
          } else {
            totalExpenses += amt;
          }
        }
        final netBalance = totalIncomes - totalExpenses;

        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(partnerFinancialEntriesProvider(params));
            ref.invalidate(partnerCostCentersProvider);
            ref.invalidate(partnerFilteredFinancialSummaryProvider(params));
          },
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Top actions bar
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  Text(
                    'Livro-caixa · $accountCount conta${accountCount == 1 ? '' : 's'} ativa${accountCount == 1 ? '' : 's'}',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () =>
                            _showCostCentersDialog(costCentersAsync),
                        icon: const Icon(Icons.category_outlined, size: 16),
                        label: const Text('Centros de Custo'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _showFinancialAccountsDialog(),
                        icon: const Icon(
                          Icons.account_balance_outlined,
                          size: 16,
                        ),
                        label: const Text('Contas'),
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.blue.shade900,
                        ),
                        onPressed: () => _showNewEntryDialog(costCentersAsync),
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Lançamento'),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Summary cards
              Row(
                children: [
                  Expanded(
                    child: Card(
                      color: Colors.green.shade50,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(
                                  Icons.arrow_upward,
                                  size: 16,
                                  color: Colors.green,
                                ),
                                SizedBox(width: 4),
                                Text(
                                  'Entradas',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.green,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _money(totalIncomes),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color: Colors.green,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Card(
                      color: Colors.red.shade50,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(
                                  Icons.arrow_downward,
                                  size: 16,
                                  color: Colors.red,
                                ),
                                SizedBox(width: 4),
                                Text(
                                  'Saídas',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.red,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _money(totalExpenses),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color: Colors.red,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Card(
                      color: netBalance >= 0
                          ? Colors.blue.shade50
                          : Colors.orange.shade50,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.balance,
                                  size: 16,
                                  color: netBalance >= 0
                                      ? Colors.blue.shade900
                                      : Colors.deepOrange,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Saldo',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: netBalance >= 0
                                        ? Colors.blue.shade900
                                        : Colors.deepOrange,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _money(netBalance),
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color: netBalance >= 0
                                    ? Colors.blue.shade900
                                    : Colors.deepOrange,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              Text(
                'Histórico de Lançamentos (${entries.length})',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 8),

              if (entries.isEmpty)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      children: [
                        const Icon(
                          Icons.receipt_long_outlined,
                          size: 48,
                          color: AppTheme.textMuted,
                        ),
                        const SizedBox(height: 8),
                        const Text('Nenhum lançamento no período selecionado.'),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () =>
                              _showNewEntryDialog(costCentersAsync),
                          icon: const Icon(Icons.add),
                          label: const Text('Cadastrar Lançamento'),
                        ),
                      ],
                    ),
                  ),
                )
              else
                for (final entry in entries) _buildEntryCard(entry),
            ],
          ),
        );
      },
    );
  }

  Widget _buildEntryCard(Map<String, dynamic> entry) {
    final isIncome = entry['entry_type'] == 'income';
    final amount = (entry['amount'] as num? ?? 0).toDouble();
    final category = entry['category'] as String? ?? 'Geral';
    final desc = entry['description'] as String? ?? '';
    final ccName = entry['cost_center_name'] as String? ?? 'Geral';
    final ccCode = entry['cost_center_code'] as String?;
    final method = entry['payment_method'] as String? ?? 'outros';
    final serviceType = entry['service_type'] as String?;
    final source = entry['source'] as String?;
    final createdBy = entry['created_by_name'] as String? ?? 'Gestor';
    final dateStr = entry['entry_date'] != null
        ? DateTime.tryParse(entry['entry_date'] as String)?.toLocal()
        : null;
    final formattedDate = dateStr != null
        ? '${dateStr.day.toString().padLeft(2, '0')}/${dateStr.month.toString().padLeft(2, '0')} ${dateStr.hour.toString().padLeft(2, '0')}:${dateStr.minute.toString().padLeft(2, '0')}'
        : '';

    return Card(
      elevation: 0.5,
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: isIncome
              ? Colors.green.shade100
              : Colors.red.shade100,
          foregroundColor: isIncome
              ? Colors.green.shade800
              : Colors.red.shade800,
          child: Icon(isIncome ? Icons.arrow_upward : Icons.arrow_downward),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                category,
                style: const TextStyle(fontWeight: FontWeight.bold),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.grey.shade200,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                ccCode != null && ccCode != '-' ? '$ccCode $ccName' : ccName,
                style: const TextStyle(fontSize: 10, color: Colors.black87),
              ),
            ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (desc.isNotEmpty)
              Text(desc, style: const TextStyle(fontSize: 13)),
            if (serviceType != null || source != null)
              Text(
                '${serviceType == null ? '' : _serviceLabel(serviceType)}${source == 'reservation'
                    ? ' · Reserva'
                    : source == 'convenience_sale'
                    ? ' · Venda PDV'
                    : ''}',
                style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
              ),
            Text(
              '$formattedDate · ${_paymentText(method)} · Por: $createdBy',
              style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
            ),
          ],
        ),
        trailing: Text(
          '${isIncome ? '+' : '-'} ${_money(amount)}',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 15,
            color: isIncome ? Colors.green.shade700 : Colors.red.shade700,
          ),
        ),
      ),
    );
  }

  Future<void> _showNewEntryDialog(
    AsyncValue<List<Map<String, dynamic>>> costCentersAsync,
  ) async {
    final costCenters = costCentersAsync.asData?.value ?? [];
    List<Map<String, dynamic>> accounts;
    List<Map<String, dynamic>> employees = [];
    try {
      // The account selector must use the current server result. Reading only
      // AsyncData made a fast tap on “Lançamento” look like there were no
      // accounts while the provider was still loading.
      accounts = await ref.read(partnerFinancialAccountsProvider.future);
      try {
        final token = ref.read(authProvider).accessToken;
        if (token != null) {
          final raw = await ApiService().getAuthorized(
            '/partners/operators',
            token,
          );
          employees = raw.whereType<Map<String, dynamic>>().toList();
        }
      } catch (_) {
        // Employee association is optional; the entry can still be posted.
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível carregar as contas: $error'),
          ),
        );
      }
      return;
    }
    if (!mounted) return;
    String entryType = 'expense';
    String? selectedCostCenterId = costCenters.isNotEmpty
        ? costCenters.first['id'] as String?
        : null;
    final categoryCtrl = TextEditingController(text: 'Manutenção');
    final descCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    String? selectedAccountId = accounts.isNotEmpty
        ? accounts.first['id'] as String?
        : null;
    String? selectedEmployeeId;
    String paymentMethod = 'pix';
    DateTime selectedDate = DateTime.now();
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Novo Lançamento Financeiro'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Type selector
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'expense',
                      label: Text('Saída / Despesa'),
                      icon: Icon(Icons.arrow_downward, color: Colors.red),
                    ),
                    ButtonSegment(
                      value: 'income',
                      label: Text('Entrada / Receita'),
                      icon: Icon(Icons.arrow_upward, color: Colors.green),
                    ),
                  ],
                  selected: {entryType},
                  onSelectionChanged: (val) {
                    setDialogState(() {
                      entryType = val.first;
                      if (entryType == 'income') {
                        categoryCtrl.text = 'Receita Extra';
                      } else {
                        categoryCtrl.text = 'Manutenção';
                      }
                    });
                  },
                ),
                const SizedBox(height: 14),

                // Cost center dropdown
                DropdownButtonFormField<String>(
                  decoration: const InputDecoration(
                    labelText: 'Centro de Custo *',
                    border: OutlineInputBorder(),
                  ),
                  initialValue: selectedCostCenterId,
                  items: [
                    for (final cc in costCenters)
                      DropdownMenuItem<String>(
                        value: cc['id'] as String?,
                        child: Text('${cc['code'] ?? ''} ${cc['name']}'.trim()),
                      ),
                  ],
                  onChanged: (val) =>
                      setDialogState(() => selectedCostCenterId = val),
                ),
                const SizedBox(height: 12),

                if (entryType == 'expense' && employees.isNotEmpty) ...[
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Funcionário relacionado (opcional)',
                      helperText:
                          'Use para salário, comissão ou outro débito pessoal.',
                      border: OutlineInputBorder(),
                    ),
                    initialValue: selectedEmployeeId,
                    items: [
                      const DropdownMenuItem<String>(
                        value: null,
                        child: Text('Nenhum funcionário'),
                      ),
                      for (final employee in employees)
                        DropdownMenuItem<String>(
                          value: employee['id']?.toString(),
                          child: Text(
                            employee['name']?.toString() ?? 'Funcionário',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) =>
                        setDialogState(() => selectedEmployeeId = value),
                  ),
                  const SizedBox(height: 12),
                ],

                // Category
                TextField(
                  controller: categoryCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Categoria *',
                    hintText: 'Ex: Aluguel, Limpeza, Manutenção, Salários',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),

                // Description
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Descrição detalhada *',
                    hintText: 'Ex: Compra de bobinas para impressora',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),

                // Amount
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: r'Valor (R$) *',
                    prefixText: r'R$ ',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),

                // Payment Method
                DropdownButtonFormField<String>(
                  decoration: const InputDecoration(
                    labelText: 'Forma de Pagamento *',
                    border: OutlineInputBorder(),
                  ),
                  initialValue: paymentMethod,
                  items: const [
                    DropdownMenuItem(value: 'pix', child: Text('PIX')),
                    DropdownMenuItem(value: 'cash', child: Text('Dinheiro')),
                    DropdownMenuItem(
                      value: 'credit_card',
                      child: Text('Cartão de Crédito'),
                    ),
                    DropdownMenuItem(
                      value: 'debit_card',
                      child: Text('Cartão de Débito'),
                    ),
                    DropdownMenuItem(
                      value: 'bank_transfer',
                      child: Text('Transferência Bancária'),
                    ),
                    DropdownMenuItem(value: 'other', child: Text('Outros')),
                  ],
                  onChanged: (val) {
                    if (val != null) setDialogState(() => paymentMethod = val);
                  },
                ),
                const SizedBox(height: 12),

                if (accounts.isEmpty)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Crie uma conta para definir de onde sai ou onde entra este valor.',
                        style: TextStyle(color: AppTheme.textMuted),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () async {
                          Navigator.pop(dialogCtx);
                          await _showNewFinancialAccountDialog();
                          ref.invalidate(partnerFinancialAccountsProvider);
                          if (mounted) {
                            await _showNewEntryDialog(costCentersAsync);
                          }
                        },
                        icon: const Icon(Icons.add_card_outlined),
                        label: const Text('Criar conta financeira'),
                      ),
                    ],
                  )
                else
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Conta de origem/destino *',
                      border: OutlineInputBorder(),
                    ),
                    initialValue: selectedAccountId,
                    items: [
                      for (final account in accounts)
                        DropdownMenuItem<String>(
                          value: account['id'] as String?,
                          child: Text(
                            '${account['name'] ?? 'Conta'} · ${_accountTypeLabel(account['account_type'] as String?)}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) =>
                        setDialogState(() => selectedAccountId = value),
                  ),
                const SizedBox(height: 12),

                // Date picker
                Row(
                  children: [
                    const Icon(
                      Icons.event,
                      size: 20,
                      color: AppTheme.textMuted,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Data: ${selectedDate.day.toString().padLeft(2, '0')}/${selectedDate.month.toString().padLeft(2, '0')}/${selectedDate.year}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: selectedDate,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2030),
                        );
                        if (picked != null) {
                          setDialogState(() => selectedDate = picked);
                        }
                      },
                      child: const Text('Alterar'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.pop(dialogCtx),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: entryType == 'income'
                    ? Colors.green.shade800
                    : Colors.red.shade800,
              ),
              onPressed: isSaving
                  ? null
                  : () async {
                      final amount = double.tryParse(
                        amountCtrl.text.replaceAll(',', '.'),
                      );
                      final category = categoryCtrl.text.trim();
                      final desc = descCtrl.text.trim();

                      if (amount == null || amount <= 0) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(
                            content: Text('Informe um valor válido.'),
                          ),
                        );
                        return;
                      }
                      if (category.isEmpty || desc.isEmpty) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(
                            content: Text('Preencha categoria e descrição.'),
                          ),
                        );
                        return;
                      }
                      if (selectedAccountId == null) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(
                            content: Text('Selecione uma conta financeira.'),
                          ),
                        );
                        return;
                      }

                      setDialogState(() => isSaving = true);
                      try {
                        final token = ref.read(authProvider).accessToken;
                        if (token == null) throw Exception('Sessão expirada');

                        await createPartnerFinancialEntry(
                          token: token,
                          entryType: entryType,
                          category: category,
                          description: desc,
                          amount: amount,
                          paymentMethod: paymentMethod,
                          accountId: selectedAccountId,
                          costCenterId: selectedCostCenterId,
                          employeeId: entryType == 'expense'
                              ? selectedEmployeeId
                              : null,
                          entryDate: selectedDate,
                        );

                        if (!dialogCtx.mounted) return;
                        Navigator.pop(dialogCtx);

                        // Refresh providers
                        ref.invalidate(
                          partnerFinancialEntriesProvider(_filterParams),
                        );
                        ref.invalidate(
                          partnerFilteredFinancialSummaryProvider(
                            _filterParams,
                          ),
                        );

                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Lançamento de ${entryType == 'income' ? 'receita' : 'despesa'} criado com sucesso!',
                              ),
                              backgroundColor: Colors.green,
                            ),
                          );
                        }
                      } catch (e) {
                        setDialogState(() => isSaving = false);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Erro ao salvar lançamento: $e'),
                            ),
                          );
                        }
                      }
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Salvar Lançamento'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showCostCentersDialog(
    AsyncValue<List<Map<String, dynamic>>> costCentersAsync,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final centers =
              ref.watch(partnerCostCentersProvider).asData?.value ?? [];
          return AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.category, color: Colors.blue),
                const SizedBox(width: 8),
                const Text('Centros de Custo'),
                const Spacer(),
                IconButton(
                  tooltip: 'Novo Centro de Custo',
                  icon: const Icon(Icons.add_circle, color: Colors.green),
                  onPressed: () async {
                    await _showNewCostCenterDialog();
                    setModalState(() {});
                  },
                ),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: centers.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text('Nenhum centro de custo cadastrado.'),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: centers.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (c, idx) {
                        final cc = centers[idx];
                        final code = cc['code'] as String?;
                        final name = cc['name'] as String? ?? '';
                        final type = cc['type'] as String? ?? 'both';
                        final typeLabel = switch (type) {
                          'revenue' => 'Receita',
                          'expense' => 'Despesa',
                          _ => 'Ambos',
                        };

                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '$name ${code != null ? '($code)' : ''}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text('Tipo: $typeLabel'),
                          trailing: IconButton(
                            icon: const Icon(
                              Icons.delete_outline,
                              color: Colors.red,
                              size: 20,
                            ),
                            tooltip: 'Desativar',
                            onPressed: () async {
                              final confirm = await showDialog<bool>(
                                context: ctx,
                                builder: (_) => AlertDialog(
                                  title: const Text(
                                    'Desativar Centro de Custo?',
                                  ),
                                  content: Text(
                                    'Deseja realmente desativar o centro de custo "$name"?',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, false),
                                      child: const Text('Cancelar'),
                                    ),
                                    FilledButton(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: Colors.red,
                                      ),
                                      onPressed: () => Navigator.pop(ctx, true),
                                      child: const Text('Desativar'),
                                    ),
                                  ],
                                ),
                              );
                              if (confirm == true) {
                                final token = ref
                                    .read(authProvider)
                                    .accessToken;
                                if (token != null) {
                                  await deactivatePartnerCostCenter(
                                    token: token,
                                    costCenterId: cc['id'] as String,
                                  );
                                  ref.invalidate(partnerCostCentersProvider);
                                  setModalState(() {});
                                }
                              }
                            },
                          ),
                        );
                      },
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text('Fechar'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showFinancialAccountsDialog() async {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final accounts =
              ref.watch(partnerFinancialAccountsProvider).asData?.value ?? [];
          return AlertDialog(
            title: Row(
              children: [
                const Icon(
                  Icons.account_balance_outlined,
                  color: AppTheme.primary,
                ),
                const SizedBox(width: 8),
                const Expanded(child: Text('Contas financeiras')),
                IconButton(
                  tooltip: 'Nova conta',
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: () async {
                    await _showNewFinancialAccountDialog();
                    setDialogState(() {});
                  },
                ),
              ],
            ),
            content: SizedBox(
              width: 520,
              child: accounts.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text(
                        'Nenhuma conta cadastrada. Crie Caixa, Banco ou PIX para direcionar entradas e saídas.',
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: accounts.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, index) {
                        final account = accounts[index];
                        final name = account['name'] as String? ?? 'Conta';
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(
                            Icons.account_balance_wallet_outlined,
                          ),
                          title: Text(name),
                          subtitle: Text(
                            '${_accountTypeLabel(account['account_type'] as String?)} · saldo inicial ${_money((account['opening_balance'] as num? ?? 0).toDouble())}',
                          ),
                          trailing: IconButton(
                            tooltip: 'Desativar conta',
                            icon: const Icon(
                              Icons.delete_outline,
                              color: Colors.red,
                            ),
                            onPressed: () async {
                              final token = ref.read(authProvider).accessToken;
                              if (token == null) return;
                              await deactivatePartnerFinancialAccount(
                                token: token,
                                accountId: account['id'] as String,
                              );
                              ref.invalidate(partnerFinancialAccountsProvider);
                              setDialogState(() {});
                            },
                          ),
                        );
                      },
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text('Fechar'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showNewFinancialAccountDialog() async {
    final nameCtrl = TextEditingController();
    final openingCtrl = TextEditingController(text: '0');
    var accountType = 'bank';
    var saving = false;
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Nova conta financeira'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  maxLength: 120,
                  decoration: const InputDecoration(
                    labelText: 'Nome da conta *',
                    hintText: 'Ex.: Caixa da unidade, Banco principal, PIX',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: accountType,
                  decoration: const InputDecoration(
                    labelText: 'Tipo de conta',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'cash',
                      child: Text('Caixa físico'),
                    ),
                    DropdownMenuItem(
                      value: 'bank',
                      child: Text('Conta bancária'),
                    ),
                    DropdownMenuItem(value: 'pix', child: Text('Carteira PIX')),
                    DropdownMenuItem(
                      value: 'card',
                      child: Text('Recebíveis de cartão'),
                    ),
                    DropdownMenuItem(
                      value: 'other',
                      child: Text('Outra conta'),
                    ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => accountType = value ?? 'bank'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: openingCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Saldo inicial',
                    prefixText: 'R\$ ',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogCtx),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final name = nameCtrl.text.trim();
                      final opening = double.tryParse(
                        openingCtrl.text.replaceAll(',', '.'),
                      );
                      if (name.length < 2 || opening == null) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Informe nome e saldo inicial válidos.',
                            ),
                          ),
                        );
                        return;
                      }
                      final token = ref.read(authProvider).accessToken;
                      if (token == null) return;
                      setDialogState(() => saving = true);
                      try {
                        await createPartnerFinancialAccount(
                          token: token,
                          name: name,
                          accountType: accountType,
                          openingBalance: opening,
                        );
                        ref.invalidate(partnerFinancialAccountsProvider);
                        if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                      } catch (error) {
                        setDialogState(() => saving = false);
                        if (!ctx.mounted) return;
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Não foi possível criar a conta: $error',
                            ),
                          ),
                        );
                      }
                    },
              child: saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Criar conta'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showNewCostCenterDialog() async {
    final nameCtrl = TextEditingController();
    final codeCtrl = TextEditingController();
    String type = 'both';
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Novo Centro de Custo'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nome do Centro de Custo *',
                  hintText: 'Ex: Operacional, Administrativo, TI',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: codeCtrl,
                decoration: const InputDecoration(
                  labelText: 'Código identificador (opcional)',
                  hintText: 'Ex: CC-01, ADM, OPR',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                decoration: const InputDecoration(
                  labelText: 'Tipo de Lançamento *',
                  border: OutlineInputBorder(),
                ),
                initialValue: type,
                items: const [
                  DropdownMenuItem(
                    value: 'both',
                    child: Text('Receitas e Despesas (Misto)'),
                  ),
                  DropdownMenuItem(
                    value: 'expense',
                    child: Text('Apenas Despesas'),
                  ),
                  DropdownMenuItem(
                    value: 'revenue',
                    child: Text('Apenas Receitas'),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) setDialogState(() => type = val);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.pop(dialogCtx),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      final name = nameCtrl.text.trim();
                      if (name.isEmpty) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(
                            content: Text('Informe o nome do centro de custo.'),
                          ),
                        );
                        return;
                      }

                      setDialogState(() => isSaving = true);
                      try {
                        final token = ref.read(authProvider).accessToken;
                        if (token == null) throw Exception('Sessão expirada');

                        await createPartnerCostCenter(
                          token: token,
                          name: name,
                          code: codeCtrl.text.trim().isNotEmpty
                              ? codeCtrl.text.trim()
                              : null,
                          type: type,
                        );

                        if (!dialogCtx.mounted) return;
                        Navigator.pop(dialogCtx);

                        ref.invalidate(partnerCostCentersProvider);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Centro de custo criado com sucesso!',
                              ),
                              backgroundColor: Colors.green,
                            ),
                          );
                        }
                      } catch (e) {
                        setDialogState(() => isSaving = false);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Erro ao criar centro de custo: $e',
                              ),
                            ),
                          );
                        }
                      }
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Criar Centro de Custo'),
            ),
          ],
        ),
      ),
    );
  }

  String _money(double value) => 'R\$ ${value.toStringAsFixed(2)}';

  String _paymentText(String p) => switch (p) {
    'paid' => 'Pago',
    'pending' => 'Pendente',
    'refunded' => 'Estornado',
    'refunded_pending' => 'Estorno pendente',
    'failed' => 'Falhou',
    'pix' => 'PIX',
    'cash' => 'Dinheiro',
    'credit_card' => 'Cartão de Crédito',
    'debit_card' => 'Cartão de Débito',
    'bank_transfer' => 'Transferência',
    _ => p,
  };

  String _accountTypeLabel(String? type) => switch (type) {
    'cash' => 'Caixa físico',
    'bank' => 'Conta bancária',
    'pix' => 'Carteira PIX',
    'card' => 'Recebíveis de cartão',
    _ => 'Outra conta',
  };
}

class _FinancialReservationRow extends StatelessWidget {
  const _FinancialReservationRow({required this.item});

  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final paymentStatus = item['payment_status'] as String? ?? 'pending';
    final status = item['status'] as String? ?? 'pending';
    final isPaid = paymentStatus == 'paid';
    final isPartial =
        paymentStatus == 'partial' || paymentStatus == 'reservation_fee_paid';
    final isCancelled = status == 'cancelled';
    final color = isPaid
        ? Colors.green
        : isPartial
        ? Colors.orange
        : isCancelled
        ? Colors.red
        : Colors.blue;
    final amount = (item['amount'] as num? ?? 0).toDouble();
    final received = (item['received_amount'] as num? ?? 0).toDouble();
    final createdAt = DateTime.tryParse(
      item['created_at'] as String? ?? '',
    )?.toLocal();
    final dateLabel = createdAt == null
        ? 'Data não informada'
        : '${createdAt.day.toString().padLeft(2, '0')}/${createdAt.month.toString().padLeft(2, '0')} ${createdAt.hour.toString().padLeft(2, '0')}:${createdAt.minute.toString().padLeft(2, '0')}';

    final isTourism = item['service_type'] == 'tourism_company';
    return Card(
      elevation: 0.5,
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.12),
          foregroundColor: color,
          child: Icon(
            isPaid ? Icons.check_circle : Icons.receipt_long_outlined,
          ),
        ),
        title: Text(
          item['reference'] as String? ?? 'Reserva',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${item['service_name'] ?? 'Serviço'} · ${item['unit_name'] ?? 'Unidade'}\n$dateLabel · ${_paymentLabel(paymentStatus)}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              'R\$ ${amount.toStringAsFixed(2)}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(
              'Recebido R\$ ${received.toStringAsFixed(2)}',
              style: TextStyle(fontSize: 11, color: color),
            ),
          ],
        ),
        children: [
          if (isTourism)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Wrap(
                spacing: 18,
                runSpacing: 8,
                children: [
                  _detail('Passeio', item['offer_name']),
                  _detail(
                    'Repasse',
                    _moneyValue(item['provider_payout_amount']),
                  ),
                  _detail(
                    'Receita da agência',
                    _moneyValue(item['agency_revenue']),
                  ),
                  _detail(
                    'Taxa do app',
                    _moneyValue(item['platform_fee_amount']),
                  ),
                  _detail(
                    'Afiliado',
                    _moneyValue(item['affiliate_commission_amount']),
                  ),
                  _detail(
                    'Operador',
                    _moneyValue(item['operator_commission_amount']),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static Widget _detail(String label, dynamic value) => SizedBox(
    width: 155,
    child: Text(
      '$label: ${value ?? '—'}',
      style: const TextStyle(fontSize: 12),
    ),
  );

  static String _moneyValue(dynamic value) =>
      'R\$ ${(value as num? ?? 0).toDouble().toStringAsFixed(2)}';

  String _paymentLabel(String status) => switch (status) {
    'paid' => 'Pago',
    'partial' => 'Pagamento parcial',
    'reservation_fee_paid' => 'Taxa de reserva paga',
    'refunded' => 'Estornado',
    'refunded_pending' => 'Estorno pendente',
    _ => 'Aguardando pagamento',
  };
}
