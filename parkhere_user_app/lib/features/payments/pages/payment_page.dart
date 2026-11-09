import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../account/pages/wallet_page.dart';
import '../../account/models/account_models.dart';
import '../../account/providers/account_provider.dart';
import '../../auth/providers/auth_provider.dart';
import '../../../core/i18n/app_localizations.dart';
import '../../../core/services/location_service.dart';
import '../../../core/widgets/api_feedback.dart';
import '../model/payment_method_enum.dart';
import '../model/payment_result.dart';
import '../services/payment_service.dart';

class PaymentPage extends ConsumerStatefulWidget {
  final double amount;
  final String? reservationId;
  final String? featureRequestId;
  final String paymentPurpose;
  final bool checkoutPayment;
  final bool payNow;
  final bool requireParkingLocation;
  final List<Map<String, dynamic>> contractedModules;
  final FutureOr<void> Function() onPaymentSuccess;

  const PaymentPage({
    super.key,
    required this.amount,
    this.reservationId,
    this.featureRequestId,
    this.paymentPurpose = 'reservation',
    this.checkoutPayment = false,
    required this.payNow,
    this.requireParkingLocation = false,
    this.contractedModules = const [],
    required this.onPaymentSuccess,
  });

  @override
  ConsumerState<PaymentPage> createState() => _PaymentPageState();
}

class _PaymentPageState extends ConsumerState<PaymentPage> {
  PaymentMethod? _selectedMethod;
  final cvvController = TextEditingController();
  bool _isLoading = false;
  Map<String, dynamic>? _quote;

  @override
  void initState() {
    super.initState();
    _loadQuote();
  }

  Future<void> _loadQuote() async {
    final reservationId = widget.reservationId;
    final token = ref.read(authProvider).accessToken;
    if (reservationId == null || token == null || widget.checkoutPayment) {
      return;
    }
    try {
      final quote = await PaymentService().reservationQuote(
        reservationId,
        token,
      );
      if (mounted) setState(() => _quote = quote);
    } catch (_) {
      // The payment page can still use the reservation total if the quote is unavailable.
    }
  }

  @override
  void dispose() {
    cvvController.dispose();
    super.dispose();
  }

