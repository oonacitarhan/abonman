import 'package:abonman/core.dart';

import 'fixture.dart';

/// Collapsible Yol Üstü (Carpool) panel rendered in `MatchPage → Kadro`.
class CarpoolPanel extends StatefulWidget {
  const CarpoolPanel({super.key, required this.fixture});
  final Fixture fixture;

  @override
  State<CarpoolPanel> createState() => _CarpoolPanelState();
}

class _CarpoolPanelState extends State<CarpoolPanel> {
  bool _expanded = false;
  bool _loading = true;
  bool _failed = false;
  int _request = 0;
  String? _busyId;
  List<Json> _carpools = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CarpoolPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fixture.id != widget.fixture.id) {
      _carpools = const [];
      _load();
    } else if (oldWidget.fixture != widget.fixture) {
      _load(silent: true);
    }
  }

  Future<void> _load({bool silent = false}) async {
    final request = ++_request;
    if (!silent && mounted) {
      setState(() {
        _loading = true;
        _failed = false;
      });
    }
    try {
      final groupId = context.clubRead.id;
      final rows = await db
          .from('match_carpools')
          .select(
            'id,driver_member_id,origin_area,total_seats,notes,created_at,'
            // Riders also link a carpool to group_members. Select the driver here.
            'group_members!match_carpools_driver_member_id_fkey(id,guest_name,is_guest,profiles(display_name,avatar_url)),'
            'match_carpool_riders(member_id,group_members(id,guest_name,is_guest,profiles(display_name,avatar_url)))',
          )
          .eq('match_id', widget.fixture.id)
          .eq('group_id', groupId)
          .order('created_at');
      if (!mounted || request != _request) return;
      setState(() {
        _carpools = rows.cast<Json>();
        _loading = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _toggleSeat(Json carpool) async {
    final id = carpool['id'] as String;
    if (_busyId != null) return;
    setState(() => _busyId = id);
    try {
      final Json res = await db.rpc(
        'rpc_toggle_carpool_seat',
        params: {'p_carpool_id': id},
      );
      if (!mounted) return;
      toast(
        context,
        res['joined'] == true
            ? 'Araçta yerin ayrıldı.'
            : 'Koltuktan vazgeçtin.',
      );
      await _load(silent: true);
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _deleteRide(Json carpool) async {
    final id = carpool['id'] as String;
    if (!await confirm(
      context,
      'Araç paylaşımı kaldırılsın mı?',
      'Aracında yer ayıran oyuncuların kaydı da iptal edilecek.',
      label: 'Kaldır',
      danger: true,
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _busyId = id);
    try {
      await db.rpc('rpc_delete_carpool', params: {'p_carpool_id': id});
      if (!mounted) return;
      toast(context, 'Araç paylaşımı kaldırıldı.');
      await _load(silent: true);
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _openEditor([Json? existing]) async {
    String origin = (existing?['origin_area'] as String?) ?? '';
    int seats = ((existing?['total_seats'] as int?) ?? 3).clamp(1, 4);
    String notes = (existing?['notes'] as String?) ?? '';
    final saved = await sheet<bool>(
      context,
      StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionTitle(
                existing == null
                    ? 'Araçla gidiyorum'
                    : 'Araç bilgilerini düzenle',
              ),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: origin,
                maxLength: 80,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Kalkış bölgesi / güzergah',
                  hintText: 'Örn. Kadıköy, Göztepe, E-5',
                  counterText: '',
                ),
                onChanged: (v) => origin = v,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Expanded(child: Text('Boş koltuk sayısı')),
                  IconButton(
                    tooltip: 'Azalt',
                    onPressed: seats <= 1
                        ? null
                        : () => setSheetState(() => seats--),
                    icon: const Icon(LucideIcons.minus, size: 18),
                  ),
                  Text('$seats', style: board(26)),
                  IconButton(
                    tooltip: 'Artır',
                    onPressed: seats >= 4
                        ? null
                        : () => setSheetState(() => seats++),
                    icon: const Icon(LucideIcons.plus, size: 18),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextFormField(
                initialValue: notes,
                maxLength: 200,
                minLines: 2,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Not (isteğe bağlı)',
                  hintText: 'Örn. 20:15’te metro çıkışından alırım.',
                ),
                onChanged: (v) => notes = v,
              ),
              const SizedBox(height: 14),
              ActionButton(
                existing == null ? 'Aracı paylaş' : 'Güncelle',
                icon: LucideIcons.car,
                onPressed: () async {
                  if (origin.trim().length < 2) {
                    throw const FormatException(
                      'Kalkış bölgesi en az 2 karakter olmalı.',
                    );
                  }
                  await db.rpc(
                    'rpc_upsert_carpool',
                    params: {
                      'p_match_id': widget.fixture.id,
                      'p_origin_area': origin.trim(),
                      'p_total_seats': seats,
                      'p_notes': notes.trim().isEmpty ? null : notes.trim(),
                    },
                  );
                  if (ctx.mounted) Navigator.pop(ctx, true);
                },
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || saved != true) return;
    setState(() => _expanded = true);
    toast(
      context,
      existing == null
          ? 'Araç paylaşımı açıldı.'
          : 'Araç bilgileri güncellendi.',
    );
    await _load(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final club = context.club;
    final selfReg = widget.fixture.registration(club.memberId);
    final isRegistered =
        selfReg?['status'] == 'main' || selfReg?['status'] == 'waitlist';
    final myRide = _carpools
        .where((r) => r['driver_member_id'] == club.memberId)
        .firstOrNull;
    final totalOpenSeats = _carpools.fold<int>(0, (sum, row) {
      final total = (row['total_seats'] as int?) ?? 0;
      final taken = ((row['match_carpool_riders'] as List?) ?? const []).length;
      return sum + (total - taken).clamp(0, total);
    });
    final summary = _loading
        ? 'Yükleniyor…'
        : _failed
        ? 'Araç listesi yenilenemedi'
        : _carpools.isEmpty
        ? 'Henüz araç paylaşımı yok'
        : '${_carpools.length} araç · $totalOpenSeats boş koltuk';

    return Panel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Icon(LucideIcons.car, size: 19, color: c.accent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Yol üstü',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          summary,
                          style: TextStyle(color: c.secondary, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    _expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                    size: 18,
                    color: c.muted,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) ...[
            Divider(height: 1, color: c.line),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_failed)
                    TextButton(
                      onPressed: _load,
                      child: const Text('Tekrar dene'),
                    ),
                  if (!_loading && !_failed && _carpools.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        'Maça araçla gidiyorsan boş koltuklarını paylaşabilirsin.',
                        style: TextStyle(color: c.secondary, fontSize: 14),
                      ),
                    )
                  else
                    for (final row in _carpools)
                      _CarpoolRow(
                        row: row,
                        selfMemberId: club.memberId,
                        isAdmin: club.isAdmin,
                        busy: _busyId == row['id'],
                        onToggleSeat: () => _toggleSeat(row),
                        onEdit: () => _openEditor(row),
                        onDelete: () => _deleteRide(row),
                      ),
                  if (!_loading && !_failed && (isRegistered || myRide != null))
                    ActionButton(
                      myRide == null ? 'Araçla gidiyorum' : 'Aracımı düzenle',
                      secondary: true,
                      icon: LucideIcons.car,
                      onPressed: () async {
                        _openEditor(myRide);
                      },
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CarpoolRow extends StatelessWidget {
  const _CarpoolRow({
    required this.row,
    required this.selfMemberId,
    required this.isAdmin,
    required this.busy,
    required this.onToggleSeat,
    required this.onEdit,
    required this.onDelete,
  });

  final Json row;
  final String selfMemberId;
  final bool isAdmin;
  final bool busy;
  final VoidCallback onToggleSeat;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final driver = (row['group_members'] as Json?) ?? const <String, dynamic>{};
    final driverName = playerName(driver);
    final riders = ((row['match_carpool_riders'] as List?) ?? const [])
        .cast<Json>();
    final total = (row['total_seats'] as int?) ?? 1;
    final occupied = riders.length;
    final full = occupied >= total;
    final isDriver = row['driver_member_id'] == selfMemberId;
    final isRider = riders.any((r) => r['member_id'] == selfMemberId);
    final riderNames = riders
        .map((r) => playerName((r['group_members'] as Json?) ?? const {}))
        .toList();
    final notes = (row['notes'] as String?)?.trim();

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.field,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              PersonAvatar(
                driverName,
                url: driver['profiles']?['avatar_url'],
                size: 32,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row['origin_area'] ?? '',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      isDriver ? '$driverName (Sen)' : driverName,
                      style: TextStyle(color: c.secondary, fontSize: 13),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: full ? c.pressed : c.tint(c.accent),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$occupied/$total dolu',
                  style: board(14, color: full ? c.muted : c.accent),
                ),
              ),
            ],
          ),
          if (notes != null && notes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                notes,
                style: TextStyle(color: c.secondary, fontSize: 13),
              ),
            ),
          if (riderNames.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Yolcular: ${riderNames.join(', ')}',
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
            ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (isDriver) ...[
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 40),
                    foregroundColor: c.ink,
                  ),
                  onPressed: busy ? null : onEdit,
                  child: const Text('Düzenle', style: TextStyle(fontSize: 14)),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 40),
                    foregroundColor: c.danger,
                  ),
                  onPressed: busy ? null : onDelete,
                  child: const Text('Kaldır', style: TextStyle(fontSize: 14)),
                ),
              ] else ...[
                if (isAdmin)
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 40),
                      foregroundColor: c.danger,
                    ),
                    onPressed: busy ? null : onDelete,
                    child: const Text('Kaldır', style: TextStyle(fontSize: 14)),
                  ),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 40),
                    foregroundColor: isRider
                        ? c.warning
                        : full
                        ? c.muted
                        : c.accent,
                  ),
                  onPressed: busy || (!isRider && full) ? null : onToggleSeat,
                  child: Text(
                    busy
                        ? 'İşleniyor…'
                        : isRider
                        ? 'Vazgeç'
                        : full
                        ? 'Dolu'
                        : 'Yer al',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
