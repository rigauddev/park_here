import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/api_feedback.dart';
import '../providers/auth_provider.dart';
import 'login_page.dart';

/// Página aberta pelo link de ativação de 48 horas enviado ao cliente.
/// Não recebe nem mostra uma senha temporária.
class FirstAccessActivationPage extends ConsumerStatefulWidget {
  final String activationToken;

  const FirstAccessActivationPage({super.key, required this.activationToken});

  @override
  ConsumerState<FirstAccessActivationPage> createState() =>
      _FirstAccessActivationPageState();
}

class _FirstAccessActivationPageState
    extends ConsumerState<FirstAccessActivationPage> {
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  bool get _hasStrongPassword {
    final value = _password.text;
    return value.length >= 8 &&
        RegExp(r'[A-Z]').hasMatch(value) &&
        RegExp(r'[a-z]').hasMatch(value) &&
        RegExp(r'[^A-Za-z0-9]').hasMatch(value);
  }

  Future<void> _submit() async {
    if (!_hasStrongPassword) {
      await ApiFeedback.show(
        context,
        'Use ao menos 8 caracteres, com letras maiúscula e minúscula e um símbolo.',
      );
      return;
    }
    if (_password.text != _confirmation.text) {
      await ApiFeedback.show(context, 'As senhas não coincidem.');
      return;
    }
    setState(() => _submitting = true);
    try {
      await ref.read(authProvider.notifier).activateFirstAccess(
            activationToken: widget.activationToken,
            newPassword: _password.text,
          );
      if (!mounted) return;
      await ApiFeedback.show(
        context,
        'Conta ativada. Entre com seu e-mail e a nova senha.',
        isError: false,
      );
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginPage()),
        (_) => false,
      );
    } catch (_) {
      if (!mounted) return;
      await ApiFeedback.show(
        context,
        'Este link é inválido, já foi utilizado ou expirou. Solicite uma nova ativação.',
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ativar conta')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Defina sua senha',
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    const Text(
                      'Este link é pessoal, de uso único e expira em 48 horas.',
                      style: TextStyle(color: AppTheme.textMuted),
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _password,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(
                        labelText: 'Nova senha',
                        prefixIcon: Icon(Icons.lock_outline),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _confirmation,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(
                        labelText: 'Confirmar nova senha',
                        prefixIcon: Icon(Icons.lock_reset),
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _submitting ? null : _submit,
                        child: Text(_submitting ? 'Ativando...' : 'Ativar conta'),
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
}