  Future<void> _processPayment() async {
    final account = ref.read(accountProvider);
    final activeMethod = account.activePaymentMethod;

    final paymentMethod = activeMethod == null
        ? null
        : _selectedMethod ?? _mapMethod(activeMethod.type);

    if (activeMethod == null || paymentMethod == null) {
      await ApiFeedback.show(context, 'Selecione um método de pagamento.');
      return;
    }

    if (_requiresCvv(activeMethod) && cvvController.text.trim().length < 3) {
      await ApiFeedback.show(context, 'Informe o CVV para continuar.');
      return;
    }

    setState(() => _isLoading = true);

    try {
      final accessToken = ref.read(authProvider).accessToken;
      if (accessToken == null) {
        throw Exception("Sessao expirada. Entre novamente.");
      }

      double? latitude;
      double? longitude;
      if (widget.requireParkingLocation) {
        final position = await LocationService().getCurrentLocation();
        latitude = position.latitude;
        longitude = position.longitude;
      }
      final result = widget.featureRequestId != null
          ? await PaymentService().processFeaturePayment(
              requestId: widget.featureRequestId!,
              amount: widget.amount,
              method: paymentMethod,
              accessToken: accessToken,
            )
          : await PaymentService().processPayment(
              amount: widget.amount,
              method: paymentMethod,
              accessToken: accessToken,
              reservationId: widget.reservationId,
              purpose: widget.paymentPurpose,
              latitude: latitude,
              longitude: longitude,
            );

      if (result.success) {
        if (!mounted) return;
        await widget.onPaymentSuccess();
        if (!mounted) return;
        await Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => PaymentReceiptPage(
              result: result,
              reservationId: widget.reservationId,
            ),
          ),
        );
        if (mounted) Navigator.pop(context, true);
      } else {
        throw Exception("Pagamento recusado");
      }
    } catch (e) {
      if (!mounted) return;
      await ApiFeedback.show(context, 'Erro: ${e.toString()}');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final en = context.strings.isEnglish;
    final account = ref.watch(accountProvider);
    final activeMethod = account.activePaymentMethod;

    return Scaffold(
      appBar: AppBar(title: const Text("Pagamento")),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              if (!account.hasActivePaymentMethod)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF7E6),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        "Cadastre uma forma de pagamento para continuar.",
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const WalletPage(),
                            ),
                          );
                        },
                        icon: const Icon(Icons.account_balance_wallet),
                        label: const Text("Abrir carteira"),
                      ),
                    ],
                  ),
                ),
              if (activeMethod != null) ...[
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.account_balance_wallet),
                    title: Text(activeMethod.label),
                    subtitle: Text(_activeMethodDescription(activeMethod)),
                    trailing: TextButton(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const WalletPage()),
                        );
                      },
                      child: const Text("Trocar"),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (_requiresCvv(activeMethod))
                  TextField(
                    controller: cvvController,
                    onChanged: (_) => setState(() {}),
                    keyboardType: TextInputType.number,
                    obscureText: true,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(4),
                    ],
                    decoration: const InputDecoration(
                      labelText: "CVV",
                      prefixIcon: Icon(Icons.lock_outline),
                    ),
                  ),
                const SizedBox(height: 18),
              ],

              if ((_selectedMethod ??
                      (activeMethod == null
                          ? null
                          : _mapMethod(activeMethod.type))) ==
                  PaymentMethod.pix)
                Card(
                  color: const Color(0xFFEAFBFF),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        const Text('QR Code Pix / Pix QR Code'),
                        QrImageView(
                          data:
                              'servicehub://pix/${widget.reservationId ?? widget.amount}',
                          size: 150,
                        ),
                        const Text('Validade: 15:00 / Valid for 15:00'),
                        TextButton.icon(
                          onPressed: () => Clipboard.setData(
                            ClipboardData(
                              text:
                                  'servicehub://pix/${widget.reservationId ?? widget.amount}',
                            ),
                          ),
                          icon: const Icon(Icons.copy),
                          label: const Text('Copiar código / Copy code'),
                        ),
                      ],
                    ),
                  ),
                ),

              Text(
                widget.checkoutPayment
                    ? (widget.paymentPurpose == 'checkout_excess'
                          ? 'Pagamento do excedente de permanência'
                          : 'Pagamento pendente para liberar o checkout')
                    : widget.payNow
                    ? "Pagamento necessário para iniciar"
                    : "Pagamento no checkout",
                style: const TextStyle(fontSize: 18),
              ),

              const SizedBox(height: 20),

              Text(
                "Valor: R\$ ${widget.amount.toStringAsFixed(2)}",
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (widget.contractedModules.isNotEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          en
                              ? 'Partner module summary'
                              : 'Resumo dos módulos do parceiro',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        for (final module in widget.contractedModules)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              module['is_enabled'] == true
                                  ? Icons.check_circle_outline
                                  : Icons.lock_outline,
                            ),
                            title: Text(module['name'] as String? ?? ''),
                            subtitle: Text(
                              '${module['is_enabled'] == true ? (en ? 'Already enabled' : 'Já contratado/liberado') : (en ? 'Included in this request' : 'Incluído nesta solicitação')} · '
                              '${en ? 'Amount' : 'Valor'}: R\$ ${((module['amount'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}',
                            ),
                          ),
                        const Divider(),
                        Text(
                          en
                              ? 'Total for this purchase: the amount above. The server recalculates the final charge.'
                              : 'Total desta contratação: o valor acima. A cobrança final é recalculada pelo servidor.',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
              if (_quote != null && !widget.checkoutPayment)
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        title: const Text('Resumo da reserva'),
                        trailing: Text(
                          'R\$ ${_money(_quote!['reservation_amount'])}',
                        ),
                      ),
                      ListTile(
                        title: const Text('Taxa do usuário'),
                        trailing: Text(
                          'R\$ ${_money(_quote!['customer_fee_amount'])}',
                        ),
                      ),
                      ListTile(
                        title: const Text('Taxa do estabelecimento'),
                        trailing: Text(
                          'R\$ ${_money(_quote!['establishment_fee_amount'])}',
                        ),
                      ),
                      ListTile(
                        title: const Text('Total'),
                        trailing: Text(
                          'R\$ ${_money(_quote!['total_amount'])}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
              if (widget.reservationId != null) ...[
                const SizedBox(height: 8),
                const Text(
                  "Pagamento via Mercado Pago preparado com split ServiceHub/parceiro.",
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFF55708F)),
                ),
              ],

              const SizedBox(height: 30),

              if (activeMethod != null)
                SegmentedButton<PaymentMethod>(
                  segments: [
                    if (activeMethod.type == WalletMethodType.pix)
                      const ButtonSegment(
                        value: PaymentMethod.pix,
                        label: Text("Pix"),
                        icon: Icon(Icons.qr_code_2),
                      ),
                    if (activeMethod.type == WalletMethodType.creditCard)
                      const ButtonSegment(
                        value: PaymentMethod.creditCard,
                        label: Text("Credito"),
                        icon: Icon(Icons.credit_card),
                      ),
                    if (activeMethod.type == WalletMethodType.debitCard)
                      const ButtonSegment(
                        value: PaymentMethod.debitCard,
                        label: Text("Debito"),
                        icon: Icon(Icons.payment),
                      ),
                  ],
                  selected: {_selectedMethod ?? _mapMethod(activeMethod.type)},
                  onSelectionChanged: (value) {
                    setState(() => _selectedMethod = value.first);
                  },
                ),

              const SizedBox(height: 20),

              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed:
                      _isLoading ||
                          activeMethod == null ||
                          !account.hasActivePaymentMethod ||
                          (_requiresCvv(activeMethod) &&
                              cvvController.text.trim().length < 3)
                      ? null
                      : _processPayment,
                  child: _isLoading
                      ? const CircularProgressIndicator(color: Colors.white)
                      : const Text("Realizar pagamento"),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _requiresCvv(WalletMethodModel method) {
    return method.type == WalletMethodType.creditCard ||
        method.type == WalletMethodType.debitCard;
  }

  PaymentMethod _mapMethod(WalletMethodType type) {
    switch (type) {
      case WalletMethodType.creditCard:
        return PaymentMethod.creditCard;
      case WalletMethodType.debitCard:
        return PaymentMethod.debitCard;
      case WalletMethodType.pix:
        return PaymentMethod.pix;
    }
  }

  String _activeMethodDescription(WalletMethodModel method) {
    switch (method.type) {
      case WalletMethodType.creditCard:
        return "Cartao de credito | CVV solicitado agora";
      case WalletMethodType.debitCard:
        return "Cartao de debito | CVV solicitado agora";
      case WalletMethodType.pix:
        return method.pixKey ?? "Pix cadastrado";
    }
  }

  String _money(dynamic value) =>
      ((value as num?)?.toDouble() ?? widget.amount).toStringAsFixed(2);
}

