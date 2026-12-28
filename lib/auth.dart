import 'package:flutter/services.dart';

import 'core.dart';
import 'people/people.dart';
import 'settings.dart';
import 'recovery.dart';

class AuthPage extends StatefulWidget {
  const AuthPage({super.key, this.invite = '', this.onConsumeInvite});
  final String invite;
  final VoidCallback? onConsumeInvite;
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  late bool register = widget.invite.isNotEmpty;
  bool hide = true, create = false, submitting = false;
  String? error;
  final identifier = TextEditingController(),
      password = TextEditingController(),
      name = TextEditingController(),
      email = TextEditingController(),
      group = TextEditingController();
  late final code = TextEditingController(text: widget.invite);

  @override
  void dispose() {
    for (final t in [identifier, password, name, email, group, code]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    if (submitting) return;
    FocusScope.of(context).unfocus();
    setState(() {
      error = null;
      submitting = true;
    });
    final id = identifier.text
        .trim()
        .replaceFirst(RegExp(r'^@+'), '')
        .toLowerCase();
    final secret = password.text;
    try {
      if (register && name.text.trim().length < 2) {
        throw const FormatException('Adını ve soyadını gir.');
      }
      if (id.isEmpty && (!register || email.text.trim().isEmpty)) {
        throw const FormatException('Kullanıcı adı veya e-posta adresini gir.');
      }
      if (secret.isEmpty) {
        throw const FormatException('Şifreni gir.');
      }
      if (register && secret.length < 6) {
        throw const FormatException('Şifren en az 6 karakter olmalı.');
      }
      if (register && create && group.text.trim().length < 2) {
        throw const FormatException('Grubuna bir ad ver.');
      }
      if (!register && id.contains('@')) {
        await db.auth.signInWithPassword(email: id, password: secret);
      } else {
        final response = await db.functions.invoke(
          register ? 'password-register' : 'password-login',
          body: {
            'password': secret,
            'username': id,
            if (register) ...{
              'displayName': name.text.trim(),
              'email': email.text.trim(),
              if (create)
                'groupName': group.text.trim()
              else if (code.text.trim().isNotEmpty)
                'inviteCode': inviteCode(code.text),
            },
          },
        );
        final session = response.data['session'];
        if (register) widget.onConsumeInvite?.call();
        await db.auth.setSession(
          session['refresh_token'],
          accessToken: session['access_token'],
        );
      }
      TextInput.finishAutofillContext();
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  Future<void> _openPasswordReset() async {
    final initial = identifier.text.trim().contains('@')
        ? identifier.text.trim()
        : '';
    final sent = await showDialog<bool>(
      context: context,
      builder: (_) => _PasswordResetDialog(initialEmail: initial),
    );
    if (sent == true && mounted) {
      toast(
        context,
        'E-posta adresin kayıtlıysa şifre sıfırlama bağlantısı gönderildi.',
      );
    }
  }

  Widget field(
    TextEditingController controller,
    String label, {
    String? hint,
    String? fill,
    TextInputType? keyboard,
    TextCapitalization caps = TextCapitalization.none,
    Widget? suffix,
    bool isDone = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextField(
      controller: controller,
      autocorrect: false,
      enableSuggestions: false,
      textCapitalization: caps,
      keyboardType: keyboard,
      autofillHints: fill == null ? null : [fill],
      obscureText: controller == password && hide,
      onSubmitted: isDone && !submitting ? (_) => submit() : null,
      textInputAction: isDone ? TextInputAction.done : TextInputAction.next,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        suffixIcon: suffix,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final pendingInvite = !register && inviteCode(code.text).isNotEmpty;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: Stack(
                        children: [
                          const Positioned.fill(child: PitchLines()),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              children: [
                                const BrandMark(size: 52),
                                const SizedBox(width: 14),
                                Flexible(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text('ABONMAN', style: board(34)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      register ? 'Hesap oluştur' : 'Giriş yap',
                      style: const TextStyle(
                        fontSize: 32,
                        height: 1.1,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      register
                          ? 'Kullanıcı adı veya e-posta yeterli. İstersen ikisini de ekleyebilirsin.'
                          : 'Maç programını gör ve kadroya katıl.',
                      style: TextStyle(color: c.secondary),
                    ),
                    const SizedBox(height: 24),
                    if (pendingInvite)
                      Container(
                        margin: const EdgeInsets.only(bottom: 16),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: c.tint(c.accent),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: c.accent.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(LucideIcons.ticket, size: 18, color: c.accent),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Davet kodun hazır, giriş yapınca katılabilirsin.',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (register)
                      field(
                        name,
                        'Ad soyad',
                        fill: AutofillHints.name,
                        caps: TextCapitalization.words,
                      ),
                    field(
                      identifier,
                      register
                          ? 'Kullanıcı adı (biri yeterli)'
                          : 'Kullanıcı adı veya e-posta',
                      hint: register ? '@kullaniciadi' : null,
                      fill: register
                          ? AutofillHints.newUsername
                          : AutofillHints.username,
                      keyboard: TextInputType.emailAddress,
                    ),
                    if (register)
                      field(
                        email,
                        'E-posta (biri yeterli)',
                        hint: 'ad@ornek.com',
                        fill: AutofillHints.email,
                        keyboard: TextInputType.emailAddress,
                      ),
                    field(
                      password,
                      'Şifre',
                      hint: register ? 'En az 6 karakter' : null,
                      fill: register
                          ? AutofillHints.newPassword
                          : AutofillHints.password,
                      isDone: !register,
                      suffix: IconButton(
                        tooltip: hide ? 'Şifreyi göster' : 'Şifreyi gizle',
                        icon: Icon(
                          hide ? LucideIcons.eye : LucideIcons.eyeOff,
                          size: 20,
                        ),
                        onPressed: () => setState(() => hide = !hide),
                      ),
                    ),
                    if (!register)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: c.secondary,
                            minimumSize: const Size(48, 40),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            textStyle: const TextStyle(
                              fontFamily: 'Barlow',
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onPressed: submitting ? null : _openPasswordReset,
                          child: const Text('Şifremi unuttum'),
                        ),
                      ),
                    if (register) ...[
                      if (create)
                        field(
                          group,
                          'Yeni grubun adı',
                          caps: TextCapitalization.words,
                          isDone: true,
                        )
                      else
                        field(
                          code,
                          'Davet kodu veya bağlantısı (isteğe bağlı)',
                          hint: 'Yoksa boş bırak, sonra katılırsın',
                          caps: TextCapitalization.characters,
                          isDone: true,
                        ),
                      TextButton(
                        onPressed: () => setState(() {
                          create = !create;
                          error = null;
                        }),
                        child: Text(
                          create
                              ? 'Davet kodum var'
                              : 'Davetim yok, grup kuracağım',
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            error!,
                            style: TextStyle(color: c.danger),
                          ),
                        ),
                      ),
                    const SizedBox(height: 6),
                    ActionButton(
                      register ? 'Hesap oluştur' : 'Giriş yap',
                      loading: submitting,
                      onPressed: submitting ? null : submit,
                    ),
                    const SizedBox(height: 6),
                    Center(
                      child: TextButton(
                        onPressed: () => setState(() {
                          register = !register;
                          error = null;
                          password.clear();
                        }),
                        child: Text(
                          register
                              ? 'Hesabım var, giriş yap'
                              : 'Yeni hesap oluştur',
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Center(
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        children: [
                          for (final terms in [false, true])
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: c.muted,
                                textStyle: const TextStyle(
                                  fontFamily: 'Barlow',
                                  fontSize: 14,
                                ),
                              ),
                              onPressed: () =>
                                  push(context, PolicyPage(terms: terms)),
                              child: Text(
                                terms ? 'Kullanım şartları' : 'Gizlilik',
                              ),
                            ),
                        ],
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

class _PasswordResetDialog extends StatefulWidget {
  const _PasswordResetDialog({this.initialEmail = ''});
  final String initialEmail;

  @override
  State<_PasswordResetDialog> createState() => _PasswordResetDialogState();
}

class _PasswordResetDialogState extends State<_PasswordResetDialog> {
  late final _email = TextEditingController(text: widget.initialEmail);
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending) return;
    final mail = _email.text.trim().toLowerCase();
    if (!mail.contains('@') || !mail.contains('.')) {
      setState(() => _error = 'Geçerli bir e-posta adresi gir.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await requestRecovery(mail);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = errorText(e);
          _sending = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AlertDialog(
      scrollable: true,
      title: const Text('Şifre sıfırlama'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'E-posta adresinle kayıt olduysan sıfırlama bağlantısı gönderelim.',
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _email,
            autofocus: true,
            autocorrect: false,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _send(),
            decoration: InputDecoration(
              labelText: 'E-posta adresi',
              hintText: 'ad@ornek.com',
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Yalnızca kullanıcı adıyla kayıt olduysan şifre sıfırlama e-postası gönderilemez; grup kurucundan veya yöneticinden destek al.',
            style: TextStyle(fontSize: 13, color: c.secondary),
          ),
        ],
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(foregroundColor: c.secondary),
          onPressed: _sending ? null : () => Navigator.pop(context, false),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: _sending ? null : _send,
          child: _sending
              ? SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(
                    color: c.onAccent,
                    strokeWidth: 2,
                  ),
                )
              : const Text('Bağlantı gönder'),
        ),
      ],
    );
  }
}
