import 'package:abonman/admin.dart';
import 'package:abonman/core.dart';
import 'package:abonman/settings.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException, SignOutScope;

import 'avatar.dart';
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
                            child: Icon(LucideIcons.image, size: 16),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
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
                    const SizedBox(height: 4),
                    Text(p.identity, style: detailText(context)),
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
                  () => push<void>(context, PlayerPage(club.memberId)),
                ),
                const Divider(),
                _Link('Profil fotoğrafı', LucideIcons.image, photo),
              ],
            ),
          ),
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
            child: Column(
              children: [
                GroupPicker(),
                if (club.isAdmin) ...[
                  const Divider(),
                  _Link(
                    'Yönetim paneli',
                    LucideIcons.shield,
                    () => push<void>(context, AdminPage()),
                  ),
                ],
              ],
            ),
          ),
          sectionGap,
          SectionTitle('Uygulama'),
          gap,
          Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                AppearanceSwitch(),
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
    final refresh = Preferences.of(context).refresh;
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
            Row(
              children: [
                PersonAvatar(
                  widget.profile.name,
                  url: widget.profile['avatar_url'],
                  size: 68,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      OutlinedButton.icon(
                        icon: const Icon(LucideIcons.image, size: 18),
                        onPressed: saving
                            ? null
                            : () => sheet<void>(
                                context,
                                AvatarEditor(widget.profile),
                              ),
                        label: Text(
                          widget.profile['avatar_url'] == null
                              ? 'Fotoğraf ekle'
                              : 'Fotoğrafı değiştir',
                        ),
                      ),
                      Text('İsteğe bağlı', style: detailText(context)),
                    ],
                  ),
                ),
              ],
            ),
            sectionGap,
          ] else ...[
            SectionTitle('Oyuncu bilgileri'),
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
          ],
          TextFormField(
            initialValue: shirt,
            enabled: !saving,
            onChanged: (v) => shirt = v,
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
          sectionGap,
          const Text('Mevkiler', style: TextStyle(fontWeight: FontWeight.w600)),
          Text(
            chosen.isEmpty
                ? 'İlk seçimin ana mevkin olur.'
                : 'Ana mevki · ${positions[chosen.first]}',
            style: detailText(context),
          ),
          Wrap(
            spacing: 6,
            children: [
              for (final entry in positions.entries)
                QuickFilter(entry.value, chosen.contains(entry.key), () {
                  if (saving) return;
                  setState(() {
                    error = null;
                    if (!chosen.contains(entry.key)) {
                      chosen.add(entry.key);
                    } else if (widget.firstRun || chosen.length > 1) {
                      chosen.remove(entry.key);
                    }
                  });
                }),
            ],
          ),
          gap,
          const Text(
            'Baskın ayak',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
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
          if (error != null)
            Text(error!, style: TextStyle(color: context.c.danger)),
          gap,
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
      SectionTitle('Hesabımı sil'),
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
