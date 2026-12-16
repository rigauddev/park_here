import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart' as pdf;
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';

class CustomerBoardingPassPage extends StatefulWidget {
  final Map<String, dynamic> reservation;

  const CustomerBoardingPassPage({super.key, required this.reservation});

  @override
  State<CustomerBoardingPassPage> createState() =>
      _CustomerBoardingPassPageState();
}

class _CustomerBoardingPassPageState extends State<CustomerBoardingPassPage> {
  Map<String, dynamic>? _pass;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _issue();
  }

  Future<void> _issue() async {
    try {
      final token = (await LocalStorageService().getTokens())['access'];
      final departureId = widget.reservation['departure_id']?.toString();
      final participants = (widget.reservation['participants'] as List? ?? [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      final currentEmail = (await LocalStorageService()
          .getTokens())['user_email'];
      final participant = participants.firstWhere(
        (item) =>
            item['email']?.toString().toLowerCase() ==
            currentEmail?.toLowerCase(),
        orElse: () => participants.isNotEmpty ? participants.first : {},
      );
      final participantId = participant['id']?.toString();
      if (token == null || departureId == null || participantId == null) {
        throw Exception('Cartão de embarque ainda não está disponível.');
      }
      final result = await ApiService().postAuthorized(
        '/tourism/departures/$departureId/participants/$participantId/boarding-pass',
        const {},
        token,
      );
      if (!mounted) return;
      setState(() => _pass = result);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _print() async {
    final pass = _pass;
    if (pass == null) return;
    final number = widget.reservation['reservation_number'] ?? 'Reserva';
    final partner = widget.reservation['partner_name'] ?? 'Parceiro';
    final service = widget.reservation['service_name'] ?? 'Passeio';
    final qr =
        pass['qr_payload']?.toString() ?? pass['boarding_url']?.toString();
    if (qr == null) return;
    final logoBytes = await rootBundle.load(
      'assets/branding/servicehub_icon_launcher.png',
    );
    await Printing.layoutPdf(
      onLayout: (_) async {
        final document = pw.Document();
        final logo = pw.MemoryImage(logoBytes.buffer.asUint8List());
        document.addPage(
          pw.Page(
            pageFormat: const pdf.PdfPageFormat(419, 595),
            build: (_) => pw.Container(
              padding: const pw.EdgeInsets.all(22),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: pdf.PdfColors.blue900, width: 2),
                borderRadius: pw.BorderRadius.circular(14),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Row(
                    children: [
                      pw.Image(logo, width: 42, height: 42),
                      pw.SizedBox(width: 10),
                      pw.Text(
                        'ServiceHub',
                        style: pw.TextStyle(
                          fontSize: 24,
                          fontWeight: pw.FontWeight.bold,
                          color: pdf.PdfColors.blue900,
                        ),
                      ),
                    ],
                  ),
                  pw.Text(
                    partner,
                    style: const pw.TextStyle(
                      fontSize: 11,
                      color: pdf.PdfColors.grey700,
                    ),
                  ),
                  pw.SizedBox(height: 18),
                  pw.Text(
                    'CARTÃO DE EMBARQUE',
                    style: pw.TextStyle(
                      fontSize: 14,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Divider(),
                  pw.Text('Reserva: $number'),
                  pw.Text('Passeio: $service'),
                  pw.SizedBox(height: 14),
                  pw.Center(
                    child: pw.BarcodeWidget(
                      barcode: pw.Barcode.qrCode(),
                      data: qr,
                      width: 150,
                      height: 150,
                    ),
                  ),
                  pw.SizedBox(height: 12),
                  pw.Text(
                    'Apresente este QR Code no embarque. Válido por 24 horas.',
                    style: const pw.TextStyle(fontSize: 9),
                  ),
                ],
              ),
            ),
          ),
        );
        return Uint8List.fromList(await document.save());
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Cartão de embarque')),
      body: Center(
        child: _loading
            ? const CircularProgressIndicator()
            : _error != null
            ? Padding(padding: const EdgeInsets.all(24), child: Text(_error!))
            : _pass == null
            ? const Text('Cartão indisponível')
            : ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        children: [
                          if ((widget.reservation['partner_logo_url']
                                      ?.toString() ??
                                  '')
                              .isNotEmpty)
                            Image.network(
                              widget.reservation['partner_logo_url'].toString(),
                              height: 48,
                              errorBuilder: (_, __, ___) =>
                                  const SizedBox.shrink(),
                            ),
                          const Icon(
                            Icons.confirmation_number_outlined,
                            size: 48,
                            color: Colors.blue,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'ServiceHub',
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            widget.reservation['partner_name']?.toString() ??
                                'Parceiro',
                          ),
                          const Divider(height: 28),
                          Text(
                            widget.reservation['service_name']?.toString() ??
                                'Passeio',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 18,
                            ),
                          ),
                          Text(
                            'Reserva ${widget.reservation['reservation_number'] ?? ''}',
                          ),
                          const SizedBox(height: 18),
                          QrImageView(
                            data:
                                _pass!['qr_payload']?.toString() ??
                                _pass!['boarding_url'].toString(),
                            size: 220,
                          ),
                          const SizedBox(height: 10),
                          const Text('Apresente este QR Code no embarque.'),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: _print,
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('Abrir cartão em PDF'),
                  ),
                ],
              ),
      ),
    );
  }
}
