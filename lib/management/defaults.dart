part of '../admin.dart';

const _weights = {
  'rating': 'Ortalama puan',
  'goal': 'Gol',
  'assist': 'Asist',
  'win': 'Galibiyet',
  'mvp_vote_share': 'Maçın oyuncusu oy oranı',
};
const _features = {
  'voting': 'Maç sonu oylaması',
  'assists': 'Asist takibi',
  'attribute_cards': 'Oyuncu kartları',
  'reliability': 'Katılım istatistikleri',
};
const _days = [
  'Pazar',
  'Pazartesi',
  'Salı',
  'Çarşamba',
  'Perşembe',
  'Cuma',
  'Cumartesi',
];
const _colors = {
  '#F2F6F3': 'Beyaz',
  '#1C2420': 'Siyah',
  '#22C55E': 'Yeşil',
  '#F97316': 'Turuncu',
  '#EF4444': 'Kırmızı',
  '#3B82F6': 'Mavi',
  '#EAB308': 'Sarı',
  '#991B1B': 'Bordo',
};

class _Defaults extends StatefulWidget {
  const _Defaults(this.club, this.venues);
  final Club club;
  final List<Json> venues;
  @override
  State<_Defaults> createState() => _DefaultsState();
}

class _DefaultsState extends State<_Defaults> {
  late String name = widget.club.name;
  late final settings = <String, dynamic>{...widget.club.settings};
  late final toggles = <String, dynamic>{...settings['feature_toggles']};
  late final weights = <String, dynamic>{...settings['mvp_weights']};
  late final Map<String, String> numbers = {
    'late_cancel_hours': settings['late_cancel_hours'].toString(),
    'voting_reveal_hours': settings['voting_reveal_hours'].toString(),
    for (final key in _weights.keys) key: weights[key].toString(),
  };

  @override
  void initState() {
    super.initState();
    if (!widget.venues.any((v) => v['id'] == settings['default_venue_id'])) {
      settings['default_venue_id'] = null;
    }
  }

  num number(
    String key,
    String label,
    int minimum,
    int maximum, {
    bool whole = false,
  }) {
    final value = num.tryParse(numbers[key]!.trim().replaceAll(',', '.'));
    if (value == null ||
        !value.isFinite ||
        value < minimum ||
        value > maximum ||
        (whole && value != value.round())) {
      throw FormatException(
        '$label için $minimum ile $maximum arasında ${whole ? 'tam ' : ''}bir sayı gir.',
      );
    }
    return whole ? value.toInt() : value;
  }

  Future<void> save() async {
    if (name.trim().length < 2) {
      throw const FormatException('Grup adı en az iki karakter olmalı.');
    }
    for (final key in ['team_a_name', 'team_b_name']) {
      if ((settings[key] as String).trim().isEmpty) {
        throw const FormatException('Takım adları boş olamaz.');
      }
      settings[key] = settings[key].trim();
    }
    settings['late_cancel_hours'] = number(
      'late_cancel_hours',
      'Geç iptal sınırı',
      0,
      72,
    );
    settings['voting_reveal_hours'] = number(
      'voting_reveal_hours',
      'Oylama süresi',
      1,
      168,
      whole: true,
    );
    for (final entry in _weights.entries) {
      weights[entry.key] = number(entry.key, entry.value, 0, 10);
    }
    settings['mvp_weights'] = weights;
    settings['feature_toggles'] = toggles;
    await _saveGroup(widget.club, {'name': name.trim(), 'settings': settings});
    if (mounted) {
      toast(context, 'Grup ayarları kaydedildi.');
      Navigator.pop(context);
    }
  }

