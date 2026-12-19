import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/legacy.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';
import '../../../core/services/push_notification_service.dart';
import '../../../core/widgets/api_feedback.dart';
import '../models/auth_state.dart';

final authProvider = StateNotifierProvider<AuthNotifier, AuthState>(
  (ref) => AuthNotifier(),
);

class AuthNotifier extends StateNotifier<AuthState> {
  AuthNotifier() : super(AuthState.initial()) {
    ApiService.onUnauthorized = () async {
      await logout();
      await ApiFeedback.showSessionExpired();
    };
    checkAuthOnStartup();
  }

  final _storage = LocalStorageService();
  final _api = ApiService();
  int _authFlowGeneration = 0;

  /// 🔎 Verifica token ao iniciar app
  Future<void> checkAuthOnStartup() async {
    final startupGeneration = _authFlowGeneration;
    final tokens = await _storage.getTokens();
    if (startupGeneration != _authFlowGeneration ||
        state.status == AuthStatus.authenticated ||
        state.status == AuthStatus.mfaRequired) {
      return;
    }
    final tokenClaims = _decodeAccessClaims(tokens["access"]);
    final role = tokens["role"] ?? tokenClaims["role"];
    final tenantId = tokens["tenant_id"] ?? tokenClaims["tenant_id"];
    final accountTypeName =
        tokens["account_type"] ?? _accountTypeNameFromRole(role);
    final accountType = accountTypeName == "partner"
        ? AuthAccountType.partner
        : accountTypeName == "admin"
        ? AuthAccountType.admin
        : AuthAccountType.customer;

    // A login/MFA flow may finish while this asynchronous startup check is
    // reading storage. Never overwrite the freshly authenticated session
    // (this was causing admin login to return with the previous customer role).
    if (state.status == AuthStatus.authenticated) return;

    if (tokens["access"] != null && _isExpired(tokenClaims["exp"])) {
      if (startupGeneration != _authFlowGeneration) return;
      await logout();
      // Let AuthGate rebuild to the signed-out screen before presenting the
      // same centered feedback used for an API 401 during an active session.
      await Future<void>.delayed(Duration.zero);
      await ApiFeedback.showSessionExpired();
      return;
    }

    if (tokens["access"] != null) {
      state = state.copyWith(
        status: AuthStatus.authenticated,
        accessToken: tokens["access"],
        refreshToken: tokens["refresh"],
        userEmail: tokens["user_email"],
        accountType: accountType,
        role: role,
        tenantId: tenantId,
        clearMfaToken: true,
      );
      unawaited(
        PushNotificationService.instance.registerForUser(tokens["access"]!),
      );
    } else if (state.status == AuthStatus.initial ||
        state.status == AuthStatus.loading) {
      // Do not overwrite a login/MFA transition that completed while the
      // asynchronous startup token check was still running.
      state = state.copyWith(status: AuthStatus.unauthenticated);
    }
  }

  /// 🔑 LOGIN
  Future<void> login(
    String email,
    String password, {
    AuthAccountType accountType = AuthAccountType.customer,
  }) async {
    _authFlowGeneration++;
    // Discard the previous identity before beginning a new MFA challenge.
    // This prevents account switching from reusing stale tokens or role data.
    state = AuthState(status: AuthStatus.loading, accountType: accountType);

    final normalizedEmail = email.toLowerCase();
    final accountTypeName = accountType == AuthAccountType.customer
        ? "customer"
        : accountType == AuthAccountType.admin
        ? "admin"
        : "partner";

    try {
      final response = await _api.post("/auth/login", {
        "email": normalizedEmail,
        "password": password,
        "account_type": accountTypeName,
      });

      // When MFA is disabled by the backend, login already returns the
      // session tokens. Do not force the user into the MFA screen or call
      // /auth/verify-mfa with a missing token.
      final accessToken = response["access_token"]?.toString();
      final refreshToken = response["refresh_token"]?.toString();
      if (response["mfa_required"] != true &&
          accessToken != null &&
          refreshToken != null) {
        final tokenClaims = _decodeAccessClaims(accessToken);
        final role = response["role"] as String? ?? tokenClaims["role"];
        final tenantId =
            response["tenant_id"] as String? ?? tokenClaims["tenant_id"];
        final resolvedAccountType =
            response["account_type"] as String? ?? accountTypeName;
        final resolvedType = resolvedAccountType == "partner"
            ? AuthAccountType.partner
            : resolvedAccountType == "admin"
            ? AuthAccountType.admin
            : AuthAccountType.customer;

        state = state.copyWith(
          status: AuthStatus.authenticated,
          accessToken: accessToken,
          refreshToken: refreshToken,
          accountType: resolvedType,
          role: role,
          tenantId: tenantId,
          clearMfaToken: true,
        );
        try {
          await _storage.saveTokens(
            accessToken,
            refreshToken,
            accountType: resolvedAccountType,
            userEmail: normalizedEmail,
            role: role,
            tenantId: tenantId,
          );
        } catch (_) {
          // Keep the in-memory session authenticated if storage is unavailable.
        }
        unawaited(
          PushNotificationService.instance.registerForUser(accessToken),
        );
        return;
      }

      state = state.copyWith(
        status: AuthStatus.mfaRequired,
        userEmail: normalizedEmail,
        accountType: accountType,
        mfaToken: response["mfa_token"] as String?,
      );
    } on ApiConnectionException {
      state = const AuthState(status: AuthStatus.unauthenticated);
      throw Exception("Não foi possível conectar com a API");
    } catch (error) {
      final message = error.toString().replaceFirst('Exception: ', '');
      if (accountType == AuthAccountType.partner &&
          (message.toLowerCase().contains('aprovação') ||
              message.toLowerCase().contains('documentação') ||
              message.toLowerCase().contains('vistoria'))) {
        state = state.copyWith(
          status: AuthStatus.partnerPending,
          approvalStatus: message.toLowerCase().contains('vistoria')
              ? 'waiting_inspection'
              : 'waiting_documents',
          approvalMessage: message,
        );
        return;
      }
      state = const AuthState(status: AuthStatus.unauthenticated);
      throw Exception("Credenciais inválidas");
    }
  }

