import 'dart:math' as math;
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../models/auth_state.dart';
import '../providers/auth_provider.dart';
import '../../../core/i18n/app_language.dart';
import 'forgot_password_page.dart';
import 'register_page.dart';
import 'admin_login_page.dart';

enum LoginLanguage { ptBr, en }

enum LoginMode { customer, partner }

const _loginMapBackgroundAsset = 'assets/branding/background_login.jpeg';
const _loginMapBackgroundOpacity = 0.55;

class _LoginMapAnchors {
  const _LoginMapAnchors({
    required this.isMobile,
    required this.hub,
    required this.parking,
    required this.vehicle,
    required this.tourism,
    required this.courts,
  });

  final bool isMobile;
  final Offset hub;
  final Offset parking;
  final Offset vehicle;
  final Offset tourism;
  final Offset courts;

  factory _LoginMapAnchors.fromSize(Size size) {
    final isMobile = size.width < 980;
    return _LoginMapAnchors(
      isMobile: isMobile,
      hub: Offset(
        size.width * (isMobile ? 0.50 : 0.77),
        size.height * (isMobile ? 0.18 : 0.52),
      ),
      parking: Offset(
        size.width * (isMobile ? 0.12 : 0.10),
        size.height * (isMobile ? 0.16 : 0.29),
      ),
      vehicle: Offset(
        size.width * (isMobile ? 0.88 : 0.90),
        size.height * (isMobile ? 0.16 : 0.34),
      ),
      tourism: Offset(
        size.width * (isMobile ? 0.12 : 0.10),
        size.height * (isMobile ? 0.86 : 0.79),
      ),
      courts: Offset(
        size.width * (isMobile ? 0.88 : 0.90),
        size.height * (isMobile ? 0.86 : 0.79),
      ),
    );
  }
}

