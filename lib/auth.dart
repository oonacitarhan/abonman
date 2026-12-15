import 'package:flutter/services.dart';

import 'core.dart';
import 'password_reset.dart';
import 'people/people.dart';
import 'settings.dart';

class AuthPage extends StatefulWidget {
  const AuthPage({super.key, this.invite = ''});
  final String invite;
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  late bool register = widget.invite.isNotEmpty;
  bool hide = true, create = false;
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
    FocusScope.of(context).unfocus();
    setState(() => error = null);
    final id = identifier.text.trim().toLowerCase();
    final secret = password.text;
    try {
      if (register && name.text.trim().length < 2) {
        throw const FormatException('Adını ve soyadını gir.');
      }
      if (id.isEmpty && (!register || email.text.trim().isEmpty)) {
        throw const FormatException('Kullanıcı adı veya e-posta adresini gir.');
      }
      if (secret.isEmpty || (register && secret.length < 6)) {
        throw const FormatException('Şifren en az 6 karakter olmalı.');
      }
      if (register &&
          (create ? group.text.trim().length < 2 : code.text.trim().isEmpty)) {
        throw FormatException(
          create
              ? 'Grubuna bir ad ver.'
              : 'Davet kodunu gir veya yeni bir grup kur.',
        );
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
              else
                'inviteCode': inviteCode(code.text),
            },
          },
        );
        final session = response.data['session'];
        await db.auth.setSession(
          session['refresh_token'],
          accessToken: session['access_token'],
        );
      }
      TextInput.finishAutofillContext();
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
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
      textInputAction: controller == password
          ? TextInputAction.done
          : TextInputAction.next,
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
                    Row(
                      children: [
                        Image.asset('assets/mark.png', width: 52, height: 52),
                        const SizedBox(width: 10),
                        const Text(
                          'Abonman',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -.6,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 36),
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
                    if (register)
                      field(
                        name,
                        'Ad soyad',
                        fill: AutofillHints.name,
                        caps: TextCapitalization.words,
                      ),
                    field(
                      identifier,
                      register ? 'Kullanıcı adı' : 'Kullanıcı adı veya e-posta',
                      fill: register
                          ? AutofillHints.newUsername
                          : AutofillHints.username,
                      keyboard: TextInputType.emailAddress,
                    ),
                    if (register) ...[
                      field(
                        email,
                        'E-posta',
                        fill: AutofillHints.email,
                        keyboard: TextInputType.emailAddress,
                      ),
                      if (create)
                        field(
                          group,
                          'Yeni grubun adı',
                          caps: TextCapitalization.words,
                        )
                      else
                        field(
                          code,
                          'Davet kodu veya bağlantısı',
                          caps: TextCapitalization.characters,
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
                    field(
                      password,
                      'Şifre',
                      hint: register ? 'En az 6 karakter' : null,
                      fill: register
                          ? AutofillHints.newPassword
                          : AutofillHints.password,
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
                          onPressed: () async {
                            FocusScope.of(context).unfocus();
                            final address = await push<String>(
                              context,
                              PasswordResetPage(initialEmail: identifier.text),
                            );
                            if (!context.mounted || address == null) return;
                            identifier.text = address;
                            password.clear();
                            setState(() => error = null);
                            toast(
                              context,
                              'Şifren değişti. Yeni şifrenle giriş yapabilirsin.',
                            );
                          },
                          child: const Text('Şifremi unuttum'),
                        ),
                      ),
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
                      onPressed: submit,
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
