import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show
        AuthException,
        AuthFlowType,
        GoTrueClient,
        OtpType,
        SignOutScope,
        UserAttributes;

import 'core.dart';

enum _Step { email, code, password }

class PasswordResetPage extends StatefulWidget {
  const PasswordResetPage({
    super.key,
    this.initialEmail = '',
    this.createClient,
  });
  final String initialEmail;
  final GoTrueClient Function()? createClient;

  @override
  State<PasswordResetPage> createState() => _PasswordResetPageState();
}

class _PasswordResetPageState extends State<PasswordResetPage> {
  // Keep the short-lived recovery session out of the app's login listener
  // and secure storage. The email contains a numeric OTP, never a redirect.
  late final auth =
      widget.createClient?.call() ??
      GoTrueClient(
        url: '$backend/auth/v1',
        headers: {'apikey': publicKey},
        autoRefreshToken: false,
        flowType: AuthFlowType.implicit,
      );
  late final email = TextEditingController(
    text: widget.initialEmail.contains('@') ? widget.initialEmail.trim() : '',
  );
  final code = TextEditingController();
  final password = TextEditingController();
  final confirmPassword = TextEditingController();
  _Step step = _Step.email;
  bool busy = false;
  bool hidden = true;
  String? error;
  int seconds = 0;
  Timer? countdown;

  String get address => email.text.trim().toLowerCase();

  Future<void> closeSession() async {
    try {
      if (auth.currentSession != null) {
        await auth.signOut(scope: SignOutScope.local);
      }
    } catch (_) {
      // No session is persisted even if the device is offline.
    } finally {
      auth.dispose();
    }
  }

  @override
  void dispose() {
    countdown?.cancel();
    email.dispose();
    code.dispose();
    password.dispose();
    confirmPassword.dispose();
    unawaited(closeSession());
    super.dispose();
  }

