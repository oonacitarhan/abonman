import 'package:abonman/core.dart';
import 'package:abonman/game/game.dart' show openBatchAttendanceSheet;
import 'package:abonman/people/data.dart' show searchKey;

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

Future<void> _update(Fixture fixture, String groupId, Json changes) async {
  final result = await db
      .from('matches')
      .update(changes)
      .eq('id', fixture.id)
      .eq('group_id', groupId)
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
        if (m.status != 'cancelled' &&
            (m.main.isNotEmpty || m.withStatus('no_show').isNotEmpty))
          const PopupMenuItem(
            value: 'attendance',
            child: Text('Katılımı düzenle'),
          ),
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
    final club = context.clubRead;
    try {
      if (action == 'add') {
        await addPlayer(context, m, refresh);
        return;
      }
      if (action == 'edit') {
        if (await editMatch(context, source: m) != null) await refresh();
        return;
      }
      if (action == 'attendance') {
        if (await openBatchAttendanceSheet(context, m.row, m.roster)) {
          await refresh();
        }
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
            .eq('group_id', club.id)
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
      await _update(m, club.id, {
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
    final mainCount = (result['added_main'] as int?) ?? 0;
    final waitCount = (result['added_waitlist'] as int?) ?? 0;
    final failedCount = (result['failed'] as int?) ?? 0;
    final total = mainCount + waitCount;
    final String msg;
    if (total == 1) {
      msg = mainCount == 1
          ? 'Oyuncu asil kadroya eklendi.'
          : 'Oyuncu yedek sırasına eklendi (#${result['last_position']}).';
    } else if (mainCount > 0 && waitCount > 0) {
      msg = '$mainCount oyuncu asil kadroya, $waitCount oyuncu yedeğe eklendi.';
    } else if (mainCount > 0) {
      msg = '$mainCount oyuncu asil kadroya eklendi.';
    } else {
      msg = '$waitCount oyuncu yedek sırasına eklendi.';
    }
    toast(
      context,
      failedCount > 0 ? '$msg ($failedCount kişi eklenemedi.)' : msg,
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
  final Set<String> selected = {};
  bool guest = false, gk = false;
  String position = 'ORT', query = '', name = '';

  late final Set<String> _declinedIds = {
    for (final r in widget.m.withStatus('declined'))
      if (r['member_id'] is String) r['member_id'] as String,
  };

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
    if (guest) {
      if (name.trim().length < 2) {
        throw const FormatException('Misafir adı en az iki karakter olmalı.');
      }
      final m = widget.m;
      final Json result = await db.rpc(
        'rpc_add_guest_to_match',
        params: {
          'p_match_id': m.id,
          'p_slot_type': gk ? 'gk' : 'outfield',
          'p_group_id': m.row['group_id'],
          'p_name': name.trim(),
          'p_position': position,
        },
      );
      if (mounted) {
        Navigator.pop(context, <String, dynamic>{
          'added_main': result['status'] == 'main' ? 1 : 0,
          'added_waitlist': result['status'] == 'waitlist' ? 1 : 0,
          'last_position': result['waitlist_position'],
          'failed': 0,
        });
      }
      return;
    }

    if (selected.isEmpty) return;
    final m = widget.m;
    var addedMain = 0;
    var addedWaitlist = 0;
    var failed = 0;
    int? lastPos;
    Object? firstError;
    for (final memberId in selected.toList()) {
      try {
        final Json result = await db.rpc(
          'rpc_join_match',
          params: {
            'p_match_id': m.id,
            'p_slot_type': gk ? 'gk' : 'outfield',
            'p_target_member_id': memberId,
          },
        );
        if (result['status'] == 'main') {
          addedMain++;
        } else {
          addedWaitlist++;
          lastPos = result['waitlist_position'] as int?;
        }
      } catch (e) {
        failed++;
        firstError ??= e;
      }
    }
    if (addedMain + addedWaitlist == 0 && firstError != null) {
      throw firstError;
    }
    if (mounted) {
      Navigator.pop(context, <String, dynamic>{
        'added_main': addedMain,
        'added_waitlist': addedWaitlist,
        'last_position': lastPos,
        'failed': failed,
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final buttonLabel = guest
        ? (widget.m.slotFull(gk) ? 'Yedek sırasına ekle' : 'Kadroya ekle')
        : selected.length > 1
        ? 'Seçilenleri ekle (${selected.length})'
        : widget.m.slotFull(gk)
        ? 'Yedek sırasına ekle'
        : 'Kadroya ekle';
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
            onChanged: (s) => setState(() => query = s),
          ),
          SizedBox(
            height: MediaQuery.sizeOf(context).height * .32,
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
                final needle = searchKey(query);
                final rows = snapshot.data!
                    .where(
                      (r) => searchKey(
                        "${playerName(r)} ${r['profiles']?['username'] ?? ''}",
                      ).contains(needle),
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
                    final row = rows[i];
                    final id = row['id'] as String;
                    final name = playerName(row);
                    final username = row['profiles']?['username'];
                    final isSelected = selected.contains(id);
                    final declined = _declinedIds.contains(id);
                    final subtitleParts = <String>[
                      if (row['is_guest'] == true)
                        'Misafir'
                      else if (username != null)
                        '@$username',
                    ];
                    return ListTile(
                      selected: isSelected,
                      selectedColor: c.accent,
                      selectedTileColor: c.tint(c.accent),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      leading: PersonAvatar(
                        name,
                        url: row['profiles']?['avatar_url'],
                        size: 34,
                      ),
                      title: Row(
                        children: [
                          Flexible(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (declined) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: c.tint(c.warning),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: c.warning.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Text(
                                'Gelemiyorum dedi',
                                style: TextStyle(
                                  color: c.warning,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      subtitle: subtitleParts.isEmpty
                          ? null
                          : Text(subtitleParts.join(' · ')),
                      trailing: Icon(
                        isSelected
                            ? LucideIcons.circleCheck
                            : LucideIcons.circle,
                        size: 20,
                        color: isSelected ? c.accent : c.muted,
                      ),
                      onTap: () => setState(() {
                        if (isSelected) {
                          selected.remove(id);
                        } else {
                          selected.add(id);
                        }
                      }),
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
          buttonLabel,
          onPressed: guest || selected.isNotEmpty ? submit : null,
        ),
      ],
    );
  }
}
