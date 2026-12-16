import '../admin.dart' show openGroupMembers;
import '../core.dart';
import '../settings.dart';

enum _GroupAction { join, create, transfer, leave, delete }

class GroupPicker extends StatelessWidget {
  const GroupPicker({super.key});

  Future<void> open(BuildContext context) async {
    final prefs = Preferences.of(context);
    prefs.refresh();
    final action = await sheet<_GroupAction>(context, const _Groups());
    if (!context.mounted || action == null) return;
    switch (action) {
      case _GroupAction.join:
      case _GroupAction.create:
        await sheet<void>(
          context,
          JoinForm(create: action == _GroupAction.create),
        );
      case _GroupAction.transfer:
        await openGroupMembers(context);
      case _GroupAction.leave:
      case _GroupAction.delete:
        final club = context.club;
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => _Departure(
            club: club,
            delete: action == _GroupAction.delete,
            onSuccess: prefs.afterDeparture,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final club = context.dependOnInheritedWidgetOfExactType<ClubScope>()!.club;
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
          ListTile(
            selected: group['id'] == club.id,
            selectedColor: c.accent,
            selectedTileColor: c.tint(c.accent),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            title: Text(
              group['name'],
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            trailing: group['id'] == club.id
                ? const Icon(LucideIcons.check, size: 20)
                : null,
            onTap: () {
              Navigator.pop(context);
              if (group['id'] != club.id) prefs.select(group['id']);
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
        const Divider(height: 24),
        if (club.isOwner)
          ListTile(
            leading: const Icon(LucideIcons.shield, size: 20),
            title: const Text('Kuruculuğu devret'),
            subtitle: const Text('Ayrılmak için önce yeni bir kurucu seç.'),
            onTap: () => Navigator.pop(context, _GroupAction.transfer),
          ),
        ListTile(
          leading: Icon(
            club.isOwner ? LucideIcons.trash2 : LucideIcons.logOut,
            size: 20,
            color: c.danger,
          ),
          title: Text(
            club.isOwner ? 'Grubu sil' : 'Gruptan ayrıl',
            style: TextStyle(color: c.danger),
          ),
          subtitle: Text(club.name),
          onTap: () => Navigator.pop(
            context,
            club.isOwner ? _GroupAction.delete : _GroupAction.leave,
          ),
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
                child: Text(error!, style: TextStyle(color: context.c.danger)),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: context.c.danger,
              foregroundColor: context.c.onAccent,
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
