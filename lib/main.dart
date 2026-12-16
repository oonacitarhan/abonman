import 'dart:async';
import 'dart:convert';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth.dart';
import 'core.dart';
import 'game/game.dart' show openMatchBallot;
import 'management/groups.dart';
import 'matches/matches.dart';
import 'people/people.dart';
import 'settings.dart';

const backend = String.fromEnvironment('SUPABASE_URL');
const publicKey = String.fromEnvironment('SUPABASE_ANON_KEY');

class SessionStore extends LocalStorage {
  final storage = const FlutterSecureStorage();
  final key = 'session.${Uri.parse(backend).host}';
  @override
  Future<void> initialize() async {}
  @override
  Future<String?> accessToken() => storage.read(key: key);
  @override
  Future<bool> hasAccessToken() => storage.containsKey(key: key);
  @override
  Future<void> persistSession(String persistSessionString) =>
      storage.write(key: key, value: persistSessionString);
  @override
  Future<void> removePersistedSession() => storage.delete(key: key);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!backend.startsWith('https://') ||
      publicKey.isEmpty ||
      publicKey.startsWith('sb_secret_')) {
    runApp(
      MaterialApp(
        theme: abonmanTheme(Brightness.dark),
        home: const Scaffold(
          body: EmptyView(
            'Uygulama ayarları eksik',
            detail: 'Projeyi .env dosyasıyla yeniden derle.',
          ),
        ),
      ),
    );
    return;
  }
  await Supabase.initialize(
    url: backend,
    publishableKey: publicKey,
    authOptions: FlutterAuthClientOptions(
      localStorage: kIsWeb ? null : SessionStore(),
      detectSessionInUri: false,
    ),
  );
  runApp(Abonman(await SharedPreferences.getInstance()));
}

class Abonman extends StatefulWidget {
  const Abonman(this.prefs, {super.key});
  final SharedPreferences prefs;
  @override
  State<Abonman> createState() => _AbonmanState();
}

class _AbonmanState extends State<Abonman> {
  late bool dark = widget.prefs.getBool('dark') ?? true;
  late final StreamSubscription<AuthState> auth;
  late final StreamSubscription<Uri> links;
  late final AppLifecycleListener lifecycle;
  GlobalKey<NavigatorState> nav = GlobalKey();
  String? uid;
  int generation = 0;
  bool loaded = false, failed = false;
  List<Json> memberships = [];
  Club? current;
  Json? ungroupedProfile;
  String invitation = '';
  String? match;
  bool checkRatings = true;
  bool prompting = false;

  @override
  void initState() {
    super.initState();
    links = AppLinks().uriLinkStream.listen(handleUri, onError: (_) {});
    // Memberships can change elsewhere, e.g. an admin adds this account.
    lifecycle = AppLifecycleListener(
      onResume: () {
        if (loaded) {
          checkRatings = true;
          reload();
        }
      },
    );
    auth = db.auth.onAuthStateChange.listen(
      (event) => session(event.session?.user.id),
      onError: (_) {
        session(db.auth.currentUser?.id);
      },
    );
    session(db.auth.currentUser?.id);
  }

  @override
  void dispose() {
    auth.cancel();
    links.cancel();
    lifecycle.dispose();
    super.dispose();
  }

  void session(String? id) {
    if (uid == id) return;
    setState(() {
      generation++;
      uid = id;
      checkRatings = true;
      nav = GlobalKey();
      current = null;
      ungroupedProfile = null;
      memberships = [];
      loaded = false;
      failed = false;
    });
    if (id != null) reload();
  }

  void handleUri(Uri link) {
    final target = parseAppLink(link);
    if (target == null) return;
    if (target.route == 'davet') {
      setState(() => invitation = target.token);
      match = null;
    } else {
      invitation = '';
      match = target.token;
    }
    openLink();
  }

