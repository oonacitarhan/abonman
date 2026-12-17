import '../admin.dart' show openGroupMembers;
import '../core.dart';
import '../settings.dart';

enum _GroupAction { join, create }

Preferences _readPrefs(BuildContext context) =>
    context.getInheritedWidgetOfExactType<Preferences>()!;

String? _roleLabel(Object? role) => switch (role) {
  'owner' => 'Kurucu',
  'admin' => 'Yönetici',
  'member' => 'Üye',
  _ => null,
};

/// Opens the confirmation dialog to leave the currently selected group.
Future<void> leaveGroup(BuildContext context) async {
  final club = context.clubRead;
  final prefs = _readPrefs(context);
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        _Departure(club: club, delete: false, onSuccess: prefs.afterDeparture),
  );
}

/// Opens the confirmation dialog to permanently delete the currently selected group (owner only).
Future<void> deleteGroup(BuildContext context) async {
  final club = context.clubRead;
  final prefs = _readPrefs(context);
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        _Departure(club: club, delete: true, onSuccess: prefs.afterDeparture),
  );
}

/// Navigates to the group members screen so the owner can transfer ownership.
Future<void> transferOwnership(BuildContext context) =>
    openGroupMembers(context);

class GroupPicker extends StatelessWidget {
  const GroupPicker({super.key});

  Future<void> open(BuildContext context) async {
    final prefs = _readPrefs(context);
    prefs.refresh();
    final action = await sheet<_GroupAction>(context, const _Groups());
    if (!context.mounted || action == null) return;
    await sheet<void>(context, JoinForm(create: action == _GroupAction.create));
  }

  @override
  Widget build(BuildContext context) {
    final club = context.club;
    return Material(
      color: context.c.ground,
      shape: Border(bottom: BorderSide(color: context.c.line)),
      child: Semantics(
        header: true,
        button: true,
        child: Tooltip(
          message: 'Grup değiştir',
          child: InkWell(
            onTap: () => open(context),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        club.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      LucideIcons.chevronDown,
                      size: 20,
                      color: context.c.secondary,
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

class _Groups extends StatelessWidget {
  const _Groups();

  @override
  Widget build(BuildContext context) {
    final prefs = Preferences.of(context);
    final club = context.club;
    final c = context.c;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Gruplarım'),
        const SizedBox(height: 12),
        for (final group in prefs.groups)
          Builder(
            builder: (context) {
              final selected = group['id'] == club.id;
              final role = _roleLabel(
                selected ? club.member['role'] : group['role'],
              );
              return ListTile(
                selected: selected,
                selectedColor: c.accent,
                selectedTileColor: c.tint(c.accent),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                title: Row(
                  children: [
                    Flexible(
                      child: Text(
                        group['name'],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (role != null) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: selected ? c.tint(c.accent) : c.field,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: selected
                                ? c.accent.withValues(alpha: 0.35)
                                : c.line,
                          ),
                        ),
                        child: Text(
                          role,
                          style: TextStyle(
                            color: selected ? c.accent : c.secondary,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                trailing: selected
                    ? const Icon(LucideIcons.check, size: 20)
                    : null,
                onTap: () {
                  Navigator.pop(context);
                  if (!selected) prefs.select(group['id']);
                },
              );
            },
          ),
        const Divider(height: 24),
        ListTile(
          leading: const Icon(LucideIcons.userRoundPlus, size: 20),
          title: const Text('Gruba katıl'),
          onTap: () => Navigator.pop(context, _GroupAction.join),
        ),
        ListTile(
          leading: const Icon(LucideIcons.plus, size: 20),
          title: const Text('Yeni grup kur'),
          onTap: () => Navigator.pop(context, _GroupAction.create),
        ),
      ],
    );
  }
}

class _Departure extends StatefulWidget {
  const _Departure({
    required this.club,
    required this.delete,
    required this.onSuccess,
  });
  final Club club;
  final bool delete;
  final Future<void> Function(String) onSuccess;

  @override
  State<_Departure> createState() => _DepartureState();
}

class _DepartureState extends State<_Departure> {
  String name = '';
  String? error;
  bool busy = false;

  Future<void> submit() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await db.rpc(
        widget.delete ? 'rpc_delete_group' : 'rpc_leave_group',
        params: {
          'p_group_id': widget.club.id,
          if (widget.delete) 'p_confirm_name': name,
        },
      );
      if (mounted) Navigator.pop(context);
      await widget.onSuccess(widget.club.id);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final club = widget.club;
    final deleting = widget.delete;
    final enabled = !busy && (!deleting || name == club.name);
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        scrollable: true,
        title: Text(
          deleting ? 'Grup silinsin mi?' : 'Gruptan ayrılmak istiyor musun?',
        ),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              club.name,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            if (deleting) ...[
              const Text(
                'Bu grubun tüm maçları, sezonları ve istatistikleri herkes için kalıcı olarak silinecek. Oyuncu hesapları silinmeyecek.',
              ),
              const SizedBox(height: 20),
              TextField(
                enabled: !busy,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: 'Grup adını yaz'),
                onChanged: (v) => setState(() => name = v.trim()),
              ),
            ] else ...[
              const Text(
                'Yaklaşan maçlardaki kayıtların iptal edilecek. Geçmiş maçların korunacak. Tekrar katılmak için davet kodu gerekecek.',
              ),
              if (club.isAdmin) ...[
                const SizedBox(height: 12),
                const Text('Yönetici yetkin sona erecek.'),
              ],
            ],
            if (error != null) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(error!, style: TextStyle(color: c.danger)),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: c.secondary),
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: c.danger,
              foregroundColor: c.dark ? c.ground : Colors.white,
            ),
            onPressed: enabled ? submit : null,
            child: Text(
              busy
                  ? 'İşleniyor…'
                  : deleting
                  ? 'Grubu sil'
                  : 'Gruptan ayrıl',
            ),
          ),
        ],
      ),
    );
  }
}
