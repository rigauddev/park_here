import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/account/pages/vehicles_page.dart';
import '../../features/account/pages/wallet_page.dart';
import '../../features/help/pages/help_center_page.dart';
import '../../features/auth/pages/login_page.dart';
import '../../features/auth/pages/profile_page.dart';
import '../../features/parking_search/pages/home_map_page.dart';
import '../../features/parking_search/models/parking_model.dart';
import '../../features/parking_search/providers/parking_provider.dart';
import '../../features/partner_management/pages/partner_financial_page.dart';
import '../../features/partner_management/pages/partner_management_home_page.dart';
import '../../features/rental/pages/rental_companies_page.dart';
import '../../features/rental/pages/rental_management_page.dart';
import '../../features/rental/pages/rental_operations_page.dart';
import '../../features/rental/pages/rental_reservations_page.dart';
import '../../features/partner_management/pages/partner_parking_map_page.dart';
import '../../features/partner_management/pages/partner_users_page.dart';
import '../../features/reservation/pages/reservation_page.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../i18n/app_localizations.dart';
import '../theme/app_theme.dart';
import '../../features/partner_management/pages/parking_dashboard_page.dart';
import '../../features/partner_management/pages/guide_affiliations_page.dart';
import '../../features/partner_management/pages/guide_dashboard_page.dart';
import '../../features/partner_management/pages/affiliate_indications_page.dart';
import '../../features/partner_management/pages/guide_services_page.dart';
import '../../features/partner_management/pages/admin_management_page.dart';
import '../../features/partner_management/pages/partner_shifts_page.dart';
import '../../features/partner_management/pages/partner_hr_page.dart';
import '../../features/partner_management/providers/partner_operators_provider.dart';
import '../../features/partner_management/pages/convenience_pos_page.dart';
import '../../features/partner_management/pages/parking_convenience_page.dart';
import '../../features/partner_management/pages/convenience_order_queue_page.dart';
import '../../features/partner_management/pages/convenience_waiter_page.dart';
import '../../features/convenience/pages/customer_orders_page.dart';
import '../../features/notifications/pages/notifications_page.dart';
import '../../features/partner_management/providers/partner_parking_provider.dart';
import '../../features/partner_management/providers/partner_profile_provider.dart';
import '../../features/sports/pages/sports_field_operations_page.dart';
import '../../features/tourism/pages/tourism_services_page.dart';
import '../../features/tourism/pages/tourism_operations_page.dart';
import '../../features/tourism/pages/tourism_reservations_management_page.dart';
import '../../features/partner_management/models/partner_profile_model.dart';
import '../../features/partner_management/pages/partner_feature_access_page.dart';
import '../../features/partner_management/widgets/cash_session_dialog.dart';
import '../../features/partner_management/providers/partner_operations_provider.dart';
import '../services/api_service.dart';

enum _MainArea {
  menu,
  map,
  services,
  reservations,
  vehicles,
  wallet,
  management,
  users,
  shifts,
  hr,
  financial,
  dashboard,
  profile,
  help,
  notifications,
  conveniencePos,
  convenienceProducts,
  convenienceQueue,
  convenienceWaiter,
  rentalManagement,
  rentalReservations,
  customerOrders,
  sportsOperations,
  tourismManagement,
  tourismReservations,
  affiliateIndications,
  affiliateMarketplace,
  affiliatePublicPage,
}

class MainNavigation extends ConsumerStatefulWidget {
  const MainNavigation({super.key});