  void openLink() {
    if (!loaded || current == null || current!.needsPlayerSetup) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || current == null) return;
      final ctx = nav.currentState?.overlay?.context;
      if (ctx == null) return;
      if (invitation.isNotEmpty) {
        final code = invitation;
        invitation = '';
        if (current!.group['invite_code'] != code) {
          await sheet(ctx, JoinForm(invite: code));
        }
      } else if (match != null) {
        final id = match!;
        match = null;
        try {
          final row = await db
              .from('matches')
              .select('group_id')
              .eq('id', id)
              .maybeSingle();
          if (!ctx.mounted) return;
          if (row == null) {
            toast(ctx, 'Bu maç bulunamadı veya grubuna üye değilsin.');
            return;
          }
          if (row['group_id'] != current?.id) {
            match = id;
            await reload(row['group_id']);
            return;
          }
          await push(ctx, MatchPage(id));
        } catch (e) {
          if (ctx.mounted) toast(ctx, errorText(e));
        }
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> reload([String? selected]) async {
    final id = uid;
    if (id == null) return;
    final epoch = ++generation;
    if (failed) setState(() => failed = false);
    try {
      final rows = await db
          .from('group_members')
          .select('*,groups(*),profiles(*)')
          .eq('user_id', id)
          .isFilter('merged_into_member_id', null)
          .order('joined_at');
      if (!mounted || epoch != generation) return;
      final key = 'group.$id';
      final preferred = selected ?? widget.prefs.getString(key);
      final member =
          rows
              .where((m) => m['groups']['invite_code'] == invitation)
              .firstOrNull ??
          rows.where((m) => m['group_id'] == preferred).firstOrNull ??
          rows.firstOrNull;
      // A new account can complete its profile before joining a group.
      final ownProfile = member == null
          ? await db.from('profiles').select().eq('id', id).single()
          : null;
      if (!mounted || epoch != generation) return;
      // Keep the same Club when nothing changed so open tabs keep their state.
      final next = member == null
          ? null
          : current?.id == member['group_id'] &&
                jsonEncode(current!.member) == jsonEncode(member)
          ? current
          : Club(
              member: member,
              group: member['groups'],
              profile: member['profiles'],
              reload: reload,
            );
      if (next == null) {
        unawaited(widget.prefs.remove(key));
      } else {
        unawaited(widget.prefs.setString(key, next.id));
      }
      setState(() {
        // A switch from the title stays on the same tab. A detail route or
        // dialog may still reference the old group and must be discarded.
        if ((current?.id != next?.id || selected != null) &&
            (nav.currentState?.canPop() ?? false)) {
          nav = GlobalKey();
        }
        current = next;
        ungroupedProfile = ownProfile;
        memberships = rows;
        loaded = true;
      });
      if (invitation.isNotEmpty || match != null) {
        checkRatings = false;
        openLink();
      } else if (checkRatings && next != null && !next.needsPlayerSetup) {
        checkRatings = false;
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _promptForRatings(epoch),
        );
      }
    } catch (e) {
      if (!mounted || epoch != generation) return;
      final ctx = nav.currentState?.overlay?.context;
      if (loaded && ctx != null && ctx.mounted) {
        toast(ctx, errorText(e));
      } else {
        setState(() => failed = true);
      }
    }
  }

  // Check once on launch/resume, never as a side effect of editing a score.
  // A notification must not take over a deep link or an open editor.
  Future<void> _promptForRatings(int epoch) async {
    bool available() =>
        mounted &&
        generation == epoch &&
        uid != null &&
        current != null &&
        invitation.isEmpty &&
        match == null &&
        nav.currentState?.canPop() == false;
    if (prompting || !available()) return;
    prompting = true;
    try {
      final game = await db.rpc<Json?>(
        'rpc_pending_match_rating',
        params: {
          'p_group_ids': [for (final m in memberships) m['group_id']],
        },
      );
      if (game == null || !available()) return;
      final key = 'ratingPrompt.$uid.${game['group_id']}';
      if (widget.prefs.getString(key) == game['id']) return;
      final ctx = nav.currentState?.overlay?.context;
      if (ctx == null || !ctx.mounted) return;
      final rate = await showDialog<bool>(
        context: ctx,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('Son maçını puanla'),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("${game['group_name']} · ${game['title']}"),
              const SizedBox(height: 8),
              Text(
                "${game['team_a_name']}  ${game['score_a']} – ${game['score_b']}  ${game['team_b_name']}",
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'İstediğin oyuncuları puanlayabilir veya oylamayı maç sayfasından daha sonra tamamlayabilirsin.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Şimdi değil'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Puanla'),
            ),
          ],
        ),
      );
      if (!ctx.mounted) return;
      unawaited(widget.prefs.setString(key, game['id']));
      if (rate != true) return;
      try {
        await openMatchBallot(ctx, game, game['member_id']);
      } catch (e) {
        if (ctx.mounted) toast(ctx, errorText(e));
      }
    } catch (_) {
      // A failed background check must never prevent the home screen loading.
    } finally {
      prompting = false;
    }
  }

  Future<void> afterDeparture(String groupId) async {
    if (!mounted || current?.id != groupId) return;
    // Drop the old routes even if the follow-up membership request fails.
    setState(() {
      current = null;
      memberships = [];
      nav = GlobalKey();
      loaded = false;
    });
    await reload();
  }

  @override
  Widget build(BuildContext context) {
    final club = current;
    final profile = club?.profile ?? ungroupedProfile;
    final home = uid == null
        ? AuthPage(key: ValueKey(invitation), invite: invitation)
        : !loaded
        ? Scaffold(
            body: SafeArea(
              child: failed ? LoadError(reload) : const LoadingView(),
            ),
          )
        : profile != null && profile['player_setup_complete'] == false
        ? PlayerSetupPage(profile)
        : club == null
        ? Scaffold(
            appBar: AppBar(
              title: const Text('Gruplarım'),
              actions: [
                TextButton(
                  onPressed: () => db.auth.signOut(scope: SignOutScope.local),
                  child: const Text('Çıkış yap'),
                ),
              ],
            ),
            body: RefreshIndicator(
              onRefresh: reload,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                children: [
                  const Text(
                    'Henüz bir grubun yok',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Organizatörden aldığın davet kodunu ya da bağlantısını gir. '
                    'Kendi maçını düzenliyorsan yeni bir grup kur.',
                  ),
                  const SizedBox(height: 24),
                  JoinForm(key: ValueKey(invitation), invite: invitation),
                  const SizedBox(height: 24),
                  const Center(child: DeleteAccountButton()),
                ],
              ),
            ),
          )
        : const Home();
    return Preferences(
      groups: memberships.map<Json>((m) => m['groups']).toList(),
      select: reload,
      refresh: reload,
      afterDeparture: afterDeparture,
      theme: (value) {
        setState(() => dark = value);
        widget.prefs.setBool('dark', value);
      },
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Abonman',
        locale: const Locale('tr', 'TR'),
        supportedLocales: const [Locale('tr', 'TR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: abonmanTheme(Brightness.light),
        darkTheme: abonmanTheme(Brightness.dark),
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        navigatorKey: nav,
        builder: (ctx, child) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
              .copyWith(
                systemNavigationBarColor: ctx.c.ground,
                systemNavigationBarContrastEnforced: false,
              ),
          child: _AppViewport(
            child: club == null ? child! : ClubScope(club: club, child: child!),
          ),
        ),
        home: home,
      ),
    );
  }
}

