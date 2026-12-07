import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/widgets/api_feedback.dart';
import '../../../core/widgets/form_input_formatters.dart';
import '../../../core/i18n/app_localizations.dart';
import '../providers/auth_provider.dart';

enum RegisterAccountType { customer, partner }

enum PartnerServiceType {
  parking,
  vehicleRental,
  sportsField,
  tourGuide,
  tourismCompany,
  affiliate,
}

class RegisterPage extends ConsumerStatefulWidget {
  final RegisterAccountType initialType;

  const RegisterPage({
    super.key,
    this.initialType = RegisterAccountType.customer,
  });

  @override
  ConsumerState<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends ConsumerState<RegisterPage> {
  final nameController = TextEditingController();
  final cpfController = TextEditingController();
  final emailController = TextEditingController();
  final emailCodeController = TextEditingController();
  final passwordController = TextEditingController();
  final confirmPasswordController = TextEditingController();

  final companyNameController = TextEditingController();
  final documentController = TextEditingController();
  final responsibleNameController = TextEditingController();
  final phoneController = TextEditingController();
  final insuranceCompanyController = TextEditingController();
  final instagramController = TextEditingController();
  final _scrollController = ScrollController();
  final Map<String, FocusNode> _fieldFocusNodes = {
    'name': FocusNode(),
    'cpf': FocusNode(),
    'email': FocusNode(),
    'company_name': FocusNode(),
    'document_number': FocusNode(),
    'responsible_name': FocusNode(),
    'phone': FocusNode(),
    'insurance_provider': FocusNode(),
    'instagram': FocusNode(),
    'password': FocusNode(),
    'password_confirmation': FocusNode(),
  };
  Map<String, String> _fieldErrors = {};

  late RegisterAccountType accountType;
  PartnerServiceType? serviceType;
  String documentType = 'cnpj';
  bool hasInsurance = false;
  bool emailVerified = false;
  String? emailToken;
  bool isLoading = false;
  bool obscurePassword = true;
  bool obscureConfirmation = true;
  String _phoneCountryCode = '+55';
  bool _phoneIsWhatsApp = false;
  Uint8List? profilePhoto;
  final Map<String, PlatformFile> partnerDocuments = {};
  String personalDocumentType = 'rg';

  bool get needsInsuranceInfo => accountType == RegisterAccountType.partner;

  String? get serviceTypeApiValue {
    final selected = serviceType;
    if (selected == null) return null;
    switch (selected) {
      case PartnerServiceType.parking:
        return 'parking';
      case PartnerServiceType.vehicleRental:
        return 'vehicle_rental';
      case PartnerServiceType.sportsField:
        return 'sports_field';
      case PartnerServiceType.tourGuide:
        return 'tour_guide';
      case PartnerServiceType.tourismCompany:
        return 'tourism_company';
      case PartnerServiceType.affiliate:
        return 'affiliate';
    }
  }

  @override
  void initState() {
    super.initState();
    accountType = widget.initialType;
  }

  @override
  void dispose() {
    nameController.dispose();
    cpfController.dispose();
    emailController.dispose();
    emailCodeController.dispose();
    passwordController.dispose();
    confirmPasswordController.dispose();
    companyNameController.dispose();
    documentController.dispose();
    responsibleNameController.dispose();
    phoneController.dispose();
    insuranceCompanyController.dispose();
    instagramController.dispose();
    _scrollController.dispose();
    for (final node in _fieldFocusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isPartner = accountType == RegisterAccountType.partner;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F8FB),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Card(
              margin: const EdgeInsets.all(20),
              elevation: 14,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              child: SingleChildScrollView(
                controller: _scrollController,
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isPartner
                          ? _t('Cadastrar parceiro', 'Register partner')
                          : _t(
                              'Criar conta de cliente',
                              'Create customer account',
                            ),
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF102657),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Chip(
                      avatar: Icon(
                        isPartner ? Icons.storefront : Icons.person,
                        size: 18,
                      ),
                      label: Text(
                        isPartner
                            ? _t('Cadastro de parceiro', 'Partner registration')
                            : _t(
                                'Cadastro de cliente',
                                'Customer registration',
                              ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    _emailValidationStep(),
                    if (emailVerified) ...[
                      const SizedBox(height: 22),
                      if (isPartner) _partnerFields() else _customerFields(),
                      const SizedBox(height: 22),
                      _passwordFields(),
                      const SizedBox(height: 24),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF102657),
                            padding: const EdgeInsets.all(16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: isLoading ? null : _submit,
                          child: isLoading
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(
                                  isPartner
                                      ? _t(
                                          'Enviar cadastro para análise',
                                          'Submit registration for review',
                                        )
                                      : _t('Criar conta', 'Create account'),
                                  style: const TextStyle(color: Colors.white),
                                ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        _t(
                          'Já possui conta? Entrar',
                          'Already have an account? Sign in',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _customerFields() {
    return Column(
      children: [
        _field(
          nameController,
          _t('Nome completo', 'Full name'),
          fieldKey: 'name',
          textCapitalization: TextCapitalization.words,
        ),
        _field(
          cpfController,
          'CPF',
          fieldKey: 'cpf',
          keyboardType: TextInputType.number,
          inputFormatters: [BrazilianInputFormatters.cpf],
        ),
        _phoneField(),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          value: _phoneIsWhatsApp,
          onChanged: (value) => setState(() => _phoneIsWhatsApp = value),
          title: const Text('Este telefone também é WhatsApp'),
          subtitle: const Text(
            'Usaremos este canal somente para comunicações do serviço.',
          ),
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                CircleAvatar(
                  radius: 34,
                  backgroundColor: const Color(0xFFE6EEF8),
                  backgroundImage: profilePhoto == null
                      ? null
                      : MemoryImage(profilePhoto!),
                  child: profilePhoto == null
                      ? const Icon(
                          Icons.person_outline,
                          size: 34,
                          color: Color(0xFF60758F),
                        )
                      : null,
                ),
                Positioned(
                  right: -4,
                  bottom: -4,
                  child: Material(
                    color: const Color(0xFF1464F4),
                    shape: const CircleBorder(),
                    child: IconButton(
                      tooltip: _t(
                        'Escolher ou trocar foto',
                        'Choose or change photo',
                      ),
                      visualDensity: VisualDensity.compact,
                      color: Colors.white,
                      iconSize: 18,
                      onPressed: isLoading ? null : _pickProfilePhoto,
                      icon: const Icon(Icons.edit_outlined),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                profilePhoto == null
                    ? _t(
                        'Foto de perfil (opcional)',
                        'Profile photo (optional)',
                      )
                    : _t(
                        'Foto selecionada. Toque no lápis para trocar.',
                        'Photo selected. Tap the pencil to change.',
                      ),
                style: const TextStyle(color: Color(0xFF4B6280)),
              ),
            ),
            TextButton.icon(
              onPressed: isLoading ? null : _pickProfilePhoto,
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(_t('Escolher', 'Choose')),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _pickProfilePhoto() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
    );
    if (file != null) {
      final bytes = await file.readAsBytes();
      if (mounted) setState(() => profilePhoto = bytes);
    }
  }

  Widget _partnerFields() {
    return Column(
      children: [
        DropdownButtonFormField<PartnerServiceType>(
          initialValue: serviceType,
          isExpanded: true,
          decoration: _inputDecoration(
            _t('Tipo de serviço', 'Service type'),
            errorText: _fieldErrors['service_type'],
          ),
          items: [
            DropdownMenuItem(
              value: PartnerServiceType.parking,
              child: Text(_t('Estacionamento', 'Parking')),
            ),
            DropdownMenuItem(
              value: PartnerServiceType.vehicleRental,
              child: Text(_t('Locação veicular', 'Vehicle rental')),
            ),
            DropdownMenuItem(
              value: PartnerServiceType.sportsField,
              child: Text(
                _t('Campos e quadras esportivas', 'Sports fields and courts'),
              ),
            ),
            DropdownMenuItem(
              value: PartnerServiceType.tourGuide,
              child: Text(_t('Guia turístico', 'Tour guide')),
            ),
            DropdownMenuItem(
              value: PartnerServiceType.tourismCompany,
              child: Text(_t('Agência de turismo', 'Tourism agency')),
            ),
            DropdownMenuItem(
              value: PartnerServiceType.affiliate,
              child: Text(_t('Afiliado', 'Affiliate')),
            ),
          ],
          onChanged: (value) {
            if (value != null) {
              setState(() {
                serviceType = value;
                _fieldErrors.remove('service_type');
              });
            }
          },
        ),
        if (serviceType == null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _t(
                'Selecione o tipo de serviço para continuar o cadastro.',
                'Select a service type to continue registration.',
              ),
            ),
          ),
        if (serviceType != null) ...[
          const SizedBox(height: 12),
          _field(
            companyNameController,
            _t('Nome da empresa', 'Company name'),
            fieldKey: 'company_name',
            textCapitalization: TextCapitalization.words,
            maxLength: 40,
            helperText: _t(
              'Máximo de 40 caracteres.',
              'Maximum 40 characters.',
            ),
          ),
          DropdownButtonFormField<String>(
            initialValue: documentType,
            decoration: _inputDecoration(
              _t('Documento do parceiro', 'Partner document'),
            ),
            items: const [
              DropdownMenuItem(value: 'cnpj', child: Text('CNPJ')),
              DropdownMenuItem(value: 'cpf', child: Text('CPF')),
            ],
            onChanged: (value) {
              if (value != null) setState(() => documentType = value);
            },
          ),
          const SizedBox(height: 12),
          _field(
            documentController,
            documentType == 'cnpj' ? 'CNPJ' : 'CPF',
            fieldKey: 'document_number',
            keyboardType: TextInputType.number,
            inputFormatters: [
              documentType == 'cnpj'
                  ? BrazilianInputFormatters.cnpj
                  : BrazilianInputFormatters.cpf,
            ],
          ),
          _field(
            responsibleNameController,
            _t('Responsável legal', 'Legal representative'),
            fieldKey: 'responsible_name',
            textCapitalization: TextCapitalization.words,
          ),
          _phoneField(),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _phoneIsWhatsApp,
            onChanged: (value) => setState(() => _phoneIsWhatsApp = value),
            title: const Text('Este telefone também é WhatsApp'),
            subtitle: const Text(
              'Permite o envio de avisos e links pelo WhatsApp.',
            ),
          ),
          SwitchListTile(
            value: hasInsurance,
            onChanged: (value) => setState(() => hasInsurance = value),
            title: Text(
              _t(
                'O estabelecimento possui seguro?',
                'Does the business have insurance?',
              ),
            ),
            contentPadding: EdgeInsets.zero,
          ),
          if (hasInsurance)
            _field(
              insuranceCompanyController,
              _t('Seguradora ou apólice', 'Insurer or policy'),
              fieldKey: 'insurance_provider',
            ),
          _field(
            instagramController,
            _t('Instagram (opcional)', 'Instagram (optional)'),
            fieldKey: 'instagram',
            prefixIcon: const Icon(Icons.alternate_email),
            helperText: _t(
              '@empresa ou instagram.com/empresa',
              '@business or instagram.com/business',
            ),
          ),
          const SizedBox(height: 8),
          _partnerDocumentCard(
            'alvara',
            documentType == 'cnpj'
                ? _t('Alvará do estabelecimento', 'Business license')
                : _t(
                    'Alvará do estabelecimento (opcional)',
                    'Business license (optional)',
                  ),
            required: documentType == 'cnpj',
            icon: Icons.account_balance_outlined,
          ),
          DropdownButtonFormField<String>(
            initialValue: personalDocumentType,
            decoration: _inputDecoration(
              _t('Documento do responsável', 'Representative document'),
              errorText: _fieldErrors['personal_document'],
            ),
            items: const [
              DropdownMenuItem(value: 'rg', child: Text('RG')),
              DropdownMenuItem(value: 'cnh', child: Text('CNH')),
            ],
            onChanged: (value) {
              if (value != null && value != personalDocumentType) {
                setState(() {
                  personalDocumentType = value;
                  partnerDocuments.remove('personal');
                  partnerDocuments.remove('personal_front');
                  partnerDocuments.remove('personal_back');
                  _fieldErrors.remove('personal_document');
                });
              }
            },
          ),
          const SizedBox(height: 10),
          _personalDocumentCaptureCard(),
          if (hasInsurance)
            _partnerDocumentCard(
              'insurance_policy',
              _t('Documento do seguro', 'Insurance document'),
              required: true,
              icon: Icons.health_and_safety_outlined,
            ),
        ],
      ],
    );
  }

  Widget _partnerDocumentCard(
    String key,
    String label, {
    required bool required,
    required IconData icon,
  }) {
    final selected = partnerDocuments[key];
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(
            color: _fieldErrors[key] == null
                ? const Color(0xFFB8C8DD)
                : Theme.of(context).colorScheme.error,
            width: _fieldErrors[key] == null ? 1 : 1.5,
          ),
          borderRadius: BorderRadius.circular(16),
          color: const Color(0xFFF8FBFF),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: const Color(0xFF0A5DCE)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (required)
                    Text(
                      '* ${_t('obrigatório', 'required')}',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (selected == null)
                Text(
                  _t(
                    'Envie PDF, JPG ou PNG. Você poderá substituir o arquivo antes de enviar.',
                    'Upload a PDF, JPG or PNG. You can replace it before submitting.',
                  ),
                )
              else
                _documentPreview(selected),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: isLoading ? null : () => _pickPartnerDocument(key),
                icon: Icon(
                  selected == null ? Icons.upload_file_outlined : Icons.sync,
                ),
                label: Text(
                  selected == null
                      ? _t('Selecionar arquivo', 'Select file')
                      : _t('Substituir arquivo', 'Replace file'),
                ),
              ),
              if (_fieldErrors[key] != null) ...[
                const SizedBox(height: 6),
                Text(
                  _fieldErrors[key]!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _documentPreview(PlatformFile selected) {
    final isImage = RegExp(
      r'\.(jpe?g|png)$',
      caseSensitive: false,
    ).hasMatch(selected.name);
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 72,
            height: 52,
            child: isImage && selected.bytes != null
                ? Image.memory(selected.bytes!, fit: BoxFit.cover)
                : const ColoredBox(
                    color: Color(0xFFE6EEF8),
                    child: Icon(
                      Icons.picture_as_pdf_outlined,
                      color: Color(0xFFD83333),
                    ),
                  ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            selected.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const Icon(Icons.check_circle, color: Colors.green),
      ],
    );
  }

  Future<void> _pickPartnerDocument(String key) async {
    final result = await FilePicker.platform.pickFiles(
      withData: true,
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
    );
    if (result == null || result.files.single.bytes == null || !mounted) return;
    setState(() {
      partnerDocuments[key] = result.files.single;
      _fieldErrors.remove(key);
    });
  }

  Widget _personalDocumentCaptureCard() {
    final complete = partnerDocuments['personal'];
    final front = partnerDocuments['personal_front'];
    final back = partnerDocuments['personal_back'];
    final label = personalDocumentType == 'rg' ? 'RG' : 'CNH';
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(
            color: _fieldErrors['personal_document'] == null
                ? const Color(0xFFB8C8DD)
                : Theme.of(context).colorScheme.error,
            width: _fieldErrors['personal_document'] == null ? 1 : 1.5,
          ),
          borderRadius: BorderRadius.circular(16),
          color: const Color(0xFFF8FBFF),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.badge_outlined, color: Color(0xFF0A5DCE)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '$label ${_t('do responsável', 'of the representative')}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(
                    '* ${_t('obrigatório', 'required')}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                _t(
                  'Use a câmera para registrar frente e verso com o gabarito, ou selecione um arquivo já salvo.',
                  'Use the camera to capture front and back with the guide, or select a saved file.',
                ),
              ),
              const SizedBox(height: 12),
              if (complete != null) _documentPreview(complete),
              if (complete == null && (front != null || back != null))
                Row(
                  children: [
                    Expanded(
                      child: _documentSidePreview(_t('Frente', 'Front'), front),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _documentSidePreview(_t('Verso', 'Back'), back),
                    ),
                  ],
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: isLoading ? null : _pickPersonalDocumentFile,
                    icon: const Icon(Icons.upload_file_outlined),
                    label: Text(_t('Enviar arquivo', 'Upload file')),
                  ),
                  FilledButton.icon(
                    onPressed: isLoading ? null : _captureDocumentSides,
                    icon: const Icon(Icons.camera_alt_outlined),
                    label: Text(
                      _t('Capturar frente e verso', 'Capture front and back'),
                    ),
                  ),
                ],
              ),
              if (_fieldErrors['personal_document'] != null) ...[
                const SizedBox(height: 6),
                Text(
                  _fieldErrors['personal_document']!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _documentSidePreview(String label, PlatformFile? file) => DecoratedBox(
    decoration: BoxDecoration(
      color: file == null ? const Color(0xFFEFF4FA) : const Color(0xFFE7F7EC),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        children: [
          Icon(
            file == null ? Icons.crop_free : Icons.check_circle,
            color: file == null ? const Color(0xFF55718F) : Colors.green,
          ),
          const SizedBox(height: 4),
          Text(
            '$label ${file == null ? _t('pendente', 'pending') : _t('capturada', 'captured')}',
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
  );

  Future<void> _pickPersonalDocumentFile() async {
    await _pickPartnerDocument('personal');
    if (!mounted || partnerDocuments['personal'] == null) return;
    setState(() {
      partnerDocuments.remove('personal_front');
      partnerDocuments.remove('personal_back');
      _fieldErrors.remove('personal_document');
    });
  }

  Future<void> _captureDocumentSides() async {
    final front = await _captureDocumentSide(
      _t('Frente do $personalDocumentType', 'Front of $personalDocumentType'),
    );
    if (front == null || !mounted) return;
    final back = await _captureDocumentSide(
      _t('Verso do $personalDocumentType', 'Back of $personalDocumentType'),
    );
    if (back == null || !mounted) return;
    setState(() {
      partnerDocuments['personal_front'] = front;
      partnerDocuments['personal_back'] = back;
      partnerDocuments.remove('personal');
      _fieldErrors.remove('personal_document');
    });
  }

  Future<PlatformFile?> _captureDocumentSide(String sideLabel) async {
    final shouldOpenCamera = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              sideLabel,
              style: Theme.of(
                sheetContext,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            AspectRatio(
              aspectRatio: 1.58,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFF0B2143),
                  border: Border.all(color: const Color(0xFF25D6E8), width: 2),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.badge_outlined,
                        color: Colors.white,
                        size: 48,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        sideLabel.toUpperCase(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _t(
                          'Posicione todo o documento dentro do gabarito.',
                          'Fit the entire document inside the guide.',
                        ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFFD9E8F9)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => Navigator.pop(sheetContext, true),
              icon: const Icon(Icons.camera_alt),
              label: Text(_t('Abrir câmera', 'Open camera')),
            ),
          ],
        ),
      ),
    );
    if (shouldOpenCamera != true) return null;
    final captured = await ImagePicker().pickImage(
      source: ImageSource.camera,
      imageQuality: 85,
    );
    if (captured == null) return null;
    final bytes = await captured.readAsBytes();
    return PlatformFile(name: captured.name, size: bytes.length, bytes: bytes);
  }

  Widget _passwordFields() {
    return Column(
      children: [
        _field(
          passwordController,
          _t(
            'Senha (mín. 8, maiúscula, minúscula e símbolo)',
            'Password (min. 8, upper/lowercase and symbol)',
          ),
          fieldKey: 'password',
          obscureText: obscurePassword,
          suffixIcon: IconButton(
            icon: Icon(
              obscurePassword ? Icons.visibility : Icons.visibility_off,
            ),
            onPressed: () => setState(() => obscurePassword = !obscurePassword),
          ),
        ),
        _field(
          confirmPasswordController,
          _t('Confirmar senha', 'Confirm password'),
          fieldKey: 'password_confirmation',
          obscureText: obscureConfirmation,
          suffixIcon: IconButton(
            icon: Icon(
              obscureConfirmation ? Icons.visibility : Icons.visibility_off,
            ),
            onPressed: () =>
                setState(() => obscureConfirmation = !obscureConfirmation),
          ),
        ),
      ],
    );
  }

  Widget _emailValidationStep() {
    return Column(
      children: [
        TextField(
          controller: emailController,
          focusNode: _fieldFocusNodes['email'],
          enabled: !emailVerified,
          keyboardType: TextInputType.emailAddress,
          onChanged: (value) {
            final normalized = value.trim();
            final valid = RegExp(
              r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
            ).hasMatch(normalized);
            setState(() {
              emailToken = null;
              emailVerified = false;
              if (normalized.isEmpty || valid) {
                _fieldErrors.remove('email');
              } else {
                _fieldErrors['email'] = _t(
                  'Informe um e-mail válido.',
                  'Enter a valid email.',
                );
              }
            });
          },
          decoration: InputDecoration(
            labelText: accountType == RegisterAccountType.partner
                ? _t('E-mail de acesso', 'Access email')
                : _t('E-mail', 'Email'),
            prefixIcon: const Icon(Icons.mail_outline),
            errorText: _fieldErrors['email'],
            suffixIcon: emailVerified
                ? const Icon(Icons.check_circle, color: Colors.green)
                : null,
          ),
        ),
        if (!emailVerified) ...[
          const SizedBox(height: 12),
          if (emailToken != null)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: emailCodeController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: _t('Código recebido', 'Received code'),
                    prefixIcon: const Icon(Icons.verified_user_outlined),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _t(
                    'Homologação: use o código 000000.',
                    'Homologation: use code 000000.',
                  ),
                  style: TextStyle(
                    color: Colors.red.shade700,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: isLoading
                  ? null
                  : emailToken == null
                  ? _requestEmailCode
                  : _verifyEmailCode,
              icon: Icon(
                emailToken == null ? Icons.mark_email_read : Icons.verified,
              ),
              label: Text(
                emailToken == null
                    ? _t('Validar e-mail', 'Validate email')
                    : _t('Confirmar código', 'Confirm code'),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    String? fieldKey,
    bool obscureText = false,
    TextInputType? keyboardType,
    int maxLines = 1,
    int? maxLength,
    Widget? suffixIcon,
    Widget? prefixIcon,
    String? helperText,
    TextCapitalization textCapitalization = TextCapitalization.none,
    List<TextInputFormatter>? inputFormatters,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        focusNode: fieldKey == null ? null : _fieldFocusNodes[fieldKey],
        obscureText: obscureText,
        keyboardType: keyboardType,
        maxLines: obscureText ? 1 : maxLines,
        maxLength: maxLength,
        textCapitalization: textCapitalization,
        inputFormatters: inputFormatters,
        onChanged: (_) {
          if (fieldKey != null && _fieldErrors.containsKey(fieldKey)) {
            setState(() => _fieldErrors.remove(fieldKey));
          }
        },
        decoration: _inputDecoration(
          label,
          errorText: fieldKey == null ? null : _fieldErrors[fieldKey],
          suffixIcon: suffixIcon,
          prefixIcon: prefixIcon,
          helperText: helperText,
        ),
      ),
    );
  }

  Widget _phoneField() => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: CountryPhoneField(
      controller: phoneController,
      labelText: _t('Telefone de contato', 'Contact phone'),
      required: true,
      initialCountryCode: _phoneCountryCode,
      errorText: _fieldErrors['phone'],
      onCountryCodeChanged: (countryCode) {
        setState(() => _phoneCountryCode = countryCode);
      },
      onChanged: (_) {
        if (_fieldErrors.containsKey('phone')) {
          setState(() => _fieldErrors.remove('phone'));
        }
      },
    ),
  );

  String? _normalizedPhoneForApi() {
    final localDigits = phoneController.text.replaceAll(RegExp(r'\D'), '');
    if (localDigits.isEmpty) return null;
    final countryDigits = _phoneCountryCode.replaceAll(RegExp(r'\D'), '');
    return '$countryDigits$localDigits';
  }

  InputDecoration _inputDecoration(
    String label, {
    String? errorText,
    Widget? suffixIcon,
    Widget? prefixIcon,
    String? helperText,
  }) => InputDecoration(
    labelText: label,
    errorText: errorText,
    helperText: helperText,
    suffixIcon: suffixIcon,
    prefixIcon: prefixIcon,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
  );

  Future<void> _submit() async {
    final validationErrors = _validateFields();
    if (validationErrors.isNotEmpty) {
      setState(() => _fieldErrors = validationErrors);
      _focusFirstError(validationErrors);
      return;
    }
    setState(() => isLoading = true);

    try {
      if (accountType == RegisterAccountType.partner) {
        final selectedServiceType = serviceTypeApiValue;
        if (selectedServiceType == null) {
          throw Exception('Selecione o módulo de serviço do parceiro.');
        }
        await ref
            .read(authProvider.notifier)
            .registerPartner(
              serviceType: selectedServiceType,
              companyName: companyNameController.text,
              documentType: documentType,
              documentNumber: documentController.text,
              responsibleName: responsibleNameController.text,
              email: emailController.text,
              password: passwordController.text,
              phone: _normalizedPhoneForApi(),
              phoneIsWhatsApp: _phoneIsWhatsApp,
              hasInsurance: hasInsurance,
              insuranceProvider: insuranceCompanyController.text,
              instagram: instagramController.text,
              documents: _partnerDocumentPayload(),
            );
      } else {
        await ref
            .read(authProvider.notifier)
            .registerCustomer(
              name: nameController.text,
              cpf: cpfController.text,
              email: emailController.text,
              password: passwordController.text,
              phone: _normalizedPhoneForApi() ?? '',
              phoneIsWhatsApp: _phoneIsWhatsApp,
            );
        if (profilePhoto != null) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(
            'profile_avatar_${emailController.text.trim().toLowerCase()}',
            base64Encode(profilePhoto!),
          );
        }
      }

      if (!mounted) return;

      await ApiFeedback.show(
        context,
        accountType == RegisterAccountType.partner
            ? _t(
                'Cadastro enviado para análise documental e vistoria.',
                'Registration submitted for document review and inspection.',
              )
            : _t('Conta criada com sucesso!', 'Account created successfully!'),
        isError: false,
      );

      if (!mounted) return;
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      await ApiFeedback.show(context, _localizedApiError(e.toString()));
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  Future<void> _requestEmailCode() async {
    if (emailController.text.trim().isEmpty) {
      setState(
        () => _fieldErrors['email'] = _t(
          'Informe o e-mail.',
          'Enter your email.',
        ),
      );
      _focusFirstError(_fieldErrors);
      return;
    }

    setState(() => isLoading = true);
    try {
      final token = await ref
          .read(authProvider.notifier)
          .requestEmailValidationCode(emailController.text);
      if (!mounted) return;
      setState(() => emailToken = token);
      _showMessage(
        _t(
          'Código enviado para validação do e-mail.',
          'Email validation code sent.',
        ),
      );
    } catch (_) {
      _showMessage(
        _t(
          'Não foi possível validar o e-mail.',
          'Could not validate the email.',
        ),
      );
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  Future<void> _verifyEmailCode() async {
    final token = emailToken;
    if (token == null || emailCodeController.text.trim().isEmpty) {
      _showMessage(
        _t('Informe o código recebido.', 'Enter the received code.'),
      );
      return;
    }

    setState(() => isLoading = true);
    try {
      await ref
          .read(authProvider.notifier)
          .verifyEmailValidationCode(token, emailCodeController.text.trim());
      if (!mounted) return;
      setState(() => emailVerified = true);
      _showMessage(
        _t(
          'E-mail validado. Continue o cadastro.',
          'Email validated. Continue registration.',
        ),
      );
    } catch (_) {
      _showMessage(
        _t('Código inválido ou expirado.', 'Invalid or expired code.'),
      );
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Map<String, String> _validateFields() {
    final errors = <String, String>{};
    final isPartner = accountType == RegisterAccountType.partner;
    void required(String key, TextEditingController controller) {
      if (controller.text.trim().isEmpty) {
        errors[key] = _t(
          'Este campo é obrigatório.',
          'This field is required.',
        );
      }
    }

    required('email', emailController);
    required('password', passwordController);
    required('password_confirmation', confirmPasswordController);
    if (isPartner) {
      required('company_name', companyNameController);
      required('document_number', documentController);
      required('responsible_name', responsibleNameController);
      required('phone', phoneController);
    } else {
      required('name', nameController);
      required('cpf', cpfController);
      required('phone', phoneController);
    }
    if (!emailVerified) {
      errors['email'] = _t(
        'Valide o e-mail antes de concluir.',
        'Validate the email before finishing.',
      );
    }
    if (isPartner && serviceType == null) {
      errors['service_type'] = _t(
        'Selecione o tipo de serviço.',
        'Select a service type.',
      );
    }
    if (needsInsuranceInfo &&
        hasInsurance &&
        insuranceCompanyController.text.trim().isEmpty) {
      errors['insurance_provider'] = _t(
        'Informe a seguradora ou a apólice.',
        'Enter the insurer or policy.',
      );
    }
    if (isPartner) {
      if (documentType == 'cnpj' && partnerDocuments['alvara'] == null) {
        errors['alvara'] = _t(
          'Anexe o alvará do estabelecimento.',
          'Attach the business license.',
        );
      }
      final hasCompleteDocument = partnerDocuments['personal'] != null;
      final hasDocumentSides =
          partnerDocuments['personal_front'] != null &&
          partnerDocuments['personal_back'] != null;
      if (!hasCompleteDocument && !hasDocumentSides) {
        errors['personal_document'] = _t(
          'Anexe o documento completo ou capture frente e verso.',
          'Attach the complete document or capture front and back.',
        );
      }
      if (hasInsurance && partnerDocuments['insurance_policy'] == null) {
        errors['insurance_policy'] = _t(
          'Anexe o documento do seguro informado.',
          'Attach the insurance document.',
        );
      }
    }
    if (companyNameController.text.trim().length > 40) {
      errors['company_name'] = _t(
        'Use no máximo 40 caracteres.',
        'Use at most 40 characters.',
      );
    }
    if (emailController.text.trim().isNotEmpty &&
        !RegExp(
          r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
        ).hasMatch(emailController.text.trim())) {
      errors['email'] = _t('Informe um e-mail válido.', 'Enter a valid email.');
    }
    final phoneDigits = phoneController.text.replaceAll(RegExp(r'\D'), '');
    if (phoneDigits.isNotEmpty &&
        _phoneCountryCode == '+55' &&
        (phoneDigits.length != 10 && phoneDigits.length != 11)) {
      errors['phone'] = _t(
        'Informe um telefone brasileiro válido com DDD.',
        'Enter a valid Brazilian phone number with area code.',
      );
    }
    final documentDigits = documentController.text.replaceAll(
      RegExp(r'\D'),
      '',
    );
    if (isPartner &&
        documentDigits.isNotEmpty &&
        documentDigits.length != (documentType == 'cnpj' ? 14 : 11)) {
      errors['document_number'] = documentType == 'cnpj'
          ? _t('Informe um CNPJ válido.', 'Enter a valid CNPJ.')
          : _t('Informe um CPF válido.', 'Enter a valid CPF.');
    }
    final cpfDigits = cpfController.text.replaceAll(RegExp(r'\D'), '');
    if (!isPartner &&
        cpfDigits.isNotEmpty &&
        (cpfDigits.length != 11 ||
            RegExp(r'^(\d)\1{10}$').hasMatch(cpfDigits))) {
      errors['cpf'] = _t('Informe um CPF válido.', 'Enter a valid CPF.');
    }
    if (passwordController.text != confirmPasswordController.text) {
      errors['password_confirmation'] = _t(
        'As senhas não coincidem.',
        'Passwords do not match.',
      );
    }
    if (!_isStrongPassword(passwordController.text)) {
      errors['password'] = _t(
        'Use ao menos 8 caracteres, maiúscula, minúscula e símbolo.',
        'Use at least 8 characters, uppercase, lowercase and a symbol.',
      );
    }
    return errors;
  }

  List<Map<String, dynamic>> _partnerDocumentPayload() {
    final payload = <Map<String, dynamic>>[];
    for (final entry in partnerDocuments.entries) {
      final file = entry.value;
      final bytes = file.bytes;
      if (bytes == null) continue;
      final type = switch (entry.key) {
        'personal' => personalDocumentType,
        'personal_front' => '${personalDocumentType}_front',
        'personal_back' => '${personalDocumentType}_back',
        _ => entry.key,
      };
      payload.add({
        'document_type': type,
        'file_name': file.name,
        'content_base64': base64Encode(bytes),
      });
    }
    return payload;
  }

  bool _isStrongPassword(String password) {
    final hasMinLength = password.length >= 8;
    final hasUpper = RegExp(r'[A-Z]').hasMatch(password);
    final hasLower = RegExp(r'[a-z]').hasMatch(password);
    final hasSpecial = RegExp(r'[^A-Za-z0-9]').hasMatch(password);
    return hasMinLength && hasUpper && hasLower && hasSpecial;
  }

  void _focusFirstError(Map<String, String> errors) {
    const focusOrder = [
      'service_type',
      'company_name',
      'document_number',
      'responsible_name',
      'phone',
      'email',
      'insurance_provider',
      'password',
      'password_confirmation',
    ];
    String? key;
    for (final candidate in focusOrder) {
      if (errors.containsKey(candidate)) {
        key = candidate;
        break;
      }
    }
    final node = key == null ? null : _fieldFocusNodes[key];
    if (node != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        node.requestFocus();
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.offset > 120 ? 0 : _scrollController.offset,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  String _t(String portuguese, String english) =>
      context.strings.isEnglish ? english : portuguese;

  String _localizedApiError(String error) {
    final normalized = error.toLowerCase();
    if (normalized.contains('email already') ||
        normalized.contains('e-mail já')) {
      return _t(
        'Este e-mail já está cadastrado.',
        'This email is already registered.',
      );
    }
    if (normalized.contains('telefone já') ||
        normalized.contains('phone already')) {
      return _t(
        'Este telefone já está cadastrado.',
        'This phone number is already registered.',
      );
    }
    if (normalized.contains('tipo de servico') ||
        normalized.contains('service type')) {
      return _t(
        'Selecione um tipo de serviço válido.',
        'Select a valid service type.',
      );
    }
    return error.replaceFirst('Exception: ', '');
  }
}
