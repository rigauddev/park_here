import 'package:flutter/material.dart';

/// Local strings used by the app. Keep product copy here instead of scattering
/// language conditionals through widgets; feature-specific keys can be added
/// incrementally without changing the language selector or persistence layer.
class AppLocalizations {
  final Locale locale;
  const AppLocalizations(this.locale);

  static const delegate = _AppLocalizationsDelegate();
  static const supportedLocales = [Locale('pt', 'BR'), Locale('en')];

  bool get isEnglish => locale.languageCode == 'en';
  String get appName => 'ServiceHub';
  // Short brand line used by the approved ServiceHub login composition.
  // Keep it independent from the selected account mode so the customer and
  // partner flows share the same visual identity.
  String get loginTagline =>
      isEnglish ? 'Your hub of services' : 'Seu hub de serviços';
  String get email => isEnglish ? 'Email' : 'E-mail';
  String get password => isEnglish ? 'Password' : 'Senha';
  String get customer => isEnglish ? 'Customer' : 'Cliente';
  String get partner => isEnglish ? 'Partner' : 'Parceiro';
  String get bookParking => isEnglish ? 'Book parking' : 'Reservar vaga';
  String get manageServices => isEnglish ? 'Manage services' : 'Gerir serviços';

  String reservationStatus(String value) => switch (value) {
    'pre_reserved' => isEnglish ? 'Pre-reserved' : 'Pré-reserva',
    'pending' => isEnglish ? 'Pending' : 'Pendente',
    'pending_payment' => isEnglish ? 'Payment pending' : 'Pagamento pendente',
    'pending_invite' =>
      isEnglish ? 'Invitation pending' : 'Convocação pendente',
    'pending_whatsapp' =>
      isEnglish ? 'Awaiting confirmation' : 'Aguardando confirmação',
    'paid' => isEnglish ? 'Paid' : 'Pago',
    'confirmed' => isEnglish ? 'Confirmed' : 'Confirmada',
    'checked_in' => isEnglish ? 'Checked in' : 'Em permanência',
    'completed' => isEnglish ? 'Completed' : 'Finalizada',
    'cancelled' => isEnglish ? 'Cancelled' : 'Cancelada',
    'expired' => isEnglish ? 'Expired' : 'Expirada',
    _ => value,
  };

  String paymentStatus(String value) => switch (value) {
    'paid' => isEnglish ? 'Paid' : 'Pago',
    'pending_checkin' =>
      isEnglish ? 'Pay at check-in' : 'Pagamento no check-in',
    'pending' || 'payment_pending' => isEnglish ? 'Pending' : 'Pendente',
    'pending_payment' => isEnglish ? 'Payment pending' : 'Pagamento pendente',
    'failed' => isEnglish ? 'Failed' : 'Falhou',
    _ => value,
  };
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'pt' || locale.languageCode == 'en';

  @override
  Future<AppLocalizations> load(Locale locale) async =>
      AppLocalizations(locale);

  @override
  bool shouldReload(covariant LocalizationsDelegate<AppLocalizations> old) =>
      false;
}

extension AppLocalizationsContext on BuildContext {
  AppLocalizations get strings =>
      Localizations.of<AppLocalizations>(this, AppLocalizations) ??
      const AppLocalizations(Locale('pt', 'BR'));
}