class _AppViewport extends StatelessWidget {
  const _AppViewport({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb || MediaQuery.sizeOf(context).width <= 960) return child;
    return ColoredBox(
      color: context.c.ground,
      child: Center(
        child: SizedBox(
          width: 960,
          child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(size: Size(960, MediaQuery.sizeOf(context).height)),
            child: child,
          ),
        ),
      ),
    );
  }
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int tab = 0;
  @override
  Widget build(BuildContext context) {
    final club = context.dependOnInheritedWidgetOfExactType<ClubScope>()!.club;
    final content = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
          children: [
            const GroupPicker(),
            Expanded(
              child: KeyedSubtree(
                key: ValueKey(club),
                child: const [
                  MatchesPage(),
                  RosterPage(),
                  StatsPage(),
                  ProfilePage(),
                ][tab],
              ),
            ),
          ],
        ),
      ),
    );
    void select(int i) => setState(() => tab = i);
    return PopScope(
      canPop: tab == 0,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) setState(() => tab = 0);
      },
      child: AppNavigation(index: tab, onSelect: select, content: content),
    );
  }
}

class AppNavigation extends StatelessWidget {
  const AppNavigation({
    super.key,
    required this.index,
    required this.onSelect,
    required this.content,
  });
  final int index;
  final ValueChanged<int> onSelect;
  final Widget content;

  @override
  Widget build(BuildContext context) {
    final wide = kIsWeb && MediaQuery.sizeOf(context).width >= 900;
    return Scaffold(
      body: SafeArea(
        bottom: wide,
        child: wide
            ? Row(
                children: [
                  _WebMenu(index: index, onSelect: onSelect),
                  VerticalDivider(width: 1, color: context.c.line),
                  Expanded(child: content),
                ],
              )
            : content,
      ),
      bottomNavigationBar: wide
          ? null
          : TabStrip(index: index, onSelect: onSelect),
    );
  }
}

class _WebMenu extends StatelessWidget {
  const _WebMenu({required this.index, required this.onSelect});
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 228,
    child: ListView(
      padding: const EdgeInsets.fromLTRB(12, 28, 20, 20),
      children: [
        Row(
          children: [
            Image.asset('assets/mark.png', width: 40, height: 40),
            const SizedBox(width: 10),
            const Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Abonman',
                  style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 32),
        for (final (i, (title, icon)) in TabStrip.tabs.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: ListTile(
              leading: Icon(icon, size: 21),
              selected: i == index,
              selectedColor: context.c.accent,
              selectedTileColor: context.c.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              title: Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              onTap: () => onSelect(i),
            ),
          ),
      ],
    ),
  );
}

class TabStrip extends StatelessWidget {
  const TabStrip({super.key, required this.index, required this.onSelect});
  final int index;
  final ValueChanged<int> onSelect;
  static const tabs = [
    ('Maçlar', LucideIcons.calendarDays),
    ('Kadro', LucideIcons.users),
    ('İstatistik', LucideIcons.chartNoAxesColumn),
    ('Profil', LucideIcons.userRound),
  ];
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            for (final (i, (title, icon)) in tabs.indexed)
              Expanded(
                child: Semantics(
                  selected: i == index,
                  button: true,
                  child: InkWell(
                    onTap: () => onSelect(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            icon,
                            size: 22,
                            color: index == i ? c.accent : c.secondary,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            title,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                              color: index == i ? c.accent : c.secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
