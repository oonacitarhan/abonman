import 'package:abonman/core.dart';

import 'fixture.dart';
import 'live.dart';

part 'editor.dart';

Future<void> _log(Club club, String id, String type, String message) async {
  try {
    await db.from('match_activity_log').insert({
      'group_id': club.id,
      'actor_member_id': club.memberId,
      'match_id': id,
      'event_type': type,
      'message_tr': message,
    });
  } catch (_) {
    // The match write is already committed. Don't prompt the user to retry it.
  }
}

Future<void> _update(Fixture fixture, Json changes) async {
  final result = await db
      .from('matches')
      .update(changes)
      .eq('id', fixture.id)
      .eq('updated_at', fixture.row['updated_at'])
      .select('id')
      .maybeSingle();
  if (result == null) {
    throw const FormatException(
      'Maç bilgileri değişti. Yenileyip tekrar dene.',
    );
  }
}

class ManageMenu extends StatelessWidget {
  const ManageMenu(this.m, {super.key, required this.refresh});
  final Fixture m;
  final Refresh refresh;
  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Maçı yönet',
      icon: const Icon(LucideIcons.ellipsisVertical),
      onSelected: (action) => handle(context, action),
      itemBuilder: (context) => [
        if (!m.terminal) ...[
          const PopupMenuItem(
            value: 'add',
            child: Text('Oyuncu veya misafir ekle'),
          ),
          const PopupMenuItem(value: 'edit', child: Text('Maçı düzenle')),
        ],
        if (m.status != 'open' && m.status != 'completed')
          const PopupMenuItem(value: 'open', child: Text('Kayıtları aç')),
        if (!m.terminal && m.status != 'locked')
          const PopupMenuItem(value: 'locked', child: Text('Kadroyu kilitle')),
        const PopupMenuDivider(),
        if (!m.terminal)
          PopupMenuItem(
            value: 'cancelled',
            child: Text(
              'Maçı iptal et',
              style: TextStyle(color: context.c.danger),
            ),
          ),
        PopupMenuItem(
          value: 'delete',
          child: Text('Maçı sil', style: TextStyle(color: context.c.danger)),
        ),
      ],
    );
  }

  Future<void> handle(BuildContext context, String action) async {
    final club = context.club;
    try {
      if (action == 'add') {
        await addPlayer(context, m, refresh);
        return;
      }
      if (action == 'edit') {
        if (await editMatch(context, source: m) != null) await refresh();
        return;
      }
      if (action == 'delete') {
        if (!await confirm(
          context,
          'Maç kalıcı olarak silinsin mi?',
          'Kadro, skor ve oylar da silinecek. Bu işlem geri alınamaz.',
          label: 'Maçı sil',
          danger: true,
        )) {
          return;
        }
        final deleted = await db
            .from('matches')
            .delete()
            .eq('id', m.id)
            .eq('updated_at', m.row['updated_at'])
            .select('id')
            .maybeSingle();
        if (deleted == null) {
          throw const FormatException('Maç silinemedi. Yenileyip tekrar dene.');
        }
        if (context.mounted) {
          toast(context, 'Maç silindi.');
          Navigator.pop(context);
        }
        return;
      }
      final (title, description, message) = switch (action) {
        'open' => (
          'Kayıtlar açılsın mı?',
          'Oyuncular hemen kadroya katılabilir.',
          'Maç kayıtları açıldı.',
        ),
        'locked' => (
          'Kadro kilitlensin mi?',
          'Yalnızca yöneticiler değişiklik yapabilir.',
          'Kadro kilitlendi.',
        ),
        _ => (
          'Maç iptal edilsin mi?',
          'Kayıtlar kapanacak. Oyuncu listesi korunacak.',
          'Maç iptal edildi.',
        ),
      };
      if (!await confirm(
        context,
        title,
        description,
        danger: action == 'cancelled',
      )) {
        return;
      }
      await _update(m, {
        'status': action,
        if (action == 'open' && m.opens.isAfter(DateTime.now()))
          'signup_opens_at': DateTime.now().toUtc().toIso8601String(),
      });
      await _log(club, m.id, 'status_changed', message);
      if (context.mounted) toast(context, message);
      await refresh();
    } catch (e) {
      if (context.mounted) toast(context, errorText(e));
    }
  }
}

Future<void> removePlayer(
  BuildContext context,
  Fixture m,
  Json reg,
  Refresh refresh,
) async {
  final name = playerName(reg['group_members']);
  if (!await confirm(
    context,
    '$name kadrodan çıkarılsın mı?',
    reg['status'] == 'main'
        ? 'Sıradaki uygun yedek otomatik olarak kadroya geçecek.'
        : 'Oyuncu yedek sırasındaki yerini kaybedecek.',
    label: 'Çıkar',
    danger: true,
  )) {
    return;
  }
  try {
    final Json result = await db.rpc(
      'rpc_cancel_registration',
      params: {'p_match_id': m.id, 'p_target_member_id': reg['member_id']},
    );
    final promoted = result['promoted_display_name'];
    if (context.mounted) {
      toast(
        context,
        promoted == null
            ? 'Oyuncu çıkarıldı.'
            : '$promoted asil kadroya geçti.',
      );
    }
    await refresh();
  } catch (e) {
    if (context.mounted) toast(context, errorText(e));
  }
}

