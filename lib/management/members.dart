part of '../admin.dart';

const _guestPositions = {
  'KL': 'Kaleci',
  'DEF': 'Defans',
  'ORT': 'Orta saha',
  'FOR': 'Forvet',
};

// Matches searchKey() in lib/people/data.dart for Turkish diacritic-insensitive search.
String _search(String text) => text
    .trim()
    .replaceAll('İ', 'i')
    .toLowerCase()
    .replaceAll('ı', 'i')
    .replaceAll('ç', 'c')
    .replaceAll('ğ', 'g')
    .replaceAll('ö', 'o')
    .replaceAll('ş', 's')
    .replaceAll('ü', 'u');

bool _matches(Json member, String query) =>
    _search("${playerName(member)} ${member['profiles']?['username'] ?? ''}")
        .contains(_search(query));

class _Members extends StatefulWidget {
  const _Members(this.club, this.rows, this.refresh);
  final Club club;
  final List<Json> rows;
  final _Refresh refresh;
  @override
  State<_Members> createState() => _MembersState();
}

class _MembersState extends State<_Members> {
  String query = '';
  bool guests = false;
  List<Json> get users => widget.rows
      .where((m) => m['user_id'] != null && m['is_guest'] == false)
      .toList();
  List<Json> get visitors =>
      widget.rows.where((m) => m['is_guest'] == true).toList();

