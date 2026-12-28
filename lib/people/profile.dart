import 'dart:async';

import 'package:abonman/admin.dart';
import 'package:abonman/core.dart';
import 'package:abonman/management/groups.dart'
    show deleteGroup, leaveGroup, transferOwnership;
import 'package:abonman/settings.dart';
import 'package:flutter/services.dart'
    show FilteringTextInputFormatter, HapticFeedback;
import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException, SignOutScope, UserAttributes;

import 'avatar.dart';
import 'blocked.dart';
import 'data.dart';
import 'player.dart';
import 'policy.dart';
import 'shared.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    final club = context.club;
    final p = club.profile;
    final user = db.auth.currentUser;
    final email = user?.appMetadata['abonman_username_only'] == true
        ? null
        : user?.email;
    final c = context.c;
    void photo() => sheet<void>(context, AvatarEditor(p));
    void edit() => sheet<void>(context, _EditProfile(p));
    return RefreshIndicator(
      onRefresh: club.reload,
      child: ListView(
        physics: listPhysics,
        padding: pagePadding,
        children: [
          PageHead(
            'Profil',
            trailing: TextButton.icon(
              onPressed: edit,
              icon: const Icon(LucideIcons.pencil, size: 16),
              label: const Text('Düzenle'),
            ),
          ),
          gap,
          Row(
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    button: true,
                    label: 'Fotoğrafı düzenle',
                    child: InkWell(
                      onTap: photo,
                      borderRadius: BorderRadius.circular(48),
                      child: Stack(
                        children: [
                          PersonAvatar(p.name, url: p['avatar_url'], size: 78),
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: c.pressed,
                                border: Border.all(color: c.ground, width: 2),
                              ),
                              child: const Padding(
                                padding: EdgeInsets.all(6),
                                child: Icon(LucideIcons.camera, size: 16),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  InkWell(
                    onTap: photo,
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      child: Text(
                        'Fotoğrafı düzenle',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: c.secondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 21,
                      ),
                    ),
                    if (p['username'] != null)
                      Text("@${p['username']}", style: detailText(context)),
                    if (email != null) Text(email, style: detailText(context)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (p['shirt_number'] != null)
                          NumberPlate('#${p['shirt_number']}'),
                        for (final (i, code) in p.positionsPlayed.indexed)
                          PositionTag(code, primary: i == 0),
                        if (p['dominant_foot'] != null)
                          Text(
                            p['dominant_foot'] == 'İkisi'
                                ? 'İki ayak'
                                : '${p['dominant_foot']} ayak',
                            style: detailText(context),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          sectionGap,
          Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _Link(
                  'Oyuncu kartım',
                  LucideIcons.contact,
                  () => push<void>(
                    context,
                    PlayerPage(club.memberId, initialName: p.name),
                  ),
                ),
                const Divider(),
                _Link(
                  'Şifre değiştir',
                  LucideIcons.keyRound,
                  () => sheet<void>(context, const ChangePassword()),
                ),
              ],
            ),
          ),
          if (club.isAdmin) ...[
            sectionGap,
            SectionTitle(
              'Grup',
              trailing: Text(
                roles[club.member['role']] ?? 'Oyuncu',
                style: detailText(context),
              ),
            ),
            gap,
            Panel(
              padding: EdgeInsets.zero,
              child: _Link(
                'Yönetim paneli',
                LucideIcons.shield,
                () => push<void>(context, const AdminPage()),
              ),
            ),
          ],
          sectionGap,
          SectionTitle(
            'Grup üyeliği',
            trailing: Text(club.name, style: detailText(context)),
          ),
          gap,
          Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                if (club.isOwner) ...[
                  ListTile(
                    leading: const Icon(LucideIcons.arrowLeftRight, size: 20),
                    title: const Text('Kuruculuğu devret'),
                    subtitle: const Text(
                      'Ayrılmak için önce yeni bir kurucu seç.',
                    ),
                    trailing: Icon(
                      LucideIcons.chevronRight,
                      size: 18,
                      color: c.muted,
                    ),
                    onTap: () => transferOwnership(context),
                  ),
                  const Divider(),
                  ListTile(
                    leading: Icon(
                      LucideIcons.trash2,
                      size: 20,
                      color: c.danger,
                    ),
                    title: Text('Grubu sil', style: TextStyle(color: c.danger)),
                    subtitle: Text(club.name),
                    onTap: () => deleteGroup(context),
                  ),
                ] else
                  ListTile(
                    leading: Icon(
                      LucideIcons.logOut,
                      size: 20,
                      color: c.danger,
                    ),
                    title: Text(
                      'Gruptan ayrıl',
                      style: TextStyle(color: c.danger),
                    ),
                    subtitle: Text(club.name),
                    onTap: () => leaveGroup(context),
                  ),
              ],
            ),
          ),
          sectionGap,
          const SectionTitle('Uygulama'),
          gap,
          Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                const AppearanceSwitch(),
                const Divider(),
                _Link(
                  'Engellenen oyuncular',
                  LucideIcons.ban,
                  () => push<void>(context, const BlockedPlayersPage()),
                ),
                const Divider(),
                _Link(
                  'Gizlilik politikası',
                  LucideIcons.lock,
                  () => push<void>(context, const PolicyPage()),
                ),
                const Divider(),
                _Link(
                  'Kullanım şartları',
                  LucideIcons.fileText,
                  () => push<void>(context, const PolicyPage(terms: true)),
                ),
                const Divider(),
                _Link(
                  'Yardım ve destek',
                  LucideIcons.lifeBuoy,
                  () => push<void>(context, const PolicyPage(support: true)),
                ),
              ],
            ),
          ),
          sectionGap,
          ActionButton(
            'Çıkış yap',
            icon: LucideIcons.logOut,
            secondary: true,
            onPressed: () async {
              if (await confirm(
                context,
                'Çıkış yapılsın mı?',
                'Yalnızca bu cihazdaki oturumun kapanacak.',
                label: 'Çıkış yap',
              )) {
                await db.auth.signOut(scope: SignOutScope.local);
              }
            },
          ),
          gap,
          const DeleteAccountButton(),
        ],
      ),
    );
  }
}