  @override
  ConsumerState<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends ConsumerState<MainNavigation> {
  late _MainArea _selectedArea;
  int _servicesInitialIndex = 0;
  int _adminSection = 0;
  GlobalKey<NavigatorState> _nestedKey = GlobalKey<NavigatorState>();
  bool _menuExpanded = true;
  bool _operatorHasShiftToday = false;
  bool _cashPromptShown = false;

  @override
  void initState() {
    super.initState();
    _selectedArea = _initialArea();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadOperatorShiftAccess();
    });
  }

  Future<void> _loadOperatorShiftAccess() async {
    if (!ref.read(authProvider).isOperator) return;
    try {
      final profile = await ref.read(partnerProfileProvider.future);
      if (!mounted) return;
      if (!profile.requiresShift) {
        setState(() => _operatorHasShiftToday = true);
        return;
      }
      final token = ref.read(authProvider).accessToken;
      Map<String, dynamic> session = const {'open': false};
      if (token != null) {
        try {
          session = await fetchCashSession(token: token);
        } catch (_) {}
      }
      final isCashOpen = session['open'] == true;

      final shifts = await ref
          .read(partnerOperatorsProvider.notifier)
          .fetchShifts();
      final now = DateTime.now();
      final todayStart = DateTime(now.year, now.month, now.day);
      final tomorrowStart = todayStart.add(const Duration(days: 1));

      final hasActiveOrTodayShift = shifts.any((shift) {
        final starts = DateTime.parse(shift['starts_at'] as String).toLocal();
        final ends = DateTime.parse(shift['ends_at'] as String).toLocal();
        return starts.isBefore(tomorrowStart) && ends.isAfter(todayStart);
      });

      // A static unit assignment does not open operational access. The source
      // of truth is an active shift for today (or an already open cash box).
      final canOperate = isCashOpen || hasActiveOrTodayShift;

      if (!mounted) return;
      setState(() {
        _operatorHasShiftToday = canOperate;
        if (!canOperate && !_isOperatorAllowedArea(_selectedArea)) {
          _selectedArea = _MainArea.shifts;
        }
      });
      if (canOperate && !isCashOpen && !_cashPromptShown) {
        _cashPromptShown = true;
        await _promptCashIfNeeded(shifts);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _operatorHasShiftToday = false;
        if (!_isOperatorAllowedArea(_selectedArea)) {
          _selectedArea = _MainArea.shifts;
        }
      });
    }
  }

  Widget _notificationAction() {
    final token = ref.watch(authProvider).accessToken;
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: token == null
          ? Future.value(const <Map<String, dynamic>>[])
          : ApiService()
                .getAuthorized('/notifications?unread_only=true', token)
                .then(
                  (items) => items.whereType<Map<String, dynamic>>().toList(),
                ),
      builder: (context, snapshot) {
        final hasUnread = (snapshot.data?.isNotEmpty ?? false);
        return Stack(
          alignment: Alignment.center,
          children: [
            IconButton(
              tooltip: 'Notificações',
              onPressed: () => _selectArea(_MainArea.notifications),
              icon: const Icon(Icons.notifications_none_outlined),
            ),
            if (hasUnread)
              Positioned(
                right: 9,
                top: 9,
                child: Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: Colors.redAccent,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color:
                          Theme.of(context).appBarTheme.backgroundColor ??
                          Colors.white,
                      width: 1.5,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Future<List<Map<String, String>>> _cashParkingOptions(
    List<Map<String, dynamic>> shifts,
  ) async {
    final parkings = await ref.read(partnerParkingProvider.future);
    if (parkings.isEmpty) return const [];

    final now = DateTime.now();
    final activeShiftParkingIds = <String>{};
    for (final shift in shifts) {
      final starts = DateTime.parse(shift['starts_at'] as String).toLocal();
      final ends = DateTime.parse(shift['ends_at'] as String).toLocal();
      if (shift['parking_id'] is String &&
          !now.isBefore(starts) &&
          !now.isAfter(ends)) {
        activeShiftParkingIds.add(shift['parking_id'] as String);
      }
    }

    // Se houver turno ativo agora, prioriza as unidades do turno;
    // caso contrário, disponibiliza todas as unidades autorizadas para o operador.
    final availableParkings = activeShiftParkingIds.isNotEmpty
        ? parkings.where(
            (p) => p.id != null && activeShiftParkingIds.contains(p.id),
          )
        : parkings;

    return [
      for (final parking in availableParkings)
        if (parking.id != null) {'id': parking.id!, 'name': parking.name},
    ];
  }

  Future<void> _promptCashIfNeeded(List<Map<String, dynamic>> shifts) async {
    if (!mounted) return;
    try {
      final token = ref.read(authProvider).accessToken;
      if (token == null) return;
      final session = await fetchCashSession(token: token);
      if (session['open'] == true || !mounted) return;
      final options = await _cashParkingOptions(shifts);
      if (!mounted || options.isEmpty) return;
      await showCashSessionDialog(
        context,
        ref,
        parkingOptions: options,
        open: true,
      );
      if (mounted) setState(() {});
    } catch (_) {
      // A transient prompt error must not prevent access to the schedule page.
    }
  }

  Future<void> _toggleCashSession() async {
    final token = ref.read(authProvider).accessToken;
    if (token == null) return;
    try {
      final session = await fetchCashSession(token: token);
      if (!mounted) return;
      if (session['open'] == true) {
        await showCashSessionDialog(
          context,
          ref,
          parkingOptions: const [],
          open: false,
        );
      } else {
        final shifts = await ref
            .read(partnerOperatorsProvider.notifier)
            .fetchShifts();
        final options = await _cashParkingOptions(shifts);
        if (mounted) {
          await showCashSessionDialog(
            context,
            ref,
            parkingOptions: options,
            open: true,
          );
        }
      }
      if (mounted) await _loadOperatorShiftAccess();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  bool _isOperatorAllowedArea(_MainArea area) =>
      area == _MainArea.shifts ||
      area == _MainArea.hr ||
      area == _MainArea.profile ||
      area == _MainArea.wallet ||
      area == _MainArea.help ||
      // Reservation/operation workspaces are available to partner users
      // whose profile does not require an opened shift (for example a
      // tourism operator assigned to a dayless schedule).
      area == _MainArea.tourismReservations ||
      area == _MainArea.tourismManagement ||
      area == _MainArea.sportsOperations ||
      area == _MainArea.reservations ||
      area == _MainArea.rentalReservations;

  List<PartnerServiceUnit> _partnerServiceUnits() {
    final profile = ref.read(partnerProfileProvider).asData?.value;
    return _effectiveServiceUnits(profile);
  }

  /// Older profile responses may expose only `service_type` while the units
  /// endpoint is still warming up. Keep the partner navigation usable in that
  /// short window instead of falling back to the generic parking menu.
  List<PartnerServiceUnit> _effectiveServiceUnits(
    PartnerProfileModel? profile,
  ) {
    if (profile == null) return const <PartnerServiceUnit>[];
    if (profile.serviceUnits.isNotEmpty) return profile.serviceUnits;
    final type = profile.serviceType;
    if (type == null || type.isEmpty || type == 'affiliate') {
      return const <PartnerServiceUnit>[];
    }
    return <PartnerServiceUnit>[
      PartnerServiceUnit(
        id: '',
        serviceType: type,
        name: profile.companyName ?? 'Serviço',
        unitKind: 'matrix',
        parentUnitId: null,
        isActive: true,
      ),
    ];
  }

  String? _primaryPartnerServiceType() {
    final units = _partnerServiceUnits();
    if (units.isEmpty) return null;
    final matrix = units.where((unit) => unit.unitKind == 'matrix');
    return (matrix.isNotEmpty ? matrix.first : units.first).serviceType;
  }

  _MainArea _defaultPartnerOperationalArea({required bool reservations}) {
    return switch (_primaryPartnerServiceType()) {
      'vehicle_rental' =>
        reservations
            ? _MainArea.rentalReservations
            : _MainArea.rentalManagement,
      'tourism_company' || 'tourism' =>
        reservations
            ? _MainArea.tourismReservations
            : _MainArea.tourismManagement,
      'sports_field' => _MainArea.sportsOperations,
      _ => reservations ? _MainArea.reservations : _MainArea.map,
    };
  }

  String _appBarTitle(
    bool isPartner,
    bool isGuide,
    bool isAffiliate,
    bool isAdmin,
  ) {
    if (isAdmin) return 'Gestão ServiceHub';
    if (isAffiliate) return 'ServiceHub · Afiliado';
    if (isGuide) return 'ServiceHub · Guia';
    if (!isPartner) return 'ServiceHub';
    final serviceName = switch (_primaryPartnerServiceType()) {
      'vehicle_rental' => 'Locadora',
      'tourism_company' || 'tourism' => 'Turismo',
      'sports_field' => 'Campos e quadras',
      'parking' => 'Mobilidade',
      _ => 'Serviços',
    };
    return 'ServiceHub · $serviceName';
  }

  Widget _partnerServiceManagementPage({required bool isOperator}) {
    // A partner can own mixed service units. Never infer this destination from
    // the matrix service; the selector opens the correct module per unit.
    return const PartnerManagementHomePage();
  }

  @override
  Widget build(BuildContext context) {
    final isWebLayout = MediaQuery.sizeOf(context).width >= 900;
    final auth = ref.watch(authProvider);
    final isPartner = auth.isPartnerSession;
    final isPartnerOwner = auth.isPartnerOwner;
    final partnerProfile = isPartner
        ? ref
              .watch(partnerProfileProvider)
              .maybeWhen(data: (value) => value, orElse: () => null)
        : null;
    // Affiliate and guide are distinct product roles. Older affiliate seed
    // users used the technical tour_guide role, so the profile is the source
    // of truth while those accounts are migrated safely.
    final isAffiliate = isPartner && partnerProfile?.serviceType == 'affiliate';
    // The navigation family is shared, but the affiliate branch below has its
    // own labels/pages and never exposes guide operations.
    // Afiliado e guia turístico são perfis diferentes. Um afiliado não herda
    // navegação de passeios, escala ou operação de um guia.
    final isGuide = auth.isTourGuide && !isAffiliate;
    final isOperator = auth.isOperator;
    final isAdmin = auth.role == 'super_admin';
    final serviceUnits = _effectiveServiceUnits(partnerProfile);
    if (isGuide &&
        (_selectedArea == _MainArea.financial ||
            _selectedArea == _MainArea.reservations)) {
      _selectedArea = _MainArea.management;
    } else if (isPartner &&
        !isPartnerOwner &&
        _selectedArea == _MainArea.financial) {
      _selectedArea = _MainArea.map;
    }
    final nestedKey = _nestedKey;
    final page = NavigatorPopHandler<void>(
      onPopWithResult: (_) => nestedKey.currentState?.pop(),
      child: Navigator(
        key: nestedKey,
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => _pageFor(
            _selectedArea,
            isPartner,
            isPartnerOwner,
            isGuide,
            isAdmin,
            isOperator,
            _operatorHasShiftToday,
            _adminSection,
          ),
        ),
      ),
    );
    final topBar = AppBar(
      title: Text(_appBarTitle(isPartner, isGuide, isAffiliate, isAdmin)),
      automaticallyImplyLeading: false,
      actions: [
        _notificationAction(),
        if (isOperator) ...[
          if (_operatorHasShiftToday)
            IconButton(
              tooltip: 'Abrir ou fechar caixas',
              onPressed: _toggleCashSession,
              icon: const Icon(Icons.point_of_sale_outlined),
            ),
          IconButton(
            tooltip: 'Atualizar acesso do turno',
            onPressed: _loadOperatorShiftAccess,
            icon: const Icon(Icons.sync),
          ),
        ],
      ],
      leading: isWebLayout
          ? IconButton(
              tooltip: _menuExpanded ? 'Ocultar menu' : 'Mostrar menu',
              icon: Icon(_menuExpanded ? Icons.menu_open : Icons.menu),
              onPressed: () => setState(() => _menuExpanded = !_menuExpanded),
            )
          : Builder(
              builder: (context) => IconButton(
                tooltip: 'Menu',
                icon: const Icon(Icons.menu),
                onPressed: () => Scaffold.of(context).openDrawer(),
              ),
            ),
    );

    if (isWebLayout) {
      return Scaffold(
        appBar: topBar,
        body: Row(
          children: [
            _WebMenu(
              expanded: _menuExpanded,
              onToggle: () => setState(() => _menuExpanded = !_menuExpanded),
              selectedArea: _selectedArea,
              isPartner: isPartner,
              isPartnerOwner: isPartnerOwner,
              isGuide: isGuide,
              isAffiliate: isAffiliate,
              isAdmin: isAdmin,
              isOperator: isOperator,
              operatorHasShiftToday: _operatorHasShiftToday,
              serviceUnits: serviceUnits,
              convenienceEnabled:
                  partnerProfile?.hasFeature('convenience_management') ?? false,
              onSelected: _selectArea,
            ),
            const VerticalDivider(width: 1),
            Expanded(child: page),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: topBar,
      drawer: _MobileDrawer(
        isPartner: isPartner,
        isPartnerOwner: isPartnerOwner,
        isGuide: isGuide,
        isAffiliate: isAffiliate,
        isAdmin: isAdmin,
        isOperator: isOperator,
        operatorHasShiftToday: _operatorHasShiftToday,
        serviceUnits: serviceUnits,
        convenienceEnabled:
            partnerProfile?.hasFeature('convenience_management') ?? false,
        onSelected: (area, [serviceTabIndex]) {
          Navigator.pop(context);
          _selectArea(area, serviceTabIndex);
        },
      ),
      body: Row(
        children: [
          if (!_menuExpanded)
            _WebMenu(
              expanded: false,
              onToggle: () => setState(() => _menuExpanded = !_menuExpanded),
              selectedArea: _selectedArea,
              isPartner: isPartner,
              isPartnerOwner: isPartnerOwner,
              isGuide: isGuide,
              isAffiliate: isAffiliate,
              isAdmin: isAdmin,
              isOperator: isOperator,
              operatorHasShiftToday: _operatorHasShiftToday,
              serviceUnits: serviceUnits,
              convenienceEnabled:
                  partnerProfile?.hasFeature('convenience_management') ?? false,
              onSelected: _selectArea,
            ),
          Expanded(child: page),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _mobileIndexFor(
          _selectedArea,
          isPartner,
          isPartnerOwner,
          isGuide,
          isAdmin,
          isOperator,
          _operatorHasShiftToday,
        ),
        onDestinationSelected: (index) {
          _selectArea(
            _areaForMobileIndex(
              index,
              isPartner,
              isPartnerOwner,
              isGuide,
              isAdmin,
              isOperator,
              _operatorHasShiftToday,
            ),
            isAdmin ? index : null,
          );
        },
        destinations: [
          if (isAdmin) ...[
            const NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              label: 'Visão geral',
            ),
            const NavigationDestination(
              icon: Icon(Icons.business_outlined),
              label: 'Parceiros',
            ),
            const NavigationDestination(
              icon: Icon(Icons.people_outline),
              label: 'Clientes',
            ),
            const NavigationDestination(
              icon: Icon(Icons.approval_outlined),
              label: 'Aprovações',
            ),
            const NavigationDestination(
              icon: Icon(Icons.payments_outlined),
              label: 'Taxas',
            ),
            const NavigationDestination(
              icon: Icon(Icons.extension_outlined),
              label: 'Módulos',
            ),
            const NavigationDestination(
              icon: Icon(Icons.admin_panel_settings_outlined),
              label: 'Permissões',
            ),
          ],
          if (!isAdmin && isOperator && !_operatorHasShiftToday) ...[
            const NavigationDestination(
              icon: Icon(Icons.calendar_month_outlined),
              selectedIcon: Icon(Icons.calendar_month),
              label: 'Escala',
            ),
            const NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Perfil',
            ),
            const NavigationDestination(
              icon: Icon(Icons.account_balance_wallet_outlined),
              selectedIcon: Icon(Icons.account_balance_wallet),
              label: 'Repasse',
            ),
          ],
          if (!isAdmin &&
              isPartner &&
              !isAffiliate &&
              (isPartnerOwner || isGuide))
            const NavigationDestination(
              icon: Icon(Icons.business_center_outlined),
              selectedIcon: Icon(Icons.business_center),
              label: 'Gestão',
            ),
          if (!isAdmin &&
              isPartner &&
              !isAffiliate &&
              (!isOperator || _operatorHasShiftToday))
            NavigationDestination(
              icon: const Icon(Icons.local_parking_outlined),
              selectedIcon: const Icon(Icons.local_parking),
              label: isGuide ? 'Turismo' : 'Serviços',
            )
          else if (!isAdmin && !isPartner)
            const NavigationDestination(
              icon: Icon(Icons.widgets_outlined),
              selectedIcon: Icon(Icons.widgets),
              label: 'Serviços',
            ),
          if (!isAdmin &&
              isPartner &&
              !isGuide &&
              !isAffiliate &&
              (!isOperator || _operatorHasShiftToday))
            const NavigationDestination(
              icon: Icon(Icons.confirmation_number_outlined),
              selectedIcon: Icon(Icons.confirmation_number),
              label: 'Reservas',
            ),
          if (!isAdmin && !isPartner)
            const NavigationDestination(
              icon: Icon(Icons.map_outlined),
              selectedIcon: Icon(Icons.map),
              label: 'Mapa',
            ),
          if (!isAdmin && !isPartner)
            const NavigationDestination(
              icon: Icon(Icons.confirmation_number_outlined),
              selectedIcon: Icon(Icons.confirmation_number),
              label: 'Reservas',
            ),
          if (!isAdmin && (!isPartner || isGuide))
            const NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Perfil',
            ),
          if (!isAdmin &&
              isPartner &&
              isPartnerOwner &&
              !isGuide &&
              !isAffiliate)
            const NavigationDestination(
              icon: Icon(Icons.lock_outline),
              selectedIcon: Icon(Icons.lock),
              label: 'Financeiro',
            ),
          if (!isAdmin &&
              isPartner &&
              !isGuide &&
              !isAffiliate &&
              (!isOperator || _operatorHasShiftToday))
            const NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Perfil',
            ),
        ],
      ),
    );
  }

  Widget _pageFor(
    _MainArea area,
    bool isPartner,
    bool isPartnerOwner,
    bool isGuide,
    bool isAdmin,
    bool isOperator,
    bool operatorHasShiftToday,
    int adminSection,
  ) {
    if (area == _MainArea.help) return const HelpCenterPage();
    if (area == _MainArea.notifications) return const NotificationsPage();
    if (isAdmin) return AdminManagementPage(initialSection: adminSection);
    final partnerProfile = ref
        .read(partnerProfileProvider)
        .maybeWhen(data: (value) => value, orElse: () => null);
    if (isPartner && partnerProfile?.serviceType == 'affiliate') {
      // Affiliates have a dedicated non-operational workspace. They do not
      // inherit parking, shift, cash-box or guide-service pages.
      return switch (area) {
        _MainArea.affiliateMarketplace => const AffiliateIndicationsPage(
          initialSection: AffiliateWorkspaceSection.marketplace,
        ),
        _MainArea.affiliatePublicPage => const AffiliateIndicationsPage(
          initialSection: AffiliateWorkspaceSection.publicPage,
        ),
        _ => const AffiliateIndicationsPage(),
      };
    }
    if (isOperator && !operatorHasShiftToday && !_isOperatorAllowedArea(area)) {
      return const PartnerShiftsPage();
    }
    switch (area) {
      case _MainArea.menu:
        return const _MenuHubPage();
      case _MainArea.map:
        if (isGuide) return const GuideAffiliationsPage();
        if (isPartner) {
          return const PartnerManagementHomePage(
            mode: PartnerServiceHubMode.operations,
          );
        }
        return const HomeMapPage();
      case _MainArea.services:
        if (isGuide) return const GuideServicesPage();
        if (isPartner) {
          return _partnerServiceManagementPage(isOperator: isOperator);
        }
        return _ServicesHubPage(
          key: ValueKey(_servicesInitialIndex),
          initialIndex: _servicesInitialIndex,
        );
      case _MainArea.reservations:
        if (isGuide) return const GuideDashboardPage();
        if (isPartner) {
          // Turismo has a dedicated reservations workspace. When the partner
          // has a single tourism unit, open it directly so the old generic
          // calendar/unit picker is not shown first. Mixed-service partners
          // keep the picker because the user must choose the module/unit.
          final tourismUnits = (partnerProfile?.serviceUnits ?? const [])
              .where(
                (unit) =>
                    unit.serviceType == 'tourism_company' ||
                    unit.serviceType == 'tourism',
              )
              .toList(growable: false);
          final profileIsTourism =
              partnerProfile?.serviceType == 'tourism_company' ||
              partnerProfile?.serviceType == 'tourism' ||
              (partnerProfile?.serviceTypes ?? const <String>[]).contains(
                'tourism_company',
              );
          if (profileIsTourism && tourismUnits.length <= 1) {
            return TourismReservationsManagementPage(
              initialUnitId: tourismUnits.isEmpty
                  ? null
                  : tourismUnits.single.id,
            );
          }
          return const PartnerManagementHomePage(
            mode: PartnerServiceHubMode.reservations,
          );
        }
        return const ReservationPage();
      case _MainArea.vehicles:
        if (isPartner) return const ProfilePage();
        return const VehiclesPage();
      case _MainArea.wallet:
        return const WalletPage();
      case _MainArea.management:
        if (isGuide) return const GuideDashboardPage();
        // "Minha empresa" is the common entry point for every service
        // module. From there the manager selects a unit and opens its own
        // configuration/operation, instead of being redirected to whichever
        // module happened to be the matrix.
        return isPartnerOwner
            ? const PartnerManagementHomePage()
            : _pageFor(
                _defaultPartnerOperationalArea(reservations: false),
                isPartner,
                isPartnerOwner,
                isGuide,
                isAdmin,
                isOperator,
                operatorHasShiftToday,
                adminSection,
              );
      case _MainArea.users:
        return isPartnerOwner ? const PartnerUsersPage() : const ProfilePage();
      case _MainArea.shifts:
        return isPartner ? const PartnerShiftsPage() : const ProfilePage();
      case _MainArea.hr:
        return isPartner ? const PartnerHrPage() : const ProfilePage();
      case _MainArea.dashboard:
        if (isGuide) return const GuideDashboardPage();
        return isPartnerOwner
            ? ParkingDashboardPage(
                initialServiceType: _primaryPartnerServiceType() ?? 'all',
              )
            : const PartnerParkingMapPage();
      case _MainArea.financial:
        return isPartnerOwner
            ? const PartnerFinancialPage()
            : const PartnerParkingMapPage();
      case _MainArea.profile:
        return const ProfilePage();
      case _MainArea.help:
        return const HelpCenterPage();
      case _MainArea.notifications:
        return const NotificationsPage();
      case _MainArea.conveniencePos:
        return const _ConvenienceEntryPage(pos: true);
      case _MainArea.convenienceProducts:
        return const _ConvenienceEntryPage(pos: false);
      case _MainArea.convenienceQueue:
        return const _ConvenienceEntryPage(queue: true);
      case _MainArea.convenienceWaiter:
        return const _ConvenienceEntryPage(waiter: true);
      case _MainArea.rentalManagement:
        return isOperator
            ? const RentalOperationsPage()
            : const RentalManagementPage(managementMode: true);
      case _MainArea.rentalReservations:
        return const RentalReservationsPage();
      case _MainArea.customerOrders:
        return const CustomerOrdersPage();
      case _MainArea.sportsOperations:
        final profile = ref
            .read(partnerProfileProvider)
            .maybeWhen(data: (value) => value, orElse: () => null);
        final unit = profile?.serviceUnits.firstWhere(
          (item) => item.serviceType == 'sports_field',
          orElse: () => const PartnerServiceUnit(
            id: '',
            serviceType: 'sports_field',
            name: 'Campos',
            unitKind: 'branch',
            parentUnitId: null,
            isActive: true,
          ),
        );
        return SportsFieldOperationsPage(
          unitId: unit?.id ?? '',
          unitName: unit?.name ?? 'Campos',
        );
      case _MainArea.tourismManagement:
        return const TourismOperationsPage();
      case _MainArea.tourismReservations:
        final tourismUnit = (partnerProfile?.serviceUnits ?? const [])
            .where(
              (unit) =>
                  unit.serviceType == 'tourism_company' ||
                  unit.serviceType == 'tourism',
            )
            .firstOrNull;
        return TourismReservationsManagementPage(
          initialUnitId: tourismUnit?.id,
        );
      case _MainArea.affiliateIndications:
        return const AffiliateIndicationsPage();
      case _MainArea.affiliateMarketplace:
        return const AffiliateIndicationsPage(
          initialSection: AffiliateWorkspaceSection.marketplace,
        );
      case _MainArea.affiliatePublicPage:
        return const AffiliateIndicationsPage(
          initialSection: AffiliateWorkspaceSection.publicPage,
        );
    }
  }

  int _mobileIndexFor(
    _MainArea area,
    bool isPartner,
    bool isPartnerOwner,
    bool isGuide,
    bool isAdmin,
    bool isOperator,
    bool operatorHasShiftToday,
  ) {
    if (isAdmin) return _adminSection.clamp(0, 6);
    if (area == _MainArea.tourismReservations) {
      return isPartnerOwner ? 2 : (operatorHasShiftToday ? 1 : 0);
    }
    if (area == _MainArea.tourismManagement) return isPartnerOwner ? 1 : 0;
    if (isGuide) return area == _MainArea.map ? 1 : 0;
    if (isOperator && !operatorHasShiftToday) {
      switch (area) {
        case _MainArea.shifts:
          return 0;
        case _MainArea.profile:
          return 1;
        case _MainArea.wallet:
          return 2;
        case _MainArea.help:
          return 1;
        default:
          return 0;
      }
    }
    if (isPartner && !isPartnerOwner) {
      switch (area) {
        case _MainArea.map:
          return 0;
        case _MainArea.reservations:
          return 1;
        case _MainArea.vehicles:
        case _MainArea.wallet:
        case _MainArea.profile:
          return 2;
        case _MainArea.help:
          return 2;
        default:
          return 0;
      }
    }

    switch (area) {
      case _MainArea.menu:
        return isPartner ? 0 : 0;
      case _MainArea.map:
        return isPartner ? 1 : 1;
      case _MainArea.services:
        return isPartner ? 1 : 0;
      case _MainArea.vehicles:
      case _MainArea.wallet:
        return isPartner ? 4 : 3;
      case _MainArea.management:
        return isPartner ? 0 : 3;
      case _MainArea.users:
      case _MainArea.shifts:
      case _MainArea.hr:
        return isPartner ? 0 : 3;
      case _MainArea.financial:
        return isPartner ? 3 : 3;
      case _MainArea.dashboard:
        return isPartner ? 0 : 3;
      case _MainArea.profile:
        return isPartner ? 4 : 3;
      case _MainArea.help:
        return isPartner ? 4 : 3;
      case _MainArea.notifications:
        return isPartner ? 4 : 3;
      case _MainArea.reservations:
        return isPartner ? 2 : 2;
      case _MainArea.conveniencePos:
      case _MainArea.convenienceProducts:
      case _MainArea.convenienceQueue:
      case _MainArea.convenienceWaiter:
        return isPartner ? 0 : 0;
      case _MainArea.rentalManagement:
        return 0;
      case _MainArea.rentalReservations:
        return 0;
      case _MainArea.customerOrders:
        return 3;
      case _MainArea.sportsOperations:
        return 0;
      case _MainArea.tourismManagement:
        return 0;
      case _MainArea.tourismReservations:
        return 0;
      case _MainArea.affiliateIndications:
      case _MainArea.affiliateMarketplace:
      case _MainArea.affiliatePublicPage:
        return 0;
    }
  }

  _MainArea _areaForMobileIndex(
    int index,
    bool isPartner,
    bool isPartnerOwner,
    bool isGuide,
    bool isAdmin,
    bool isOperator,
    bool operatorHasShiftToday,
  ) {
    if (isAdmin) return _MainArea.management;
    if (isGuide) {
      if (index == 1) return _MainArea.map;
      if (index == 2) return _MainArea.profile;
      return _MainArea.management;
    }
    if (isOperator && !operatorHasShiftToday) {
      switch (index) {
        case 0:
          return _MainArea.shifts;
        case 1:
          return _MainArea.profile;
        case 2:
          return _MainArea.wallet;
        default:
          return _MainArea.shifts;
      }
    }
    if (isPartner && !isPartnerOwner) {
      switch (index) {
        case 0:
          return _defaultPartnerOperationalArea(reservations: false);
        case 1:
          return _defaultPartnerOperationalArea(reservations: true);
        case 2:
          return _MainArea.profile;
        default:
          return _MainArea.map;
      }
    }

    switch (index) {
      case 0:
        return isPartner ? _MainArea.management : _MainArea.services;
      case 1:
        return isPartner
            ? _defaultPartnerOperationalArea(reservations: false)
            : _MainArea.map;
      case 2:
        return isPartner
            ? _defaultPartnerOperationalArea(reservations: true)
            : _MainArea.reservations;
      case 3:
        return isPartner ? _MainArea.financial : _MainArea.profile;
      case 4:
        return _MainArea.profile;
      default:
        return _MainArea.profile;
    }
  }

  void _selectArea(_MainArea area, [int? serviceTabIndex]) {
    final previous = (_selectedArea, _servicesInitialIndex, _adminSection);
    if (area == _selectedArea &&
        (serviceTabIndex == null || serviceTabIndex == _servicesInitialIndex)) {
      return;
    }
    ModalRoute.of(context)?.addLocalHistoryEntry(
      LocalHistoryEntry(
        onRemove: () {
          if (!mounted) return;
          setState(() {
            _selectedArea = previous.$1;
            _servicesInitialIndex = previous.$2;
            _adminSection = previous.$3;
            _nestedKey = GlobalKey<NavigatorState>();
          });
        },
      ),
    );
    setState(() {
      _nestedKey = GlobalKey<NavigatorState>();
      _selectedArea = area;
      if (ref.read(authProvider).role == 'super_admin' &&
          serviceTabIndex != null) {
        _adminSection = serviceTabIndex.clamp(0, 7);
      }
      if (serviceTabIndex != null) {
        _servicesInitialIndex = serviceTabIndex;
      }
    });
  }

  _MainArea _initialArea() {
    final auth = ref.read(authProvider);
    if (auth.role == 'super_admin') return _MainArea.management;
    if (!auth.isPartnerSession) return _MainArea.map;
    if (auth.isOperator) return _MainArea.shifts;
    return auth.isTourGuide || auth.isPartnerOwner
        ? _MainArea.management
        : _MainArea.map;
  }
}

class _WebMenu extends ConsumerWidget {
  final bool expanded;
  final _MainArea selectedArea;
  final bool isPartner;
  final bool isPartnerOwner;
  final bool isGuide;
  final bool isAffiliate;
  final bool isAdmin;
  final bool isOperator;
  final bool operatorHasShiftToday;
  final List<PartnerServiceUnit> serviceUnits;
  final bool convenienceEnabled;
  final VoidCallback? onToggle;
  final void Function(_MainArea area, [int? serviceTabIndex]) onSelected;

  const _WebMenu({
    this.expanded = true,
    required this.selectedArea,
    required this.isPartner,
    required this.isPartnerOwner,
    required this.isGuide,
    required this.isAffiliate,
    required this.isAdmin,
    required this.isOperator,
    required this.operatorHasShiftToday,
    required this.serviceUnits,
    required this.convenienceEnabled,
    this.onToggle,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final navigationTheme = Theme.of(context).copyWith(
      listTileTheme: const ListTileThemeData(
        iconColor: Colors.white70,
        textColor: Colors.white,
        selectedColor: Colors.white,
        selectedTileColor: Color(0x3321D4FD),
      ),
    );
    return Container(
      width: expanded ? 280 : 72,
      decoration: const BoxDecoration(color: Color(0xFF061B42)),
      child: Theme(
        data: navigationTheme,
        child: SafeArea(
          child: ListView(
            padding: EdgeInsets.all(expanded ? 16 : 4),
            children: [
              Align(
                alignment: expanded ? Alignment.centerRight : Alignment.center,
                child: IconButton(
                  tooltip: expanded ? 'Ocultar menu' : 'Mostrar menu',
                  onPressed: onToggle,
                  icon: Icon(
                    expanded ? Icons.chevron_left : Icons.chevron_right,
                    color: Colors.white,
                  ),
                ),
              ),
              if (isAdmin)
                _MenuCategory(
                  expanded: expanded,
                  title: 'Gestão do sistema',
                  items: const [
                    _MenuItem(
                      Icons.dashboard_outlined,
                      'Visão geral',
                      _MainArea.management,
                      serviceTabIndex: 0,
                    ),
                    _MenuItem(
                      Icons.approval_outlined,
                      'Aprovações',
                      _MainArea.management,
                      serviceTabIndex: 1,
                    ),
                    _MenuItem(
                      Icons.payments_outlined,
                      'Taxas e planos',
                      _MainArea.management,
                      serviceTabIndex: 2,
                    ),
                    _MenuItem(
                      Icons.extension_outlined,
                      'Funcionalidades',
                      _MainArea.management,
                      serviceTabIndex: 3,
                    ),
                    _MenuItem(
                      Icons.business_outlined,
                      'Parceiros',
                      _MainArea.management,
                      serviceTabIndex: 4,
                    ),
                    _MenuItem(
                      Icons.people_outline,
                      'Clientes',
                      _MainArea.management,
                      serviceTabIndex: 5,
                    ),
                    _MenuItem(
                      Icons.admin_panel_settings_outlined,
                      'Perfis e permissões',
                      _MainArea.management,
                      serviceTabIndex: 7,
                    ),
                  ],
                  selectedArea: selectedArea,
                  onSelected: onSelected,
                ),
              if (isAdmin) const Divider(height: 24),
              if (expanded)
                const Padding(
                  padding: EdgeInsets.only(left: 12),
                  child: Text(
                    'ServiceHub',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              const SizedBox(height: 18),
              if (!isAdmin && isPartner && !isGuide && !isAffiliate)
                _MenuCategory(
                  expanded: expanded,
                  title: 'Gestão do parceiro',
                  items: [
                    if (isPartner && isPartnerOwner)
                      _MenuItem(
                        Icons.business_center_outlined,
                        'Minha empresa',
                        _MainArea.management,
                      ),
                    if (isPartner && isPartnerOwner && !isGuide && !isAffiliate)
                      _MenuItem(
                        Icons.group_outlined,
                        'Usuarios',
                        _MainArea.users,
                      ),
                  ],
                  selectedArea: selectedArea,
                  onSelected: onSelected,
                ),
              if (!isAdmin &&
                  isPartner &&
                  isPartnerOwner &&
                  !isGuide &&
                  !isAffiliate)
                _MenuCategory(
                  expanded: expanded,
                  title: 'Funcionalidades',
                  items: [
                    _MenuItem(
                      Icons.dashboard_outlined,
                      'Dashboard',
                      _MainArea.dashboard,
                    ),
                    _MenuItem(
                      Icons.lock_outline,
                      'Financeiro',
                      _MainArea.financial,
                    ),
                    _MenuItem(
                      Icons.people_alt_outlined,
                      'Departamento pessoal',
                      _MainArea.hr,
                    ),
                  ],
                  selectedArea: selectedArea,
                  onSelected: onSelected,
                ),
              if (!isAdmin && isPartner && !isGuide && !isAffiliate)
                _OperationalServiceSections(
                  expanded: expanded,
                  // Turismo is operated from the reservation workspace and
                  // does not require opening a shift. Keep its operational
                  // menu available to operators with a dayless schedule.
                  groups:
                      (!isOperator ||
                          operatorHasShiftToday ||
                          serviceUnits.any(
                            (unit) =>
                                _isTourismUnit(unit) ||
                                unit.serviceType == 'sports_field',
                          ))
                      ? _operationalGroups(serviceUnits)
                      : const [],
                  selectedArea: selectedArea,
                  onSelected: onSelected,
                ),
              if (!isAdmin &&
                  isPartner &&
                  !isGuide &&
                  !isAffiliate &&
                  serviceUnits.any(
                    (unit) =>
                        unit.serviceType == 'parking' ||
                        unit.serviceType == 'vehicle_rental' ||
                        unit.serviceType == 'sports_field',
                  ) &&
                  convenienceEnabled &&
                  (isPartnerOwner || (isOperator && operatorHasShiftToday)))
                _MenuCategory(
                  expanded: expanded,
                  title: 'Conveniência',
                  items: [
                    _MenuItem(
                      Icons.point_of_sale_outlined,
                      'Ponto de venda',
                      _MainArea.conveniencePos,
                    ),
                    if (isPartnerOwner)
                      _MenuItem(
                        Icons.inventory_2_outlined,
                        'Produtos',
                        _MainArea.convenienceProducts,
                      ),
                    _MenuItem(
                      Icons.view_list_outlined,
                      'Fila de pedidos',
                      _MainArea.convenienceQueue,
                    ),
                    _MenuItem(
                      Icons.room_service_outlined,
                      'Atendimento do garçom',
                      _MainArea.convenienceWaiter,
                    ),
                  ],
                  selectedArea: selectedArea,
                  onSelected: onSelected,
                ),
              if (!isAdmin && !isPartner)
                _MenuCategory(
                  expanded: expanded,
                  title: 'Navegação',
                  items: [
                    _MenuItem(Icons.map_outlined, 'Mapa', _MainArea.map),
                    _MenuItem(
                      Icons.confirmation_number_outlined,
                      'Reservas',
                      _MainArea.reservations,
                    ),
                  ],
                  selectedArea: selectedArea,
                  onSelected: onSelected,
                ),
              if (!isAdmin && isPartner && (isGuide || isAffiliate))
                _MenuCategory(
                  expanded: expanded,
                  title: isAffiliate ? 'Afiliado' : 'Guia turístico',
                  items: isAffiliate
                      ? const [
                          _MenuItem(
                            Icons.handshake_outlined,
                            'Minhas indicações',
                            _MainArea.affiliateIndications,
                          ),
                          _MenuItem(
                            Icons.storefront_outlined,
                            'Empresas parceiras',
                            _MainArea.affiliateMarketplace,
                          ),
                          _MenuItem(
                            Icons.public_outlined,
                            'Minha página pública',
                            _MainArea.affiliatePublicPage,
                          ),
                        ]
                      : const [
                          _MenuItem(
                            Icons.handshake_outlined,
                            'Minhas indicações',
                            _MainArea.map,
                          ),
                          _MenuItem(
                            Icons.tour_outlined,
                            'Meus passeios',
                            _MainArea.services,
                          ),
                        ],
                  selectedArea: selectedArea,
                  onSelected: onSelected,
                ),
              if (!isPartner)
                _MenuCategory(
                  expanded: expanded,
                  title: 'Serviços',
                  items: [
                    _MenuItem(
                      Icons.local_parking,
                      'Mobilidade',
                      _MainArea.services,
                      serviceTabIndex: 0,
                    ),
                    _MenuItem(
                      Icons.tour_outlined,
                      'Turismo',
                      _MainArea.services,
                      serviceTabIndex: 1,
                    ),
                  ],
                  selectedArea: selectedArea,
                  onSelected: onSelected,
                ),
              if (!isAdmin)
                _MenuCategory(
                  expanded: expanded,
                  title: 'Conta',
                  items: [
                    _MenuItem(
                      Icons.person_outline,
                      'Perfil',
                      _MainArea.profile,
                    ),
                    if (!isPartner)
                      _MenuItem(
                        Icons.directions_car_outlined,
                        'Veículos',
                        _MainArea.vehicles,
                      ),
                    _MenuItem(
                      Icons.account_balance_wallet_outlined,
                      isPartner ? 'Conta de repasse' : 'Minha carteira',
                      _MainArea.wallet,
                    ),
                    if (isPartner)
                      _MenuItem(
                        Icons.access_time_outlined,
                        'Meu ponto',
                        _MainArea.hr,
                      ),
                    if (isPartner)
                      _MenuItem(
                        Icons.calendar_month_outlined,
                        'Minha escala',
                        _MainArea.shifts,
                      ),
                    if (!isPartner)
                      _MenuItem(
                        Icons.confirmation_number_outlined,
                        'Reservas',
                        _MainArea.reservations,
                      ),
                  ],
                  selectedArea: selectedArea,
                  onSelected: onSelected,
                ),
              _MenuCategory(
                expanded: expanded,
                title: context.strings.isEnglish ? 'Support' : 'Ajuda',
                items: [
                  _MenuItem(
                    Icons.help_outline,
                    context.strings.isEnglish
                        ? 'Help center'
                        : 'Central de ajuda',
                    _MainArea.help,
                  ),
                ],
                selectedArea: selectedArea,
                onSelected: onSelected,
              ),
              if (!expanded)
                IconButton(
                  tooltip: 'Sair',
                  onPressed: () => _logout(context, ref),
                  icon: const Icon(Icons.logout),
                ),
              if (expanded)
                ListTile(
                  leading: const Icon(Icons.logout, color: Colors.red),
                  title: const Text(
                    'Sair',
                    style: TextStyle(color: Colors.red),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  onTap: () => _logout(context, ref),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<_OperationalServiceGroup> _operationalGroups(
    List<PartnerServiceUnit> units,
  ) {
    final sections = <_OperationalServiceGroup>[];
    final groups = <String, List<PartnerServiceUnit>>{};
    for (final unit in units) {
      groups.putIfAbsent(unit.serviceType, () => []).add(unit);
    }
    for (final entry in groups.entries) {
      final label = (entry.key == 'tourism_company' || entry.key == 'tourism')
          ? 'Turismo'
          : entry.value.length == 1
          ? entry.value.first.name
          : _operationalServiceLabel(entry.key);
      final items = <_MenuItem>[];
      final icon = switch (entry.key) {
        'parking' => Icons.local_parking_outlined,
        'vehicle_rental' => Icons.directions_car_filled_outlined,
        'sports_field' => Icons.sports_soccer_outlined,
        'tourism_company' || 'tourism' => Icons.tour_outlined,
        _ => Icons.miscellaneous_services_outlined,
      };
      if (entry.key == 'parking') {
        items.add(
          _MenuItem(
            Icons.local_parking_outlined,
            'Mapa de serviços',
            _MainArea.map,
          ),
        );
        items.add(
          _MenuItem(
            Icons.confirmation_number_outlined,
            'Reservas',
            _MainArea.reservations,
          ),
        );
      } else if (entry.key == 'vehicle_rental') {
        items.add(
          _MenuItem(
            Icons.directions_car_filled_outlined,
            'Operação da frota',
            _MainArea.rentalManagement,
          ),
        );
        items.add(
          _MenuItem(
            Icons.assignment_outlined,
            'Reservas',
            _MainArea.rentalReservations,
          ),
        );
      } else if (entry.key == 'sports_field') {
        items.add(
          _MenuItem(
            Icons.sports_soccer_outlined,
            'Operação dos campos',
            _MainArea.sportsOperations,
          ),
        );
        items.add(
          _MenuItem(
            Icons.calendar_month_outlined,
            'Reservas',
            _MainArea.reservations,
          ),
        );
        items.add(
          _MenuItem(
            Icons.tune_outlined,
            'Gestão do serviço',
            _MainArea.management,
          ),
        );
      } else if (entry.key == 'tourism_company' || entry.key == 'tourism') {
        items.add(
          _MenuItem(
            Icons.tour_outlined,
            'Operação do passeio',
            _MainArea.tourismManagement,
          ),
        );
        items.add(
          _MenuItem(
            Icons.assignment_outlined,
            'Reservas',
            _MainArea.tourismReservations,
          ),
        );
      } else if (entry.key == 'tour_guide') {
        items.add(
          _MenuItem(Icons.handshake_outlined, 'Afiliações', _MainArea.map),
        );
      }
      if (items.isNotEmpty) {
        sections.add(_OperationalServiceGroup(label, icon, items));
      }
    }
    if (sections.isEmpty) {
      sections.add(
        const _OperationalServiceGroup(
          'Serviços',
          Icons.miscellaneous_services_outlined,
          [
            _MenuItem(
              Icons.miscellaneous_services_outlined,
              'Serviços',
              _MainArea.map,
            ),
          ],
        ),
      );
    }
    return sections;
  }

  bool _isTourismUnit(PartnerServiceUnit unit) =>
      unit.serviceType == 'tourism_company' || unit.serviceType == 'tourism';

  String _operationalServiceLabel(String serviceType) => switch (serviceType) {
    'parking' => 'Mobilidade',
    'vehicle_rental' => 'Mobilidade',
    'car_wash' => 'Mobilidade',
    'tour_guide' => 'Turismo',
    'tourism_company' => 'Turismo',
    'tourism' => 'Turismo',
    'sports_field' => 'Campos esportivos',
    _ => 'Serviços',
  };

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    await ref.read(authProvider.notifier).logout();
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginPage()),
      (_) => false,
    );
  }
}

class _MobileDrawer extends StatelessWidget {
  final bool isPartner;
  final bool isPartnerOwner;
  final bool isGuide;
  final bool isAffiliate;
  final bool isAdmin;
  final bool isOperator;
  final bool operatorHasShiftToday;
  final List<PartnerServiceUnit> serviceUnits;
  final bool convenienceEnabled;
  final void Function(_MainArea area, [int? serviceTabIndex]) onSelected;

  const _MobileDrawer({
    required this.isPartner,
    required this.isPartnerOwner,
    required this.isGuide,
    required this.isAffiliate,
    required this.isAdmin,
    required this.isOperator,
    required this.operatorHasShiftToday,
    required this.serviceUnits,
    required this.convenienceEnabled,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Drawer(
      backgroundColor: const Color(0xFF061B42),
      child: Theme(
        data: Theme.of(context).copyWith(
          listTileTheme: const ListTileThemeData(
            iconColor: Colors.white70,
            textColor: Colors.white,
            selectedColor: Colors.white,
          ),
          expansionTileTheme: const ExpansionTileThemeData(
            iconColor: Colors.white70,
            collapsedIconColor: Colors.white70,
            textColor: Colors.white,
            collapsedTextColor: Colors.white,
          ),
        ),
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'ServiceHub',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 16),
              if (isAdmin) ...[
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.dashboard_outlined),
                  title: const Text('Visão geral'),
                  onTap: () => onSelected(_MainArea.management, 0),
                ),
                ListTile(
                  leading: const Icon(Icons.business_outlined),
                  title: const Text('Parceiros'),
                  onTap: () => onSelected(_MainArea.management, 4),
                ),
                ListTile(
                  leading: const Icon(Icons.people_outline),
                  title: const Text('Clientes'),
                  onTap: () => onSelected(_MainArea.management, 5),
                ),
                ListTile(
                  leading: const Icon(Icons.approval_outlined),
                  title: const Text('Aprovações'),
                  onTap: () => onSelected(_MainArea.management, 1),
                ),
                ListTile(
                  leading: const Icon(Icons.payments_outlined),
                  title: const Text('Taxas e planos'),
                  onTap: () => onSelected(_MainArea.management, 2),
                ),
                ListTile(
                  leading: const Icon(Icons.extension_outlined),
                  title: const Text('Funcionalidades'),
                  onTap: () => onSelected(_MainArea.management, 3),
                ),
              ] else ...[
                if (isPartner && !isGuide && !isAffiliate) ...[
                  _MobileMenuGroup(
                    title: 'Gestão do parceiro',
                    icon: Icons.business_center_outlined,
                    children: [
                      if (isPartnerOwner)
                        _MobileMenuItem(
                          icon: Icons.business_center_outlined,
                          title: 'Minha empresa',
                          onTap: () => onSelected(_MainArea.management),
                        ),
                      if (isPartnerOwner)
                        _MobileMenuItem(
                          icon: Icons.group_outlined,
                          title: 'Usuários',
                          onTap: () => onSelected(_MainArea.users),
                        ),
                    ],
                  ),
                  if (isPartnerOwner)
                    _MobileMenuGroup(
                      title: 'Funcionalidades',
                      icon: Icons.extension_outlined,
                      children: [
                        _MobileMenuItem(
                          icon: Icons.dashboard_outlined,
                          title: 'Dashboard',
                          onTap: () => onSelected(_MainArea.dashboard),
                        ),
                        _MobileMenuItem(
                          icon: Icons.lock_outline,
                          title: 'Financeiro',
                          onTap: () => onSelected(_MainArea.financial),
                        ),
                        _MobileMenuItem(
                          icon: Icons.people_alt_outlined,
                          title: 'Departamento pessoal',
                          onTap: () => onSelected(_MainArea.hr),
                        ),
                      ],
                    ),
                  if (!isOperator ||
                      operatorHasShiftToday ||
                      serviceUnits.any(
                        (unit) =>
                            _isTourismUnit(unit) ||
                            unit.serviceType == 'sports_field',
                      ))
                    ..._mobileOperationalGroups(serviceUnits, onSelected),
                  if (convenienceEnabled &&
                      serviceUnits.any(
                        (unit) =>
                            unit.serviceType == 'parking' ||
                            unit.serviceType == 'vehicle_rental',
                      ) &&
                      (isPartnerOwner || (isOperator && operatorHasShiftToday)))
                    _MobileMenuGroup(
                      title: 'Conveniência',
                      icon: Icons.storefront_outlined,
                      children: [
                        _MobileMenuItem(
                          icon: Icons.point_of_sale_outlined,
                          title: 'Ponto de venda',
                          onTap: () => onSelected(_MainArea.conveniencePos),
                        ),
                        if (isPartnerOwner)
                          _MobileMenuItem(
                            icon: Icons.inventory_2_outlined,
                            title: 'Produtos',
                            onTap: () =>
                                onSelected(_MainArea.convenienceProducts),
                          ),
                        _MobileMenuItem(
                          icon: Icons.view_list_outlined,
                          title: 'Fila de pedidos',
                          onTap: () => onSelected(_MainArea.convenienceQueue),
                        ),
                        _MobileMenuItem(
                          icon: Icons.room_service_outlined,
                          title: 'Atendimento do garçom',
                          onTap: () => onSelected(_MainArea.convenienceWaiter),
                        ),
                      ],
                    ),
                ] else if (isGuide || isAffiliate) ...[
                  ListTile(
                    leading: Icon(
                      isAffiliate
                          ? Icons.handshake_outlined
                          : Icons.handshake_outlined,
                    ),
                    title: Text(
                      isAffiliate ? 'Minhas indicações' : 'Minhas indicações',
                    ),
                    onTap: () => onSelected(
                      isAffiliate
                          ? _MainArea.affiliateIndications
                          : _MainArea.map,
                    ),
                  ),
                  ListTile(
                    leading: Icon(
                      isAffiliate
                          ? Icons.storefront_outlined
                          : Icons.tour_outlined,
                    ),
                    title: Text(
                      isAffiliate ? 'Empresas parceiras' : 'Meus passeios',
                    ),
                    onTap: () => onSelected(
                      isAffiliate
                          ? _MainArea.affiliateMarketplace
                          : _MainArea.services,
                    ),
                  ),
                  if (isAffiliate)
                    ListTile(
                      leading: const Icon(Icons.public_outlined),
                      title: const Text('Minha página pública'),
                      onTap: () => onSelected(_MainArea.affiliatePublicPage),
                    ),
                ] else ...[
                  ListTile(
                    leading: const Icon(Icons.local_parking),
                    title: const Text('Mobilidade'),
                    onTap: () => onSelected(_MainArea.services, 0),
                  ),
                  ListTile(
                    leading: const Icon(Icons.tour_outlined),
                    title: const Text('Turismo'),
                    onTap: () => onSelected(_MainArea.services, 1),
                  ),
                ],
                ExpansionTile(
                  leading: const Icon(Icons.person_outline),
                  title: const Text('Perfil'),
                  childrenPadding: const EdgeInsets.only(left: 12),
                  children: [
                    ListTile(
                      leading: const Icon(Icons.badge_outlined),
                      title: const Text('Meus dados'),
                      onTap: () => onSelected(_MainArea.profile),
                    ),
                    if (!isPartner) ...[
                      ListTile(
                        leading: const Icon(Icons.directions_car_outlined),
                        title: const Text('Veículos'),
                        onTap: () => onSelected(_MainArea.vehicles),
                      ),
                      ListTile(
                        leading: const Icon(Icons.confirmation_number_outlined),
                        title: const Text('Reservas'),
                        onTap: () => onSelected(_MainArea.reservations),
                      ),
                      ListTile(
                        leading: const Icon(Icons.receipt_long_outlined),
                        title: const Text('Minhas comandas'),
                        onTap: () => onSelected(_MainArea.customerOrders),
                      ),
                    ],
                    if (isPartner)
                      ListTile(
                        leading: const Icon(
                          Icons.account_balance_wallet_outlined,
                        ),
                        title: const Text('Conta de repasse'),
                        onTap: () => onSelected(_MainArea.wallet),
                      ),
                    if (isPartner) ...[
                      ListTile(
                        leading: const Icon(Icons.access_time_outlined),
                        title: const Text('Meu ponto'),
                        onTap: () => onSelected(_MainArea.hr),
                      ),
                      ListTile(
                        leading: const Icon(Icons.calendar_month_outlined),
                        title: const Text('Minha escala'),
                        onTap: () => onSelected(_MainArea.shifts),
                      ),
                    ],
                  ],
                ),
              ],
              ListTile(
                leading: const Icon(Icons.help_outline),
                title: Text(
                  context.strings.isEnglish
                      ? 'Help center'
                      : 'Central de ajuda',
                ),
                onTap: () => onSelected(_MainArea.help),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<_MobileMenuGroup> _mobileOperationalGroups(
    List<PartnerServiceUnit> units,
    void Function(_MainArea area, [int? serviceTabIndex]) onSelected,
  ) {
    final sections = <_MobileMenuGroup>[];
    final groups = <String, List<PartnerServiceUnit>>{};
    for (final unit in units) {
      groups.putIfAbsent(unit.serviceType, () => []).add(unit);
    }
    for (final entry in groups.entries) {
      final label = (entry.key == 'tourism_company' || entry.key == 'tourism')
          ? 'Turismo'
          : entry.value.length == 1
          ? entry.value.first.name
          : _operationalServiceLabel(entry.key);
      final items = <_MobileMenuItem>[];
      final icon = switch (entry.key) {
        'parking' => Icons.local_parking_outlined,
        'vehicle_rental' => Icons.directions_car_filled_outlined,
        'sports_field' => Icons.sports_soccer_outlined,
        'tourism_company' || 'tourism' => Icons.tour_outlined,
        _ => Icons.miscellaneous_services_outlined,
      };
      if (entry.key == 'parking') {
        items.add(
          _MobileMenuItem(
            icon: Icons.local_parking_outlined,
            title: 'Mapa de serviços',
            onTap: () => onSelected(_MainArea.map),
          ),
        );
        items.add(
          _MobileMenuItem(
            icon: Icons.confirmation_number_outlined,
            title: 'Reservas',
            onTap: () => onSelected(_MainArea.reservations),
          ),
        );
      } else if (entry.key == 'vehicle_rental') {
        items.add(
          _MobileMenuItem(
            icon: Icons.directions_car_filled_outlined,
            title: 'Operação da frota',
            onTap: () => onSelected(_MainArea.rentalManagement),
          ),
        );
        items.add(
          _MobileMenuItem(
            icon: Icons.assignment_outlined,
            title: 'Reservas',
            onTap: () => onSelected(_MainArea.rentalReservations),
          ),
        );
      } else if (entry.key == 'sports_field') {
        items.add(
          _MobileMenuItem(
            icon: Icons.sports_soccer_outlined,
            title: 'Operação dos campos',
            onTap: () => onSelected(_MainArea.sportsOperations),
          ),
        );
        items.add(
          _MobileMenuItem(
            icon: Icons.calendar_month_outlined,
            title: 'Reservas',
            onTap: () => onSelected(_MainArea.reservations),
          ),
        );
        items.add(
          _MobileMenuItem(
            icon: Icons.tune_outlined,
            title: 'Gestão do serviço',
            onTap: () => onSelected(_MainArea.management),
          ),
        );
      } else if (entry.key == 'tourism_company' || entry.key == 'tourism') {
        items.add(
          _MobileMenuItem(
            icon: Icons.tour_outlined,
            title: 'Operação do passeio',
            onTap: () => onSelected(_MainArea.tourismManagement),
          ),
        );
        items.add(
          _MobileMenuItem(
            icon: Icons.assignment_outlined,
            title: 'Reservas',
            onTap: () => onSelected(_MainArea.tourismReservations),
          ),
        );
      } else if (entry.key == 'tour_guide') {
        items.add(
          _MobileMenuItem(
            icon: Icons.handshake_outlined,
            title: 'Afiliações',
            onTap: () => onSelected(_MainArea.map),
          ),
        );
      }
      if (items.isNotEmpty) {
        sections.add(
          _MobileMenuGroup(title: label, icon: icon, children: items),
        );
      }
    }
    if (sections.isEmpty) {
      sections.add(
        _MobileMenuGroup(
          title: 'Operacional',
          icon: Icons.miscellaneous_services_outlined,
          children: [
            _MobileMenuItem(
              icon: Icons.miscellaneous_services_outlined,
              title: 'Serviços',
              onTap: () => onSelected(_MainArea.map),
            ),
          ],
        ),
      );
    }
    return sections;
  }

  bool _isTourismUnit(PartnerServiceUnit unit) =>
      unit.serviceType == 'tourism_company' || unit.serviceType == 'tourism';

  String _operationalServiceLabel(String serviceType) => switch (serviceType) {
    'parking' => 'Mobilidade',
    'vehicle_rental' => 'Mobilidade',
    'car_wash' => 'Mobilidade',
    'tour_guide' => 'Turismo',
    'tourism_company' => 'Turismo',
    'tourism' => 'Turismo',
    _ => 'Serviços',
  };
}

class _MenuCategory extends StatelessWidget {
  final bool expanded;
  final String title;
  final List<_MenuItem> items;
  final _MainArea selectedArea;
  final void Function(_MainArea area, [int? serviceTabIndex]) onSelected;

  const _MenuCategory({
    this.expanded = true,
    required this.title,
    required this.items,
    required this.selectedArea,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (expanded)
            Padding(
              padding: const EdgeInsets.only(left: 12, bottom: 6),
              child: Text(
                title,
                style: const TextStyle(
                  color: Colors.white70,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ),
          for (final item in items)
            if (!expanded)
              IconButton(
                tooltip: item.label,
                isSelected: selectedArea == item.area,
                onPressed: () => onSelected(item.area, item.serviceTabIndex),
                icon: Icon(item.icon),
              )
            else
              ListTile(
                selected: selectedArea == item.area,
                leading: Icon(item.icon),
                title: Text(item.label),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                onTap: () => onSelected(item.area, item.serviceTabIndex),
              ),
        ],
      ),
    );
  }
}

class _OperationalServiceGroup {
  final String title;
  final IconData icon;
  final List<_MenuItem> items;

  const _OperationalServiceGroup(this.title, this.icon, this.items);
}

/// Keeps the hierarchy visible on desktop: a service unit is the parent and
/// its operational pages are children. This avoids labels such as
/// "Locadora / Reservas" that become ambiguous once a tenant has more than
/// one module.
class _OperationalServiceSections extends StatelessWidget {
  final bool expanded;
  final List<_OperationalServiceGroup> groups;
  final _MainArea selectedArea;
  final void Function(_MainArea area, [int? serviceTabIndex]) onSelected;

  const _OperationalServiceSections({
    required this.expanded,
    required this.groups,
    required this.selectedArea,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    if (!expanded) {
      return Column(
        children: [
          for (final group in groups)
            IconButton(
              tooltip: group.title,
              onPressed: () => onSelected(group.items.first.area),
              icon: Icon(group.icon),
            ),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(left: 12, bottom: 6),
            child: Text(
              'OPERACIONAL',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          for (final group in groups) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: Row(
                children: [
                  Icon(group.icon, size: 17, color: const Color(0xFF21D4FD)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      group.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            for (final item in group.items)
              ListTile(
                dense: true,
                selected: selectedArea == item.area,
                contentPadding: const EdgeInsets.only(left: 28, right: 12),
                leading: Icon(item.icon, size: 20),
                title: Text(item.label),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                onTap: () => onSelected(item.area, item.serviceTabIndex),
              ),
          ],
        ],
      ),
    );
  }
}

class _MobileMenuGroup extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<_MobileMenuItem> children;

  const _MobileMenuGroup({
    required this.title,
    required this.icon,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      initiallyExpanded: true,
      leading: Icon(icon),
      title: Text(title),
      childrenPadding: const EdgeInsets.only(left: 16),
      children: children,
    );
  }
}

class _MobileMenuItem extends StatelessWidget {
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  const _MobileMenuItem({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      leading: Icon(icon, size: 21),
      title: Text(title),
      onTap: onTap,
    );
  }
}

class _MenuItem {
  final IconData icon;
  final String label;
  final _MainArea area;
  final int? serviceTabIndex;

  const _MenuItem(this.icon, this.label, this.area, {this.serviceTabIndex});
}

class _MenuHubPage extends StatelessWidget {
  const _MenuHubPage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Menu')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _MenuActionCard(
            icon: Icons.directions_car_outlined,
            title: 'Veículos',
            subtitle: 'Gerencie o veículo ativo para reservas',
            page: VehiclesPage(),
          ),
          _MenuActionCard(
            icon: Icons.account_balance_wallet_outlined,
            title: 'Carteira',
            subtitle: 'Cartões, Pix e método principal',
            page: WalletPage(),
          ),
          _MenuActionCard(
            icon: Icons.confirmation_number_outlined,
            title: 'Reservas',
            subtitle: 'Acompanhe reservas ativas e histórico',
            page: ReservationPage(),
          ),
          _MenuActionCard(
            icon: Icons.help_outline,
            title: context.strings.isEnglish
                ? 'Help center'
                : 'Central de ajuda',
            subtitle: context.strings.isEnglish
                ? 'Answers and guidance for using the app'
                : 'Respostas e orientações para usar o app',
            page: const HelpCenterPage(),
          ),
        ],
      ),
    );
  }
}

class _ConvenienceEntryPage extends ConsumerWidget {
  final bool pos;
  final bool queue;
  final bool waiter;

  const _ConvenienceEntryPage({
    this.pos = false,
    this.queue = false,
    this.waiter = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final partner = ref.watch(partnerProfileProvider).asData?.value;
    // Rental/sports/tourism units do not belong to the legacy parking table.
    // Do not call /partners/parking-management for those partners: route the
    // convenience screen through its generic service-unit endpoint instead.
    final nonParkingUnit = partner?.serviceUnits
        .where((unit) => unit.serviceType != 'parking')
        .firstOrNull;
    if (partner != null && nonParkingUnit != null) {
      if (queue) {
        return ConvenienceOrderQueuePage(
          parkingId: nonParkingUnit.id,
          parkingName: nonParkingUnit.name,
          serviceType: nonParkingUnit.serviceType,
        );
      }
      if (waiter) {
        return ConvenienceWaiterPage(
          parkingId: nonParkingUnit.id,
          parkingName: nonParkingUnit.name,
          serviceType: nonParkingUnit.serviceType,
        );
      }
      if (pos) {
        return ConveniencePosPage(
          parkingId: nonParkingUnit.id,
          parkingName: nonParkingUnit.name,
          serviceType: nonParkingUnit.serviceType,
        );
      }
      return ParkingConveniencePage(
        parkingId: nonParkingUnit.id,
        parkingName: nonParkingUnit.name,
        serviceType: nonParkingUnit.serviceType,
      );
    }
    final parkings = ref.watch(partnerParkingProvider);
    return Scaffold(
      appBar: AppBar(title: Text(pos ? 'Ponto de venda' : 'Produtos')),
      body: parkings.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) =>
            partner != null && !partner.hasFeature('convenience_management')
            ? _lockedModule(context, partner)
            : Center(
                child: Text('Não foi possível carregar as unidades: $error'),
              ),
        data: (items) {
          if (partner != null &&
              !partner.hasFeature('convenience_management')) {
            return _lockedModule(context, partner);
          }
          final active = items.where((item) => item.id != null).toList();
          if (active.isEmpty) {
            return const Center(
              child: Text(
                'Cadastre uma unidade antes de acessar a conveniência.',
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: active.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final parking = active[index];
              return Card(
                child: ListTile(
                  leading: Icon(
                    pos
                        ? Icons.point_of_sale_outlined
                        : Icons.inventory_2_outlined,
                  ),
                  title: Text(parking.name),
                  subtitle: Text(parking.address),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    final id = parking.id!;
                    if (queue) {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ConvenienceOrderQueuePage(
                            parkingId: id,
                            parkingName: parking.name,
                          ),
                        ),
                      );
                      return;
                    }
                    if (waiter) {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ConvenienceWaiterPage(
                            parkingId: id,
                            parkingName: parking.name,
                          ),
                        ),
                      );
                      return;
                    }
                    final page = pos
                        ? ConveniencePosPage(
                            parkingId: id,
                            parkingName: parking.name,
                          )
                        : ParkingConveniencePage(
                            parkingId: id,
                            parkingName: parking.name,
                          );
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => page),
                    );
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _lockedModule(BuildContext context, PartnerProfileModel partner) {
    final details = partner.featureDetails('convenience_management') ?? {};
    final price = (details['price'] as num?)?.toDouble() ?? 0;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Card(
          margin: const EdgeInsets.all(20),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.storefront_outlined, size: 52),
                const SizedBox(height: 12),
                Text(
                  'Módulo de conveniência',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Venda produtos, controle estoque e gere comprovantes operacionais no caixa.',
                ),
                const SizedBox(height: 12),
                Text(
                  price > 0
                      ? 'A partir de R\$ ${price.toStringAsFixed(2)} por mês'
                      : 'Valor definido pela gestão do sistema.',
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PartnerFeatureAccessPage(
                        partner: partner,
                        featureKey: 'convenience_management',
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.add_card),
                  label: const Text('Adicionar ao plano'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ServicesHubPage extends StatelessWidget {
  final int initialIndex;

  const _ServicesHubPage({super.key, required this.initialIndex});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      initialIndex: initialIndex.clamp(0, 1),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Serviços'),
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(icon: Icon(Icons.directions_car_filled), text: 'Mobilidade'),
              Tab(icon: Icon(Icons.tour_outlined), text: 'Turismo'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _MobilityServicesList(),
            // Turismo não é uma promoção estática: a aba precisa consultar as
            // unidades e os passeios efetivamente publicados pelos parceiros.
            // Isso também mantém agência de turismo e guia turístico separados
            // do módulo de afiliados.
            TourismServicesPage(),
          ],
        ),
      ),
    );
  }
}

/// Mobilidade reúne os serviços de estacionamento, locação e lava-jato.
/// Cada card continua levando ao fluxo específico do módulo.
class _MobilityServicesList extends StatelessWidget {
  const _MobilityServicesList();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: const [
        _AvailableParkingsList(),
        SizedBox(height: 24),
        RentalCompaniesPage(),
      ],
    );
  }
}

class _AvailableParkingsList extends ConsumerWidget {
  const _AvailableParkingsList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parkings = ref.watch(parkingProvider);

    return parkings.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(child: Text('Erro: $error')),
      data: (items) {
        final available =
            items.where((parking) => parking.availableSpots > 0).toList()
              ..sort((a, b) => b.availableSpots.compareTo(a.availableSpots));

        if (available.isEmpty) {
          return const Center(
            child: Text('Nenhum estacionamento disponivel no momento.'),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: available.length,
          itemBuilder: (context, index) {
            return _ParkingServiceCard(parking: available[index]);
          },
        );
      },
    );
  }
}

class _ParkingServiceCard extends StatelessWidget {
  final ParkingModel parking;

  const _ParkingServiceCard({required this.parking});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: AppTheme.softCyan,
          foregroundColor: AppTheme.primary,
          child: const Icon(Icons.local_parking),
        ),
        title: Text(parking.name),
        subtitle: Text(
          '${parking.availableSpots} vagas | R\$ ${parking.pricing.firstHourPrice.toStringAsFixed(2)} primeira hora',
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.star, color: Colors.amber, size: 18),
            Text(parking.rating.toStringAsFixed(1)),
          ],
        ),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => HomeMapPage(initialParkingId: parking.id),
          ),
        ),
      ),
    );
  }
}

class _MenuActionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget page;

  const _MenuActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.page,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: AppTheme.softCyan,
          foregroundColor: AppTheme.primary,
          child: Icon(icon),
        ),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: () {
          Navigator.push(context, MaterialPageRoute(builder: (_) => page));
        },
      ),
    );
  }
}
