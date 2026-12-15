import 'core.dart';

class Preferences extends InheritedWidget {
  const Preferences({
    super.key,
    required super.child,
    required this.groups,
    required this.select,
    required this.refresh,
    required this.theme,
  });
  final List<Json> groups;
  final Future<void> Function(String groupId) select;
  final Future<void> Function() refresh;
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

class GroupPicker extends StatelessWidget {
  const GroupPicker({super.key});
  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(LucideIcons.users, size: 20),
    title: const Text('Gruplarım'),
    subtitle: Text(context.club.name),
    trailing: const Icon(LucideIcons.chevronRight, size: 18),
    onTap: () {
      Preferences.of(context).refresh();
      sheet(context, const Groups());
    },
  );
}

class Groups extends StatelessWidget {
  const Groups({super.key});
  @override
  Widget build(BuildContext context) {
    final prefs = Preferences.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Gruplarım'),
        const SizedBox(height: 8),
        for (final group in prefs.groups)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(group['name']),
            trailing: group['id'] == context.club.id
                ? Icon(LucideIcons.check, color: context.c.accent)
                : null,
            onTap: () {
              Navigator.pop(context);
              prefs.select(group['id']);
            },
          ),
        const Divider(),
        const SizedBox(height: 20),
        const JoinForm(),
      ],
    );
  }
}

class JoinForm extends StatefulWidget {
  const JoinForm({super.key, this.invite = ''});
  final String invite;
  @override
  State<JoinForm> createState() => _JoinFormState();
}

class _JoinFormState extends State<JoinForm> {
  bool create = false;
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

String inviteCode(String input) {
  final value = input.trim();
  final uri = Uri.tryParse(value);
  if (uri != null && uri.hasScheme && uri.pathSegments.isNotEmpty) {
    if (uri.host == 'davet' || uri.pathSegments.first == 'davet') {
      return uri.pathSegments.last.toUpperCase();
    }
  }
  return value.toUpperCase();
}

/// Custom links only open an installed app, so the code always leads.
String inviteMessage(String group, String code) => [
  'Abonman’da $group grubuna katıl.',
  'Davet kodun: $code',
  '',
  'Abonman’ı yükle. Hesap oluştururken ya da Profil → Gruplarım’da bu kodu gir.',
  'Uygulama yüklüyse bu bağlantı doğrudan açar: ${appUrl}davet/$code',
].join('\n');