class _Link extends StatelessWidget {
  const _Link(this.label, this.icon, this.onTap);
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, size: 20),
    title: Text(label),
    trailing: Icon(LucideIcons.chevronRight, size: 18, color: context.c.muted),
    onTap: onTap,
  );
}

class ChangePassword extends StatefulWidget {
  const ChangePassword({super.key, this.onReset});
  final Future<void> Function(String)? onReset;
  @override
  State<ChangePassword> createState() => _ChangePasswordState();
}

class _ChangePasswordState extends State<ChangePassword> {
  final _form = GlobalKey<FormState>();
  String _password = '';
  bool _obscure = true;
  bool _saving = false;
  String? _error;

  Future<void> _submit() async {
    if (!_form.currentState!.validate() || _saving) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (widget.onReset case final reset?) {
        await reset(_password);
        return;
      }
      await db.auth.updateUser(UserAttributes(password: _password));
      if (!mounted) return;
      Navigator.pop(context);
      toast(context, 'Şifren güncellendi.');
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Şifre değiştir'),
        const SizedBox(height: 6),
        Text(
          'Yeni şifren en az 6 karakter olmalı.',
          style: detailText(context),
        ),
        sectionGap,
        TextFormField(
          enabled: !_saving,
          obscureText: _obscure,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.next,
          onChanged: (v) => _password = v,
          validator: (v) =>
              (v ?? '').length < 6 ? 'Şifren en az 6 karakter olmalı.' : null,
          decoration: InputDecoration(
            labelText: 'Yeni şifre',
            suffixIcon: IconButton(
              tooltip: _obscure ? 'Şifreyi göster' : 'Şifreyi gizle',
              icon: Icon(
                _obscure ? LucideIcons.eye : LucideIcons.eyeOff,
                size: 18,
              ),
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
          ),
        ),
        gap,
        TextFormField(
          enabled: !_saving,
          obscureText: _obscure,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.done,
          onFieldSubmitted: (_) => _submit(),
          validator: (v) => v != _password ? 'Şifreler eşleşmiyor.' : null,
          decoration: const InputDecoration(labelText: 'Yeni şifre (tekrar)'),
        ),
        if (_error != null) ...[
          gap,
          Text(_error!, style: TextStyle(color: context.c.danger)),
        ],
        sectionGap,
        ActionButton(
          'Şifreyi güncelle',
          loading: _saving,
          onPressed: _saving ? null : _submit,
        ),
      ],
    ),
  );
}

