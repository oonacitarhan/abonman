part of '../admin.dart';

class _Catalog extends StatelessWidget {
  const _Catalog(this.club, this.rows, this.refresh, {required this.season});
  final Club club;
  final List<Json> rows;
  final _Refresh refresh;
  final bool season;

  String get table => season ? 'seasons' : 'venues';
  String get label => season ? 'Sezon' : 'Saha';
  bool selected(Json row) => season
      ? row['is_active'] == true
      : club.settings['default_venue_id'] == row['id'];

  Future<void> save(BuildContext context, [Json? item]) async {
    final done = await sheet<bool>(
      context,
      _CatalogEditor(
        season: season,
        item: item,
        firstSeason: season && rows.isEmpty,
      ),
    );
    if (done != true || !context.mounted) return;
    toast(context, '$label kaydedildi.');
    await refresh();
  }

  Future<void> act(BuildContext context, Json row, String action) async {
    if (action == 'edit') return save(context, row);
    final isDelete = action == 'delete';
    final enabled = selected(row);
    if (isDelete &&
        !await confirm(
          context,
          '$label silinsin mi?',
          season
              ? "${row['name']} silinecek. Maçlar korunacak ve tarihlerine uyan başka bir sezon varsa oraya taşınacak."
              : "${row['name']} silinecek. İlişkili maçlar korunacak, ancak saha bilgisi kaldırılacak.",
          label: 'Sil',
          danger: true,
        )) {
      return;
    }
    if (!context.mounted) return;
    await _modify(context, refresh, () async {
      if (!season && (!isDelete || enabled)) {
        await _saveGroup(club, {
          'settings': {
            ...club.settings,
            'default_venue_id': enabled ? null : row['id'],
          },
        });
      }
      if (isDelete) {
        await _delete(table, row['id'], club);
      } else if (season) {
        await db
            .from('seasons')
            .update({'is_active': !enabled})
            .eq('group_id', club.id)
            .eq('id', row['id'])
            .select('id')
            .single();
      }
    }, isDelete ? '$label silindi.' : '$label güncellendi.');
  }