/// Entrada administrativa exposta apenas em builds internos/homologação.
const _showAdminEntry = bool.fromEnvironment(
  'PARKHERE_ADMIN_ENTRY',
  defaultValue: false,
);
const _currentAppVersion = '1.1.1';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage>
    with SingleTickerProviderStateMixin {
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final mfaController = TextEditingController();

  bool isLoading = false;
  bool showPassword = false;
  LoginLanguage language = LoginLanguage.ptBr;
  LoginMode loginMode = LoginMode.customer;
  String? loginError;
  String? _newWebVersion;
  bool _versionDialogShown = false;
  late final AnimationController _backgroundAnimation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 560),
  );

  bool get isPortuguese => language == LoginLanguage.ptBr;

  @override
  void initState() {
    super.initState();
    _backgroundAnimation.value = 1;
    _checkWebVersion();
  }

  Future<void> _checkWebVersion() async {
    try {
      final versionUrl = kIsWeb
          ? Uri.base.resolve('version.json')
          : Uri.parse('https://servicehub.servehttp.com/version.json');
      final response = await http.get(versionUrl);
      if (response.statusCode != 200) return;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final version = data['version']?.toString();
      if (!mounted || version == null || version == _currentAppVersion) return;
      setState(() => _newWebVersion = version);
      if (!_versionDialogShown) {
        _versionDialogShown = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _showVersionDialog(version);
        });
      }
    } catch (_) {
      // Version checking is advisory and must never block login.
    }
  }

  Future<void> _showVersionDialog(String version) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Atualização disponível'),
        content: Text(
          'A versão $version está disponível. Sua versão atual é $_currentAppVersion.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Agora não'),
          ),
          FilledButton(
            onPressed: () async {
              final uri = kIsWeb
                  ? Uri.base.resolve('downloads/servicehub-1.1.1+3.apk')
                  : Uri.parse(
                      'https://servicehub.servehttp.com/downloads/servicehub-1.1.1+3.apk',
                    );
              await launchUrl(uri, mode: LaunchMode.externalApplication);
              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
            },
            child: const Text('Baixar atualização'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    emailController.dispose();
    passwordController.dispose();
    mfaController.dispose();
    _backgroundAnimation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context);
    language = locale.languageCode == 'en'
        ? LoginLanguage.en
        : LoginLanguage.ptBr;
    final authState = ref.watch(authProvider);
    final isMfaStep = authState.status == AuthStatus.mfaRequired;
    final displayedLoginMode = isMfaStep
        ? (authState.accountType == AuthAccountType.partner
              ? LoginMode.partner
              : LoginMode.customer)
        : loginMode;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Container(
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(0.18, 0.22),
                    radius: 1.15,
                    colors: [
                      Color(0xFF0B355A),
                      Color(0xFF04162D),
                      Color(0xFF031126),
                    ],
                    stops: [0, 0.55, 1],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: Opacity(
                opacity: _loginMapBackgroundOpacity,
                child: Image.asset(_loginMapBackgroundAsset, fit: BoxFit.cover),
              ),
            ),
            const Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        Color(0x99020D1B),
                        Color(0x55020D1B),
                        Color(0x12020D1B),
                      ],
                      stops: [0, 0.55, 1],
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: SizedBox.expand(
                child: CustomPaint(painter: _LoginBackgroundPainter(loginMode)),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _backgroundAnimation,
                  builder: (context, _) => SizedBox.expand(
                    child: CustomPaint(
                      painter: _ModeGlowPainter(
                        loginMode,
                        progress: _backgroundAnimation.value,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(painter: _BrandHaloPainter()),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 18, 0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_showAdminEntry)
                      TextButton.icon(
                        onPressed: isMfaStep
                            ? null
                            : () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const AdminLoginPage(),
                                ),
                              ),
                        icon: const Icon(Icons.settings_outlined, size: 15),
                        label: Text(isPortuguese ? 'Gestão' : 'Admin'),
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white.withValues(alpha: 0.72),
                          textStyle: const TextStyle(fontSize: 11),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                        ),
                      )
                    else
                      const SizedBox(width: 8),
                    _LanguageFlagButton(
                      language: language,
                      onChanged: (value) {
                        setState(() => language = value);
                        ref
                            .read(appLanguageProvider.notifier)
                            .setLanguage(
                              value == LoginLanguage.en
                                  ? const Locale('en')
                                  : const Locale('pt', 'BR'),
                            );
                      },
                    ),
                  ],
                ),
              ),
            ),
            Positioned.fill(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth < 980) {
                    return const SizedBox.shrink();
                  }
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox(
                      // Reserve a real column for the brand panel.  The old
                      // unconstrained padding allowed the hero to paint
                      // underneath the form at desktop widths.
                      width: constraints.maxWidth * 0.30,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 34, right: 12),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: _ServiceHubHero(isPortuguese: isPortuguese),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 980;
                final cardMaxWidth = math
                    .max(
                      280.0,
                      math.min(
                        320.0,
                        math.min(
                          constraints.maxWidth * 0.92,
                          constraints.maxHeight * 0.62,
                        ),
                      ),
                    )
                    .toDouble();
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 72, 20, 54),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: math
                          .max(0, constraints.maxHeight - 126)
                          .toDouble(),
                    ),
                    child: Align(
                      alignment: isWide
                          ? const Alignment(0.03, 0)
                          : Alignment.center,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: cardMaxWidth),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: const Color(0xFFFCFDFE),
                                borderRadius: BorderRadius.circular(22),
                                boxShadow: const [
                                  BoxShadow(
                                    blurRadius: 36,
                                    offset: Offset(0, 18),
                                    color: Color(0x66020D1B),
                                  ),
                                ],
                              ),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  10,
                                  16,
                                  8,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const _ServiceHubBrand(
                                      onLight: true,
                                      scale: 0.78,
                                    ),
                                    if (!isMfaStep) ...[
                                      const SizedBox(height: 4),
                                      _AccessModeSelector(
                                        loginMode: displayedLoginMode,
                                        isPortuguese: isPortuguese,
                                        enabled: true,
                                        onChanged: (mode) {
                                          if (mode == loginMode) return;
                                          ref
                                              .read(authProvider.notifier)
                                              .resetLoginFlow();
                                          setState(() {
                                            loginMode = mode;
                                            loginError = null;
                                            mfaController.clear();
                                          });
                                          _backgroundAnimation.forward(from: 0);
                                        },
                                      ),
                                      const SizedBox(height: 7),
                                      _textField(
                                        controller: emailController,
                                        label: isPortuguese
                                            ? "E-mail ou usuário"
                                            : "Email or username",
                                        icon: Icons.mail_outline,
                                      ),
                                      const SizedBox(height: 7),
                                      _textField(
                                        controller: passwordController,
                                        label: isPortuguese
                                            ? "Senha"
                                            : "Password",
                                        icon: Icons.lock_outline,
                                        obscureText: !showPassword,
                                        suffixIcon: IconButton(
                                          tooltip: showPassword
                                              ? (isPortuguese
                                                    ? 'Ocultar senha'
                                                    : 'Hide password')
                                              : (isPortuguese
                                                    ? 'Mostrar senha'
                                                    : 'Show password'),
                                          onPressed: () => setState(
                                            () => showPassword = !showPassword,
                                          ),
                                          icon: Icon(
                                            showPassword
                                                ? Icons.visibility_off_outlined
                                                : Icons.visibility_outlined,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 9),
                                      SizedBox(
                                        width: double.infinity,
                                        height: 44,
                                        child: FilledButton(
                                          style: FilledButton.styleFrom(
                                            backgroundColor: const Color(
                                              0xFF0864F7,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(11),
                                            ),
                                          ),
                                          onPressed: isLoading
                                              ? null
                                              : _submitLogin,
                                          child: isLoading
                                              ? const _LoginLoadingLabel()
                                              : Text(
                                                  _loginButtonLabel(
                                                    isPortuguese,
                                                  ),
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 15,
                                                  ),
                                                ),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      SizedBox(
                                        width: double.infinity,
                                        height: 44,
                                        child: OutlinedButton(
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: const Color(
                                              0xFF0864F7,
                                            ),
                                            side: const BorderSide(
                                              color: Color(0xFF0864F7),
                                              width: 1.4,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(11),
                                            ),
                                            padding: EdgeInsets.zero,
                                            minimumSize: Size.zero,
                                          ),
                                          onPressed: () {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => RegisterPage(
                                                  initialType:
                                                      loginMode ==
                                                          LoginMode.customer
                                                      ? RegisterAccountType
                                                            .customer
                                                      : RegisterAccountType
                                                            .partner,
                                                ),
                                              ),
                                            );
                                          },
                                          child: Text(
                                            isPortuguese
                                                ? "Criar conta"
                                                : "Create account",
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                      SizedBox(
                                        height: 30,
                                        child: TextButton(
                                          onPressed: () {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) =>
                                                    const ForgotPasswordPage(),
                                              ),
                                            );
                                          },
                                          style: TextButton.styleFrom(
                                            foregroundColor: const Color(
                                              0xFF0864F7,
                                            ),
                                            padding: EdgeInsets.zero,
                                          ),
                                          child: Text(
                                            isPortuguese
                                                ? "Esqueci minha senha"
                                                : "Forgot password",
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 7),
                                      const Divider(
                                        height: 1,
                                        color: Color(0xFFDCE5EF),
                                      ),
                                      const SizedBox(height: 7),
                                      _ServiceCategoryStrip(
                                        isPortuguese: isPortuguese,
                                      ),
                                      const SizedBox(height: 6),
                                      if (kIsWeb) ...[
                                        _DownloadLinks(
                                          isPortuguese: isPortuguese,
                                        ),
                                        if (_newWebVersion != null)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              top: 8,
                                            ),
                                            child: Text(
                                              isPortuguese
                                                  ? 'Nova versão $_newWebVersion disponível.'
                                                  : 'New version $_newWebVersion available.',
                                              textAlign: TextAlign.center,
                                              style: const TextStyle(
                                                color: Color(0xFF0864F7),
                                                fontWeight: FontWeight.w700,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                      ] else
                                        Text(
                                          isPortuguese
                                              ? 'Versão $_currentAppVersion'
                                              : 'Version $_currentAppVersion',
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            color: Color(0xFF526477),
                                            fontSize: 11,
                                          ),
                                        ),
                                      const SizedBox(height: 3),
                                      _RigaudTechFooter(
                                        isPortuguese: isPortuguese,
                                      ),
                                    ] else ...[
                                      // MFA STEP: Apenas os elementos de MFA são exibidos
                                      const SizedBox(height: 8),
                                      const CircleAvatar(
                                        radius: 28,
                                        backgroundColor: Color(0xFFE8F6FA),
                                        foregroundColor: Color(0xFF169FC4),
                                        child: Icon(
                                          Icons.shield_outlined,
                                          size: 30,
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        isPortuguese
                                            ? "Verificação em Duas Etapas (MFA)"
                                            : "Two-Factor Authentication",
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 16,
                                          color: Color(0xFF102657),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        isPortuguese
                                            ? "Digite o código gerado pelo seu aplicativo autenticador para continuar."
                                            : "Enter the code generated by your authenticator app to proceed.",
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          color: Color(0xFF55708F),
                                        ),
                                      ),
                                      const SizedBox(height: 16),
                                      _textField(
                                        controller: mfaController,
                                        label: isPortuguese
                                            ? "Código de verificação"
                                            : "Verification code",
                                        icon: Icons.verified_user_outlined,
                                      ),
                                      const SizedBox(height: 18),
                                      SizedBox(
                                        width: double.infinity,
                                        height: 50,
                                        child: FilledButton(
                                          style: FilledButton.styleFrom(
                                            backgroundColor: const Color(
                                              0xFF169FC4,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(16),
                                            ),
                                          ),
                                          onPressed: isLoading
                                              ? null
                                              : _submitLogin,
                                          child: isLoading
                                              ? const _LoginLoadingLabel()
                                              : Text(
                                                  isPortuguese
                                                      ? "Verificar código"
                                                      : "Verify code",
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 15,
                                                  ),
                                                ),
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      SizedBox(
                                        width: double.infinity,
                                        child: OutlinedButton.icon(
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: const Color(
                                              0xFF55708F,
                                            ),
                                            side: const BorderSide(
                                              color: Color(0xFFD9E8F0),
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(16),
                                            ),
                                          ),
                                          onPressed: isLoading
                                              ? null
                                              : () {
                                                  emailController.clear();
                                                  passwordController.clear();
                                                  mfaController.clear();
                                                  ref
                                                      .read(
                                                        authProvider.notifier,
                                                      )
                                                      .resetLoginFlow();
                                                },
                                          icon: const Icon(
                                            Icons.arrow_back,
                                            size: 18,
                                          ),
                                          label: Text(
                                            isPortuguese
                                                ? 'Cancelar acesso e voltar'
                                                : 'Cancel access and return',
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            if (loginError != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: Center(child: _LoginErrorBanner(message: loginError!)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _textField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    bool obscureText = false,
    Widget? suffixIcon,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscureText,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: const Color(0xFF169FC4)),
        suffixIcon: suffixIcon,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 42,
          minHeight: 42,
        ),
        filled: true,
        fillColor: const Color(0xFFFFFFFF),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFD9E8F0)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFD9E8F0)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFF1677FF), width: 1.5),
        ),
      ),
    );
  }

  Future<void> _submitLogin() async {
    final authState = ref.read(authProvider);
    final isMfaAttempt = authState.status == AuthStatus.mfaRequired;

    setState(() {
      isLoading = true;
      loginError = null;
    });

    try {
      if (authState.status != AuthStatus.mfaRequired) {
        if (emailController.text.isEmpty || passwordController.text.isEmpty) {
          throw Exception(
            isPortuguese ? "Preencha todos os campos" : "Fill in all fields",
          );
        }

        await ref
            .read(authProvider.notifier)
            .login(
              emailController.text.trim(),
              passwordController.text.trim(),
              accountType: loginMode == LoginMode.customer
                  ? AuthAccountType.customer
                  : AuthAccountType.partner,
            );
      } else {
        if (mfaController.text.isEmpty) {
          throw Exception(
            isPortuguese ? "Digite o código MFA" : "Enter MFA code",
          );
        }

        await ref
            .read(authProvider.notifier)
            .verifyMfa(mfaController.text.trim());
      }
    } catch (e) {
      // Never leave secrets or an MFA challenge visible after a failed
      // authentication attempt. The user must start a fresh challenge.
      passwordController.clear();
      if (isMfaAttempt) {
        emailController.clear();
        mfaController.clear();
        ref.read(authProvider.notifier).resetLoginFlow();
      }
      if (!mounted) return;
      final message = _authErrorMessage(e);
      setState(() => loginError = message);
      Future<void>.delayed(const Duration(seconds: 4), () {
        if (!mounted || loginError != message) return;
        setState(() => loginError = null);
      });
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  String _authErrorMessage(Object error) {
    final rawMessage = error.toString().replaceFirst("Exception: ", "");

    if (rawMessage == "Credenciais inválidas") {
      return isPortuguese ? "Credenciais inválidas" : "Invalid credentials";
    }

    return rawMessage;
  }

  String _loginButtonLabel(bool isPortuguese) {
    return isPortuguese ? "Entrar" : "Sign in";
  }
}

class _ServiceHubHero extends StatelessWidget {
  final bool isPortuguese;

  const _ServiceHubHero({required this.isPortuguese});

  @override
  Widget build(BuildContext context) {
    final labels = isPortuguese
        ? const [
            'Estacionamento',
            'Locação de veículos',
            'Turismo',
            'Campos e quadras',
          ]
        : const ['Parking', 'Car rental', 'Tourism', 'Fields and courts'];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const _ServiceHubBrand(scale: 1.35),
        const SizedBox(height: 18),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < labels.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              _ServiceFeature(
                category: _ServiceCategory.values[i],
                label: labels[i],
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _ServiceFeature extends StatelessWidget {
  final _ServiceCategory category;
  final String label;

  const _ServiceFeature({required this.category, required this.label});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 78,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _ServiceIconBadge(category: category, size: 30),
        const SizedBox(height: 7),
        Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10,
            height: 1.15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

enum _ServiceCategory { parking, vehicles, tourism, courts }

enum _RouteAgent { car, motorcycle, pedestrian }

class _ServiceCategoryStrip extends StatelessWidget {
  final bool isPortuguese;

  const _ServiceCategoryStrip({required this.isPortuguese});

  @override
  Widget build(BuildContext context) {
    final labels = isPortuguese
        ? const [
            'Estacionamento',
            'Locação de veículos',
            'Turismo',
            'Campos e quadras',
          ]
        : const ['Parking', 'Car rental', 'Tourism', 'Fields and courts'];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var index = 0; index < labels.length; index++) ...[
          if (index > 0)
            Container(
              width: 1,
              height: 36,
              margin: const EdgeInsets.only(top: 2),
              color: const Color(0xFFDCE5EF),
            ),
          Expanded(
            child: Column(
              children: [
                _ServiceIconBadge(
                  category: _ServiceCategory.values[index],
                  size: 20,
                ),
                const SizedBox(height: 3),
                Text(
                  labels[index],
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF253B55),
                    fontSize: 8.5,
                    height: 1.1,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ServiceIconBadge extends StatelessWidget {
  final _ServiceCategory category;
  final double size;

  const _ServiceIconBadge({required this.category, required this.size});

  @override
  Widget build(BuildContext context) {
    final color = switch (category) {
      _ServiceCategory.parking => const Color(0xFF0875F5),
      _ServiceCategory.vehicles => const Color(0xFF08AEBE),
      _ServiceCategory.tourism => const Color(0xFF0BA983),
      _ServiceCategory.courts => const Color(0xFF17A847),
    };
    final radius = size < 28 ? 4.0 : 7.0;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.28),
            blurRadius: size * 0.35,
          ),
        ],
      ),
      child: CustomPaint(
        painter: _ServiceGlyphPainter(category: category, color: Colors.white),
      ),
    );
  }
}

class _ServiceGlyphPainter extends CustomPainter {
  final _ServiceCategory category;
  final Color color;

  const _ServiceGlyphPainter({required this.category, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = (size.shortestSide * 0.09).clamp(1.4, 2.6).toDouble()
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final center = Offset(size.width / 2, size.height / 2);

    switch (category) {
      case _ServiceCategory.parking:
        final painter = TextPainter(
          text: TextSpan(
            text: 'P',
            style: TextStyle(
              color: color,
              fontSize: size.shortestSide * 0.73,
              fontWeight: FontWeight.w800,
              height: 1,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        painter.paint(
          canvas,
          center - Offset(painter.width / 2, painter.height / 2),
        );
      case _ServiceCategory.vehicles:
        final car = Path()
          ..moveTo(size.width * 0.20, size.height * 0.60)
          ..lineTo(size.width * 0.27, size.height * 0.43)
          ..quadraticBezierTo(
            size.width * 0.31,
            size.height * 0.34,
            size.width * 0.43,
            size.height * 0.34,
          )
          ..lineTo(size.width * 0.68, size.height * 0.34)
          ..quadraticBezierTo(
            size.width * 0.74,
            size.height * 0.34,
            size.width * 0.79,
            size.height * 0.47,
          )
          ..lineTo(size.width * 0.84, size.height * 0.60)
          ..lineTo(size.width * 0.84, size.height * 0.72)
          ..lineTo(size.width * 0.17, size.height * 0.72)
          ..close();
        canvas.drawPath(car, stroke);
        canvas.drawLine(
          Offset(size.width * 0.30, size.height * 0.55),
          Offset(size.width * 0.74, size.height * 0.55),
          stroke,
        );
        canvas.drawCircle(
          Offset(size.width * 0.31, size.height * 0.74),
          size.width * 0.07,
          Paint()..color = color,
        );
        canvas.drawCircle(
          Offset(size.width * 0.70, size.height * 0.74),
          size.width * 0.07,
          Paint()..color = color,
        );
      case _ServiceCategory.tourism:
        canvas.drawCircle(
          Offset(center.dx, size.height * 0.25),
          size.width * 0.10,
          stroke,
        );
        canvas.drawLine(
          Offset(center.dx, size.height * 0.36),
          Offset(center.dx, size.height * 0.68),
          stroke,
        );
        canvas.drawLine(
          Offset(size.width * 0.31, size.height * 0.51),
          Offset(size.width * 0.69, size.height * 0.51),
          stroke,
        );
        canvas.drawLine(
          Offset(center.dx, size.height * 0.68),
          Offset(size.width * 0.35, size.height * 0.85),
          stroke,
        );
        canvas.drawLine(
          Offset(center.dx, size.height * 0.68),
          Offset(size.width * 0.65, size.height * 0.85),
          stroke,
        );
        canvas.drawLine(
          Offset(size.width * 0.76, size.height * 0.14),
          Offset(size.width * 0.76, size.height * 0.49),
          stroke,
        );
        final flag = Path()
          ..moveTo(size.width * 0.76, size.height * 0.16)
          ..lineTo(size.width * 0.94, size.height * 0.20)
          ..lineTo(size.width * 0.76, size.height * 0.28);
        canvas.drawPath(flag, stroke);
      case _ServiceCategory.courts:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              size.width * 0.16,
              size.height * 0.23,
              size.width * 0.68,
              size.height * 0.54,
            ),
            Radius.circular(size.width * 0.04),
          ),
          stroke,
        );
        canvas.drawLine(
          Offset(center.dx, size.height * 0.24),
          Offset(center.dx, size.height * 0.76),
          stroke,
        );
        canvas.drawCircle(
          center,
          size.width * 0.10,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke.strokeWidth,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _ServiceGlyphPainter oldDelegate) =>
      oldDelegate.category != category || oldDelegate.color != color;
}

class _ServiceHubBrand extends StatelessWidget {
  final double scale;
  final bool onLight;

  const _ServiceHubBrand({this.scale = 1, this.onLight = false});

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    onLight
        ? 'assets/branding/servicehub_logo_service_blue.svg'
        : 'assets/branding/servicehub_logo_service_white.svg',
    width: 270 * scale,
    height: 78 * scale,
    fit: BoxFit.contain,
    semanticsLabel: 'ServiceHub - Seu hub de serviços',
  );
}

class _LoginErrorBanner extends StatelessWidget {
  final String message;

  const _LoginErrorBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 28),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFFFEBEE),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFD32F2F)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 18,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Color(0xFFD32F2F)),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                message,
                style: const TextStyle(
                  color: Color(0xFFD32F2F),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LanguageFlagButton extends StatelessWidget {
  final LoginLanguage language;
  final ValueChanged<LoginLanguage> onChanged;

  const _LanguageFlagButton({required this.language, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final label = language == LoginLanguage.ptBr ? "PT-BR" : "EN";
    final flag = language == LoginLanguage.ptBr ? "🇧🇷" : "🇺🇸";

    return PopupMenuButton<LoginLanguage>(
      tooltip: "Idioma / Language",
      initialValue: language,
      onSelected: onChanged,
      itemBuilder: (context) => const [
        PopupMenuItem(
          value: LoginLanguage.ptBr,
          child: Row(
            children: [
              Text('🇧🇷', style: TextStyle(fontSize: 22)),
              SizedBox(width: 8),
              Text('Português Brasil'),
            ],
          ),
        ),
        PopupMenuItem(
          value: LoginLanguage.en,
          child: Row(
            children: [
              Text('🇺🇸', style: TextStyle(fontSize: 22)),
              SizedBox(width: 8),
              Text('English'),
            ],
          ),
        ),
      ],
      child: Material(
        color: Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(flag, style: const TextStyle(fontSize: 22)),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  color: Color(0xFF102657),
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.keyboard_arrow_down,
                color: Color(0xFF102657),
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RigaudTechFooter extends StatelessWidget {
  final bool isPortuguese;

  const _RigaudTechFooter({required this.isPortuguese});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: _openRigaudTech,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.60),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isPortuguese ? "Desenvolvido por" : "Developed by",
                style: const TextStyle(
                  color: Color(0xFF55708F),
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Image.asset(
                  "assets/branding/logo_rigaud_tech_clean.png",
                  width: 58,
                  height: 16,
                  fit: BoxFit.contain,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openRigaudTech() async {
    final uri = Uri.parse('https://rigaudtech.com.br');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

class _LoginLoadingLabel extends StatelessWidget {
  const _LoginLoadingLabel();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset(
          "assets/branding/logo_rigaud_tech_clean.png",
          width: 34,
          height: 16,
          fit: BoxFit.contain,
        ),
        const SizedBox(width: 10),
        const Text(
          'Entrando...',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }
}

class _DownloadLinks extends StatelessWidget {
  final bool isPortuguese;

  const _DownloadLinks({required this.isPortuguese});

  Future<void> _openAndroidDownload() async {
    // Keep the version in the filename so downloaded installers can be
    // identified without opening the package metadata.
    final uri = Uri.base.resolve('downloads/servicehub-1.1.1+3.apk');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      children: [
        OutlinedButton.icon(
          onPressed: _openAndroidDownload,
          icon: const Icon(Icons.android, size: 16),
          label: Text(isPortuguese ? 'Download Android' : 'Android download'),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFF168A55),
            backgroundColor: const Color(0xFFEAF8F1),
            side: const BorderSide(color: Color(0xFFA8DCC0)),
            minimumSize: const Size(0, 36),
            padding: const EdgeInsets.symmetric(horizontal: 9),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
            ),
            textStyle: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        OutlinedButton.icon(
          onPressed: null,
          icon: const Icon(Icons.apple, size: 16),
          label: Text(isPortuguese ? 'App Store em breve' : 'App Store soon'),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFF526477),
            disabledForegroundColor: const Color(0xFF526477),
            backgroundColor: const Color(0xFFF0F4F8),
            side: const BorderSide(color: Color(0xFFD1DCE7)),
            minimumSize: const Size(0, 36),
            padding: const EdgeInsets.symmetric(horizontal: 9),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
            ),
            textStyle: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _AccessModeSelector extends StatelessWidget {
  final LoginMode loginMode;
  final bool isPortuguese;
  final bool enabled;
  final ValueChanged<LoginMode> onChanged;

  const _AccessModeSelector({
    required this.loginMode,
    required this.isPortuguese,
    this.enabled = true,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F7FC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFD8E7F2)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _AccessModeButton(
              selected: loginMode == LoginMode.customer,
              icon: Icons.person_outline,
              title: isPortuguese ? "Cliente" : "Customer",
              subtitle: isPortuguese ? "Buscar serviços" : "Find services",
              onTap: enabled ? () => onChanged(LoginMode.customer) : null,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _AccessModeButton(
              selected: loginMode == LoginMode.partner,
              icon: Icons.business_outlined,
              title: isPortuguese ? "Parceiro" : "Partner",
              subtitle: isPortuguese ? "Gerir serviços" : "Manage services",
              onTap: enabled ? () => onChanged(LoginMode.partner) : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _AccessModeButton extends StatelessWidget {
  final bool selected;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  const _AccessModeButton({
    required this.selected,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      decoration: BoxDecoration(
        color: selected ? Colors.white : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        boxShadow: selected
            ? const [
                BoxShadow(
                  color: Color(0x1A102657),
                  blurRadius: 14,
                  offset: Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                color: selected
                    ? const Color(0xFF169FC4)
                    : const Color(0xFF55708F),
                size: 19,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF102657),
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF55708F),
                        fontSize: 10,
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
}

class _BrandHaloPainter extends CustomPainter {
  const _BrandHaloPainter();

  // Adjust corner fade and halo opacity here (0.0 transparent, 1.0 opaque).
  static const double leftFadeOpacity = 0.48;
  static const double midFadeOpacity = 0.20;
  static const double haloCoreOpacity = 0.42;
  static const double haloMidOpacity = 0.18;
  static const double haloGlowOpacity = 0.38;
  static const double haloRingOpacity = 0.88;

  @override
  void paint(Canvas canvas, Size size) {
    final fadeBounds = Rect.fromLTWH(0, 0, size.width * 0.72, size.height);
    final themeBlue = const Color(0xFF087ECB);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            themeBlue.withValues(alpha: leftFadeOpacity),
            themeBlue.withValues(alpha: midFadeOpacity),
            themeBlue.withValues(alpha: 0),
          ],
          stops: const [0, 0.52, 1],
        ).createShader(fadeBounds),
    );
    if (size.width < 980) return;

    final center = Offset(size.width * 0.02, size.height * 0.52);
    final radius = math.min(size.width * 0.32, size.height * 0.56).toDouble();
    final bounds = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          center: Alignment(0.18, 0),
          colors: [
            const Color.fromARGB(
              251,
              7,
              76,
              130,
            ).withValues(alpha: haloCoreOpacity),
            const Color.fromARGB(
              251,
              7,
              76,
              130,
            ).withValues(alpha: haloMidOpacity),
            const Color.fromARGB(255, 1, 79, 139).withValues(alpha: 0),
          ],
          stops: [0, 0.68, 1],
        ).createShader(bounds),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = themeBlue.withValues(alpha: haloGlowOpacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = const Color.fromARGB(
          255,
          6,
          72,
          158,
        ).withValues(alpha: haloRingOpacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(covariant _BrandHaloPainter oldDelegate) => false;
}

class _LoginBackgroundPainter extends CustomPainter {
  final LoginMode mode;

  const _LoginBackgroundPainter(this.mode);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();

    final anchors = _LoginMapAnchors.fromSize(size);

    final parkingRoute = _routeBetween(anchors.hub, anchors.parking, 0.16);
    _drawNavigationRoute(
      canvas,
      parkingRoute,
      const Color(0xFF318BFF),
      opacity: 0.58,
    );

    final route = _routeBetween(anchors.hub, anchors.vehicle, -0.15);
    final routeColor = mode == LoginMode.customer
        ? const Color(0xFF05D9F2)
        : const Color(0xFF27DDAA);
    _drawNavigationRoute(canvas, route, routeColor, opacity: 0.9);

    final motorcycleRoute = _routeBetween(anchors.hub, anchors.tourism, 0.14);
    _drawNavigationRoute(
      canvas,
      motorcycleRoute,
      const Color(0xFF34A9FF),
      opacity: 0.55,
    );

    final pedestrianRoute = _routeBetween(anchors.hub, anchors.courts, -0.12);
    _drawNavigationRoute(
      canvas,
      pedestrianRoute,
      const Color(0xFF5BCBFF),
      opacity: 0.48,
    );

    _drawMapPin(
      canvas,
      anchors.parking,
      size.shortestSide * (anchors.isMobile ? 0.074 : 0.086),
      _ServiceCategory.parking,
      const Color(0xFF358BFF),
    );
    _drawMapPin(
      canvas,
      anchors.vehicle,
      size.shortestSide * (anchors.isMobile ? 0.074 : 0.086),
      _ServiceCategory.vehicles,
      const Color(0xFF39C6FF),
    );
    _drawMapPin(
      canvas,
      anchors.tourism,
      size.shortestSide * (anchors.isMobile ? 0.074 : 0.086),
      _ServiceCategory.tourism,
      const Color(0xFF269DFF),
    );
    _drawMapPin(
      canvas,
      anchors.courts,
      size.shortestSide * (anchors.isMobile ? 0.074 : 0.086),
      _ServiceCategory.courts,
      const Color(0xFF55D4FF),
    );

    _drawRouteAgent(canvas, _pointOnPath(route, 0.56), _RouteAgent.car);
    _drawRouteAgent(
      canvas,
      _pointOnPath(motorcycleRoute, 0.42),
      _RouteAgent.motorcycle,
    );
    _drawRouteAgent(
      canvas,
      _pointOnPath(pedestrianRoute, 0.62),
      _RouteAgent.pedestrian,
    );
    _drawHubMarker(
      canvas,
      anchors.hub,
      size.shortestSide * (anchors.isMobile ? 0.12 : 0.15),
      routeColor,
    );
    canvas.restore();
  }

  Path _routeBetween(Offset start, Offset end, double bend) {
    final delta = end - start;
    final normal = Offset(-delta.dy, delta.dx) * bend;
    return Path()
      ..moveTo(start.dx, start.dy)
      ..cubicTo(
        start.dx + delta.dx * 0.32 + normal.dx,
        start.dy + delta.dy * 0.32 + normal.dy,
        start.dx + delta.dx * 0.68 + normal.dx,
        start.dy + delta.dy * 0.68 + normal.dy,
        end.dx,
        end.dy,
      );
  }

  void _drawNavigationRoute(
    Canvas canvas,
    Path path,
    Color color, {
    double opacity = 1,
  }) {
    final strokePaint = Paint()
      ..color = color.withValues(alpha: 0.58 * opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: 0.20 * opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawPath(path, strokePaint);
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFFE1FAFF).withValues(alpha: 0.34 * opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7
        ..strokeCap = StrokeCap.round,
    );
    final dashPaint = Paint()
      ..color = const Color(0xFFE9FCFF).withValues(alpha: 0.78 * opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..strokeCap = StrokeCap.round;
    for (final metric in path.computeMetrics()) {
      for (var distance = 0.0; distance < metric.length; distance += 14) {
        final end = math.min(distance + 4.5, metric.length).toDouble();
        canvas.drawPath(metric.extractPath(distance, end), dashPaint);
      }
    }
  }

  Offset _pointOnPath(Path path, double progress) {
    final metrics = path.computeMetrics();
    if (metrics.isEmpty) return Offset.zero;
    final metric = metrics.first;
    final distance = metric.length * progress.clamp(0, 1);
    return metric.getTangentForOffset(distance)?.position ?? Offset.zero;
  }

  void _drawMapPin(
    Canvas canvas,
    Offset anchor,
    double size,
    _ServiceCategory category,
    Color color,
  ) {
    final center = Offset(anchor.dx, anchor.dy - size * 0.42);
    canvas.drawCircle(
      Offset(anchor.dx, anchor.dy + 2),
      size * 0.19,
      Paint()
        ..color = color.withValues(alpha: 0.42)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, size * 0.13),
    );
    final pin = Path()
      ..moveTo(center.dx - size * 0.43, center.dy - size * 0.05)
      ..cubicTo(
        center.dx - size * 0.43,
        center.dy - size * 0.64,
        center.dx + size * 0.43,
        center.dy - size * 0.64,
        center.dx + size * 0.43,
        center.dy - size * 0.05,
      )
      ..cubicTo(
        center.dx + size * 0.43,
        center.dy + size * 0.32,
        center.dx,
        anchor.dy,
        center.dx,
        anchor.dy,
      )
      ..cubicTo(
        center.dx,
        anchor.dy,
        center.dx - size * 0.43,
        center.dy + size * 0.32,
        center.dx - size * 0.43,
        center.dy - size * 0.05,
      )
      ..close();
    final pinBounds = Rect.fromLTRB(
      anchor.dx - size * 0.44,
      anchor.dy - size * 1.08,
      anchor.dx + size * 0.44,
      anchor.dy + size * 0.06,
    );
    canvas.drawPath(
      pin,
      Paint()
        ..color = color.withValues(alpha: 0.32)
        ..style = PaintingStyle.stroke
        ..strokeWidth = size * 0.13
        ..strokeCap = StrokeCap.round
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, size * 0.12),
    );
    canvas.drawPath(
      pin,
      Paint()..color = const Color(0xFF07162A).withValues(alpha: 0.84),
    );
    canvas.drawPath(
      pin,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color, const Color(0xFF42E8FF)],
        ).createShader(pinBounds)
        ..style = PaintingStyle.stroke
        ..strokeWidth = size * 0.045
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    canvas.drawCircle(
      center,
      size * 0.26,
      Paint()..color = const Color(0xFF06152B).withValues(alpha: 0.96),
    );
    canvas.drawCircle(
      center,
      size * 0.26,
      Paint()
        ..color = color.withValues(alpha: 0.82)
        ..style = PaintingStyle.stroke
        ..strokeWidth = size * 0.025,
    );
    canvas.save();
    canvas.translate(center.dx - size * 0.17, center.dy - size * 0.17);
    canvas.scale(size * 0.34 / 24);
    _ServiceGlyphPainter(
      category: category,
      color: const Color(0xFFEAF9FF),
    ).paint(canvas, const Size(24, 24));
    canvas.restore();
  }

  void _drawHubMarker(Canvas canvas, Offset anchor, double size, Color color) {
    final center = Offset(anchor.dx, anchor.dy - size * 0.28);
    final pin = Path()
      ..moveTo(anchor.dx, anchor.dy + size * 0.52)
      ..cubicTo(
        anchor.dx + size * 0.13,
        anchor.dy + size * 0.24,
        anchor.dx + size * 0.49,
        anchor.dy - size * 0.06,
        anchor.dx + size * 0.49,
        anchor.dy - size * 0.24,
      )
      ..cubicTo(
        anchor.dx + size * 0.49,
        anchor.dy - size * 0.83,
        anchor.dx - size * 0.49,
        anchor.dy - size * 0.83,
        anchor.dx - size * 0.49,
        anchor.dy - size * 0.24,
      )
      ..cubicTo(
        anchor.dx - size * 0.49,
        anchor.dy - size * 0.06,
        anchor.dx - size * 0.13,
        anchor.dy + size * 0.24,
        anchor.dx,
        anchor.dy + size * 0.52,
      )
      ..close();
    final bounds = Rect.fromLTRB(
      anchor.dx - size * 0.5,
      anchor.dy - size * 1.12,
      anchor.dx + size * 0.5,
      anchor.dy + size * 0.58,
    );
    canvas.drawPath(
      pin,
      Paint()
        ..color = color.withValues(alpha: 0.40)
        ..style = PaintingStyle.stroke
        ..strokeWidth = size * 0.14
        ..strokeCap = StrokeCap.round
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, size * 0.14),
    );
    canvas.drawPath(
      pin,
      Paint()..color = const Color(0xFF06152B).withValues(alpha: 0.30),
    );
    canvas.drawPath(
      pin,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color, const Color(0xFF54E9FF)],
        ).createShader(bounds)
        ..style = PaintingStyle.stroke
        ..strokeWidth = size * 0.045
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    canvas.drawCircle(
      center,
      size * 0.30,
      Paint()
        ..color = color.withValues(alpha: 0.84)
        ..style = PaintingStyle.stroke
        ..strokeWidth = size * 0.035,
    );
    final iconPaint = Paint()
      ..color = const Color(0xFFEAF9FF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = size * 0.032
      ..strokeCap = StrokeCap.round;
    final nodes = [
      Offset(center.dx, center.dy - size * 0.13),
      Offset(center.dx - size * 0.14, center.dy + size * 0.09),
      Offset(center.dx + size * 0.14, center.dy + size * 0.09),
    ];
    canvas.drawLine(nodes[0], nodes[1], iconPaint);
    canvas.drawLine(nodes[0], nodes[2], iconPaint);
    canvas.drawLine(nodes[1], nodes[2], iconPaint);
    for (final node in nodes) {
      canvas.drawCircle(
        node,
        size * 0.042,
        Paint()..color = const Color(0xFFEAF9FF),
      );
    }
  }

  void _drawRouteAgent(Canvas canvas, Offset center, _RouteAgent agent) {
    const size = 23.0;
    canvas.drawCircle(
      center,
      size * 0.66,
      Paint()..color = const Color(0xFF041A34).withValues(alpha: 0.94),
    );
    final glyphColor = switch (agent) {
      _RouteAgent.car => const Color(0xFFE8FCFF),
      _RouteAgent.motorcycle => const Color(0xFFB7FFF0),
      _RouteAgent.pedestrian => const Color(0xFFFFFFFF),
    };
    if (agent == _RouteAgent.car) {
      canvas.save();
      canvas.translate(center.dx - 8, center.dy - 8);
      canvas.scale(16 / 24);
      _ServiceGlyphPainter(
        category: _ServiceCategory.vehicles,
        color: glyphColor,
      ).paint(canvas, const Size(24, 24));
      canvas.restore();
      return;
    }

    final paint = Paint()
      ..color = glyphColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (agent == _RouteAgent.motorcycle) {
      canvas.drawCircle(Offset(center.dx - 6, center.dy + 4), 3, paint);
      canvas.drawCircle(Offset(center.dx + 6, center.dy + 4), 3, paint);
      final bike = Path()
        ..moveTo(center.dx - 6, center.dy + 4)
        ..lineTo(center.dx - 1, center.dy - 2)
        ..lineTo(center.dx + 2, center.dy + 4)
        ..lineTo(center.dx + 6, center.dy + 4)
        ..lineTo(center.dx + 2, center.dy - 2)
        ..lineTo(center.dx - 1, center.dy - 2);
      canvas.drawPath(bike, paint);
      canvas.drawCircle(
        Offset(center.dx + 2, center.dy - 5),
        2,
        Paint()..color = glyphColor,
      );
      return;
    }

    canvas.drawCircle(
      Offset(center.dx, center.dy - 6),
      2.3,
      Paint()..color = glyphColor,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - 3),
      Offset(center.dx, center.dy + 3),
      paint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - 1),
      Offset(center.dx - 4, center.dy + 1),
      paint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - 1),
      Offset(center.dx + 4, center.dy + 1),
      paint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy + 3),
      Offset(center.dx - 3, center.dy + 7),
      paint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy + 3),
      Offset(center.dx + 3, center.dy + 7),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _LoginBackgroundPainter oldDelegate) {
    return oldDelegate.mode != mode;
  }
}

class _ModeGlowPainter extends CustomPainter {
  const _ModeGlowPainter(this.mode, {required this.progress});

  final LoginMode mode;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final anchors = _LoginMapAnchors.fromSize(size);
    final points = [
      anchors.hub,
      anchors.parking,
      anchors.vehicle,
      anchors.tourism,
      anchors.courts,
    ];
    final color = mode == LoginMode.customer
        ? const Color(0xFF39DFFF)
        : const Color(0xFF3CE8B2);
    final easedProgress = Curves.easeOutCubic.transform(
      progress.clamp(0, 1).toDouble(),
    );

    for (var index = 0; index < points.length; index++) {
      final start = index * 0.08;
      final phase = (easedProgress - start) / 0.42;
      if (phase <= 0 || phase >= 1) continue;

      final intensity = math.sin(phase * math.pi);
      final point = points[index];
      final radius = size.shortestSide * (0.006 + intensity * 0.014);
      canvas.drawCircle(
        point,
        radius,
        Paint()
          ..color = color.withValues(alpha: 0.28 * intensity)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.75),
      );
      canvas.drawCircle(
        point,
        size.shortestSide * (0.003 + intensity * 0.003),
        Paint()..color = const Color(0xFFE7FCFF).withValues(alpha: intensity),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ModeGlowPainter oldDelegate) {
    return oldDelegate.mode != mode || oldDelegate.progress != progress;
  }
}
