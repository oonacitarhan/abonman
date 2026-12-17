import 'core.dart';

class Preferences extends InheritedWidget {
  const Preferences({
    super.key,
    required super.child,
    required this.groups,
    required this.select,
    required this.refresh,
    required this.afterDeparture,
    required this.theme,
  });
  final List<Json> groups;
  final Future<void> Function(String groupId) select;
  final Future<void> Function() refresh;
  final Future<void> Function(String groupId) afterDeparture;
  final ValueChanged<bool> theme;
  static Preferences of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Preferences>()!;
  @override
  bool updateShouldNotify(Preferences oldWidget) => groups != oldWidget.groups;
}

class AppearanceSwitch extends StatelessWidget {
  const AppearanceSwitch({super.key});
  @override
  Widget build(BuildContext context) => SwitchListTile(
    secondary: const Icon(LucideIcons.moon, size: 20),
    title: const Text('Koyu tema'),
    value: context.c.dark,
    onChanged: Preferences.of(context).theme,
  );
}

class JoinForm extends StatefulWidget {
  const JoinForm({super.key, this.invite = '', this.create = false});
  final String invite;
  final bool create;
  @override
  State<JoinForm> createState() => _JoinFormState();
}

class _JoinFormState extends State<JoinForm> {
  late bool create = widget.create;
  late final code = TextEditingController(text: widget.invite);
  final name = TextEditingController();
  String? error;
  @override
  void dispose() {
    code.dispose();
    name.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    final prefs = Preferences.of(context);
    final invite = inviteCode(code.text);
    if (create ? name.text.trim().length < 2 : invite.isEmpty) {
      setState(
        () => error = create
            ? 'Grup adı en az iki karakter olmalı.'
            : 'Davet kodunu gir.',
      );
      return;
    }
    try {
      final result = await db.rpc(
        create ? 'rpc_create_group' : 'rpc_bootstrap_or_join_group',
        params: create
            ? {'p_name': name.text.trim()}
            : {'p_invite_code': invite},
      );
      if (!mounted) return;
      if (Navigator.canPop(context)) Navigator.pop(context);
      await prefs.select(result['group_id']);
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      TextField(
        key: ValueKey(create),
        controller: create ? name : code,
        textCapitalization: create
            ? TextCapitalization.words
            : TextCapitalization.characters,
        autocorrect: false,
        maxLength: create ? 48 : null,
        decoration: InputDecoration(
          labelText: create ? 'Grup adı' : 'Davet kodu veya bağlantısı',
          errorText: error,
          errorMaxLines: 3,
        ),
      ),
      const SizedBox(height: 16),
      ActionButton(create ? 'Grubu kur' : 'Gruba katıl', onPressed: submit),
      TextButton(
        onPressed: () => setState(() {
          create = !create;
          error = null;
        }),
        child: Text(create ? 'Davet kodum var' : 'Yeni grup kur'),
      ),
    ],
  );
}

/// Extracts an 8-character invite code from a raw code, URL, or pasted WhatsApp message.
String inviteCode(String input) {
  final value = input.trim();
  if (value.isEmpty) return '';
  final fromLink = RegExp(
    r'davet/([A-Za-z0-9]{8})(?![A-Za-z0-9])',
    caseSensitive: false,
  ).firstMatch(value);
  if (fromLink != null) return fromLink.group(1)!.toUpperCase();
  final fromLabel = RegExp(
    r'davet\s+kod(?:un|u)?\s*[:\-]?\s*([A-Za-z0-9]{8})(?![A-Za-z0-9])',
    caseSensitive: false,
  ).firstMatch(value);
  if (fromLabel != null) return fromLabel.group(1)!.toUpperCase();
  if (value.contains(RegExp(r'\s'))) {
    final standalone = RegExp(
      r'(?<![A-Za-z0-9])([A-Za-z0-9]{8})(?![A-Za-z0-9])',
    ).firstMatch(value);
    if (standalone != null) return standalone.group(1)!.toUpperCase();
  }
  final uri = Uri.tryParse(value);
  if (uri != null && uri.hasScheme && uri.pathSegments.isNotEmpty) {
    if (uri.host == 'davet' || uri.pathSegments.first == 'davet') {
      final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      if (segs.isNotEmpty) return segs.last.toUpperCase();
    }
  }
  return value.toUpperCase();
}

/// Keep the code usable on mobile even when the link opens in a browser.
String inviteMessage(String group, String code) => [
  'Abonman’da $group grubuna katıl.',
  'Davet kodun: $code',
  '',
  'Bağlantıyı aç veya bu kodu hesap oluştururken ya da Gruplarım ekranında gir.',
  '${appUrl}davet/$code',
].join('\n');