  String displayDate(String value) =>
      DateFormat('d MMM y', 'tr_TR').format(DateTime.parse(value));

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: _inset,
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        ActionButton(
          '$label ekle',
          icon: LucideIcons.plus,
          onPressed: () async {
            save(context);
          },
        ),
        _gap,
        if (rows.isEmpty)
          EmptyView(
            'Henüz ${label.toLowerCase()} yok.',
            detail: season
                ? 'İstediğin tarih aralığını seç. Bu aralıkta oynanan maçlar sezona otomatik eklenir.'
                : 'Sık oynadığın sahayı adresiyle birlikte kaydet.',
          ),
        for (final row in rows)
          ListTile(
            onTap: () => save(context, row),
            contentPadding: EdgeInsets.zero,
            title: Text(row['name']),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (selected(row))
                  Text(
                    season ? 'Aktif sezon' : 'Varsayılan saha',
                    style: TextStyle(
                      color: context.c.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                if (season)
                  Text(
                    [
                      displayDate(row['start_date']),
                      if (row['end_date'] != null)
                        displayDate(row['end_date'])
                      else
                        'Bitiş belirlenmedi',
                    ].join(' – '),
                  )
                else ...[
                  if (row['notes'] != null) Text(row['notes']),
                  if (row['maps_url'] != null)
                    Text(
                      row['maps_url'],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ],
            ),
            trailing: PopupMenuButton<String>(
              icon: const Icon(LucideIcons.ellipsisVertical),
              tooltip: '$label işlemleri',
              onSelected: (action) => act(context, row, action),
              itemBuilder: (ctx) => [
                const PopupMenuItem(value: 'edit', child: Text('Düzenle')),
                PopupMenuItem(
                  value: 'toggle',
                  child: Text(
                    season
                        ? (selected(row)
                              ? 'Aktif sezonu kaldır'
                              : 'Aktif sezon yap')
                        : (selected(row)
                              ? 'Varsayılanı kaldır'
                              : 'Varsayılan saha yap'),
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Text('Sil', style: TextStyle(color: ctx.c.danger)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _CatalogEditor extends StatefulWidget {
  const _CatalogEditor({
    required this.item,
    required this.season,
    required this.firstSeason,
  });
  final bool firstSeason;
  final Json? item;
  final bool season;
  @override
  State<_CatalogEditor> createState() => _CatalogEditorState();
}

class _CatalogEditorState extends State<_CatalogEditor> {
  late String name = widget.item?['name'] ?? '',
      notes = widget.item?['notes'] ?? '',
      url = widget.item?['maps_url'] ?? '';
  late final TextEditingController _latCtrl = TextEditingController(
    text: widget.item?['latitude']?.toString() ?? '',
  );
  late final TextEditingController _lngCtrl = TextEditingController(
    text: widget.item?['longitude']?.toString() ?? '',
  );
  late bool active = widget.item?['is_active'] ?? widget.firstSeason;
  late DateTime start = DateUtils.dateOnly(
    DateTime.tryParse(widget.item?['start_date'] ?? '') ??
        turkeyTime(DateTime.now()),
  );
  late DateTime? end = DateTime.tryParse(widget.item?['end_date'] ?? '');

  @override
  void dispose() {
    _latCtrl.dispose();
    _lngCtrl.dispose();
    super.dispose();
  }

  /// Extracts `(lat, lng)` from pasted Google Maps URLs (`@lat,lng`, `!3dLAT!4dLNG`, `q=lat,lng`, `ll=lat,lng`).
  (double, double)? _extractCoords(String rawUrl) {
    final patterns = [
      RegExp(r'@(-?\d+\.\d+),(-?\d+\.\d+)'),
      RegExp(r'!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)'),
      RegExp(r'[?&](?:q|ll|query)=(-?\d+\.\d+),(-?\d+\.\d+)'),
    ];
    for (final pattern in patterns) {
      final match = pattern.firstMatch(rawUrl);
      if (match != null) {
        final lat = double.tryParse(match.group(1)!);
        final lng = double.tryParse(match.group(2)!);
        if (lat != null &&
            lng != null &&
            lat >= -90 &&
            lat <= 90 &&
            lng >= -180 &&
            lng <= 180) {
          return (lat, lng);
        }
      }
    }
    return null;
  }

  void _onUrlChanged(String value) {
    url = value;
    final extracted = _extractCoords(value);
    if (extracted != null &&
        _latCtrl.text.trim().isEmpty &&
        _lngCtrl.text.trim().isEmpty) {
      _latCtrl.text = extracted.$1.toStringAsFixed(6);
      _lngCtrl.text = extracted.$2.toStringAsFixed(6);
    }
  }

  Widget dateButton(bool first) {
    final date = first ? start : end;
    final text = first ? 'Başlangıç' : 'Bitiş';
    return OutlinedButton.icon(
      icon: const Icon(LucideIcons.calendarDays, size: 18),
      label: Text(
        date == null
            ? 'Bitiş tarihi ekle'
            : '$text · ${DateFormat('d MMMM y', 'tr_TR').format(date)}',
      ),
      onPressed: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: date ?? start,
          firstDate: DateTime(1900),
          lastDate: DateTime(2200),
        );
        if (!mounted || picked == null) return;
        setState(() {
          if (first) {
            start = picked;
          } else {
            end = picked;
          }
        });
      },
    );
  }

  Future<void> save() async {
    final season = widget.season;
    final group = context.clubRead.id;
    final table = season ? 'seasons' : 'venues';
    final id = widget.item?['id'];
    if (name.trim().length < 2) {
      throw const FormatException('Ad en az iki karakter olmalı.');
    }
    if (season && end != null && end!.isBefore(start)) {
      throw const FormatException('Bitiş tarihi başlangıçtan önce olamaz.');
    }
    final uri = Uri.tryParse(url.trim());
    if (!season &&
        url.trim().isNotEmpty &&
        (uri == null ||
            !['https', 'http'].contains(uri.scheme) ||
            uri.host.isEmpty)) {
      throw const FormatException('Geçerli bir harita bağlantısı gir.');
    }
    double? lat, lng;
    if (!season) {
      final rawLat = _latCtrl.text.trim().replaceAll(',', '.');
      final rawLng = _lngCtrl.text.trim().replaceAll(',', '.');
      if (rawLat.isNotEmpty || rawLng.isNotEmpty) {
        lat = double.tryParse(rawLat);
        lng = double.tryParse(rawLng);
        if (lat == null ||
            lng == null ||
            lat < -90 ||
            lat > 90 ||
            lng < -180 ||
            lng > 180) {
          throw const FormatException(
            'Geçerli bir enlem (-90..90) ve boylam (-180..180) gir.',
          );
        }
      }
    }
    final data = <String, dynamic>{
      'name': name.trim(),
      if (season) ...{
        'start_date': DateFormat('yyyy-MM-dd').format(start),
        'end_date': end == null ? null : DateFormat('yyyy-MM-dd').format(end!),
        'is_active': active,
      } else ...{
        'maps_url': url.trim().isEmpty ? null : url.trim(),
        'notes': notes.trim().isEmpty ? null : notes.trim(),
        'latitude': lat,
        'longitude': lng,
      },
    };
    if (id == null) {
      await db.from(table).insert({...data, 'group_id': group});
    } else {
      await db
          .from(table)
          .update(data)
          .eq('group_id', group)
          .eq('id', id)
          .select('id')
          .single();
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.season ? 'Sezon' : 'Saha';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SectionTitle('$label ${widget.item == null ? 'ekle' : 'düzenle'}'),
        _gap,
        TextFormField(
          initialValue: name,
          onChanged: (s) => name = s,
          maxLength: widget.season ? 60 : 80,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(labelText: '$label adı', counterText: ''),
        ),
        _gap,
        if (widget.season) ...[
          Text(
            'Başlangıç ve bitiş günleri dahildir. Tarihleri değiştirirsen geçmiş maçlar da yeni aralığa göre güncellenir.',
            style: TextStyle(color: context.c.secondary, fontSize: 14),
          ),
          _gap,
          dateButton(true),
          _gap,
          dateButton(false),
          if (end != null)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: context.c.danger),
              onPressed: () => setState(() => end = null),
              child: const Text('Bitiş tarihini kaldır'),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Aktif sezon'),
            subtitle: const Text(
              'İstatistiklerde ilk bu sezon açılır. Tarihler çakışırsa maçlar aktif sezona, yoksa en son başlayan sezona eklenir.',
            ),
            value: active,
            onChanged: (value) => setState(() => active = value),
          ),
        ] else ...[
          TextFormField(
            initialValue: url,
            onChanged: _onUrlChanged,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Harita bağlantısı',
              hintText: 'https://',
            ),
          ),
          _gap,
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _latCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    signed: true,
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Enlem (isteğe bağlı)',
                    hintText: '40.98',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _lngCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    signed: true,
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Boylam (isteğe bağlı)',
                    hintText: '29.06',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Hava durumu tahmini için Google Haritalar bağlantısından otomatik alınır.',
            style: TextStyle(color: context.c.secondary, fontSize: 12),
          ),
          _gap,
          TextFormField(
            initialValue: notes,
            onChanged: (s) => notes = s,
            minLines: 2,
            maxLines: 4,
            maxLength: 240,
            decoration: const InputDecoration(labelText: 'Adres veya not'),
          ),
        ],
        _gap,
        ActionButton('Kaydet', onPressed: save),
      ],
    );
  }
}