  Future<void> createGuest() async {
    final id = widget.club.id;
    String name = '', position = 'ORT';
    final done = await sheet<bool>(
      context,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SectionTitle('Misafir ekle'),
          _gap,
          TextField(
            maxLength: 50,
            onChanged: (text) => name = text,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Oyuncunun adı'),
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
            onChanged: (value) => position = value!,
          ),
          _section,
          Builder(
            builder: (ctx) => ActionButton(
              'Misafiri kaydet',
              onPressed: () async {
                if (name.trim().length < 2) {
                  throw const FormatException(
                    'Oyuncu adı en az iki karakter olmalı.',
                  );
                }
                await db.from('group_members').insert({
                  'group_id': id,
                  'is_guest': true,
                  'guest_name': name.trim(),
                  'guest_position': position,
                });
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
            ),
          ),
        ],
      ),
    );
    if (!mounted || done != true) return;
    setState(() => guests = true);
    toast(context, 'Misafir eklendi.');
    await widget.refresh();
  }

  Future<void> merge(Json member) async {
    String filter = '';
    final target = await sheet<Json>(
      context,
      StatefulBuilder(
        builder: (ctx, update) {
          final list = users.where((m) => _matches(m, filter)).toList();
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SectionTitle('Geçmişi aktarılacak hesap'),
              _gap,
              TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(LucideIcons.search),
                  hintText: 'Üye ara',
                ),
                onChanged: (q) => update(() => filter = q),
              ),
              SizedBox(
                height: MediaQuery.sizeOf(ctx).height * .42,
                child: list.isEmpty
                    ? const Center(child: Text('Üye bulunamadı.'))
                    : ListView.builder(
                        itemCount: list.length,
                        itemBuilder: (ctx, i) {
                          final row = list[i];
                          final name = playerName(row),
                              profile = row['profiles'];
                          return ListTile(
                            leading: PersonAvatar(
                              name,
                              url: profile?['avatar_url'],
                            ),
                            title: Text(name),
                            subtitle: profile?['username'] == null
                                ? null
                                : Text("@${profile['username']}"),
                            onTap: () => Navigator.pop(ctx, row),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || target == null) return;
    if (!await confirm(
      context,
      'Misafir geçmişi aktarılsın mı?',
      '${playerName(member)} adlı misafirin maçları, golleri ve oyları ${playerName(target)} hesabıyla birleştirilecek. Bu işlem geri alınamaz.',
      label: 'Birleştir',
    )) {
      return;
    }
    if (!mounted) return;
    await _modify(context, widget.refresh, () async {
      await db.rpc(
        'rpc_merge_guest',
        params: {
          'p_guest_member_id': member['id'],
          'p_target_member_id': target['id'],
        },
      );
    }, 'Misafir geçmişi aktarıldı.');
  }

  Future<void> updateMember(Json member, String action) async {
    final name = playerName(member);
    if (action == 'merge') return merge(member);
    final (title, body, label) = switch (action) {
      'owner' => (
        'Kuruculuğu devret',
        '$name grubun yeni kurucusu olacak. Sen yönetici olarak kalacaksın ve artık yetkileri değiştiremeyeceksin.',
        'Devret',
      ),
      'admin' => (
        'Yönetici yap',
        '$name maçları, grup ayarlarını ve davet kodunu yönetebilecek.',
        'Yetki ver',
      ),
      'member' => (
        'Yönetici yetkisini kaldır',
        '$name grupta oyuncu olarak kalacak.',
        'Yetkiyi kaldır',
      ),
      'remove' => (
        'Gruptan çıkarılsın mı?',
        '$name gelecek maçlardaki kayıtlarından çıkarılacak ve grubu göremeyecek. Geçmiş maçları grupta kalır. Davet koduyla tekrar katılmasını istemiyorsan davet kodunu yenile.',
        'Çıkar',
      ),
      _ => (
        'Misafiri sil',
        '$name ve bu misafirin maç kayıtları silinecek. Bu işlem geri alınamaz.',
        'Sil',
      ),
    };
    if (!await confirm(
      context,
      title,
      body,
      label: label,
      danger: action != 'admin',
    )) {
      return;
    }
    if (!mounted) return;
    final club = widget.club;
    await _modify(
      context,
      widget.refresh,
      () async {
        if (action == 'delete') {
          await _delete('group_members', member['id'], club);
        } else if (action == 'remove') {
          await db.rpc(
            'rpc_remove_group_member',
            params: {'p_member_id': member['id']},
          );
        } else {
          await db.rpc(
            'rpc_set_member_role',
            params: {'p_member_id': member['id'], 'p_role': action},
          );
          if (action == 'owner') await club.reload();
        }
      },
      switch (action) {
        'delete' => 'Misafir silindi.',
        'remove' => '$name gruptan çıkarıldı.',
        _ => 'Üye yetkileri güncellendi.',
      },
    );
  }

  /// Owners remove anyone but themselves; admins remove regular players.
  bool _canRemove(Json row) =>
      row['is_guest'] != true &&
      row['id'] != widget.club.memberId &&
      row['role'] != 'owner' &&
      (widget.club.isOwner || (widget.club.isAdmin && row['role'] == 'member'));

  Future<void> _openMemberDetails(Json row, String subtitle) async {
    final name = playerName(row);
    final profile = row['profiles'];
    final isGuest = row['is_guest'] == true;
    final canManageRole =
        !isGuest && widget.club.isOwner && row['id'] != widget.club.memberId;
    final canRemove = _canRemove(row);
    final action = await sheet<String>(
      context,
      Builder(
        builder: (ctx) {
          final c = ctx.c;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  PersonAvatar(name, url: profile?['avatar_url'], size: 48),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (subtitle.isNotEmpty)
                          Text(
                            subtitle,
                            style: TextStyle(color: c.secondary, fontSize: 14),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              if (isGuest || canManageRole || canRemove) ...[
                const Divider(height: 24),
                if (isGuest) ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(LucideIcons.gitMerge, size: 20),
                    title: const Text('Üyeyle birleştir'),
                    onTap: () => Navigator.pop(ctx, 'merge'),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      LucideIcons.trash2,
                      size: 20,
                      color: c.danger,
                    ),
                    title: Text(
                      'Misafiri sil',
                      style: TextStyle(color: c.danger),
                    ),
                    onTap: () => Navigator.pop(ctx, 'delete'),
                  ),
                ] else if (canManageRole) ...[
                  if (row['role'] == 'admin')
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(LucideIcons.shieldOff, size: 20),
                      title: const Text('Yönetici yetkisini kaldır'),
                      onTap: () => Navigator.pop(ctx, 'member'),
                    )
                  else
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(LucideIcons.shieldCheck, size: 20),
                      title: const Text('Yönetici yap'),
                      onTap: () => Navigator.pop(ctx, 'admin'),
                    ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(LucideIcons.crown, size: 20),
                    title: const Text('Kuruculuğu devret'),
                    onTap: () => Navigator.pop(ctx, 'owner'),
                  ),
                ],
                if (canRemove)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      LucideIcons.userMinus,
                      size: 20,
                      color: c.danger,
                    ),
                    title: Text(
                      'Gruptan çıkar',
                      style: TextStyle(color: c.danger),
                    ),
                    onTap: () => Navigator.pop(ctx, 'remove'),
                  ),
              ],
            ],
          );
        },
      ),
    );
    if (!mounted || action == null) return;
    await updateMember(row, action);
  }

  @override
  Widget build(BuildContext context) {
    final data = (guests ? visitors : users)
        .where((m) => _matches(m, query))
        .toList();
    return ListView.builder(
      padding: _inset,
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: data.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<bool>(
                showSelectedIcon: false,
                selected: {guests},
                segments: [
                  ButtonSegment(
                    value: false,
                    label: Text('Üyeler (${users.length})'),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text('Misafirler (${visitors.length})'),
                  ),
                ],
                onSelectionChanged: (value) =>
                    setState(() => guests = value.first),
              ),
              _gap,
              TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(LucideIcons.search, size: 20),
                  hintText: 'Ad veya kullanıcı adı ara',
                ),
                onChanged: (text) => setState(() => query = text),
              ),
              if (guests)
                TextButton.icon(
                  onPressed: createGuest,
                  icon: const Icon(LucideIcons.userPlus, size: 18),
                  label: const Text('Misafir ekle'),
                ),
              if (data.isEmpty)
                EmptyView(
                  query.isNotEmpty
                      ? 'Oyuncu bulunamadı.'
                      : 'Misafir oyuncu yok.',
                  detail: query.isNotEmpty ? 'Farklı bir ad dene.' : 'Üyeliği olmayan oyuncuları misafir olarak ekleyebilirsin.',
                ),
            ],
          );
        }
        final row = data[index - 1],
            name = playerName(row),
            profile = row['profiles'];
        final role = switch (row['role']) {
          'owner' => 'Kurucu',
          'admin' => 'Yönetici',
          _ => 'Oyuncu',
        };
        final guestPos = _guestPositions[row['guest_position']] ?? 'Misafir';
        final parts = <String>[
          if (guests) guestPos else role,
          if (profile?['username'] != null) "@${profile['username']}",
        ];
        final subtitle = parts.join(' · ');
        return ListTile(
          contentPadding: EdgeInsets.zero,
          onTap: () => _openMemberDetails(row, subtitle),
          leading: PersonAvatar(name, url: profile?['avatar_url']),
          title: Text(name),
          subtitle: Text(subtitle),
          trailing:
              !guests &&
                  !_canRemove(row) &&
                  (!widget.club.isOwner || row['id'] == widget.club.memberId)
              ? null
              : PopupMenuButton<String>(
                  tooltip: guests ? 'Misafiri yönet' : 'Yetkileri düzenle',
                  icon: const Icon(LucideIcons.ellipsisVertical),
                  onSelected: (action) => updateMember(row, action),
                  itemBuilder: (ctx) => guests
                      ? [
                          const PopupMenuItem(
                            value: 'merge',
                            child: Text('Üyeyle birleştir'),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text(
                              'Misafiri sil',
                              style: TextStyle(color: ctx.c.danger),
                            ),
                          ),
                        ]
                      : [
                          if (widget.club.isOwner &&
                              row['id'] != widget.club.memberId &&
                              row['role'] == 'admin')
                            const PopupMenuItem(
                              value: 'member',
                              child: Text('Yönetici yetkisini kaldır'),
                            )
                          else if (widget.club.isOwner &&
                              row['id'] != widget.club.memberId)
                            const PopupMenuItem(
                              value: 'admin',
                              child: Text('Yönetici yap'),
                            ),
                          if (widget.club.isOwner &&
                              row['id'] != widget.club.memberId)
                            const PopupMenuItem(
                              value: 'owner',
                              child: Text('Kuruculuğu devret'),
                            ),
                          if (_canRemove(row))
                            PopupMenuItem(
                              value: 'remove',
                              child: Text(
                                'Gruptan çıkar',
                                style: TextStyle(color: ctx.c.danger),
                              ),
                            ),
                        ],
                ),
        );
      },
    );
  }
}
