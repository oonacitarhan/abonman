import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import 'core.dart';
import 'settings.dart';

part 'management/defaults.dart';
part 'management/members.dart';
part 'management/venues_seasons.dart';

const _inset = EdgeInsets.fromLTRB(16, 16, 16, 36);
const _gap = SizedBox(height: 14);
const _section = SizedBox(height: 24);

Club _club(BuildContext context) => context.club;

Future<void> _saveGroup(Club club, Json fields) async {
  final result = await db
      .from('groups')
      .update(fields)
      .eq('id', club.id)
      .eq('updated_at', club.group['updated_at'])
      .select('id')
      .maybeSingle();
  await club.reload();
  if (result == null) {
    throw const FormatException(
      'Grup bilgileri değişti. Güncel ayarları kontrol edip tekrar dene.',
    );
  }
}

Future<void> openGroupMembers(BuildContext context) =>
    push<void>(context, const _AdminSection(_Area.members));

class AdminPage extends StatefulWidget {
  const AdminPage({super.key});
  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  bool busy = false;
  bool loadingCode = false;
  String? inviteCodeValue;
  String? _loadedGroupId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final club = _club(context);
    if (!club.isAdmin) return;
    final inline = club.group['invite_code'] as String?;
    if (inline != null && inline.isNotEmpty) {
      inviteCodeValue = inline;
      _loadedGroupId = club.id;
    } else if (_loadedGroupId != club.id) {
      _loadedGroupId = club.id;
      _loadInviteCode(club.id);
    }
  }

  Future<void> _loadInviteCode(String groupId) async {
    setState(() => loadingCode = true);
    try {
      final res = await db.rpc<Object?>(
        'rpc_get_group_invite_code',
        params: {'p_group_id': groupId},
      );
      if (!mounted || _loadedGroupId != groupId) return;
      final parsed = switch (res) {
        String s => s,
        Map m => m['invite_code']?.toString(),
        _ => res?.toString(),
      };
      setState(() => inviteCodeValue = parsed?.trim());
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted && _loadedGroupId == groupId) {
        setState(() => loadingCode = false);
      }
    }
  }

  Future<void> _refreshAll(Club club) async {
    await club.reload();
    if (!mounted) return;
    final current = context.clubRead;
    if (current.isAdmin && (current.group['invite_code'] as String?) == null) {
      await _loadInviteCode(current.id);
    }
  }

  Future<void> change({bool? signups}) async {
    if (busy) return;
    final club = context.clubRead;
    setState(() => busy = true);
    try {
      if (signups == null) {
        if (!await confirm(
          context,
          'Davet kodu yenilensin mi?',
          'Eski kod ve bağlantı geçersiz olacak. Mevcut üyeler etkilenmez.',
          label: 'Kodu yenile',
        )) {
          return;
        }
        await db.rpc(
          'rpc_regenerate_invite_code',
          params: {'p_group_id': club.id},
        );
        await club.reload();
        if (mounted &&
            (context.clubRead.group['invite_code'] as String?) == null) {
          await _loadInviteCode(club.id);
        }
      } else {
        await _saveGroup(club, {'signups_enabled': signups});
      }
      if (mounted) {
        toast(context, switch (signups) {
          true => 'Yeni üye alımı açıldı.',
          false => 'Yeni üye alımı kapatıldı.',
          null => 'Davet kodu yenilendi.',
        });
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _copy(String text, String ok, String fail) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) toast(context, ok);
    } catch (_) {
      if (mounted) toast(context, fail);
    }
  }

  @override
  Widget build(BuildContext context) {
    final club = _club(context);
    if (!club.isAdmin) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyView('Yönetici yetkisi gerekiyor.'),
      );
    }
    final code =
        inviteCodeValue ?? (club.group['invite_code'] as String?) ?? '';
    final hasCode = code.isNotEmpty;
    final bool enabled = club.group['signups_enabled'] == true;
    return Scaffold(
      appBar: AppBar(title: const Text('Yönetim')),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => _refreshAll(club),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: _inset,
            children: [
              Text(club.name, style: Theme.of(context).textTheme.titleLarge),
              _gap,
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SwitchListTile(
                      title: const Text('Yeni üye alımı'),
                      subtitle: Text(
                        enabled
                            ? 'Davet koduyla katılım açık.'
                            : 'Davet kodu şu an kullanılamaz.',
                      ),
                      contentPadding: EdgeInsets.zero,
                      value: enabled,
                      onChanged: busy
                          ? null
                          : (value) => change(signups: value),
                    ),
                    const Divider(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Davet kodu',
                                style: TextStyle(
                                  color: context.c.secondary,
                                  fontSize: 14,
                                ),
                              ),
                              if (loadingCode && !hasCode)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    'Yükleniyor…',
                                    style: TextStyle(
                                      color: context.c.muted,
                                      fontSize: 15,
                                    ),
                                  ),
                                )
                              else
                                SelectableText(
                                  hasCode ? code : '–',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 2,
                                    fontSize: 21,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Kodu kopyala',
                          onPressed: !enabled || busy || !hasCode
                              ? null
                              : () => _copy(
                                  code,
                                  'Davet kodu kopyalandı.',
                                  'Kod kopyalanamadı.',
                                ),
                          icon: const Icon(LucideIcons.copy, size: 19),
                        ),
                        IconButton(
                          tooltip: 'Bağlantıyı kopyala',
                          onPressed: !enabled || busy || !hasCode
                              ? null
                              : () => _copy(
                                  '${appUrl}davet/$code',
                                  'Davet bağlantısı kopyalandı.',
                                  'Bağlantı kopyalanamadı.',
                                ),
                          icon: const Icon(LucideIcons.link, size: 19),
                        ),
                        IconButton(
                          tooltip: 'Davet kodunu yenile',
                          onPressed: busy ? null : () => change(),
                          icon: const Icon(LucideIcons.refreshCw, size: 19),
                        ),
                      ],
                    ),
                    _gap,
                    ActionButton(
                      'Daveti paylaş',
                      icon: LucideIcons.share2,
                      onPressed: !enabled || busy || !hasCode
                          ? null
                          : () => shareText(
                              context,
                              inviteMessage(club.name, code),
                            ),
                    ),
                  ],
                ),
              ),
              _section,
              for (final section in _Area.values)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(section.title),
                  subtitle: Text(section.detail),
                  leading: Icon(section.icon, size: 21),
                  trailing: const Icon(LucideIcons.chevronRight, size: 18),
                  onTap: () => push(context, _AdminSection(section)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _Area {
  members(
    'Üyeler ve misafirler',
    'Yetkiler ve misafir geçmişi',
    LucideIcons.users,
  ),
  defaults(
    'Grup ayarları',
    'Maç düzeni, takımlar ve oylama',
    LucideIcons.slidersHorizontal,
  ),
  venues('Sahalar', 'Adresler ve harita bağlantıları', LucideIcons.mapPin),
  seasons(
    'Sezonlar',
    'Sezon tarihleri ve aktif sezon',
    LucideIcons.calendarDays,
  );

  const _Area(this.title, this.detail, this.icon);
  final String title, detail;
  final IconData icon;
}

typedef _Refresh = Future<void> Function();

class _AdminSection extends StatefulWidget {
  const _AdminSection(this.area);
  final _Area area;
  @override
  State<_AdminSection> createState() => _AdminSectionState();
}

class _AdminSectionState extends State<_AdminSection> {
  late Future<List<Json>> rows = load();

  Future<List<Json>> load() {
    final id = context.clubRead.id;
    return switch (widget.area) {
      _Area.members =>
        db
            .from('group_members')
            .select(
              'id,role,user_id,is_guest,guest_name,guest_position,profiles(display_name,username,avatar_url)',
            )
            .eq('group_id', id)
            .isFilter('merged_into_member_id', null)
            .order('joined_at'),
      _Area.seasons =>
        db
            .from('seasons')
            .select()
            .eq('group_id', id)
            .order('start_date', ascending: false),
      _Area.venues || _Area.defaults =>
        db.from('venues').select().eq('group_id', id).order('name'),
    };
  }

  Future<void> refresh() async {
    if (!mounted) return;
    setState(() {
      rows = load();
    });
    try {
      await rows;
    } catch (_) {
      // Handled by FutureBuilder.
    }
  }

  @override
  Widget build(BuildContext context) {
    final club = _club(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.area.title)),
      body: SafeArea(
        child: !club.isAdmin
            ? const EmptyView('Yönetici yetkisi gerekiyor.')
            : FutureBuilder<List<Json>>(
                future: rows,
                builder: (context, snapshot) {
                  if (snapshot.hasError) return LoadError(refresh);
                  if (!snapshot.hasData) return const LoadingView();
                  final data = snapshot.data!;
                  if (widget.area == _Area.defaults) {
                    return _Defaults(club, data);
                  }
                  return RefreshIndicator(
                    onRefresh: refresh,
                    child: widget.area == _Area.members
                        ? _Members(club, data, refresh)
                        : _Catalog(
                            club,
                            data,
                            refresh,
                            season: widget.area == _Area.seasons,
                          ),
                  );
                },
              ),
      ),
    );
  }
}

Future<void> _modify(
  BuildContext context,
  _Refresh refresh,
  Future<void> Function() write,
  String message,
) async {
  try {
    await write();
    if (context.mounted) toast(context, message);
    await refresh();
  } catch (e) {
    if (context.mounted) toast(context, errorText(e));
  }
}

Future<void> _delete(String table, String id, Club club) async {
  var query = db.from(table).delete().eq('id', id).eq('group_id', club.id);
  if (table == 'group_members') {
    query = query.eq('is_guest', true).isFilter('merged_into_member_id', null);
  }
  await query.select('id').single();
}