  Future<void> requestCode() async {
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(address) ||
        address.endsWith('@username.abonman.invalid')) {
      throw const FormatException(
        'Kayıt olurken kullandığın e-posta adresini gir.',
      );
    }
    try {
      await auth.resetPasswordForEmail(address);
    } on AuthException catch (e) {
      if (e.code != 'user_not_found') rethrow;
    }
    if (!mounted) return;
    code.clear();
    step = _Step.code;
    seconds = 60;
    countdown?.cancel();
    countdown = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() => seconds--);
      if (seconds == 0) timer.cancel();
    });
  }

  Future<void> submit({bool resend = false}) async {
    if (busy || (resend && seconds > 0)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      error = null;
      busy = true;
    });
    final sending = step == _Step.email || resend;
    try {
      if (sending) {
        await requestCode();
      } else if (step == _Step.code) {
        if (!RegExp(r'^\d{6,10}$').hasMatch(code.text)) {
          throw const FormatException('E-postadaki sayısal kodu gir.');
        }
        final verified = await auth.verifyOTP(
          email: address,
          token: code.text,
          type: OtpType.recovery,
        );
        if (!mounted) return;
        if (verified.session == null) {
          throw const FormatException('Kod doğrulanamadı. Yeni bir kod iste.');
        }
        countdown?.cancel();
        code.clear();
        step = _Step.password;
      } else {
        if (password.text.length < 6) {
          throw const FormatException('Şifren en az 6 karakter olmalı.');
        }
        if (utf8.encode(password.text).length > 72) {
          throw const FormatException(
            'Şifren çok uzun. Biraz kısaltıp tekrar dene.',
          );
        }
        if (password.text != confirmPassword.text) {
          throw const FormatException('Şifreler eşleşmiyor.');
        }
        await auth.updateUser(UserAttributes(password: password.text));
        if (!mounted) return;
        TextInput.finishAutofillContext();
        Navigator.pop(context, address);
      }
    } on AuthException catch (e) {
      error = switch (e.code) {
        'same_password' => 'Önceki şifrenden farklı bir şifre seç.',
        'weak_password' => 'Daha güçlü bir şifre seç.',
        'over_email_send_rate_limit' ||
        'over_request_rate_limit' => 'Biraz bekleyip tekrar dene.',
        'otp_expired' =>
          'Kod hatalı veya süresi dolmuş. Yeni bir kod isteyebilirsin.',
        _ when e.statusCode == '429' => 'Biraz bekleyip tekrar dene.',
        _ when sending => 'Kod gönderilemedi. Biraz sonra tekrar dene.',
        _ when step == _Step.code =>
          'Kod doğrulanamadı. Kodu kontrol edip tekrar dene.',
        _ => 'Şifre değiştirilemedi. Süre dolduysa baştan yeni bir kod iste.',
      };
    } catch (e) {
      error = errorText(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget secretField(TextEditingController controller, String label) =>
      TextField(
        controller: controller,
        enabled: !busy,
        obscureText: hidden,
        autocorrect: false,
        enableSuggestions: false,
        autofillHints: const [AutofillHints.newPassword],
        textInputAction: controller == password
            ? TextInputAction.next
            : TextInputAction.done,
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: controller == password
              ? IconButton(
                  onPressed: () => setState(() => hidden = !hidden),
                  tooltip: hidden ? 'Şifreleri göster' : 'Şifreleri gizle',
                  icon: Icon(
                    hidden ? LucideIcons.eye : LucideIcons.eyeOff,
                    size: 20,
                  ),
                )
              : null,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final (title, help, action) = switch (step) {
      _Step.email => (
        'Şifreni sıfırla',
        'Hesabına kayıtlı e-posta adresine bir kod göndereceğiz.',
        'Kod gönder',
      ),
      _Step.code => (
        'Kodu gir',
        '$address bir hesaba bağlıysa kod bu adrese gönderildi. Gelen kutunu ve spam klasörünü kontrol et.',
        'Kodu doğrula',
      ),
      _Step.password => (
        'Yeni şifre belirle',
        'En az 6 karakter kullan.',
        'Şifreyi değiştir',
      ),
    };
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: AutofillGroup(
                  onDisposeAction: AutofillContextAction.cancel,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PageHead(title, subtitle: help),
                      const SizedBox(height: 20),
                      if (step == _Step.email)
                        TextField(
                          key: const ValueKey('reset-email'),
                          controller: email,
                          enabled: !busy,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email],
                          autocorrect: false,
                          decoration: const InputDecoration(
                            labelText: 'E-posta',
                          ),
                        )
                      else if (step == _Step.code)
                        TextField(
                          key: const ValueKey('reset-code'),
                          controller: code,
                          enabled: !busy,
                          keyboardType: TextInputType.number,
                          autofillHints: const [AutofillHints.oneTimeCode],
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          maxLength: 10,
                          decoration: const InputDecoration(
                            labelText: 'Doğrulama kodu',
                            counterText: '',
                          ),
                        )
                      else ...[
                        secretField(password, 'Yeni şifre'),
                        const SizedBox(height: 16),
                        secretField(confirmPassword, 'Yeni şifre tekrar'),
                      ],
                      if (error != null) ...[
                        const SizedBox(height: 12),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            error!,
                            style: TextStyle(color: context.c.danger),
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      ActionButton(action, onPressed: busy ? null : submit),
                      if (step == _Step.email)
                        Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: Text(
                            'Yalnızca kullanıcı adıyla kayıt olduysan e-postayla şifre sıfırlayamazsın.',
                            style: TextStyle(
                              fontSize: 14,
                              color: context.c.secondary,
                            ),
                          ),
                        ),
                      if (step == _Step.code) ...[
                        TextButton(
                          onPressed: seconds > 0 || busy
                              ? null
                              : () => submit(resend: true),
                          child: Text(
                            seconds == 0
                                ? 'Tekrar kod gönder'
                                : 'Tekrar kod gönder ($seconds sn)',
                          ),
                        ),
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => setState(() {
                                  step = _Step.email;
                                  error = null;
                                  code.clear();
                                }),
                          child: const Text('E-posta adresini değiştir'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
