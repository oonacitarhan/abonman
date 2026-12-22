import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core.dart';
import 'people/profile.dart' show ChangePassword;

const backend = String.fromEnvironment('SUPABASE_URL');
const publicKey = String.fromEnvironment('SUPABASE_ANON_KEY');

// An email may be opened on a different device from the request.
Future<void> requestRecovery(String email) async {
  final auth = GoTrueClient(
    url: '$backend/auth/v1',
    headers: {'apikey': publicKey},
    flowType: AuthFlowType.implicit,
    autoRefreshToken: false,
  );
  try {
    await auth.resetPasswordForEmail(email, redirectTo: appUrl);
  } finally {
    auth.dispose();
  }
}

// Keep recovery credentials in memory, separate from all signed-in tabs.
class Recovery {
  Recovery._(this._hash, this._access);
  String? _hash;
  String? _access;

  static Recovery? parse(Uri uri) {
    if (uri.path != '/' || uri.fragment.isEmpty) return null;
    try {
      final values = Uri.splitQueryString(uri.fragment);
      if (values['error_code'] == 'otp_expired') return Recovery._(null, null);
      if (values['type'] != 'recovery') return null;
      return Recovery._(values['token_hash'], values['access_token']);
    } on FormatException {
      return null;
    }
  }

  static const invalid =
      'Bağlantı geçersiz veya süresi dolmuş. Yeni bir bağlantı iste.';
  bool get valid =>
      (_hash?.isNotEmpty ?? false) != (_access?.isNotEmpty ?? false);

  Future<void> submit(String password, {http.Client? client}) async {
    if (!valid) throw const FormatException(invalid);
    final api = client ?? http.Client();
    const headers = {'apikey': publicKey, 'Content-Type': 'application/json'};
    try {
      if (_hash != null) {
        final res = await api.post(
          Uri.parse('$backend/auth/v1/verify'),
          headers: headers,
          body: jsonEncode({'token_hash': _hash, 'type': 'recovery'}),
        );
        if (res.statusCode != 200) throw const FormatException(invalid);
        _access = jsonDecode(res.body)['access_token'] as String?;
        _hash = null;
        if (!valid) throw const FormatException(invalid);
      }
      final authorized = {...headers, 'Authorization': 'Bearer $_access'};
      final res = await api.put(
        Uri.parse('$backend/auth/v1/user'),
        headers: authorized,
        body: jsonEncode({'password': password}),
      );
      if (res.statusCode == 422) {
        throw const FormatException(
          'Öncekinden farklı, daha güçlü bir şifre seç.',
        );
      }
      if (res.statusCode != 200) throw const FormatException(invalid);
      _access = null;
      try {
        await api
            .post(
              Uri.parse('$backend/auth/v1/logout?scope=local'),
              headers: authorized,
            )
            .timeout(const Duration(seconds: 4));
      } catch (_) {
        // Password already changed. No session is persisted here.
      }
    } finally {
      if (client == null) api.close();
    }
  }
}

class RecoveryPage extends StatefulWidget {
  const RecoveryPage(this.recovery, this.onExit, {super.key});
  final Recovery recovery;
  final VoidCallback onExit;

  @override
  State<RecoveryPage> createState() => _RecoveryPageState();
}

class _RecoveryPageState extends State<RecoveryPage> {
  bool done = false;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Image.asset(
                    'assets/brand/kadrodayim.png',
                    width: 56,
                    height: 56,
                  ),
                ),
                const SizedBox(height: 24),
                if (!done && widget.recovery.valid)
                  ChangePassword(
                    onReset: (value) async {
                      await widget.recovery.submit(value);
                      if (mounted) setState(() => done = true);
                    },
                  )
                else ...[
                  Text(
                    done
                        ? 'Şifren güncellendi. Yeni şifrenle giriş yapabilirsin.'
                        : Recovery.invalid,
                  ),
                  const SizedBox(height: 24),
                  ActionButton(
                    'Abonman’a dön',
                    onPressed: () async => widget.onExit(),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
