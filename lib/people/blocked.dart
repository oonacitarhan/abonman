import 'package:abonman/blocks.dart';
import 'package:abonman/core.dart';

/// Hides a player's name and photo for this account, then returns to the tabs,
/// which reload with the player hidden.
Future<void> blockPlayer(
  BuildContext context,
  String memberId,
  String name,
) async {
  if (!await confirm(
        context,
        '$name engellensin mi?',
        'Adı ve fotoğrafı uygulamada sana gizlenir. Aynı grupta kalır, aynı maçlarda oynayabilirsiniz. Engellediğin ona bildirilmez. Engeli Profil ekranından kaldırabilirsin.',
        label: 'Engelle',
        danger: true,
      ) ||
      !context.mounted) {
    return;
  }
  final club = context.clubRead;
  try {
    blocks.replace(
      await db.rpc<List<dynamic>>(
        'rpc_block_member',
        params: {'p_member_id': memberId},
      ),
    );
  } catch (e) {
    if (context.mounted) toast(context, errorText(e));
    return;
  }
  if (context.mounted) {
    toast(context, 'Oyuncu engellendi.');
    Navigator.popUntil(context, (route) => route.isFirst);
  }
  await club.reload();
}

class BlockedPlayersPage extends StatefulWidget {
  const BlockedPlayersPage({super.key});
  @override
  State<BlockedPlayersPage> createState() => _BlockedPlayersPageState();
}

class _BlockedPlayersPageState extends State<BlockedPlayersPage> {
  String? _removing;

  Future<void> _unblock(Json person) async {
    final club = context.clubRead;
    setState(() => _removing = person['blocked_id']);
    try {
      blocks.replace(
        await db.rpc<List<dynamic>>(
          'rpc_unblock_user',
          params: {'p_user_id': person['blocked_id']},
        ),
      );
      if (mounted) toast(context, 'Engel kaldırıldı.');
      await club.reload();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _removing = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final people = blocks.people;
    return Scaffold(
      appBar: AppBar(title: const Text('Engellenen oyuncular')),
      body: SafeArea(
        child: people.isEmpty
            ? const EmptyView(
                'Engellediğin kimse yok',
                detail: 'Bir oyuncuyu engellemek için oyuncu kartındaki menüyü kullan.',
                icon: LucideIcons.ban,
              )
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    'Bu oyuncuların adı ve fotoğrafı sana gizlenir. Kadro ve istatistikler değişmez.',
                    style: TextStyle(color: context.c.secondary),
                  ),
                  const SizedBox(height: 12),
                  for (final person in people)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(person['blocked_name']),
                      trailing: TextButton(
                        onPressed: _removing == null
                            ? () => _unblock(person)
                            : null,
                        child: const Text('Engeli kaldır'),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