  /// 🔐 MFA
  Future<void> verifyMfa(String code) async {
    _authFlowGeneration++;
    final mfaToken = state.mfaToken;

    if (mfaToken == null) {
      state = state.copyWith(status: AuthStatus.unauthenticated);
      throw Exception("Credenciais inválidas");
    }

    try {
      final response = await _api.post("/auth/verify-mfa", {
        "mfa_token": mfaToken,
        "code": code,
      });

      final accessToken = response["access_token"]?.toString();
      final refreshToken = response["refresh_token"]?.toString();
      if (accessToken == null || refreshToken == null) {
        throw Exception("Resposta de autenticação incompleta");
      }
      final tokenClaims = _decodeAccessClaims(accessToken);
      final role = response["role"] as String? ?? tokenClaims["role"];
      final tenantId =
          response["tenant_id"] as String? ?? tokenClaims["tenant_id"];
      final accountTypeName =
          response["account_type"] as String? ?? _accountTypeNameFromRole(role);
      final accountType = accountTypeName == "partner"
          ? AuthAccountType.partner
          : accountTypeName == "admin"
          ? AuthAccountType.admin
          : AuthAccountType.customer;

      state = state.copyWith(
        status: AuthStatus.authenticated,
        accessToken: accessToken,
        refreshToken: refreshToken,
        accountType: accountType,
        role: role,
        tenantId: tenantId,
        clearMfaToken: true,
      );
      // Persistência é uma melhoria para a próxima abertura, mas não pode
      // desfazer uma autenticação concluída (isso fazia o app voltar ao login
      // no web/mobile quando o storage demorava ou falhava).
      try {
        await _storage.saveTokens(
          accessToken,
          refreshToken,
          accountType: accountTypeName,
          userEmail: state.userEmail,
          role: role,
          tenantId: tenantId,
        );
      } catch (_) {
        // A sessão em memória permanece autenticada.
      }
    } on ApiConnectionException {
      state = const AuthState(status: AuthStatus.unauthenticated);
      throw Exception("Não foi possível conectar com a API");
    } catch (_) {
      state = const AuthState(status: AuthStatus.unauthenticated);
      throw Exception("Credenciais inválidas");
    }
  }

  void resetLoginFlow() {
    _authFlowGeneration++;
    state = const AuthState(status: AuthStatus.unauthenticated);
  }

  Future<String> requestEmailValidationCode(String email) async {
    final response = await _api.post("/auth/email/request-code", {
      "email": email.trim().toLowerCase(),
    });
    return response["email_token"] as String;
  }

  Future<void> verifyEmailValidationCode(String token, String code) async {
    await _api.post("/auth/email/verify-code", {
      "email_token": token,
      "code": code,
    });
  }

