enum AuthStatus {
  initial,
  loading,
  authenticated,
  unauthenticated,
  mfaRequired,
  partnerPending,
}

enum AuthAccountType { customer, partner, admin }

class AuthState {
  final AuthStatus status;
  final String? accessToken;
  final String? refreshToken;
  final String? userEmail;
  final AuthAccountType? accountType;
  final String? role;
  final String? tenantId;
  final String? mfaToken;
  final String? approvalStatus;
  final String? approvalMessage;

  const AuthState({
    required this.status,
    this.accessToken,
    this.refreshToken,
    this.userEmail,
    this.accountType,
    this.role,
    this.tenantId,
    this.mfaToken,
    this.approvalStatus,
    this.approvalMessage,
  });

  factory AuthState.initial() => const AuthState(status: AuthStatus.initial);

  AuthState copyWith({
    AuthStatus? status,
    String? accessToken,
    String? refreshToken,
    String? userEmail,
    AuthAccountType? accountType,
    String? role,
    String? tenantId,
    String? mfaToken,
    bool clearMfaToken = false,
    String? approvalStatus,
    String? approvalMessage,
  }) {
    return AuthState(
      status: status ?? this.status,
      accessToken: accessToken ?? this.accessToken,
      refreshToken: refreshToken ?? this.refreshToken,
      userEmail: userEmail ?? this.userEmail,
      accountType: accountType ?? this.accountType,
      role: role ?? this.role,
      tenantId: tenantId ?? this.tenantId,
      mfaToken: clearMfaToken ? null : mfaToken ?? this.mfaToken,
      approvalStatus: approvalStatus ?? this.approvalStatus,
      approvalMessage: approvalMessage ?? this.approvalMessage,
    );
  }

  bool get isPartnerSession =>
      accountType == AuthAccountType.partner ||
      role != null && role != 'customer';

  bool get isPartnerOwner =>
      role == 'partner_manager' || role == 'parking_admin';

  bool get isTourGuide => role == 'tour_guide';

  bool get isOperator => role == 'operator';
}