class PlayerSetupPage extends StatelessWidget {
  const PlayerSetupPage(this.profile, {super.key});
  final Json profile;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: _EditProfile(profile, firstRun: true),
            ),
          ),
        ),
      ),
    );
  }
}

class _EditProfile extends StatefulWidget {
  const _EditProfile(this.profile, {this.firstRun = false});
  final bool firstRun;
  final Json profile;
  @override
  State<_EditProfile> createState() => _EditProfileState();
}

String? usernameError(String input, {required bool requiredForLogin}) {
  final handle = input.trim().toLowerCase();
  if (handle.isEmpty) {
    return requiredForLogin
        ? 'Giriş yapabilmek için bir kullanıcı adı gir.'
        : null;
  }
  if (!RegExp(r'^[a-z0-9._-]{3,32}$').hasMatch(handle)) {
    return '3–32 karakter kullan. Küçük Latin harfleri, rakam, nokta, tire ve alt çizgi geçerli.';
  }
  return null;
}

class _EditProfileState extends State<_EditProfile> {
  late String name = widget.profile.name,
      username = widget.profile['username'] ?? '';
  late String shirt = widget.profile['shirt_number']?.toString() ?? '';
  late String foot = widget.firstRun
      ? ''
      : widget.profile['dominant_foot'] ?? 'Sağ';
  late final chosen = widget.firstRun
      ? <String>[]
      : widget.profile.positionsPlayed.toList();
  final form = GlobalKey<FormState>();
  String? error;
  bool saving = false;
  Map<int, String> _takenShirts = const {};
  String? _loadedGroupId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.firstRun) return;
    final club = context.getInheritedWidgetOfExactType<ClubScope>()?.club;
    if (club != null && _loadedGroupId != club.id) {
      _loadedGroupId = club.id;
      unawaited(_loadTakenShirts(club));
    }
  }

  Future<void> _loadTakenShirts(Club club) async {
    try {
      final rows = await fetchRosterForm(club.id);
      if (!mounted) return;
      final map = <int, String>{};
      for (final row in rows) {
        final isSelf =
            row['member_id'] == club.memberId ||
            row['user_id'] == widget.profile['id'];
        if (isSelf) continue;
        final number = row['shirt_number'];
        if (number is int && number >= 1 && !map.containsKey(number)) {
          map[number] = row.name;
        }
      }
      setState(() => _takenShirts = map);
    } catch (_) {
      // Non-blocking shirt conflict hint; ignore lookup failures.
    }
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    if (chosen.isEmpty || foot.isEmpty) {
      setState(
        () => error = chosen.isEmpty
            ? 'En az bir mevki seç.'
            : 'Baskın ayağını seç.',
      );
      return;
    }
    final refresh = context
        .getInheritedWidgetOfExactType<Preferences>()!
        .refresh;
    final handle = username.trim().toLowerCase();
    final String id = widget.profile['id'];
    FocusScope.of(context).unfocus();
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await db
          .from('profiles')
          .update({
            if (widget.firstRun)
              'player_setup_complete': true
            else ...{
              'display_name': name.trim(),
              'username': handle.isEmpty ? null : handle,
            },
            'dominant_foot': foot,
            'shirt_number': int.tryParse(shirt),
            'positions': chosen.toList(),
          })
          .eq('id', id)
          .select('id')
          .single();
      await refresh();
      if (!mounted) return;
      if (widget.firstRun) {
        setState(() => saving = false);
        return;
      }
      Navigator.pop(context);
      toast(context, 'Profilin güncellendi.');
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = e is PostgrestException && e.code == '23505'
              ? 'Bu kullanıcı adı alınmış. Başka bir ad seç.'
              : errorText(e);
        });
      }
    }
  }

  Widget _buildPositionsSection(BuildContext context) {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Mevkiler', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 2),
        Row(
          children: [
            Expanded(
              child: Text(
                chosen.isEmpty
                    ? 'İlk seçimin ana mevkin olur.'
                    : 'Ana mevki · ${positions[chosen.first]}',
                style: detailText(context),
              ),
            ),
            if (chosen.length > 1)
              InkWell(
                onTap: saving
                    ? null
                    : () {
                        unawaited(HapticFeedback.selectionClick());
                        setState(() => chosen.add(chosen.removeAt(0)));
                      },
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Text(
                    'Ana mevkiyi değiştir',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: c.accent,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final entry in positions.entries)
              _PositionChip(
                label: entry.value,
                selected: chosen.contains(entry.key),
                primary: chosen.isNotEmpty && chosen.first == entry.key,
                onTap: () {
                  if (saving) return;
                  setState(() {
                    error = null;
                    if (!chosen.contains(entry.key)) {
                      chosen.add(entry.key);
                    } else if (widget.firstRun || chosen.length > 1) {
                      chosen.remove(entry.key);
                    }
                  });
                },
                onLongPress:
                    !saving &&
                        chosen.contains(entry.key) &&
                        chosen.first != entry.key
                    ? () {
                        unawaited(HapticFeedback.selectionClick());
                        setState(() {
                          chosen.remove(entry.key);
                          chosen.insert(0, entry.key);
                        });
                      }
                    : null,
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildFootSection() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('Baskın ayak', style: TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        children: [
          for (final leg in ['Sağ', 'Sol', 'İkisi'])
            QuickFilter(leg, foot == leg, () {
              if (saving) return;
              setState(() {
                error = null;
                foot = leg;
              });
            }),
        ],
      ),
    ],
  );

  Widget _buildShirtField(BuildContext context) {
    final c = context.c;
    final parsed = int.tryParse(shirt.trim());
    final conflictOwner = parsed != null ? _takenShirts[parsed] : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          initialValue: shirt,
          enabled: !saving,
          onChanged: (v) => setState(() => shirt = v),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          maxLength: 2,
          validator: (v) => v!.isNotEmpty && (int.tryParse(v) ?? 0) < 1
              ? '1–99 arasında bir numara seç.'
              : null,
          decoration: const InputDecoration(
            labelText: 'Forma numarası (isteğe bağlı)',
            prefixText: '# ',
            counterText: '',
            hintText: '1–99',
          ),
        ),
        if (conflictOwner != null) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(LucideIcons.info, size: 15, color: c.warning),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '#$parsed grupta $conflictOwner tarafından kullanılıyor',
                  style: detailText(context).copyWith(color: c.warning),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildOptionalPhoto(BuildContext context) => Row(
    children: [
      PersonAvatar(
        widget.profile.name,
        url: widget.profile['avatar_url'],
        size: 64,
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OutlinedButton.icon(
              icon: const Icon(LucideIcons.camera, size: 18),
              onPressed: saving
                  ? null
                  : () => sheet<void>(context, AvatarEditor(widget.profile)),
              label: Text(
                widget.profile['avatar_url'] == null
                    ? 'Fotoğraf ekle'
                    : 'Fotoğrafı değiştir',
              ),
            ),
            const SizedBox(height: 2),
            Text('Profil fotoğrafı (isteğe bağlı)', style: detailText(context)),
          ],
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final onlyName =
        db.auth.currentUser?.appMetadata['abonman_username_only'] == true;
    return Form(
      key: form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.firstRun) ...[
            const PageHead(
              'Oyuncu profilin',
              subtitle: 'Mevkilerini ve baskın ayağını seç.',
            ),
            gap,
            _buildPositionsSection(context),
            gap,
            _buildFootSection(),
            sectionGap,
            const Divider(),
            sectionGap,
            _buildShirtField(context),
            gap,
            _buildOptionalPhoto(context),
          ] else ...[
            const SectionTitle('Oyuncu bilgileri'),
            sectionGap,
            TextFormField(
              initialValue: name,
              enabled: !saving,
              onChanged: (v) => name = v,
              textInputAction: TextInputAction.next,
              textCapitalization: TextCapitalization.words,
              validator: (v) => v!.trim().length < 2 || v.trim().length > 50
                  ? 'Adın 2–50 karakter olmalı.'
                  : null,
              decoration: const InputDecoration(labelText: 'Ad soyad'),
            ),
            gap,
            TextFormField(
              initialValue: username,
              enabled: !saving,
              onChanged: (v) => username = v,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.next,
              validator: (v) =>
                  usernameError(v ?? '', requiredForLogin: onlyName),
              decoration: const InputDecoration(
                labelText: 'Kullanıcı adı',
                prefixText: '@',
                errorMaxLines: 3,
                helperText: 'Bu adla giriş yapabilirsin.',
              ),
            ),
            gap,
            _buildShirtField(context),
            sectionGap,
            _buildPositionsSection(context),
            gap,
            _buildFootSection(),
          ],
          if (error != null) ...[
            gap,
            Text(error!, style: TextStyle(color: context.c.danger)),
          ],
          sectionGap,
          ActionButton(
            widget.firstRun ? 'Profili tamamla' : 'Değişiklikleri kaydet',
            onPressed: save,
          ),
          if (widget.firstRun)
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 12,
              children: [
                TextButton(
                  onPressed: saving
                      ? null
                      : () => db.auth.signOut(scope: SignOutScope.local),
                  child: const Text('Çıkış yap'),
                ),
                DeleteAccountButton(enabled: !saving),
              ],
            ),
        ],
      ),
    );
  }
}