class PaymentReceiptPage extends StatelessWidget {
  final PaymentResult result;
  final String? reservationId;

  const PaymentReceiptPage({
    super.key,
    required this.result,
    required this.reservationId,
  });

  String get _methodLabel => switch (result.method) {
    'pix' => 'Pix',
    'credit_card' => 'Cartão de crédito',
    'debit_card' => 'Cartão de débito',
    'cash' => 'Dinheiro',
    _ => result.method,
  };

  Future<List<int>> _pdfBytes() async {
    final document = pw.Document();
    document.addPage(
      pw.Page(
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              'ServiceHub — Comprovante de pagamento',
              style: pw.TextStyle(fontSize: 18),
            ),
            pw.SizedBox(height: 18),
            pw.Text('Transação: ${result.transactionId}'),
            pw.Text('Reserva: ${reservationId ?? 'não informada'}'),
            pw.Text('Método: $_methodLabel'),
            pw.Text('Valor: R\$ ${result.amount.toStringAsFixed(2)}'),
            pw.Text('Status: Pagamento confirmado'),
          ],
        ),
      ),
    );
    return document.save();
  }

  Future<void> _share() async {
    await Printing.sharePdf(
      bytes: Uint8List.fromList(await _pdfBytes()),
      filename: 'comprovante-servicehub-${result.transactionId}.pdf',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Comprovante de pagamento')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  const Icon(Icons.check_circle, color: Colors.green, size: 58),
                  const SizedBox(height: 12),
                  const Text(
                    'Pagamento confirmado',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 18),
                  _ReceiptRow(
                    label: 'Valor',
                    value: 'R\$ ${result.amount.toStringAsFixed(2)}',
                  ),
                  _ReceiptRow(label: 'Método', value: _methodLabel),
                  _ReceiptRow(label: 'Reserva', value: reservationId ?? '—'),
                  _ReceiptRow(label: 'Transação', value: result.transactionId),
                  if (result.isSimulated)
                    const Padding(
                      padding: EdgeInsets.only(top: 14),
                      child: Text(
                        'Pagamento simulado para homologação.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: _share,
            icon: const Icon(Icons.ios_share),
            label: const Text('Exportar ou compartilhar PDF'),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Concluir'),
          ),
        ],
      ),
    );
  }
}

class _ReceiptRow extends StatelessWidget {
  final String label;
  final String value;

  const _ReceiptRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label),
        Flexible(child: Text(value, textAlign: TextAlign.right)),
      ],
    ),
  );
}