Future<void> addPlayer(BuildContext context, Fixture m, Refresh refresh) async {
  final result = await sheet<Json>(context, _AddPlayer(m));
  if (context.mounted && result != null) {
    toast(
      context,
      result['status'] == 'main'
          ? 'Oyuncu asil kadroya eklendi.'
          : 'Oyuncu yedek sırasına eklendi (#${result['waitlist_position']}).',
    );
    await refresh();
  }
}

class _AddPlayer extends StatefulWidget {
  const _AddPlayer(this.m);
  final Fixture m;
  @override
  State<_AddPlayer> createState() => _AddPlayerState();
}

class _AddPlayerState extends State<_AddPlayer> {
  late Future<List<Json>> members;
  String? selected;
  bool guest = false, gk = false;
  String position = 'ORT', query = '', name = '';

  @override
  void initState() {
    super.initState();
    members = load();
  }

  Future<List<Json>> load() async {
    final rows = await db
        .from('group_members')
        .select(
          'id,guest_name,is_guest,profiles(display_name,username,avatar_url)',
        )
        .eq('group_id', widget.m.row['group_id'])
        .or('is_guest.eq.true,user_id.not.is.null')
        .isFilter('merged_into_member_id', null);
    final inMatch = {
      for (final r in [...widget.m.main, ...widget.m.waiting]) r['member_id'],
    };
    return rows.where((r) => !inMatch.contains(r['id'])).toList()
      ..sort((a, b) => playerName(a).compareTo(playerName(b)));
  }

  Future<void> submit() async {
    if (guest && name.trim().length < 2) {
      throw const FormatException('Misafir adı en az iki karakter olmalı.');
    }
    final m = widget.m;
    final Json result = await db.rpc(
      guest ? 'rpc_add_guest_to_match' : 'rpc_join_match',
      params: {
        'p_match_id': m.id,
        'p_slot_type': gk ? 'gk' : 'outfield',
        if (guest) ...{
          'p_group_id': m.row['group_id'],
          'p_name': name.trim(),
          'p_position': position,
        } else
          'p_target_member_id': selected,
      },
    );
    if (mounted) Navigator.pop(context, result);
  }

  String fold(String text) =>
      text.toLowerCase().replaceAll('ı', 'i').replaceAll('İ', 'i');

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SectionTitle('Oyuncu ekle'),
        const SizedBox(height: 12),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('Gruptan seç')),
            ButtonSegment(value: true, label: Text('Yeni misafir')),
          ],
          selected: {guest},
          onSelectionChanged: (value) => setState(() => guest = value.first),
        ),
        const SizedBox(height: 16),
        if (guest) ...[
          TextFormField(
            initialValue: name,
            onChanged: (s) => name = s,
            maxLength: 50,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Misafirin adı'),
          ),
          DropdownButtonFormField<String>(
            initialValue: position,
            decoration: const InputDecoration(labelText: 'Mevki'),
            items: const [
              DropdownMenuItem(value: 'KL', child: Text('Kaleci')),
              DropdownMenuItem(value: 'DEF', child: Text('Defans')),
              DropdownMenuItem(value: 'ORT', child: Text('Orta saha')),
              DropdownMenuItem(value: 'FOR', child: Text('Forvet')),
            ],
            onChanged: (value) => setState(() {
              position = value!;
              gk = position == 'KL' && widget.m.hasQuota;
            }),
          ),
        ] else ...[
          TextFormField(
            initialValue: query,
            decoration: const InputDecoration(
              prefixIcon: Icon(LucideIcons.search),
              hintText: 'İsim veya kullanıcı adı ara',
            ),
            onChanged: (s) => setState(() {
              query = s;
              selected = null;
            }),
          ),
          SizedBox(
            height: MediaQuery.sizeOf(context).height * .3,
            child: FutureBuilder<List<Json>>(
              future: members,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: TextButton(
                      onPressed: () => setState(() {
                        members = load();
                      }),
                      child: const Text('Tekrar dene'),
                    ),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final rows = snapshot.data!
                    .where(
                      (r) => fold(
                        "${playerName(r)} ${r['profiles']?['username'] ?? ''}",
                      ).contains(fold(query.trim())),
                    )
                    .toList();
                if (rows.isEmpty) {
                  return const Center(
                    child: Text('Eklenebilecek oyuncu bulunamadı.'),
                  );
                }
                return ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final row = rows[i], name = playerName(row);
                    final username = row['profiles']?['username'];
                    return ListTile(
                      leading: PersonAvatar(
                        name,
                        url: row['profiles']?['avatar_url'],
                        size: 34,
                      ),
                      title: Text(name),
                      subtitle: row['is_guest'] == true
                          ? const Text('Misafir')
                          : username == null
                          ? null
                          : Text('@$username'),
                      trailing: selected == row['id']
                          ? Icon(LucideIcons.check, color: context.c.accent)
                          : null,
                      onTap: () => setState(() => selected = row['id']),
                    );
                  },
                );
              },
            ),
          ),
        ],
        if (widget.m.hasQuota)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Kaleci kontenjanı'),
            value: gk,
            onChanged: (value) => setState(() => gk = value),
          ),
        const SizedBox(height: 16),
        ActionButton(
          widget.m.slotFull(gk) ? 'Yedek sırasına ekle' : 'Kadroya ekle',
          onPressed: guest || selected != null ? submit : null,
        ),
      ],
    );
  }
}