class _PositionChip extends StatelessWidget {
  const _PositionChip({
    required this.label,
    required this.selected,
    required this.primary,
    required this.onTap,
    this.onLongPress,
  });

  final String label;
  final bool selected;
  final bool primary;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return GestureDetector(
      onLongPress: onLongPress,
      child: PressableScale(
        child: ChoiceChip(
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label),
              if (primary) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: c.accent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Ana',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: c.onAccent,
                    ),
                  ),
                ),
              ],
            ],
          ),
          selected: selected,
          showCheckmark: false,
          onSelected: (_) => onTap(),
          labelStyle: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: selected ? c.accent : c.secondary,
          ),
          shape: const StadiumBorder(),
          side: BorderSide(
            color: selected ? c.accent.withValues(alpha: .35) : c.line,
          ),
          selectedColor: c.tint(c.accent),
          backgroundColor: c.surface,
          materialTapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
    );
  }
}

class DeleteAccountButton extends StatelessWidget {
  const DeleteAccountButton({super.key, this.enabled = true});
  final bool enabled;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: enabled
        ? () => sheet<void>(context, const _DeleteAccount())
        : null,
    style: TextButton.styleFrom(foregroundColor: context.c.danger),
    child: const Text('Hesabımı sil'),
  );
}

class _DeleteAccount extends StatefulWidget {
  const _DeleteAccount();
  @override
  State<_DeleteAccount> createState() => _DeleteAccountState();
}

