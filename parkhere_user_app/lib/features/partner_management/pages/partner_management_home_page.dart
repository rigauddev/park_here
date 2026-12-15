import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/i18n/app_localizations.dart';
import '../models/partner_profile_model.dart';
import '../providers/partner_profile_provider.dart';
import 'partner_financial_page.dart';
import 'partner_parking_map_page.dart';
import 'partner_reservations_page.dart';
import 'partner_users_page.dart';
import 'parking_management_page.dart';
import 'parking_dashboard_page.dart';
import 'guide_affiliations_page.dart';
import 'guide_dashboard_page.dart';
import 'guide_requests_page.dart';
import 'partner_affiliates_page.dart';
import 'guide_services_page.dart';
import 'partner_cash_report_page.dart';
import 'partner_feature_access_page.dart';
import 'service_unit_settings_page.dart';
import 'parking_convenience_page.dart';
import 'convenience_pos_page.dart';
import '../../rental/pages/rental_management_page.dart';
import '../../rental/pages/rental_operations_page.dart';
import '../../rental/pages/rental_reservations_page.dart';
import '../../sports/pages/sports_field_operations_page.dart';
import '../../sports/pages/sports_field_service_management_page.dart';
import '../../sports/pages/sports_partner_reservations_page.dart';
import '../../tourism/pages/tourism_operations_page.dart';
import '../../tourism/pages/tourism_services_page.dart';
import '../../tourism/pages/tourism_reservations_management_page.dart';
import '../../tourism/pages/tourism_offers_management_page.dart';
import '../../car_wash/car_wash_services_page.dart';

enum PartnerServiceHubMode { management, operations, reservations }

class PartnerManagementHomePage extends ConsumerWidget {
  final PartnerServiceHubMode mode;

  const PartnerManagementHomePage({
    super.key,
    this.mode = PartnerServiceHubMode.management,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(partnerProfileProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(switch (mode) {
          PartnerServiceHubMode.management => 'Minha empresa',
          PartnerServiceHubMode.operations => 'Operação por serviço',
          PartnerServiceHubMode.reservations => 'Reservas por serviço',
        }),
        actions: [
          IconButton(
            tooltip: 'Atualizar',
            onPressed: () => ref.invalidate(partnerProfileProvider),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: profile.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('Erro: $error')),
        data: (partner) => _PartnerManagementBody(partner: partner, mode: mode),
      ),
    );
  }
}

class _PartnerManagementBody extends StatelessWidget {
  final PartnerProfileModel partner;
  final PartnerServiceHubMode mode;

  const _PartnerManagementBody({required this.partner, required this.mode});

