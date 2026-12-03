import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:convert';
import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/services/local_storage_service.dart';
import '../../../core/widgets/form_input_formatters.dart';
import '../services/rental_service.dart';

/// Lista operacional das reservas da locadora, separada da gestão da frota.
/// A separação evita misturar manutenção/cadastro de veículos com atendimento.
class RentalReservationsPage extends StatefulWidget {
  final String? companyId;

  const RentalReservationsPage({super.key, this.companyId});

  @override
  State<RentalReservationsPage> createState() => _RentalReservationsPageState();
}

class _ReservationProgressItem extends StatelessWidget {
  final String number;
  final String label;
  final bool completed;
  final bool active;

  const _ReservationProgressItem({
    required this.number,
    required this.label,
    this.completed = false,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      CircleAvatar(
        radius: 14,
        backgroundColor: completed
            ? Colors.green
            : active
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.surfaceContainerHighest,
        foregroundColor: completed || active
            ? Theme.of(context).colorScheme.onPrimary
            : Theme.of(context).colorScheme.onSurfaceVariant,
        child: Text(
          completed ? '✓' : number,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      const SizedBox(height: 4),
      Text(label, style: Theme.of(context).textTheme.labelSmall),
    ],
  );
}

class _RentalReservationsPageState extends State<RentalReservationsPage> {
  final _service = RentalService();
  final Map<String, Uint8List> _previewBytes = {};
  late Future<List<Map<String, dynamic>>> _future;
  String _selectedFilter = 'all';
  String? _role;

  @override
  void initState() {
    super.initState();
    LocalStorageService().getTokens().then((tokens) {
      if (mounted) setState(() => _role = tokens['role']);
    });
    _future = _load();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null || token.isEmpty) throw Exception('Sessão expirada.');
    final reservations = await _service.reservations(token);
    if (widget.companyId == null) return reservations;
    return reservations
        .where(
          (reservation) =>
              reservation['company_id']?.toString() == widget.companyId,
        )
        .toList();
  }

  String _text(Object? value) =>
      value?.toString().trim().isNotEmpty == true ? value.toString() : '—';

  String _statusLabel(String status) => switch (status) {
    'pending' => 'Pendente',
    'pending_payment' => 'Aguardando pagamento',
    'method_registered' => 'Forma de pagamento registrada',
    'reservation_fee_paid' => 'Taxa paga',
    'confirmed' => 'Confirmada',
    'checked_in' => 'Em locação',
    'checked_out' => 'Finalizada',
    'cancelled' => 'Cancelada',
    _ => status,
  };

  String _approvalLabel(String status) => switch (status) {
    'pending_approval' => 'Aguardando aceite',
    'approved' => 'Aceite aprovado',
    'declined' => 'Recusada',
    _ => status,
  };

  String _protectionLabel(String code) => switch (code) {
    'basic' => 'Proteção básica',
    'intermediate' => 'Proteção intermediária',
    'premium' => 'Proteção premium',
    _ => 'Não informada',
  };

  String _paymentMethodLabel(String method) => switch (method) {
    'pix' => 'PIX',
    'credit_card' => 'Cartão de crédito',
    'debit_card' => 'Cartão de débito',
    'cash' => 'Dinheiro',
    _ => 'A confirmar',
  };

  String _reservationNumber(Map<String, dynamic> reservation) {
    final number = reservation['reservation_number']?.toString();
    if (number != null && number.trim().isNotEmpty) return number;
    final id = reservation['id']?.toString() ?? '';
    return id.length > 8 ? 'SH-${id.substring(0, 8).toUpperCase()}' : id;
  }

  bool _matchesFilter(Map<String, dynamic> reservation) {
    final status = reservation['status']?.toString() ?? '';
    final approval = reservation['approval_status']?.toString() ?? '';
    return switch (_selectedFilter) {
      'approval' => approval == 'pending_approval',
      'payment' => status == 'pending' && approval == 'approved',
      'confirmed' => status == 'confirmed',
      'rental' => status == 'checked_in',
      _ => true,
    };
  }

  int _countBy(
    List<Map<String, dynamic>> reservations,
    bool Function(Map<String, dynamic>) predicate,
  ) => reservations.where(predicate).length;

  Future<void> _action(
    String id,
    String action, {
    Map<String, dynamic>? reservation,
  }) async {
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null) return;
    try {
      if (action == 'pay') {
        await _service.payReservation(reservationId: id, token: token);
      } else if (action == 'approve') {
        await _service.approveReservation(reservationId: id, token: token);
      } else if (action == 'confirm') {
        await _service.confirmReservation(reservationId: id, token: token);
      } else if (action == 'checkin') {
        if (_role == 'customer' && reservation != null) {
          await _showFaceCaptureDialog(
            reservation: reservation,
            token: token,
            staffCapture: false,
          );
        } else {
          await _showOperationDialog(
            id,
            token,
            checkout: false,
            reservation: reservation,
          );
        }
        return;
      } else if (action == 'checkout') {
        await _showOperationDialog(id, token, checkout: true);
        return;
      } else {
        await _service.cancelReservation(reservationId: id, token: token);
      }
      if (mounted) setState(() => _future = _load());
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Future<bool> _showPaymentDialog(Map<String, dynamic> reservation) async {
    final reservationId = reservation['id']?.toString();
    if (reservationId == null || reservationId.isEmpty) return false;
    String method = 'pix';
    String mode = (reservation['reservation_fee_amount'] as num? ?? 0) > 0
        ? 'reservation_fee'
        : 'full';
    var installments = 1;
    var surchargeMode = 'none';
    final surchargeValue = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Registrar pagamento recebido'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Confira a forma e o valor recebidos antes de confirmar. A reserva ficará pronta para a retirada após o registro do pagamento.',
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: method,
                decoration: const InputDecoration(
                  labelText: 'Forma de pagamento',
                ),
                items: const [
                  DropdownMenuItem(value: 'pix', child: Text('PIX')),
                  DropdownMenuItem(
                    value: 'credit_card',
                    child: Text('Cartão de crédito'),
                  ),
                  DropdownMenuItem(
                    value: 'debit_card',
                    child: Text('Cartão de débito'),
                  ),
                  DropdownMenuItem(value: 'cash', child: Text('Dinheiro')),
                ],
                onChanged: (value) => setDialogState(() {
                  method = value ?? 'pix';
                  if (method != 'credit_card') installments = 1;
                }),
              ),
              if (method == 'credit_card') ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  value: installments,
                  decoration: const InputDecoration(labelText: 'Parcelas'),
                  items: [
                    for (var value = 1; value <= 12; value++)
                      DropdownMenuItem(
                        value: value,
                        child: Text('$value vez${value == 1 ? '' : 'es'}'),
                      ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => installments = value ?? 1),
                ),
              ],
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'none', label: Text('Sem acréscimo')),
                  ButtonSegment(value: 'percent', label: Text('%')),
                  ButtonSegment(value: 'amount', label: Text('Valor')),
                ],
                selected: {surchargeMode},
                onSelectionChanged: (value) => setDialogState(() {
                  surchargeMode = value.first;
                  surchargeValue.clear();
                }),
              ),
              if (surchargeMode != 'none') ...[
                const SizedBox(height: 8),
                TextField(
                  controller: surchargeValue,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: surchargeMode == 'percent'
                        ? 'Acréscimo (%)'
                        : 'Acréscimo (R\$)',
                    hintText: surchargeMode == 'percent'
                        ? 'Ex.: 3'
                        : 'Ex.: 6,00',
                  ),
                ),
              ],
              if ((reservation['reservation_fee_amount'] as num? ?? 0) > 0) ...[
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'reservation_fee',
                      label: Text('Taxa de reserva'),
                    ),
                    ButtonSegment(value: 'full', label: Text('Valor total')),
                  ],
                  selected: {mode},
                  onSelectionChanged: (value) =>
                      setDialogState(() => mode = value.first),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Confirmar pagamento'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return false;
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null) return false;
    try {
      await _service.confirmManualPayment(
        reservationId: reservationId,
        token: token,
        method: method,
        paymentMode: mode,
        installments: installments,
        surchargePercent: surchargeMode == 'percent'
            ? (double.tryParse(surchargeValue.text.replaceAll(',', '.')) ?? 0)
            : 0,
        surchargeAmount: surchargeMode == 'amount'
            ? (double.tryParse(surchargeValue.text.replaceAll(',', '.')) ?? 0)
            : 0,
      );
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pagamento registrado e reserva confirmada.'),
        ),
      );
      setState(() => _future = _load());
      return true;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível confirmar o pagamento: $error'),
          ),
        );
      }
      return false;
    }
  }

  Future<bool> _showFaceCaptureDialog({
    required Map<String, dynamic> reservation,
    required String token,
    required bool staffCapture,
  }) async {
    XFile? face;
    var useFrontCamera = true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Etapa 2 · foto do condutor'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Posicione o rosto dentro da moldura. A foto é usada apenas para registrar a retirada do veículo.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Container(
                width: 210,
                height: 250,
                decoration: BoxDecoration(
                  color: Colors.black87,
                  borderRadius: BorderRadius.circular(120),
                  border: Border.all(
                    color: face == null
                        ? Colors.cyanAccent
                        : Colors.greenAccent,
                    width: 4,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: face == null
                    ? const Icon(
                        Icons.face_retouching_natural_outlined,
                        size: 84,
                        color: Colors.white70,
                      )
                    : Image.memory(
                        _previewBytes[face!.path] ?? Uint8List(0),
                        fit: BoxFit.cover,
                      ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final captured = await ImagePicker().pickImage(
                    source: ImageSource.camera,
                    preferredCameraDevice: useFrontCamera
                        ? CameraDevice.front
                        : CameraDevice.rear,
                    imageQuality: 85,
                    maxWidth: 1280,
                  );
                  if (captured == null) return;
                  _previewBytes[captured.path] = await captured.readAsBytes();
                  setDialogState(() => face = captured);
                },
                icon: const Icon(Icons.camera_alt_outlined),
                label: Text(face == null ? 'Abrir câmera' : 'Refazer foto'),
              ),
              TextButton.icon(
                onPressed: () => setDialogState(
                  () => useFrontCamera = !useFrontCamera,
                ),
                icon: Icon(
                  useFrontCamera
                      ? Icons.camera_rear_outlined
                      : Icons.camera_front_outlined,
                ),
                label: Text(
                  useFrontCamera
                      ? 'Usar câmera traseira'
                      : 'Usar câmera frontal',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: face == null
                  ? null
                  : () => Navigator.pop(dialogContext, true),
              child: const Text('Confirmar foto e liberar'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || face == null) return false;
    try {
      final companyId = reservation['company_id']?.toString();
      final customerId = reservation['user_id']?.toString();
      final reservationId = reservation['id']?.toString();
      if (companyId == null || customerId == null || reservationId == null) {
        throw Exception('Dados da reserva incompletos para a captura facial.');
      }
      if (staffCapture) {
        await _service.uploadCustomerLiveFace(
          companyId: companyId,
          customerId: customerId,
          token: token,
          fileName: face!.name,
          bytes: await face!.readAsBytes(),
        );
      } else {
        await _service.reservationCheckinFace(
          reservationId: reservationId,
          token: token,
          fileName: face!.name,
          bytes: await face!.readAsBytes(),
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Foto registrada. Veículo liberado.')),
        );
        setState(() => _future = _load());
      }
      return true;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível registrar a foto: $error')),
        );
      }
      return false;
    }
  }

  Future<void> _showOperationDialog(
    String id,
    String token, {
    required bool checkout,
    Map<String, dynamic>? reservation,
  }) async {
    final km = TextEditingController();
    final notes = TextEditingController();
    final photos = List<XFile?>.filled(5, null);
    const photoLabels = [
      'Lateral esquerda',
      'Lateral direita',
      'Frente',
      'Fundo',
      'Painel interno',
    ];
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            checkout ? 'Registrar checkout' : 'Liberar veículo · check-in',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  checkout
                      ? 'Confira o veículo, informe a quilometragem final e registre ocorrências antes de devolvê-lo à frota.'
                      : 'Faça a vistoria de retirada e informe a quilometragem inicial para liberar o veículo.',
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: km,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Quilometragem'),
                ),
                const SizedBox(height: 14),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    checkout
                        ? 'Vistoria de devolução · 5 fotos obrigatórias'
                        : 'Etapa 1 · vistoria de retirada (5 fotos obrigatórias)',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                const SizedBox(height: 8),
                for (var index = 0; index < photoLabels.length; index++)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: photos[index] != null
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Image.memory(
                              _previewBytes[photos[index]!.path] ??
                                  Uint8List(0),
                              width: 48,
                              height: 38,
                              fit: BoxFit.cover,
                            ),
                          )
                        : CircleAvatar(
                            radius: 18,
                            child: Text('${index + 1}'),
                          ),
                    title: Text(photoLabels[index]),
                    trailing: IconButton(
                      icon: Icon(
                        photos[index] != null
                            ? Icons.check_circle
                            : Icons.camera_alt_outlined,
                      ),
                      onPressed: () async {
                        final file = await ImagePicker().pickImage(
                          source: ImageSource.camera,
                          preferredCameraDevice: CameraDevice.rear,
                          imageQuality: 70,
                          maxWidth: 1280,
                        );
                        if (file == null) return;
                        photos[index] = file;
                        _previewBytes[file.path] = await file.readAsBytes();
                        setDialogState(() {});
                      },
                    ),
                  ),
                TextField(
                  controller: notes,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Observações da vistoria',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: !checkout && photos.whereType<XFile>().length != 5
                  ? null
                  : () => Navigator.pop(dialogContext, true),
              child: Text(
                checkout ? 'Finalizar checkout' : 'Confirmar check-in',
              ),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    try {
      if (checkout) {
        await _service.checkout(
          reservationId: id,
          token: token,
          km: int.tryParse(km.text),
          notes: notes.text.trim(),
        );
      } else {
        final encoded = <String>[];
        for (final photo in photos.whereType<XFile>()) {
          encoded.add(
            'data:image/jpeg;base64,${base64Encode(await photo.readAsBytes())}',
          );
        }
        await _service.checkin(
          reservationId: id,
          token: token,
          km: int.tryParse(km.text),
          photos: encoded,
          notes: notes.text.trim(),
        );
        if (!checkout && reservation != null && mounted) {
          final captured = await _showFaceCaptureDialog(
            reservation: reservation,
            token: token,
            staffCapture: true,
          );
          if (!captured) return;
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              checkout
                  ? 'Checkout registrado. O veículo aguarda revisão antes de voltar à disponibilidade.'
                  : 'Check-in registrado. Veículo liberado para o cliente.',
            ),
          ),
        );
        setState(() => _future = _load());
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Future<void> _showContract(
    String reservationId, {
    Map<String, dynamic>? reservation,
  }) async {
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null || !mounted) return;
    try {
      final contract = await _service.contract(reservationId, token);
      if (!mounted) return;
      var customerAccepted = contract['customer_accepted_at'] != null;
      var partnerAccepted = contract['partner_accepted_at'] != null;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Contrato de locação'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _contractStatusChip(
                        label: 'Cliente',
                        accepted: customerAccepted,
                      ),
                      _contractStatusChip(
                        label: 'Locadora',
                        accepted: partnerAccepted,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    contract['terms_text']?.toString() ??
                        'Termos da locação não informados.',
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Fechar'),
              ),
              if (!partnerAccepted)
                FilledButton(
                  onPressed: () async {
                    try {
                      await _service.acceptContract(
                        reservationId: reservationId,
                        // A equipe só registra o aceite da locadora. O aceite
                        // do cliente permanece vinculado à sessão do cliente,
                        // preservando a evidência de assinatura digital.
                        role: 'partner',
                        token: token,
                      );
                      setDialogState(() => partnerAccepted = true);
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Aceite da locadora registrado com sucesso.',
                            ),
                          ),
                        );
                        setState(() => _future = _load());
                      }
                    } catch (error) {
                      if (dialogContext.mounted) {
                        ScaffoldMessenger.of(
                          dialogContext,
                        ).showSnackBar(SnackBar(content: Text('$error')));
                      }
                    }
                  },
                  child: const Text('Registrar aceite da locadora'),
                ),
              if (!customerAccepted)
                OutlinedButton.icon(
                  onPressed: () async {
                    try {
                      await _service.acceptContract(
                        reservationId: reservationId,
                        role: 'customer_on_site',
                        token: token,
                      );
                      setDialogState(() => customerAccepted = true);
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Aceite presencial do cliente registrado.',
                            ),
                          ),
                        );
                        setState(() => _future = _load());
                      }
                    } catch (error) {
                      if (dialogContext.mounted) {
                        ScaffoldMessenger.of(
                          dialogContext,
                        ).showSnackBar(SnackBar(content: Text('$error')));
                      }
                    }
                  },
                  icon: const Icon(Icons.draw_outlined),
                  label: const Text('Registrar aceite presencial do cliente'),
                ),
              OutlinedButton.icon(
                onPressed: () =>
                    _printOrShareContract(contract, reservationId, reservation),
                icon: const Icon(Icons.print_outlined),
                label: const Text('Abrir PDF para imprimir'),
              ),
            ],
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível carregar o contrato: $error'),
          ),
        );
      }
    }
  }

  Future<void> _showCreateReservationDialog() async {
    final token = (await LocalStorageService().getTokens())['access'];
    if (token == null || token.isEmpty || !mounted) return;
    String? companyId = widget.companyId;
    var companies = <Map<String, dynamic>>[];
    try {
      final allCompanies = await _service.companies(token);
      companies = widget.companyId == null
          ? allCompanies
          : allCompanies
                .where(
                  (company) => company['id']?.toString() == widget.companyId,
                )
                .toList();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível carregar as locadoras: $error'),
        ),
      );
      return;
    }
    if ((companyId == null || companyId.isEmpty) && companies.length == 1) {
      companyId = companies.first['id']?.toString();
    }
    var vehicles = <Map<String, dynamic>>[];
    final customerQuery = TextEditingController();
    DateTimeRange? period;
    TimeOfDay? pickupTime;
    TimeOfDay? returnTime;
    String? customerId;
    String? vehicleId;
    Map<String, dynamic>? selectedVehicle;
    var customerResults = <Map<String, dynamic>>[];
    Map<String, dynamic>? selectedCustomerProfile;
    var searching = false;
    var loadingAvailability = false;
    String? availabilityError;
    String? createdReservationId;
    Map<String, dynamic>? createdReservation;
    var activeStep = 1;
    var bookingKind = 'reservation';
    var protectionCode = 'basic';
    var paymentMode = 'full';
    var selectedItemIds = <String>{};
    var rentalPlans = <Map<String, dynamic>>[];
    var rentalItems = <Map<String, dynamic>>[];
    Map<String, dynamic>? selectedCompany;
    var loadingCatalog = false;
    if (companies.isNotEmpty && companyId != null) {
      selectedCompany = companies.firstWhere(
        (company) => company['id']?.toString() == companyId,
        orElse: () => companies.first,
      );
    }

    Future<void> loadCatalog(StateSetter setDialogState) async {
      final id = companyId;
      if (id == null || id.isEmpty) return;
      setDialogState(() => loadingCatalog = true);
      try {
        final results = await Future.wait([
          _service.plans(id, token),
          _service.items(id, token),
        ]);
        if (!mounted) return;
        rentalPlans = results[0];
        rentalItems = results[1];
      } catch (_) {
        // A locadora can operate without opcionais cadastrados. The basic
        // protection fallback is rendered below.
        rentalPlans = [];
        rentalItems = [];
      } finally {
        if (mounted) setDialogState(() => loadingCatalog = false);
      }
    }

    List<Map<String, dynamic>> protectionOptions() {
      final settings =
          (selectedCompany?['settings'] as Map?)?.cast<String, dynamic>() ??
          const <String, dynamic>{};
      final configured =
          (settings['protection_options'] as List?)
              ?.whereType<Map>()
              .map((item) => item.cast<String, dynamic>())
              .toList() ??
          const <Map<String, dynamic>>[];
      if (configured.isNotEmpty) return configured;
      for (final plan in rentalPlans) {
        final options =
            (plan['protection_options'] as List?)
                ?.whereType<Map>()
                .map((item) => item.cast<String, dynamic>())
                .toList() ??
            const <Map<String, dynamic>>[];
        if (options.isNotEmpty) return options;
      }
      return const [
        {
          'code': 'basic',
          'name': 'Proteção básica',
          'description': 'Cobertura essencial da locação',
          'price_per_day': 0,
          'mandatory': true,
        },
      ];
    }

    double estimateTotal() {
      if (period == null || selectedVehicle == null) return 0;
      final days = period!.end.difference(period!.start).inDays.clamp(1, 365);
      final daily =
          (selectedVehicle!['price_per_day'] as num?)?.toDouble() ?? 0;
      final protection = protectionOptions().firstWhere(
        (item) => item['code']?.toString() == protectionCode,
        orElse: () => const <String, dynamic>{},
      );
      final protectionDaily =
          (protection['price_per_day'] as num?)?.toDouble() ?? 0;
      final extrasDaily = rentalItems
          .where((item) => selectedItemIds.contains(item['id']?.toString()))
          .fold<double>(
            0,
            (sum, item) =>
                sum + ((item['price_per_day'] as num?)?.toDouble() ?? 0),
          );
      return (daily + protectionDaily + extrasDaily) * days;
    }

    bool hasCompleteDocuments(Map<String, dynamic>? profile) {
      if (profile == null || profile['has_cnh_document'] != true) return false;
      return profile['cnh_document_is_pdf'] == true ||
          profile['has_cnh_back_document'] == true;
    }

    if (companyId != null && companyId!.isNotEmpty) {
      try {
        final results = await Future.wait([
          _service.plans(companyId!, token),
          _service.items(companyId!, token),
        ]);
        rentalPlans = results[0];
        rentalItems = results[1];
      } catch (_) {
        rentalPlans = [];
        rentalItems = [];
      }
    }

    Future<void> loadAvailability(
      DateTimeRange selected,
      TimeOfDay pickup,
      TimeOfDay returned,
      StateSetter setDialogState,
    ) async {
      final selectedCompanyId = companyId;
      if (selectedCompanyId == null || selectedCompanyId.isEmpty) {
        setDialogState(() {
          availabilityError =
              'Escolha a locadora para consultar a disponibilidade.';
        });
        return;
      }
      final start = DateTime(
        selected.start.year,
        selected.start.month,
        selected.start.day,
        pickup.hour,
        pickup.minute,
      );
      final end = DateTime(
        selected.end.year,
        selected.end.month,
        selected.end.day,
        returned.hour,
        returned.minute,
      );
      setDialogState(() {
        loadingAvailability = true;
        availabilityError = null;
        vehicleId = null;
        selectedVehicle = null;
        vehicles = [];
      });
      try {
        final results = await _service.availableVehicles(
          companyId: selectedCompanyId,
          token: token,
          start: start,
          end: end,
        );
        if (mounted) setDialogState(() => vehicles = results);
      } catch (error) {
        if (mounted) {
          setDialogState(() => availabilityError = '$error');
        }
      } finally {
        if (mounted) setDialogState(() => loadingAvailability = false);
      }
    }

    final created = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Nova reserva assistida · Etapa $activeStep de 6'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _assistantProgress(context, activeStep),
                  const SizedBox(height: 16),
                  Text(
                    'Defina o período, localize o cliente, escolha um veículo disponível e registre o pagamento para liberar a retirada.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  if (activeStep == 1) ...[
                    if (companies.isNotEmpty) ...[
                      _reservationStepCard(
                        context,
                        title: 'Locadora responsável',
                        icon: Icons.apartment_outlined,
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          value: companyId,
                          decoration: const InputDecoration(
                            labelText: 'Escolha a locadora',
                          ),
                          items: companies
                              .map(
                                (company) => DropdownMenuItem(
                                  value: company['id']?.toString(),
                                  child: Text(
                                    _text(company['name']),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (value) async {
                            setDialogState(() {
                              companyId = value;
                              selectedCompany = companies.firstWhere(
                                (company) => company['id']?.toString() == value,
                                orElse: () => <String, dynamic>{},
                              );
                              vehicleId = null;
                              selectedVehicle = null;
                              vehicles = [];
                              availabilityError = null;
                              selectedItemIds = <String>{};
                              protectionCode = 'basic';
                            });
                            await loadCatalog(setDialogState);
                          },
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    _reservationStepCard(
                      context,
                      title: '1. Período da locação',
                      icon: Icons.calendar_month_outlined,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.date_range_outlined),
                        label: Text(
                          period == null
                              ? 'Selecionar retirada e devolução'
                              : '${period!.start.day.toString().padLeft(2, '0')}/${period!.start.month.toString().padLeft(2, '0')} ${pickupTime?.format(context) ?? '--:--'} → ${period!.end.day.toString().padLeft(2, '0')}/${period!.end.month.toString().padLeft(2, '0')} ${returnTime?.format(context) ?? '--:--'}',
                        ),
                        onPressed: () async {
                          if (companyId == null || companyId!.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Escolha a locadora antes de informar o período.',
                                ),
                              ),
                            );
                            return;
                          }
                          final selected = await showDateRangePicker(
                            context: context,
                            firstDate: DateTime.now(),
                            lastDate: DateTime.now().add(
                              const Duration(days: 365),
                            ),
                            initialDateRange: period,
                          );
                          if (selected == null || !context.mounted) return;
                          final pickup = await showTimePicker(
                            context: context,
                            initialTime:
                                pickupTime ??
                                const TimeOfDay(hour: 9, minute: 0),
                            helpText: 'Hora de retirada',
                          );
                          if (pickup == null || !context.mounted) return;
                          final returned = await showTimePicker(
                            context: context,
                            initialTime: returnTime ?? pickup,
                            helpText: 'Hora de devolução',
                          );
                          if (returned == null || !context.mounted) return;
                          final start = DateTime(
                            selected.start.year,
                            selected.start.month,
                            selected.start.day,
                            pickup.hour,
                            pickup.minute,
                          );
                          final end = DateTime(
                            selected.end.year,
                            selected.end.month,
                            selected.end.day,
                            returned.hour,
                            returned.minute,
                          );
                          if (!end.isAfter(start)) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'A devolução deve ser posterior à retirada.',
                                ),
                              ),
                            );
                            return;
                          }
                          setDialogState(() {
                            period = selected;
                            pickupTime = pickup;
                            returnTime = returned;
                          });
                          await loadAvailability(
                            selected,
                            pickup,
                            returned,
                            setDialogState,
                          );
                        },
                      ),
                    ),
                    if (loadingAvailability)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: LinearProgressIndicator(),
                      )
                    else if (period != null && availabilityError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Não foi possível consultar a disponibilidade: $availabilityError',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      )
                    else if (period != null && vehicles.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text('Nenhum veículo livre neste período.'),
                      ),
                  ],
                  if (activeStep == 2) ...[
                    const SizedBox(height: 16),
                    const Divider(),
                    const SizedBox(height: 8),
                    TextField(
                      controller: customerQuery,
                      decoration: InputDecoration(
                        labelText:
                            'Buscar cliente por nome, CPF, e-mail ou telefone',
                        suffixIcon: searching
                            ? const Padding(
                                padding: EdgeInsets.all(12),
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              )
                            : IconButton(
                                tooltip: 'Buscar cliente',
                                icon: const Icon(Icons.search),
                                onPressed: () async {
                                  if (customerQuery.text.trim().length < 3) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Informe ao menos 3 caracteres.',
                                        ),
                                      ),
                                    );
                                    return;
                                  }
                                  setDialogState(() => searching = true);
                                  try {
                                    final rows = await _service.searchCustomers(
                                      query: customerQuery.text.trim(),
                                      token: token,
                                    );
                                    if (context.mounted) {
                                      setDialogState(
                                        () => customerResults = rows,
                                      );
                                    }
                                  } catch (error) {
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            'Busca indisponível: $error',
                                          ),
                                        ),
                                      );
                                    }
                                  } finally {
                                    if (context.mounted) {
                                      setDialogState(() => searching = false);
                                    }
                                  }
                                },
                              ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        icon: const Icon(Icons.person_add_alt_1_outlined),
                        label: const Text('Cadastrar novo cliente'),
                        onPressed: companyId == null
                            ? null
                            : () async {
                                final registered =
                                    await _showCustomerRegistrationDialog(
                                      companyId: companyId!,
                                      token: token,
                                    );
                                if (registered == null || !context.mounted)
                                  return;
                                setDialogState(() {
                                  customerId = registered['user_id']
                                      ?.toString();
                                  selectedCustomerProfile = registered;
                                  customerResults = [
                                    {
                                      'id': customerId,
                                      'name': registered['name'],
                                      'cpf': registered['cpf'],
                                      'email': registered['email'],
                                    },
                                  ];
                                });
                              },
                      ),
                    ),
                    if (customerResults.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: customerId,
                        decoration: const InputDecoration(
                          labelText: 'Cliente da reserva',
                        ),
                        items: customerResults
                            .map(
                              (customer) => DropdownMenuItem(
                                value: customer['id']?.toString(),
                                child: Text(
                                  '${_text(customer['name'])} · ${_text(customer['cpf'] ?? customer['email'])}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (value) async {
                          setDialogState(() {
                            customerId = value;
                            selectedCustomerProfile = null;
                          });
                          if (value == null || companyId == null) return;
                          try {
                            final profile = await _service.customerProfile(
                              companyId: companyId!,
                              customerId: value,
                              token: token,
                            );
                            if (context.mounted) {
                              setDialogState(
                                () => selectedCustomerProfile = profile,
                              );
                            }
                          } catch (error) {
                            if (context.mounted) {
                              final selected = customerResults
                                  .where(
                                    (customer) =>
                                        customer['id']?.toString() == value,
                                  )
                                  .toList();
                              if (selected.isNotEmpty) {
                                setDialogState(
                                  () => selectedCustomerProfile = {
                                    ...selected.first,
                                    'user_id': value,
                                    'has_cnh_document': false,
                                    'has_cnh_back_document': false,
                                    'cnh_document_is_pdf': false,
                                  },
                                );
                              }
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Este cliente ainda não possui cadastro de locação. Complete a CNH para continuar.',
                                  ),
                                ),
                              );
                            }
                          }
                        },
                      ),
                      if (selectedCustomerProfile != null) ...[
                        const SizedBox(height: 10),
                        _customerProfileSummary(
                          context,
                          profile: selectedCustomerProfile!,
                          companyId: companyId!,
                          customerId: customerId!,
                          token: token,
                          onComplete: () async {
                            final updated =
                                await _showCustomerRegistrationDialog(
                                  companyId: companyId!,
                                  token: token,
                                  initialCustomer: selectedCustomerProfile,
                                );
                            if (updated != null && context.mounted) {
                              setDialogState(
                                () => selectedCustomerProfile = updated,
                              );
                            }
                          },
                        ),
                      ],
                    ],
                  ],
                  if (activeStep == 3) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: vehicleId,
                      decoration: const InputDecoration(
                        labelText: 'Veículo disponível',
                      ),
                      items: vehicles
                          .map(
                            (vehicle) => DropdownMenuItem(
                              value: vehicle['id']?.toString(),
                              child: Text(
                                '${_text(vehicle['brand'])} ${_text(vehicle['model'])} · ${_text(vehicle['plate'])}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (value) => setDialogState(() {
                        vehicleId = value;
                        selectedVehicle = null;
                        for (final vehicle in vehicles) {
                          if (vehicle['id']?.toString() == value) {
                            selectedVehicle = vehicle;
                            break;
                          }
                        }
                      }),
                    ),
                    if (vehicleId != null) ...[
                      const SizedBox(height: 14),
                      _reservationStepCard(
                        context,
                        title: 'Proteção da locação',
                        icon: Icons.shield_outlined,
                        child: Column(
                          children: [
                            for (final option in protectionOptions())
                              RadioListTile<String>(
                                contentPadding: EdgeInsets.zero,
                                value: option['code']?.toString() ?? 'basic',
                                groupValue: protectionCode,
                                title: Text(
                                  _text(option['name'] ?? option['code']),
                                ),
                                subtitle: Text(
                                  '${_text(option['description'])} · R\$ ${((option['price_per_day'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}/dia',
                                ),
                                onChanged:
                                    option['mandatory'] == true &&
                                        option['code']?.toString() == 'basic'
                                    ? null
                                    : (value) => setDialogState(
                                        () => protectionCode = value ?? 'basic',
                                      ),
                              ),
                          ],
                        ),
                      ),
                      if (loadingCatalog)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: LinearProgressIndicator(),
                        ),
                      if (rentalItems.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _reservationStepCard(
                          context,
                          title: 'Itens adicionais',
                          icon: Icons.add_box_outlined,
                          child: Column(
                            children: [
                              for (final item in rentalItems)
                                CheckboxListTile(
                                  contentPadding: EdgeInsets.zero,
                                  value: selectedItemIds.contains(
                                    item['id']?.toString(),
                                  ),
                                  title: Text(_text(item['name'])),
                                  subtitle: Text(
                                    'R\$ ${((item['price_per_day'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}/dia',
                                  ),
                                  onChanged: (value) => setDialogState(() {
                                    final id = item['id']?.toString();
                                    if (id == null) return;
                                    if (value == true) {
                                      selectedItemIds = {
                                        ...selectedItemIds,
                                        id,
                                      };
                                    } else {
                                      selectedItemIds = {...selectedItemIds}
                                        ..remove(id);
                                    }
                                  }),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ],
                  if (activeStep == 4 &&
                      period != null &&
                      customerId != null &&
                      selectedCustomerProfile != null &&
                      vehicleId != null) ...[
                    const SizedBox(height: 12),
                    _reservationStepCard(
                      context,
                      title: '4. Resumo da reserva',
                      icon: Icons.receipt_long_outlined,
                      child: Text(
                        '${_text(selectedCustomerProfile!['name'])}\n'
                        '${_text(selectedVehicle?['brand'])} '
                        '${_text(selectedVehicle?['model'])}\n'
                        '${period!.start.day.toString().padLeft(2, '0')}/${period!.start.month.toString().padLeft(2, '0')} ${pickupTime?.format(context) ?? '--:--'} → '
                        '${period!.end.day.toString().padLeft(2, '0')}/${period!.end.month.toString().padLeft(2, '0')} ${returnTime?.format(context) ?? '--:--'}\n'
                        'Revise os dados antes de avançar para o pagamento.',
                      ),
                    ),
                    const SizedBox(height: 12),
                    _reservationStepCard(
                      context,
                      title: 'Tipo de registro',
                      icon: Icons.assignment_outlined,
                      child: SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(
                            value: 'reservation',
                            icon: Icon(Icons.verified_outlined),
                            label: Text('Reserva'),
                          ),
                          ButtonSegment(
                            value: 'pre_reservation',
                            icon: Icon(Icons.schedule_outlined),
                            label: Text('Pré-reserva'),
                          ),
                        ],
                        selected: {bookingKind},
                        onSelectionChanged: (value) =>
                            setDialogState(() => bookingKind = value.first),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Total estimado: R\$ ${estimateTotal().toStringAsFixed(2)}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                  if (activeStep == 5 && createdReservation != null) ...[
                    const SizedBox(height: 12),
                    _reservationStepCard(
                      context,
                      title: '5. Registrar pagamento',
                      icon: Icons.payments_outlined,
                      child: const Text(
                        'Selecione a modalidade recebida, informe parcelas e eventual acréscimo da maquininha para concluir a reserva.',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            if (activeStep > 1)
              OutlinedButton(
                onPressed: () => setDialogState(() => activeStep -= 1),
                child: const Text('Voltar'),
              ),
            FilledButton(
              onPressed: () async {
                final hasPeriod =
                    companyId != null &&
                    period != null &&
                    pickupTime != null &&
                    returnTime != null;
                if (activeStep == 1) {
                  if (!hasPeriod) return;
                  setDialogState(() => activeStep = 2);
                  return;
                }
                if (activeStep == 2) {
                  if (customerId == null ||
                      !hasCompleteDocuments(selectedCustomerProfile)) {
                    return;
                  }
                  setDialogState(() => activeStep = 3);
                  return;
                }
                if (activeStep == 3) {
                  if (vehicleId == null) return;
                  setDialogState(() => activeStep = 4);
                  return;
                }
                if (activeStep == 5) {
                  if (createdReservation == null) return;
                  final paid = await _showPaymentDialog(createdReservation!);
                  if (paid && dialogContext.mounted) {
                    Navigator.pop(dialogContext, true);
                  }
                  return;
                }
                if (!hasPeriod ||
                    customerId == null ||
                    !hasCompleteDocuments(selectedCustomerProfile) ||
                    vehicleId == null) {
                  return;
                }
                try {
                  final start = DateTime(
                    period!.start.year,
                    period!.start.month,
                    period!.start.day,
                    pickupTime!.hour,
                    pickupTime!.minute,
                  );
                  final end = DateTime(
                    period!.end.year,
                    period!.end.month,
                    period!.end.day,
                    returnTime!.hour,
                    returnTime!.minute,
                  );
                  createdReservation = await _service.reserve(
                    companyId: companyId!,
                    vehicleId: vehicleId!,
                    customerUserId: customerId,
                    start: start,
                    end: end,
                    token: token,
                    protectionCode: protectionCode,
                    paymentMode: paymentMode,
                    bookingKind: bookingKind,
                    extras: selectedItemIds.isEmpty
                        ? null
                        : {'item_ids': selectedItemIds.toList()},
                    termsAccepted: true,
                  );
                  createdReservationId = createdReservation?['id']?.toString();
                  if (dialogContext.mounted) {
                    setDialogState(() => activeStep = 5);
                    final paymentRecorded = await _showPaymentDialog(
                      createdReservation!,
                    );
                    if (paymentRecorded && dialogContext.mounted) {
                      Navigator.pop(dialogContext, true);
                    }
                  }
                } catch (error) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Não foi possível criar a reserva: $error',
                        ),
                      ),
                    );
                  }
                }
              },
              child: Text(switch (activeStep) {
                1 => 'Próximo: cliente e CNH',
                2 => 'Próximo: veículo',
                3 => 'Ver resumo',
                5 => 'Registrar pagamento',
                _ =>
                  bookingKind == 'pre_reservation'
                      ? 'Salvar pré-reserva'
                      : 'Avançar para pagamento',
              }),
            ),
          ],
        ),
      ),
    );
    if (created == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Registro salvo. Confira os dados e prossiga com o pagamento quando aplicável.',
          ),
        ),
      );
      setState(() => _future = _load());
      if (createdReservationId != null && createdReservation != null) {
        if (bookingKind == 'reservation' &&
            createdReservation!['approval_status']?.toString() == 'approved') {
          final paymentRecorded = await _showPaymentDialog(createdReservation!);
          if (paymentRecorded && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Pagamento registrado. O contrato pode ser aberto na reserva e aceito na retirada.',
                ),
              ),
            );
          }
        }
      }
    }
  }

  Future<Map<String, dynamic>?> _showCustomerRegistrationDialog({
    required String companyId,
    required String token,
    Map<String, dynamic>? initialCustomer,
  }) async {
    final formKey = GlobalKey<FormState>();
    final name = TextEditingController();
    final cpf = TextEditingController();
    final email = TextEditingController();
    final phone = TextEditingController();
    final cnhNumber = TextEditingController();
    if (initialCustomer != null) {
      name.text = initialCustomer['name']?.toString() ?? '';
      cpf.text = initialCustomer['cpf']?.toString() ?? '';
      email.text = initialCustomer['email']?.toString() ?? '';
      phone.text = initialCustomer['phone']?.toString() ?? '';
      cnhNumber.text = initialCustomer['cnh_number']?.toString() ?? '';
    }
    PlatformFile? cnhFront;
    PlatformFile? cnhBack;
    var cnhAsPdf = true;
    var consent = false;
    var saving = false;
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Cadastro do cliente para locação'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      initialCustomer == null
                          ? 'Informe os dados reais do condutor. A evidência fotográfica será registrada na vistoria de retirada, pelo operador, junto das fotos obrigatórias do veículo.'
                          : 'Complete ou atualize a documentação da locação. Os dados pessoais já cadastrados permanecem vinculados ao cliente.',
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: name,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Nome completo',
                      ),
                      validator: (value) =>
                          value == null ||
                              value.trim().split(RegExp(r'\s+')).length < 2
                          ? 'Informe nome e sobrenome'
                          : null,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: cpf,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'CPF'),
                      validator: (value) =>
                          (value?.replaceAll(RegExp(r'\D'), '').length ?? 0) ==
                              11
                          ? null
                          : 'Informe um CPF com 11 dígitos',
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: email,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'E-mail'),
                      validator: (value) =>
                          value != null &&
                              RegExp(
                                r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                              ).hasMatch(value.trim())
                          ? null
                          : 'Informe um e-mail válido',
                    ),
                    const SizedBox(height: 10),
                    CountryPhoneField(
                      controller: phone,
                      labelText: 'Telefone / WhatsApp',
                      required: true,
                      validator: (value) =>
                          (value?.replaceAll(RegExp(r'\D'), '').length ?? 0) >=
                              10
                          ? null
                          : 'Informe um telefone válido',
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: cnhNumber,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Número da CNH',
                      ),
                      validator: (value) =>
                          value == null || value.trim().length < 5
                          ? 'Informe o número da CNH'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: true, label: Text('PDF completo')),
                        ButtonSegment(
                          value: false,
                          label: Text('Fotos frente e verso'),
                        ),
                      ],
                      selected: {cnhAsPdf},
                      onSelectionChanged: saving
                          ? null
                          : (value) => setDialogState(() {
                              cnhAsPdf = value.first;
                              cnhFront = null;
                              cnhBack = null;
                            }),
                    ),
                    const SizedBox(height: 8),
                    if (cnhAsPdf || kIsWeb)
                      OutlinedButton.icon(
                        onPressed: saving
                            ? null
                            : () async {
                                final file = cnhAsPdf
                                    ? await _pickCnhPdf()
                                    : await _pickCnhImageFromSource(
                                        'frente',
                                        null,
                                      );
                                if (file != null && context.mounted) {
                                  setDialogState(() => cnhFront = file);
                                }
                              },
                        icon: Icon(
                          cnhFront == null
                              ? Icons.upload_file_outlined
                              : Icons.check_circle,
                        ),
                        label: Text(
                          cnhFront == null
                              ? (cnhAsPdf
                                    ? 'Anexar CNH completa em PDF'
                                    : 'Anexar frente da CNH')
                              : 'CNH selecionada: ${cnhFront!.name}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      )
                    else
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: saving
                                  ? null
                                  : () async {
                                      final file =
                                          await _pickCnhImageFromSource(
                                            'frente',
                                            ImageSource.camera,
                                          );
                                      if (file != null && context.mounted)
                                        setDialogState(() => cnhFront = file);
                                    },
                              icon: const Icon(Icons.camera_alt_outlined),
                              label: const Text('Câmera'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: saving
                                  ? null
                                  : () async {
                                      final file =
                                          await _pickCnhImageFromSource(
                                            'frente',
                                            ImageSource.gallery,
                                          );
                                      if (file != null && context.mounted)
                                        setDialogState(() => cnhFront = file);
                                    },
                              icon: const Icon(Icons.photo_library_outlined),
                              label: const Text('Galeria'),
                            ),
                          ),
                        ],
                      ),
                    if (!cnhAsPdf && !kIsWeb && cnhFront != null)
                      Text(
                        'Frente: ${cnhFront!.name}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (!cnhAsPdf) ...[
                      const SizedBox(height: 8),
                      if (kIsWeb)
                        OutlinedButton.icon(
                          onPressed: saving
                              ? null
                              : () async {
                                  final file = await _pickCnhImageFromSource(
                                    'verso',
                                    null,
                                  );
                                  if (file != null && context.mounted)
                                    setDialogState(() => cnhBack = file);
                                },
                          icon: Icon(
                            cnhBack == null
                                ? Icons.upload_file_outlined
                                : Icons.check_circle,
                          ),
                          label: Text(
                            cnhBack == null
                                ? 'Anexar verso da CNH'
                                : 'Verso: ${cnhBack!.name}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        )
                      else
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: saving
                                    ? null
                                    : () async {
                                        final file =
                                            await _pickCnhImageFromSource(
                                              'verso',
                                              ImageSource.camera,
                                            );
                                        if (file != null && context.mounted)
                                          setDialogState(() => cnhBack = file);
                                      },
                                icon: const Icon(Icons.camera_alt_outlined),
                                label: const Text('Câmera'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: saving
                                    ? null
                                    : () async {
                                        final file =
                                            await _pickCnhImageFromSource(
                                              'verso',
                                              ImageSource.gallery,
                                            );
                                        if (file != null && context.mounted)
                                          setDialogState(() => cnhBack = file);
                                      },
                                icon: const Icon(Icons.photo_library_outlined),
                                label: const Text('Galeria'),
                              ),
                            ),
                          ],
                        ),
                    ],
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: consent,
                      onChanged: saving
                          ? null
                          : (value) =>
                                setDialogState(() => consent = value ?? false),
                      title: const Text(
                        'Cliente consentiu com a vistoria de retirada',
                      ),
                      subtitle: const Text(
                        'A vistoria registra fotos do veículo e evidências necessárias para a execução da locação. Sem reconhecimento facial automático.',
                      ),
                    ),
                  ],
                ),
              ),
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
                      if (!(formKey.currentState?.validate() ?? false)) return;
                      if (cnhFront?.bytes == null ||
                          (!cnhAsPdf && cnhBack?.bytes == null) ||
                          !consent) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Anexe a CNH completa ou as fotos de frente e verso e registre o consentimento.',
                            ),
                          ),
                        );
                        return;
                      }
                      setDialogState(() => saving = true);
                      try {
                        final customer = await _service.registerCustomer(
                          companyId: companyId,
                          name: name.text,
                          cpf: cpf.text,
                          email: email.text,
                          phone: phone.text,
                          cnhNumber: cnhNumber.text,
                          faceCaptureConsent: consent,
                          token: token,
                        );
                        final customerId = customer['user_id']?.toString();
                        if (customerId == null) {
                          throw Exception('Cadastro sem identificador');
                        }
                        await _service.uploadCustomerCnh(
                          companyId: companyId,
                          customerId: customerId,
                          token: token,
                          fileName: cnhFront!.name,
                          bytes: cnhFront!.bytes!,
                          side: 'front',
                        );
                        if (!cnhAsPdf) {
                          await _service.uploadCustomerCnh(
                            companyId: companyId,
                            customerId: customerId,
                            token: token,
                            fileName: cnhBack!.name,
                            bytes: cnhBack!.bytes!,
                            side: 'back',
                          );
                        }
                        final completedProfile = await _service.customerProfile(
                          companyId: companyId,
                          customerId: customerId,
                          token: token,
                        );
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext, completedProfile);
                        }
                      } catch (error) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Não foi possível concluir o cadastro: $error',
                              ),
                            ),
                          );
                        }
                      } finally {
                        if (context.mounted) {
                          setDialogState(() => saving = false);
                        }
                      }
                    },
              child: const Text('Salvar cadastro e continuar'),
            ),
          ],
        ),
      ),
    );
  }

  Future<PlatformFile?> _pickCnhPdf() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
      withData: true,
    );
    return result?.files.isNotEmpty == true ? result!.files.first : null;
  }

  Widget _customerProfileSummary(
    BuildContext context, {
    required Map<String, dynamic> profile,
    required String companyId,
    required String customerId,
    required String token,
    required Future<void> Function() onComplete,
  }) {
    final hasFront = profile['has_cnh_document'] == true;
    final hasBack = profile['has_cnh_back_document'] == true;
    final pdf = profile['cnh_document_is_pdf'] == true;
    final complete = hasFront && (hasBack || pdf);
    final color = complete ? Colors.green : Theme.of(context).colorScheme.error;
    return Card(
      color: color.withValues(alpha: .08),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  complete
                      ? Icons.verified_user_outlined
                      : Icons.warning_amber_outlined,
                  color: color,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _text(profile['name']),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'CPF: ${_text(profile['cpf'])} · CNH: ${_text(profile['cnh_number'])}',
            ),
            const SizedBox(height: 8),
            if (hasFront) ...[
              SizedBox(
                height: 96,
                width: 148,
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  child: pdf
                      ? const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.picture_as_pdf_outlined, size: 34),
                              SizedBox(height: 4),
                              Text('CNH completa em PDF'),
                            ],
                          ),
                        )
                      : FutureBuilder<List<int>>(
                          future: _service.customerVerificationBytes(
                            companyId: companyId,
                            customerId: customerId,
                            kind: 'cnh',
                            token: token,
                          ),
                          builder: (context, snapshot) {
                            if (snapshot.hasData) {
                              return Image.memory(
                                Uint8List.fromList(snapshot.data!),
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => const Center(
                                  child: Icon(Icons.badge_outlined),
                                ),
                              );
                            }
                            if (snapshot.hasError) {
                              return const Center(
                                child: Icon(Icons.broken_image_outlined),
                              );
                            }
                            return const Center(
                              child: SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ),
              const SizedBox(height: 8),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Chip(
                  avatar: Icon(
                    pdf ? Icons.picture_as_pdf_outlined : Icons.badge_outlined,
                  ),
                  label: Text(
                    !hasFront
                        ? 'CNH pendente'
                        : pdf
                        ? 'CNH em PDF anexada'
                        : 'Frente da CNH anexada',
                  ),
                ),
                if (!pdf)
                  Chip(
                    avatar: Icon(
                      hasBack
                          ? Icons.check_circle_outline
                          : Icons.pending_outlined,
                    ),
                    label: Text(hasBack ? 'Verso anexado' : 'Verso pendente'),
                  ),
              ],
            ),
            if (!complete) ...[
              const SizedBox(height: 8),
              Text(
                'Complete a CNH antes de criar a reserva. Isso evita uma falha somente ao final do atendimento.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              TextButton.icon(
                onPressed: () => onComplete(),
                icon: const Icon(Icons.upload_file_outlined),
                label: const Text('Completar documentação'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<PlatformFile?> _pickCnhImage(String side) async {
    if (kIsWeb) {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        withData: true,
      );
      return result?.files.isNotEmpty == true ? result!.files.first : null;
    }
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: Text('Fotografar $side da CNH'),
              subtitle: const Text(
                'Posicione o documento dentro do enquadramento',
              ),
              onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Escolher imagem do aparelho'),
              onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return null;
    final image = await ImagePicker().pickImage(
      source: source,
      imageQuality: 82,
      maxWidth: 1800,
    );
    if (image == null) return null;
    final bytes = await image.readAsBytes();
    return PlatformFile(name: image.name, size: bytes.length, bytes: bytes);
  }

  Future<PlatformFile?> _pickCnhImageFromSource(
    String side,
    ImageSource? source,
  ) async {
    if (source == null) {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        withData: true,
      );
      return result?.files.isNotEmpty == true ? result!.files.first : null;
    }
    final image = await ImagePicker().pickImage(
      source: source,
      imageQuality: 82,
      maxWidth: 1800,
    );
    if (image == null) return null;
    final bytes = await image.readAsBytes();
    return PlatformFile(name: image.name, size: bytes.length, bytes: bytes);
  }

  Widget _assistantProgress(BuildContext context, int activeStep) =>
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _ReservationProgressItem(
              number: '1',
              label: 'Período',
              completed: activeStep > 1,
              active: activeStep == 1,
            ),
            SizedBox(width: 20, child: Divider()),
            _ReservationProgressItem(
              number: '2',
              label: 'Cliente e CNH',
              completed: activeStep > 2,
              active: activeStep == 2,
            ),
            SizedBox(width: 20, child: Divider()),
            _ReservationProgressItem(
              number: '3',
              label: 'Veículo',
              completed: activeStep > 3,
              active: activeStep == 3,
            ),
            SizedBox(width: 20, child: Divider()),
            _ReservationProgressItem(
              number: '4',
              label: 'Resumo',
              completed: activeStep > 4,
              active: activeStep == 4,
            ),
            SizedBox(width: 20, child: Divider()),
            _ReservationProgressItem(
              number: '5',
              label: 'Pagamento',
              completed: activeStep > 5,
              active: activeStep == 5,
            ),
            SizedBox(width: 20, child: Divider()),
            _ReservationProgressItem(
              number: '6',
              label: 'Contrato e retirada',
              active: activeStep == 6,
            ),
          ],
        ),
      );

  Widget _reservationStepCard(
    BuildContext context, {
    required String title,
    required IconData icon,
    required Widget child,
  }) => Card(
    margin: EdgeInsets.zero,
    color: Theme.of(context).colorScheme.surfaceContainerLowest,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                icon,
                size: 18,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    ),
  );

  Widget _contractStatusChip({required String label, required bool accepted}) =>
      Chip(
        avatar: Icon(
          accepted ? Icons.check_circle : Icons.schedule_outlined,
          color: accepted ? Colors.green.shade700 : Colors.orange.shade800,
          size: 18,
        ),
        label: Text('$label: ${accepted ? 'aceite registrado' : 'aguardando'}'),
      );

  Future<void> _printOrShareContract(
    Map<String, dynamic> contract,
    String reservationId,
    Map<String, dynamic>? reservation,
  ) async {
    final document = pw.Document();
    final number = _reservationNumber({'id': reservationId});
    document.addPage(
      pw.MultiPage(
        build: (_) => [
          pw.Text(
            'Contrato de locação · $number',
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 12),
          pw.Text(
            'Resumo da reserva',
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          ),
          pw.Text('Locadora: ${_text(reservation?['company_name'])}'),
          pw.SizedBox(height: 8),
          pw.Text(
            'Dados do cliente',
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          ),
          pw.Text('Nome: ${_text(reservation?['customer_name'])}'),
          pw.Text('CPF: ${_text(reservation?['customer_cpf'])}'),
          pw.Text('E-mail: ${_text(reservation?['customer_email'])}'),
          pw.Text('Telefone: ${_text(reservation?['customer_phone'])}'),
          pw.SizedBox(height: 8),
          pw.Text('Veículo: ${_text(reservation?['vehicle_name'])}'),
          pw.Text(
            'Período: ${_text(reservation?['start_date'])} a ${_text(reservation?['end_date'])}',
          ),
          pw.Text(
            'Valor total: R\$ ${_text(reservation?['final_total'] ?? reservation?['total_price'])}',
          ),
          pw.Text(
            'Cobertura selecionada: ${_protectionLabel(_text(reservation?['protection_code']))}',
          ),
          pw.Text(
            'Forma de pagamento: ${_paymentMethodLabel(_text(reservation?['payment_method']))}',
          ),
          pw.SizedBox(height: 16),
          pw.Text(
            contract['terms_text']?.toString() ?? 'Termos não informados.',
          ),
          pw.SizedBox(height: 24),
          pw.Text('Documento gerado pelo ServiceHub.'),
        ],
      ),
    );
    await Printing.layoutPdf(
      name: 'contrato-locacao-$number.pdf',
      onLayout: (_) async => document.save(),
    );
  }

  Widget _metricCard(
    BuildContext context, {
    required double width,
    required IconData icon,
    required String label,
    required int value,
    required Color color,
  }) => SizedBox(
    width: width,
    child: Card(
      color: color.withValues(alpha: .08),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: color.withValues(alpha: .15),
              foregroundColor: color,
              child: Icon(icon),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: Theme.of(context).textTheme.labelLarge),
                  Text(
                    '$value',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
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

  Widget _filterChip(String value, String label) => ChoiceChip(
    label: Text(label),
    selected: _selectedFilter == value,
    onSelected: (_) => setState(() => _selectedFilter = value),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Reservas da locadora'),
        actions: [
          IconButton(
            tooltip: 'Criar reserva assistida',
            onPressed: _showCreateReservationDialog,
            icon: const Icon(Icons.add_circle_outline),
          ),
          IconButton(
            tooltip: 'Atualizar',
            onPressed: () => setState(() => _future = _load()),
            icon: const Icon(Icons.refresh),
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
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Não foi possível carregar as reservas.\n${snapshot.error}',
                ),
              ),
            );
          }
          final reservations = snapshot.data ?? const <Map<String, dynamic>>[];
          if (reservations.isEmpty) {
            return const Center(
              child: Text('Nenhuma reserva de locação encontrada.'),
            );
          }
          final visibleReservations = reservations
              .where(_matchesFilter)
              .toList(growable: false);
          final awaitingApproval = _countBy(
            reservations,
            (item) => item['approval_status']?.toString() == 'pending_approval',
          );
          final awaitingPayment = _countBy(
            reservations,
            (item) =>
                item['status']?.toString() == 'pending' &&
                item['approval_status']?.toString() == 'approved',
          );
          final readyForPickup = _countBy(
            reservations,
            (item) => item['status']?.toString() == 'confirmed',
          );
          final inRental = _countBy(
            reservations,
            (item) => item['status']?.toString() == 'checked_in',
          );
          return RefreshIndicator(
            onRefresh: () async => setState(() => _future = _load()),
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: visibleReservations.length + 1,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Central de reservas',
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Crie, acompanhe o pagamento e libere veículos somente após a vistoria.',
                      ),
                      const SizedBox(height: 16),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final width = constraints.maxWidth >= 900
                              ? (constraints.maxWidth - 36) / 4
                              : constraints.maxWidth >= 560
                              ? (constraints.maxWidth - 12) / 2
                              : constraints.maxWidth;
                          return Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              _metricCard(
                                context,
                                width: width,
                                icon: Icons.rule_folder_outlined,
                                label: 'Aguardando aceite',
                                value: awaitingApproval,
                                color: Colors.orange,
                              ),
                              _metricCard(
                                context,
                                width: width,
                                icon: Icons.payments_outlined,
                                label: 'Aguardando pagamento',
                                value: awaitingPayment,
                                color: Colors.blue,
                              ),
                              _metricCard(
                                context,
                                width: width,
                                icon: Icons.key_outlined,
                                label: 'Prontas para retirada',
                                value: readyForPickup,
                                color: Colors.green,
                              ),
                              _metricCard(
                                context,
                                width: width,
                                icon: Icons.directions_car_filled_outlined,
                                label: 'Em locação',
                                value: inRental,
                                color: Colors.indigo,
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _filterChip('all', 'Todas'),
                          _filterChip('approval', 'Aguardando aceite'),
                          _filterChip('payment', 'Aguardando pagamento'),
                          _filterChip('confirmed', 'Prontas para retirada'),
                          _filterChip('rental', 'Em locação'),
                        ],
                      ),
                      if (visibleReservations.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 32),
                          child: Center(
                            child: Text('Nenhuma reserva neste filtro.'),
                          ),
                        ),
                    ],
                  );
                }
                final reservation = visibleReservations[index - 1];
                final status = _text(reservation['status']);
                final vehicle = reservation['vehicle'] as Map<String, dynamic>?;
                final vehicleName = _text(reservation['vehicle_name']) != '—'
                    ? _text(reservation['vehicle_name'])
                    : vehicle == null
                    ? _text(reservation['vehicle_id'])
                    : '${_text(vehicle['brand'])} ${_text(vehicle['model'])}'
                          .trim();
                final id = _text(reservation['id']);
                final canPay =
                    status == 'pending' &&
                    reservation['approval_status']?.toString() == 'approved' &&
                    reservation['payment_status'] != 'paid';
                final canCancel = status == 'pending' || status == 'confirmed';
                final canConfirm =
                    status == 'pending' &&
                    reservation['approval_status']?.toString() == 'approved' &&
                    reservation['payment_status']?.toString() ==
                        'reservation_fee_paid';
                final canApprove =
                    status == 'pending' &&
                    reservation['approval_status']?.toString() ==
                        'pending_approval';
                final operation = status == 'confirmed'
                    ? 'checkin'
                    : status == 'checked_in'
                    ? 'checkout'
                    : null;
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const CircleAvatar(
                            child: Icon(Icons.directions_car_outlined),
                          ),
                          title: Text(
                            'Reserva ${_reservationNumber(reservation)}',
                          ),
                          subtitle: Text(
                            'Veículo: $vehicleName\n'
                            'Locadora: ${_text(reservation['company_name'])}\n'
                            'Período: ${_text(reservation['start_date'])} → ${_text(reservation['end_date'])}\n'
                            'Total: R\$ ${_text(reservation['final_total'] ?? reservation['total_price'])}\n'
                            'Pagamento: ${_statusLabel(_text(reservation['payment_status']))}',
                          ),
                          isThreeLine: true,
                          trailing: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Chip(label: Text(_statusLabel(status))),
                              if (canApprove)
                                Text(
                                  _approvalLabel(
                                    reservation['approval_status'].toString(),
                                  ),
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                            ],
                          ),
                        ),
                        if (canPay ||
                            canApprove ||
                            canCancel ||
                            operation != null ||
                            canConfirm)
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (canPay)
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      _showPaymentDialog(reservation),
                                  icon: const Icon(Icons.payments_outlined),
                                  label: const Text('Confirmar pagamento'),
                                ),
                              if (canApprove)
                                FilledButton.icon(
                                  onPressed: () => _action(id, 'approve'),
                                  icon: const Icon(Icons.task_alt_outlined),
                                  label: const Text('Aceitar reserva'),
                                ),
                              if (canCancel)
                                TextButton.icon(
                                  onPressed: () => _action(id, 'cancel'),
                                  icon: const Icon(Icons.cancel_outlined),
                                  label: const Text('Cancelar'),
                                ),
                              if (operation != null)
                                FilledButton.icon(
                                  onPressed: () => _action(
                                    id,
                                    operation,
                                    reservation: reservation,
                                  ),
                                  icon: Icon(
                                    operation == 'checkin'
                                        ? Icons.login
                                        : Icons.logout,
                                  ),
                                  label: Text(
                                    operation == 'checkin'
                                        ? (_role == 'customer'
                                              ? 'Foto de check-in'
                                              : 'Check-in do veículo')
                                        : 'Checkout',
                                  ),
                                ),
                              if (canConfirm)
                                FilledButton.icon(
                                  onPressed: () => _action(id, 'confirm'),
                                  icon: const Icon(Icons.verified_outlined),
                                  label: const Text('Confirmar reserva'),
                                ),
                            ],
                          ),
                        if (reservation['payment_status'] ==
                            'method_registered')
                          const Padding(
                            padding: EdgeInsets.only(top: 6),
                            child: Text(
                              'Forma de pagamento registrada. A confirmação financeira será habilitada com a integração de pagamentos.',
                              style: TextStyle(
                                color: Colors.orange,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () =>
                              _showContract(id, reservation: reservation),
                          icon: const Icon(Icons.description_outlined),
                          label: const Text('Ver contrato e aceite'),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