class _DeleteAccountState extends State<_DeleteAccount> {
  String password = '';
  String? error;
  bool removing = false;
  Future<void> remove() async {
    if (!await confirm(
          context,
          'Hesabın kalıcı olarak silinsin mi?',
          'Kurucusu ve tek kayıtlı üyesi olduğun gruplar da silinecek. Bu işlem geri alınamaz.',
          label: 'Hesabımı sil',
          danger: true,
        ) ||
        !mounted) {
      return;
    }
    setState(() {
      error = null;
      removing = true;
    });
    try {
      await db.functions.invoke('delete-account', body: {'password': password});
      if (mounted) Navigator.pop(context);
      await db.auth.signOut(scope: SignOutScope.local);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = errorText(e);
          removing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SectionTitle('Hesabımı sil'),
      gap,
      const Text(
        'Profilin, fotoğrafın ve kurucusu olduğun tek üyeli gruplar silinir. Diğer gruplarda maç geçmişin kimliğinden ayrılarak korunur.',
      ),
      gap,
      Text(
        'Kurucusu olduğun bir grupta başka kayıtlı üyeler varsa önce kuruculuğu devret.',
        style: detailText(context),
      ),
      sectionGap,
      TextField(
        enabled: !removing,
        obscureText: true,
        enableSuggestions: false,
        autocorrect: false,
        decoration: const InputDecoration(labelText: 'Mevcut şifren'),
        onChanged: (v) => setState(() => password = v),
      ),
      if (error != null) ...[
        gap,
        Text(error!, style: TextStyle(color: context.c.danger)),
      ],
      gap,
      ActionButton(
        'Hesabımı kalıcı olarak sil',
        danger: true,
        onPressed: password.isEmpty ? null : remove,
      ),
    ],
  );
}