  @override
  Widget build(BuildContext context) {
    final actions = mode == PartnerServiceHubMode.management
        ? _actionsFor(context, partner)
        : const <_ManagementAction>[];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        _PartnerHeader(partner: partner),
        const SizedBox(height: 16),
        Text(switch (mode) {
          PartnerServiceHubMode.management => 'Gestão de serviços',
          PartnerServiceHubMode.operations => 'Operação por serviço',
          PartnerServiceHubMode.reservations => 'Reservas por serviço',
        }, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(switch (mode) {
          PartnerServiceHubMode.management =>
            'Escolha uma unidade para configurar o serviço, os itens oferecidos, as reservas e a operação.',
          PartnerServiceHubMode.operations =>
            'Escolha a unidade que será operada. A tela aberta respeita o tipo do serviço.',
          PartnerServiceHubMode.reservations =>
            'Escolha a unidade para consultar e atender somente as reservas daquele serviço.',
        }, style: TextStyle(color: AppTheme.textMuted)),
        const SizedBox(height: 8),
        if (partner.serviceUnits.isEmpty)
          const Card(
            child: ListTile(
              leading: Icon(Icons.business_outlined),
              title: Text('Nenhum serviço cadastrado'),
              subtitle: Text(
                'Conclua o cadastro do primeiro serviço para liberar a gestão.',
              ),
            ),
          )
        else
          ...partner.serviceUnits.map(
            (unit) => Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(_unitIcon(unit.serviceType)),
                      title: Text(unit.name),
                      subtitle: Text(
                        '${unit.serviceLabel} · ${unit.unitKind == 'matrix' ? 'Matriz' : 'Filial'}${unit.isActive ? '' : ' · Inativa'}',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _openUnit(context, partner, unit, mode),
                    ),
                    if (mode == PartnerServiceHubMode.management)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => _openUnit(
                                context,
                                partner,
                                unit,
                                PartnerServiceHubMode.management,
                              ),
                              icon: const Icon(Icons.tune_outlined),
                              label: const Text('Gestão do serviço'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => _open(
                                context,
                                ServiceUnitSettingsPage(
                                  serviceType: unit.serviceType,
                                  unitId: unit.id,
                                  unitName: unit.name,
                                ),
                              ),
                              icon: const Icon(Icons.settings_outlined),
                              label: const Text('Configuração da unidade'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => _openUnit(
                                context,
                                partner,
                                unit,
                                PartnerServiceHubMode.reservations,
                              ),
                              icon: const Icon(Icons.calendar_month_outlined),
                              label: const Text('Reservas'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => _openUnit(
                                context,
                                partner,
                                unit,
                                PartnerServiceHubMode.operations,
                              ),
                              icon: const Icon(Icons.play_circle_outline),
                              label: const Text('Operação'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        if (actions.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text(
            'Funcionalidades da conta',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 10),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: actions.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: MediaQuery.sizeOf(context).width >= 760 ? 3 : 1,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              mainAxisExtent: 142,
            ),
            itemBuilder: (context, index) =>
                _ManagementActionCard(action: actions[index], partner: partner),
          ),
        ],
        const SizedBox(height: 18),
        _ScopeNotice(serviceTypeLabel: partner.serviceTypeLabel),
      ],
    );
  }

  IconData _unitIcon(String serviceType) => switch (serviceType) {
    'vehicle_rental' => Icons.directions_car_filled_outlined,
    'sports_field' => Icons.sports_soccer_outlined,
    'tourism_company' || 'tourism' => Icons.tour_outlined,
    'car_wash' => Icons.local_car_wash_outlined,
    'tour_guide' => Icons.map_outlined,
    _ => Icons.local_parking_outlined,
  };

  void _openUnit(
    BuildContext context,
    PartnerProfileModel partner,
    PartnerServiceUnit unit,
    PartnerServiceHubMode mode,
  ) {
    final isOperator = partner.role == 'operator';
    switch (unit.serviceType) {
      case 'vehicle_rental':
        _open(context, switch (mode) {
          PartnerServiceHubMode.management =>
            isOperator
                ? RentalOperationsPage(companyId: unit.id)
                : RentalManagementPage(
                    managementMode: true,
                    companyId: unit.id,
                  ),
          PartnerServiceHubMode.operations => RentalOperationsPage(
            companyId: unit.id,
          ),
          PartnerServiceHubMode.reservations => RentalReservationsPage(
            companyId: unit.id,
          ),
        });
      case 'tourism_company':
      case 'tourism':
        _open(context, switch (mode) {
          PartnerServiceHubMode.management =>
            isOperator
                ? TourismReservationsManagementPage(initialUnitId: unit.id)
                : TourismOffersManagementPage(initialUnitId: unit.id),
          PartnerServiceHubMode.operations => TourismOperationsPage(
            unitId: unit.id,
          ),
          PartnerServiceHubMode.reservations =>
            TourismReservationsManagementPage(initialUnitId: unit.id),
        });
      case 'sports_field':
        _open(context, switch (mode) {
          PartnerServiceHubMode.management =>
            isOperator
                ? SportsPartnerReservationsPage(
                    unitId: unit.id,
                    unitName: unit.name,
                  )
                : SportsFieldServiceManagementPage(
                    unitId: unit.id,
                    unitName: unit.name,
                  ),
          PartnerServiceHubMode.operations => SportsFieldOperationsPage(
            unitId: unit.id,
            unitName: unit.name,
          ),
          PartnerServiceHubMode.reservations => SportsPartnerReservationsPage(
            unitId: unit.id,
            unitName: unit.name,
          ),
        });
      case 'car_wash':
        _open(context, const CarWashServicesPage(managementMode: true));
      case 'parking':
      default:
        _open(context, switch (mode) {
          PartnerServiceHubMode.management => const ParkingManagementPage(),
          PartnerServiceHubMode.operations => const PartnerParkingMapPage(),
          PartnerServiceHubMode.reservations => const PartnerReservationsPage(),
        });
    }
  }

  List<_ManagementAction> _actionsFor(
    BuildContext context,
    PartnerProfileModel partner,
  ) {
    switch (partner.serviceType) {
      case 'parking':
        if (partner.role == 'operator') {
          return [
            _ManagementAction(
              icon: Icons.map_outlined,
              title: 'Serviços',
              description: 'Vagas livres, pre-reservadas e ocupadas.',
              onTap: () => _open(context, const PartnerParkingMapPage()),
              featureKey: 'parking_operations',
            ),
            _ManagementAction(
              icon: Icons.confirmation_number_outlined,
              title: 'Reservas recebidas',
              description: 'Acompanhar reservas, pagamentos e entrada.',
              onTap: () => _open(context, const PartnerReservationsPage()),
              featureKey: 'parking_operations',
            ),
            _ManagementAction(
              icon: Icons.point_of_sale_outlined,
              title: 'Caixa e movimentações',
              description: 'Entradas, saídas e fechamento operacional.',
              onTap: () => _open(context, const PartnerCashReportPage()),
              featureKey: 'cash_management_basic',
            ),
          ];
        }

        return [
          _ManagementAction(
            icon: Icons.dashboard_outlined,
            title: 'Dashboard',
            description: 'Reservas, recebimentos e ticket médio.',
            onTap: () => _open(context, const ParkingDashboardPage()),
            featureKey: 'dashboard',
          ),
          _ManagementAction(
            icon: Icons.local_parking,
            title: 'Gestão de serviços',
            description:
                'Serviços oferecidos, unidades, tarifas e disponibilidade.',
            onTap: () => _open(context, const ParkingManagementPage()),
            featureKey: 'parking_management',
          ),
          _ManagementAction(
            icon: Icons.shopping_bag_outlined,
            title: 'Conveniências',
            description: 'Produtos e serviços extras de cada unidade.',
            onTap: () => _open(context, const ParkingManagementPage()),
            featureKey: 'convenience_management',
          ),
          _ManagementAction(
            icon: Icons.map_outlined,
            title: 'Serviços',
            description:
                'Painel visual das vagas livres, pre-reservadas e ocupadas.',
            onTap: () => _open(context, const PartnerParkingMapPage()),
            featureKey: 'parking_operations',
          ),
          _ManagementAction(
            icon: Icons.point_of_sale_outlined,
            title: 'Caixa e movimentações',
            description:
                'Entradas, saídas, recebimentos e fechamento do turno.',
            onTap: () => _open(context, const PartnerCashReportPage()),
            featureKey: 'cash_management_basic',
          ),
          _ManagementAction(
            icon: Icons.account_balance_wallet_outlined,
            title: 'Conta de repasse',
            description: _paymentDescription(partner),
            onTap: () => _showPending(context),
          ),
          _ManagementAction(
            icon: Icons.group_outlined,
            title: 'Usuarios',
            description:
                'Use ${partner.operatorCount} de ${partner.operatorLimit} operadores permitidos pelos serviços ativos.',
            onTap: () => _open(context, const PartnerUsersPage()),
            featureKey: 'team_management',
          ),
          _ManagementAction(
            icon: Icons.handshake_outlined,
            title: 'Solicitações de guias',
            description: 'Aprove afiliações e defina a comissão por indicação.',
            onTap: () => _open(context, const PartnerAffiliatesPage()),
            featureKey: 'guide_affiliations',
          ),
          _ManagementAction(
            icon: Icons.percent_outlined,
            title: context.strings.isEnglish
                ? 'Affiliations and commissions'
                : 'Afiliação e comissões',
            description: context.strings.isEnglish
                ? 'Choose whether each location accepts affiliates and set plan offers.'
                : 'Escolha se cada unidade aceita afiliados e configure a oferta por modalidade.',
            onTap: () =>
                _open(context, const TourismServicesPage(managementMode: true)),
            featureKey: 'guide_affiliations',
          ),
          _ManagementAction(
            icon: Icons.account_balance_outlined,
            title: 'Financeiro Pro',
            description: _financialDescription(context, partner),
            onTap: () => _open(context, const PartnerFinancialPage()),
            featureKey: 'financial_management',
          ),
        ];
      case 'car_wash':
        return [
          _ManagementAction(
            icon: Icons.local_car_wash,
            title: 'Servicos de lavagem',
            description: 'Tipos de lavagem, precos e tempo de execucao.',
            onTap: () =>
                _open(context, const CarWashServicesPage(managementMode: true)),
          ),
          _ManagementAction(
            icon: Icons.event_available_outlined,
            title: 'Agenda',
            description: 'Horarios, fila operacional e confirmacao do servico.',
            onTap: () => _showPending(context),
          ),
          _ManagementAction(
            icon: Icons.receipt_long_outlined,
            title: 'Financeiro',
            description: 'Relatorios e repasses entram no modulo pago.',
            onTap: () => _showPending(context),
          ),
        ];
      case 'hotel':
      case 'restaurant':
        return [
          _ManagementAction(
            icon: Icons.campaign_outlined,
            title: 'Banners',
            description: 'Propagandas e ofertas exibidas no app.',
            onTap: () => _showPending(context),
          ),
          _ManagementAction(
            icon: Icons.storefront_outlined,
            title: 'Pagina do servico',
            description: 'Dados comerciais, redes sociais e contratacao.',
            onTap: () => _showPending(context),
          ),
          _ManagementAction(
            icon: Icons.receipt_long_outlined,
            title: 'Financeiro',
            description: 'Modulo adicional para campanhas e vendas.',
            onTap: () => _showPending(context),
          ),
        ];
      case 'tour_guide':
        return [
          _ManagementAction(
            icon: Icons.dashboard_outlined,
            title: 'Dashboard',
            description: 'Serviços, afiliações e indicações do guia.',
            onTap: () => _open(context, const GuideDashboardPage()),
            featureKey: 'dashboard',
          ),
          _ManagementAction(
            icon: Icons.local_parking_outlined,
            title: 'Estacionamentos',
            description: 'Solicite afiliação e acompanhe as comissões.',
            onTap: () => _open(context, const GuideAffiliationsPage()),
            featureKey: 'guide_affiliations',
          ),
          _ManagementAction(
            icon: Icons.tour_outlined,
            title: 'Serviços turísticos',
            description: 'Roteiros, idiomas, agenda, capacidade e valores.',
            onTap: () => _open(context, const GuideServicesPage()),
            featureKey: 'services_management',
          ),
        ];
      case 'tourism_company':
        final tourismUnit = partner.serviceUnits
            .where(
              (unit) =>
                  unit.serviceType == 'tourism_company' ||
                  unit.serviceType == 'tourism',
            )
            .firstOrNull;
        return [
          _ManagementAction(
            icon: Icons.tour_outlined,
            title: 'Gestão do serviço',
            description: 'Passeios, calendário, capacidade e valores.',
            onTap: () => _open(
              context,
              TourismServicesPage(
                managementMode: true,
                initialUnitId: tourismUnit?.id,
              ),
            ),
            featureKey: 'services_management',
          ),
          _ManagementAction(
            icon: Icons.assignment_outlined,
            title: 'Reservas de passeios',
            description: 'Solicitações recebidas e confirmações pelo WhatsApp.',
            onTap: () => _open(
              context,
              TourismReservationsManagementPage(initialUnitId: tourismUnit?.id),
            ),
            featureKey: 'parking_operations',
          ),
          _ManagementAction(
            icon: Icons.dashboard_outlined,
            title: 'Dashboard',
            description: 'Reservas, receita e desempenho dos passeios.',
            onTap: () => _open(context, const ParkingDashboardPage()),
            featureKey: 'dashboard',
          ),
          _ManagementAction(
            icon: Icons.group_outlined,
            title: 'Usuários',
            description: 'Operadores autorizados para o serviço.',
            onTap: () => _open(context, const PartnerUsersPage()),
            featureKey: 'team_management',
          ),
          _ManagementAction(
            icon: Icons.handshake_outlined,
            title: 'Afiliados e guias',
            description: 'Aprove indicações e configure as comissões.',
            onTap: () => _open(context, const PartnerAffiliatesPage()),
            featureKey: 'guide_affiliations',
          ),
        ];
      case 'sports_field':
        final sportsUnit = partner.serviceUnits
            .where((unit) => unit.serviceType == 'sports_field')
            .firstOrNull;
        if (sportsUnit == null) {
          return [
            _ManagementAction(
              icon: Icons.sports_soccer_outlined,
              title: 'Gestão do serviço',
              description: 'Cadastre a unidade esportiva para começar.',
              onTap: () => _showPending(context),
              featureKey: 'parking_management',
            ),
          ];
        }
        if (partner.role == 'operator') {
          return [
            _ManagementAction(
              icon: Icons.sports_soccer_outlined,
              title: 'Operação do serviço',
              description: 'Agenda, reservas e confirmação de chegada.',
              onTap: () => _open(
                context,
                SportsFieldOperationsPage(
                  unitId: sportsUnit.id,
                  unitName: sportsUnit.name,
                ),
              ),
              featureKey: 'parking_operations',
            ),
            _ManagementAction(
              icon: Icons.shopping_bag_outlined,
              title: 'Conveniência',
              description: 'Ponto de venda e comandas da unidade.',
              onTap: () => _open(
                context,
                ConveniencePosPage(
                  parkingId: sportsUnit.id,
                  parkingName: sportsUnit.name,
                  serviceType: 'sports_field',
                ),
              ),
              featureKey: 'convenience_management',
            ),
            _ManagementAction(
              icon: Icons.point_of_sale_outlined,
              title: 'Caixa e movimentações',
              description: 'Abrir e fechar o caixa do turno.',
              onTap: () => _open(context, const PartnerCashReportPage()),
              featureKey: 'cash_management_basic',
            ),
          ];
        }
        return [
          _ManagementAction(
            icon: Icons.dashboard_outlined,
            title: 'Dashboard',
            description: 'Reservas, ocupação, receita e desempenho.',
            onTap: () => _open(context, const ParkingDashboardPage()),
            featureKey: 'dashboard',
          ),
          _ManagementAction(
            icon: Icons.sports_soccer_outlined,
            title: 'Gestão do serviço',
            description: 'Campos, quadras, preços e disponibilidade.',
            onTap: () => _open(
              context,
              SportsFieldServiceManagementPage(
                unitId: sportsUnit.id,
                unitName: sportsUnit.name,
              ),
            ),
            featureKey: 'parking_management',
          ),
          _ManagementAction(
            icon: Icons.calendar_month_outlined,
            title: 'Reservas',
            description: 'Calendário, reservas e confirmações de chegada.',
            onTap: () => _open(
              context,
              SportsPartnerReservationsPage(
                unitId: sportsUnit.id,
                unitName: sportsUnit.name,
              ),
            ),
            featureKey: 'parking_operations',
          ),
          _ManagementAction(
            icon: Icons.local_offer_outlined,
            title: 'Serviços oferecidos',
            description: 'Modalidades, preços e ofertas do complexo.',
            onTap: () => _open(
              context,
              SportsFieldOperationsPage(
                unitId: sportsUnit.id,
                unitName: sportsUnit.name,
              ),
            ),
            featureKey: 'services_management',
          ),
          _ManagementAction(
            icon: Icons.shopping_bag_outlined,
            title: 'Conveniência',
            description: 'Catálogo, menu online e ponto de venda da unidade.',
            onTap: () => _open(
              context,
              ParkingConveniencePage(
                parkingId: sportsUnit.id,
                parkingName: sportsUnit.name,
                serviceType: 'sports_field',
              ),
            ),
            featureKey: 'convenience_management',
          ),
          _ManagementAction(
            icon: Icons.point_of_sale_outlined,
            title: 'Caixa e movimentações',
            description: 'Entradas, saídas e fechamento operacional.',
            onTap: () => _open(context, const PartnerCashReportPage()),
            featureKey: 'cash_management_basic',
          ),
          _ManagementAction(
            icon: Icons.group_outlined,
            title: 'Usuários',
            description: 'Operadores autorizados para o complexo esportivo.',
            onTap: () => _open(context, const PartnerUsersPage()),
            featureKey: 'team_management',
          ),
          _ManagementAction(
            icon: Icons.account_balance_wallet_outlined,
            title: 'Conta de repasse',
            description: _paymentDescription(partner),
            onTap: () => _showPending(context),
          ),
          _ManagementAction(
            icon: Icons.handshake_outlined,
            title: 'Afiliações e indicações',
            description: 'Aceite guias e defina a taxa por reserva indicada.',
            onTap: () => _open(context, const GuideRequestsPage()),
            featureKey: 'guide_affiliations',
          ),
          _ManagementAction(
            icon: Icons.account_balance_outlined,
            title: 'Financeiro Pro',
            description: _financialDescription(context, partner),
            onTap: () => _open(context, const PartnerFinancialPage()),
            featureKey: 'financial_management',
          ),
        ];
      case 'vehicle_rental':
        if (partner.role == 'operator') {
          final rentalUnit = partner.serviceUnits
              .where((unit) => unit.serviceType == 'vehicle_rental')
              .firstOrNull;
          return [
            _ManagementAction(
              icon: Icons.directions_car_filled_outlined,
              title: 'Operação da frota',
              description: 'Disponibilidade, veículos e vistoria operacional.',
              onTap: () => _open(context, const RentalOperationsPage()),
              featureKey: 'rental_management',
            ),
            _ManagementAction(
              icon: Icons.assignment_outlined,
              title: 'Reservas de locação',
              description: 'Criar, acompanhar e finalizar reservas.',
              onTap: () => _open(context, const RentalReservationsPage()),
              featureKey: 'rental_management',
            ),
            if (rentalUnit != null)
              _ManagementAction(
                icon: Icons.shopping_bag_outlined,
                title: 'Conveniência',
                description: 'Ponto de venda e comandas da locadora.',
                onTap: () => _open(
                  context,
                  ConveniencePosPage(
                    parkingId: rentalUnit.id,
                    parkingName: rentalUnit.name,
                    serviceType: 'vehicle_rental',
                  ),
                ),
                featureKey: 'convenience_management',
              ),
            _ManagementAction(
              icon: Icons.point_of_sale_outlined,
              title: 'Caixa e movimentações',
              description: 'Abrir e fechar o caixa do turno.',
              onTap: () => _open(context, const PartnerCashReportPage()),
              featureKey: 'cash_management_basic',
            ),
          ];
        }
        return [
          _ManagementAction(
            icon: Icons.dashboard_outlined,
            title: 'Dashboard',
            description: 'Reservas, recebimentos e desempenho da locadora.',
            onTap: () => _open(context, const ParkingDashboardPage()),
            featureKey: 'dashboard',
          ),
          _ManagementAction(
            icon: Icons.directions_car_filled,
            title: 'Gestão do serviço',
            description: 'Frota, grupos, planos e disponibilidade da locadora.',
            onTap: () => _open(
              context,
              const RentalManagementPage(managementMode: true),
            ),
            featureKey: 'rental_management',
          ),
          _ManagementAction(
            icon: Icons.assignment_outlined,
            title: 'Reservas e operação',
            description:
                'Liberar veículos, confirmar, cancelar e acompanhar reservas.',
            onTap: () => _open(context, const RentalReservationsPage()),
            featureKey: 'rental_management',
          ),
          if (partner.serviceUnits
              .where((unit) => unit.serviceType == 'vehicle_rental')
              .isNotEmpty)
            _ManagementAction(
              icon: Icons.shopping_bag_outlined,
              title: 'Conveniência',
              description:
                  'Catálogo, menu online e ponto de venda da locadora.',
              onTap: () {
                final unit = partner.serviceUnits.firstWhere(
                  (item) => item.serviceType == 'vehicle_rental',
                );
                _open(
                  context,
                  ParkingConveniencePage(
                    parkingId: unit.id,
                    parkingName: unit.name,
                    serviceType: 'vehicle_rental',
                  ),
                );
              },
              featureKey: 'convenience_management',
            ),
          _ManagementAction(
            icon: Icons.point_of_sale_outlined,
            title: 'Caixa e movimentações',
            description: 'Entradas, saídas e fechamento operacional.',
            onTap: () => _open(context, const PartnerCashReportPage()),
            featureKey: 'cash_management_basic',
          ),
          _ManagementAction(
            icon: Icons.group_outlined,
            title: 'Usuários',
            description: 'Operadores autorizados para os serviços desta conta.',
            onTap: () => _open(context, const PartnerUsersPage()),
            featureKey: 'team_management',
          ),
          _ManagementAction(
            icon: Icons.account_balance_wallet_outlined,
            title: 'Conta de repasse',
            description: _paymentDescription(partner),
            onTap: () => _showPending(context),
          ),
          _ManagementAction(
            icon: Icons.handshake_outlined,
            title: 'Afiliações',
            description: 'Guias e indicações vinculadas aos serviços.',
            onTap: () => _open(context, const GuideRequestsPage()),
            featureKey: 'guide_affiliations',
          ),
          _ManagementAction(
            icon: Icons.account_balance_outlined,
            title: 'Financeiro Pro',
            description: _financialDescription(context, partner),
            onTap: () => _open(context, const PartnerFinancialPage()),
            featureKey: 'financial_management',
          ),
        ];
      default:
        return [
          _ManagementAction(
            icon: Icons.assignment_late_outlined,
            title: 'Cadastro pendente',
            description: 'Complete o perfil da empresa para liberar a gestao.',
            onTap: () => _showPending(context),
          ),
        ];
    }
  }

  String _paymentDescription(PartnerProfileModel partner) {
    final account = partner.paymentAccount;
    if (account == null) return 'Cadastre a conta Mercado Pago do parceiro.';
    return '${account.provider}: ${account.status}';
  }

  String _financialDescription(
    BuildContext context,
    PartnerProfileModel partner,
  ) {
    final feature = partner.featureDetails('financial_management');
    if (partner.hasFeature('financial_management')) {
      return context.strings.isEnglish
          ? 'Pro access enabled: period reports, receipts and platform fees.'
          : 'Acesso Pro liberado: relatórios por período, recebimentos e taxas administrativas.';
    }
    if (feature?['is_paid'] == true) {
      final price = (feature?['price'] as num? ?? 0).toDouble();
      final period = feature?['billing_period'] == 'annual'
          ? (context.strings.isEnglish ? 'year' : 'ano')
          : (context.strings.isEnglish ? 'month' : 'mês');
      return context.strings.isEnglish
          ? 'Optional add-on: R\$ ${price.toStringAsFixed(2)} / $period. Contact ParkHere to enable.'
          : 'Complemento opcional: R\$ ${price.toStringAsFixed(2)} / $period. Solicite a ativação à ParkHere.';
    }
    return context.strings.isEnglish
        ? 'Basic cash and operating dashboard are included. Pro reports require activation.'
        : 'Caixa e dashboard operacional básico incluídos. Relatórios Pro dependem de ativação.';
  }

  void _open(BuildContext context, Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  void _showPending(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Modulo planejado no roadmap.')),
    );
  }
}

class _PartnerHeader extends StatelessWidget {
  final PartnerProfileModel partner;

  const _PartnerHeader({required this.partner});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFD9E8F0)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: AppTheme.softCyan,
            foregroundColor: AppTheme.primary,
            child: const Icon(Icons.business_center_outlined),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  partner.companyName ?? 'Empresa parceira',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  '${partner.serviceTypeLabel} | ${partner.approvalStatusLabel}',
                  style: const TextStyle(color: AppTheme.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ManagementActionCard extends StatelessWidget {
  final _ManagementAction action;
  final PartnerProfileModel partner;

  const _ManagementActionCard({required this.action, required this.partner});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        onTap: () {
          final featureKey = action.featureKey;
          if (featureKey != null && !partner.hasFeature(featureKey)) {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => PartnerFeatureAccessPage(
                  partner: partner,
                  featureKey: featureKey,
                ),
              ),
            );
            return;
          }
          action.onTap();
        },
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(action.icon, color: AppTheme.secondary, size: 28),
                  const Spacer(),
                  if (action.featureKey != null &&
                      !partner.hasFeature(action.featureKey!))
                    const Icon(
                      Icons.lock_outline,
                      size: 20,
                      color: AppTheme.textMuted,
                    ),
                ],
              ),
              const Spacer(),
              Text(
                action.title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                action.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppTheme.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScopeNotice extends StatelessWidget {
  final String serviceTypeLabel;

  const _ScopeNotice({required this.serviceTypeLabel});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.softCyan,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        'Painel ativo: $serviceTypeLabel. O parceiro administra apenas a propria empresa. Taxas globais, aprovacao, vistoria e relatorios gerais ficam na gestao do admin do sistema.',
        style: const TextStyle(
          color: AppTheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _ManagementAction {
  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;
  final String? featureKey;

  const _ManagementAction({
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
    this.featureKey,
  });
}