  Future<void> pickTime() async {
    final current = (settings['default_time'] as String)
        .split(':')
        .map(int.parse);
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current.first, minute: current.last),
    );
    if (!mounted || time == null) return;
    setState(
      () => settings['default_time'] =
          '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
    );
  }

  Widget numberField(String label, String key) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: TextFormField(
      initialValue: numbers[key]!.replaceAll('.', ','),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label),
      onChanged: (value) => numbers[key] = value,
    ),
  );

  Widget team(String side) {
    final key = 'team_${side}_name';
    final colorKey = 'team_${side}_color';
    final color = (settings[colorKey] as String).toUpperCase();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          initialValue: settings[key],
          maxLength: 24,
          decoration: InputDecoration(
            labelText: '${side.toUpperCase()} takımı',
            counterText: '',
          ),
          onChanged: (value) => settings[key] = value,
        ),
        const SizedBox(height: 6),
        Wrap(
          children: [
            for (final hex in {..._colors.keys, color})
              Semantics(
                selected: color == hex,
                child: IconButton(
                  tooltip: _colors[hex] ?? 'Mevcut renk',
                  onPressed: () => setState(() => settings[colorKey] = hex),
                  icon: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: Color(
                        int.tryParse(hex.replaceFirst('#', 'ff'), radix: 16) ??
                            0xff121916,
                      ),
                      shape: BoxShape.circle,
                      border: Border.all(color: context.c.strong),
                    ),
                    child: color == hex
                        ? Icon(
                            LucideIcons.check,
                            size: 18,
                            color:
                                ['#1C2420', '#991B1B', '#3B82F6'].contains(hex)
                                ? Colors.white
                                : Colors.black,
                          )
                        : null,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final int n = settings['players_per_side'];
    return SingleChildScrollView(
      padding: _inset,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            initialValue: name,
            maxLength: 48,
            decoration: const InputDecoration(
              labelText: 'Grup adı',
              counterText: '',
            ),
            onChanged: (value) => name = value,
          ),
          _section,
          const SectionTitle('Yeni maçlar'),
          const SizedBox(height: 6),
          Text(
            'Maç açarken bu ayarları değiştirebilirsin.',
            style: TextStyle(color: context.c.secondary),
          ),
          _gap,
          DropdownButtonFormField<String>(
            decoration: const InputDecoration(labelText: 'Varsayılan saha'),
            isExpanded: true,
            initialValue: settings['default_venue_id'] ?? '',
            items: [
              const DropdownMenuItem(value: '', child: Text('Seçilmedi')),
              for (final row in widget.venues)
                DropdownMenuItem(
                  value: row['id'] as String,
                  child: Text(row['name'], overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) =>
                settings['default_venue_id'] = value == '' ? null : value,
          ),
          _gap,
          DropdownButtonFormField<int>(
            decoration: const InputDecoration(labelText: 'Maç günü'),
            initialValue: settings['default_day'],
            items: [
              for (final i in [1, 2, 3, 4, 5, 6, 0])
                DropdownMenuItem(value: i, child: Text(_days[i])),
            ],
            onChanged: (value) => settings['default_day'] = value,
          ),
          _gap,
          OutlinedButton.icon(
            onPressed: pickTime,
            icon: const Icon(LucideIcons.clock, size: 18),
            label: Text("Başlama saati · ${settings['default_time']}"),
          ),
          _gap,
          Row(
            children: [
              const Expanded(child: Text('Maç düzeni')),
              IconButton(
                tooltip: 'Azalt',
                onPressed: n <= 3
                    ? null
                    : () =>
                          setState(() => settings['players_per_side'] = n - 1),
                icon: const Icon(LucideIcons.minus, size: 18),
              ),
              Text('${n}v$n', style: board(24)),
              IconButton(
                tooltip: 'Artır',
                onPressed: n >= 15
                    ? null
                    : () =>
                          setState(() => settings['players_per_side'] = n + 1),
                icon: const Icon(LucideIcons.plus, size: 18),
              ),
            ],
          ),
          const Divider(height: 30),
          const SectionTitle('İptal ve oylama'),
          numberField('Geç iptal sınırı (saat)', 'late_cancel_hours'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Son dakika iptalini kilitle'),
            subtitle: const Text(
              'Süre dolduğunda yalnızca yönetici kadrodan oyuncu çıkarabilir.',
            ),
            value: settings['lock_cancel_inside_threshold'],
            onChanged: (v) =>
                setState(() => settings['lock_cancel_inside_threshold'] = v),
          ),
          numberField('Oylama süresi (saat)', 'voting_reveal_hours'),
          _gap,
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Takımlar ve renkler'),
            children: [team('a'), _gap, team('b'), _gap],
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Maçın oyuncusu puanları'),
            children: [
              Text(
                'Her ölçüt için 0 ile 10 arasında bir katsayı gir. Katkısını kaldırmak için 0 yaz.',
                style: TextStyle(color: context.c.secondary),
              ),
              for (final entry in _weights.entries)
                numberField(entry.value, entry.key),
              _gap,
            ],
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Grup özellikleri'),
            children: [
              for (final entry in _features.entries)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(entry.value),
                  value: toggles[entry.key],
                  onChanged: (value) =>
                      setState(() => toggles[entry.key] = value),
                ),
            ],
          ),
          _section,
          ActionButton('Ayarları kaydet', onPressed: save),
        ],
      ),
    );
  }
}