  Future<Map<String, dynamic>> registerPartner({
    required String serviceType,
    required String companyName,
    required String documentType,
    required String documentNumber,
    required String responsibleName,
    required String email,
    required String password,
    String? phone,
    bool phoneIsWhatsApp = false,
    required bool hasInsurance,
    String? insuranceProvider,
    String? instagram,
    List<Map<String, dynamic>> documents = const [],
  }) {
    return _api.post('/partners/signup', {
      'service_type': serviceType,
      'company_name': companyName.trim(),
      'document_type': documentType,
      'document_number': documentNumber,
      'responsible_name': responsibleName.trim(),
      'email': email.trim().toLowerCase(),
      'password': password,
      'phone': phone?.trim().isEmpty == true ? null : phone?.trim(),
      'phone_is_whatsapp': phoneIsWhatsApp,
      'has_insurance': hasInsurance,
      'insurance_provider': insuranceProvider?.trim().isEmpty == true
          ? null
          : insuranceProvider?.trim(),
      'instagram': instagram?.trim().isEmpty == true ? null : instagram?.trim(),
      'documents': documents,
    });
  }

  Future<void> registerCustomer({
    required String name,
    required String cpf,
    required String email,
    required String password,
    required String phone,
    bool phoneIsWhatsApp = false,
  }) async {
    await _api.post('/auth/customer-signup', {
      'name': name.trim(),
      'firt_name': name.trim().split(' ').first,
      'cpf': cpf,
      'email': email.trim().toLowerCase(),
      'password': password,
      'phone': phone,
      'phone_is_whatsapp': phoneIsWhatsApp,
    });
    // Cadastro não inicia sessão. O usuário deve ser redirecionado ao login
    // para confirmar explicitamente suas credenciais (evita sessão automática
    // após criação de conta e mantém o mesmo comportamento de parceiros).
    // O backend mantém os tokens na resposta por compatibilidade com clientes
    // antigos, mas este cliente deliberadamente não os persiste.
    state = const AuthState(status: AuthStatus.unauthenticated);
  }

  Future<String> requestPasswordReset(String email) async {
    final response = await _api.post("/auth/password/request-reset", {
      "email": email.trim().toLowerCase(),
    });
    return response["reset_token"] as String;
  }

  Future<void> verifyPasswordResetCode(String token, String code) async {
    await _api.post("/auth/password/verify-code", {
      "reset_token": token,
      "code": code,
    });
  }

  Future<void> resetPassword({
    required String token,
    required String code,
    required String newPassword,
  }) async {
    await _api.post("/auth/password/reset", {
      "reset_token": token,
      "code": code,
      "new_password": newPassword,
    });
  }

  /// Finaliza a ativação de uma conta criada presencialmente por um parceiro.
  /// O token é de uso único e curto; nenhuma senha provisória é enviada por e-mail.
  Future<void> activateFirstAccess({
    required String activationToken,
    required String newPassword,
  }) async {
    await _api.post('/auth/password/activate-first-access', {
      'activation_token': activationToken,
      'new_password': newPassword,
    });
  }

  /// 🆕 REGISTER
  Future<void> register(String name, String email, String password) async {
    state = state.copyWith(status: AuthStatus.loading);

    await Future.delayed(const Duration(seconds: 1));

    // Aqui depois vai chamar backend

    state = state.copyWith(status: AuthStatus.unauthenticated);
  }

  /// 🔄 REFRESH TOKEN
  Future<void> refreshToken() async {
    final tokens = await _storage.getTokens();

    if (tokens["refresh"] == null) {
      logout();
      return;
    }

    // Aqui depois chamará backend
    const newAccess = "new_access_token";

    await _storage.saveTokens(
      newAccess,
      tokens["refresh"]!,
      accountType: tokens["account_type"],
      userEmail: tokens["user_email"],
      role: tokens["role"],
      tenantId: tokens["tenant_id"],
    );

    state = state.copyWith(accessToken: newAccess);
  }

  /// 🚪 LOGOUT
  Future<void> logout() async {
    _authFlowGeneration++;
    await PushNotificationService.instance.dispose();
    await _storage.clear();
    state = const AuthState(status: AuthStatus.unauthenticated);
  }

  String _accountTypeNameFromRole(String? role) {
    return role == null || role == 'customer' ? 'customer' : 'partner';
  }

  bool _isExpired(dynamic exp) {
    if (exp == null) return false;
    final expiresAtSeconds = exp is int ? exp : int.tryParse(exp.toString());
    if (expiresAtSeconds == null) return false;
    final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return expiresAtSeconds <= nowSeconds;
  }

  Map<String, dynamic> _decodeAccessClaims(String? token) {
    if (token == null) return {};

    try {
      final parts = token.split('.');
      if (parts.length < 2) return {};

      final normalizedPayload = base64Url.normalize(parts[1]);
      final payload = utf8.decode(base64Url.decode(normalizedPayload));
      final data = jsonDecode(payload) as Map<String, dynamic>;

      return {
        'role': data['role'] as String?,
        'tenant_id': data['tenant_id'] as String?,
        'exp': data['exp'],
      };
    } catch (_) {
      return {};
    }
  }
}
