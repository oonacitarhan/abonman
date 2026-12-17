part of '../admin.dart';

const _weights = {
  'rating': 'Ortalama puan (1–10)',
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
  'minigames': 'Soyunma Odası ve mini oyunlar',
  'fee_ledger': 'Saha hesabı çetelesi',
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
    'default_signup_lead_hours': (settings['default_signup_lead_hours'] ?? 0)
        .toString(),
    'default_fee_total': settings['default_fee_total']?.toString() ?? '',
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
    settings['default_gk_quota_enabled'] =
        settings['default_gk_quota_enabled'] == true;
    settings['default_gk_quota_count'] =
        ((settings['default_gk_quota_count'] as int?) ?? 2).clamp(1, 4);
    settings['auto_recurring_enabled'] =
        settings['auto_recurring_enabled'] == true;
    settings['auto_recurring_day'] =
        (settings['auto_recurring_day'] as int?) ?? settings['default_day'];
    settings['auto_recurring_time'] =
        (settings['auto_recurring_time'] as String?) ??
        settings['default_time'];
    settings['fee_iban'] = (settings['fee_iban'] as String?) ?? '';
    settings['fee_recipient'] = (settings['fee_recipient'] as String?) ?? '';
    final a = (settings['team_a_color'] as String).toUpperCase();
    final b = (settings['team_b_color'] as String).toUpperCase();
    settings['team_a_color'] = a;
    settings['team_b_color'] = a == b
        ? kitColors.keys.firstWhere((hex) => hex != a, orElse: () => '#1C2420')
        : b;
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
    if ((settings['team_a_color'] as String).toUpperCase() ==
        (settings['team_b_color'] as String).toUpperCase()) {
      throw const FormatException('İki takım aynı renkte olamaz.');
    }
    final rawFee = numbers['default_fee_total']!.trim().replaceAll(',', '.');
    if (rawFee.isEmpty) {
      settings['default_fee_total'] = null;
    } else {
      final parsedFee = num.tryParse(rawFee);
      if (parsedFee == null ||
          !parsedFee.isFinite ||
          parsedFee < 0 ||
          parsedFee > 100000) {
        throw const FormatException(
          'Varsayılan saha ücreti 0 ile 100.000 arasında olmalı.',
        );
      }
      settings['default_fee_total'] = parsedFee;
    }
    final rawIban = (settings['fee_iban'] as String?)?.trim() ?? '';
    final rawRecipient = (settings['fee_recipient'] as String?)?.trim() ?? '';
    settings['fee_iban'] = rawIban.isEmpty ? null : rawIban;
    settings['fee_recipient'] = rawRecipient.isEmpty ? null : rawRecipient;
    settings['default_signup_lead_hours'] = number(
      'default_signup_lead_hours',
      'Kayıt açılış süresi',
      0,
      336,
      whole: true,
    );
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

  Future<void> pickTime({String key = 'default_time'}) async {
    final current = (settings[key] as String).split(':').map(int.parse);
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current.first, minute: current.last),
    );
    if (!mounted || time == null) return;
    setState(
      () => settings[key] =
          '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
    );
  }

  Widget numberField(String label, String key, {String? helper}) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: TextFormField(
      initialValue: numbers[key]!.replaceAll('.', ','),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label, helperText: helper),
      onChanged: (value) => numbers[key] = value,
    ),
  );

  Widget team(String side) {
    final c = context.c;
    final key = 'team_${side}_name';
    final colorKey = 'team_${side}_color';
    final otherKey = side == 'a' ? 'team_b_color' : 'team_a_color';
    final color = (settings[colorKey] as String).toUpperCase();
    final otherColor = (settings[otherKey] as String).toUpperCase();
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
            for (final hex in {...kitColors.keys, color})
              Builder(
                builder: (context) {
                  final bg = parseKitColor(hex);
                  final isSelected = color == hex;
                  final isOther = !isSelected && hex == otherColor;
                  final ring = needsKitRing(bg, c.dark);
                  return Semantics(
                    selected: isSelected,
                    enabled: !isOther,
                    child: IconButton(
                      tooltip: isOther
                          ? '${kitColors[hex] ?? 'Renk'} (diğer takımın rengi)'
                          : kitColors[hex] ?? 'Mevcut renk',
                      onPressed: isOther
                          ? null
                          : () => setState(() => settings[colorKey] = hex),
                      icon: Opacity(
                        opacity: isOther ? 0.3 : 1,
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: bg,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: isSelected
                                  ? c.accent
                                  : ring
                                  ? c.secondary
                                  : c.strong,
                              width: isSelected || ring ? 1.5 : 1,
                            ),
                          ),
                          child: isSelected
                              ? Icon(
                                  LucideIcons.check,
                                  size: 17,
                                  color: kitInk(bg),
                                )
                              : isOther
                              ? Icon(
                                  LucideIcons.ban,
                                  size: 14,
                                  color: kitInk(bg),
                                )
                              : null,
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final int n = settings['players_per_side'];
    final bool gkEnabled = settings['default_gk_quota_enabled'] == true;
    final int gkCount = (settings['default_gk_quota_count'] as int? ?? 2).clamp(
      1,
      4,
    );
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
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Varsayılan kaleci kontenjanı'),
            subtitle: const Text('Yeni maçlarda kaleciler için ayrı yer ayır.'),
            value: gkEnabled,
            onChanged: (v) =>
                setState(() => settings['default_gk_quota_enabled'] = v),
          ),
          if (gkEnabled)
            Row(
              children: [
                const Expanded(child: Text('Toplam kaleci')),
                IconButton(
                  tooltip: 'Kaleci sayısını azalt',
                  onPressed: gkCount <= 1
                      ? null
                      : () => setState(
                          () =>
                              settings['default_gk_quota_count'] = gkCount - 1,
                        ),
                  icon: const Icon(LucideIcons.minus, size: 18),
                ),
                Text('$gkCount', style: board(24)),
                IconButton(
                  tooltip: 'Kaleci sayısını artır',
                  onPressed: gkCount >= 4
                      ? null
                      : () => setState(
                          () =>
                              settings['default_gk_quota_count'] = gkCount + 1,
                        ),
                  icon: const Icon(LucideIcons.plus, size: 18),
                ),
              ],
            ),
          numberField(
            'Kayıt açılışı (maçtan saat önce)',
            'default_signup_lead_hours',
            helper: '0 yazarsan kayıt hemen başlar. Örn. 48 saat.',
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Sabit haftalık abonman'),
            subtitle: const Text(
              'Haftalık sabit gün ve saat düzenini hazır tut.',
            ),
            value: settings['auto_recurring_enabled'] == true,
            onChanged: (v) =>
                setState(() => settings['auto_recurring_enabled'] = v),
          ),
          if (settings['auto_recurring_enabled'] == true) ...[
            DropdownButtonFormField<int>(
              decoration: const InputDecoration(labelText: 'Abonman günü'),
              initialValue: settings['auto_recurring_day'],
              items: [
                for (final i in [1, 2, 3, 4, 5, 6, 0])
                  DropdownMenuItem(value: i, child: Text(_days[i])),
              ],
              onChanged: (value) => settings['auto_recurring_day'] = value,
            ),
            _gap,
            OutlinedButton.icon(
              onPressed: () => pickTime(key: 'auto_recurring_time'),
              icon: const Icon(LucideIcons.clock, size: 18),
              label: Text("Abonman saati · ${settings['auto_recurring_time']}"),
            ),
          ],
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
                'Oyuncu puanları 1–10 ölçeğindedir. Her ölçüt için 0 ile 10 arasında bir ağırlık katsayısı gir. Katkısını kaldırmak için 0 yaz.',
                style: TextStyle(color: context.c.secondary),
              ),
              for (final entry in _weights.entries)
                numberField(entry.value, entry.key),
              _gap,
            ],
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Özellikler'),
            children: [
              for (final entry in _features.entries)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(entry.value),
                  value: toggles[entry.key] == true,
                  onChanged: (value) =>
                      setState(() => toggles[entry.key] = value),
                ),
              if (toggles['fee_ledger'] == true) ...[
                const Divider(height: 20),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Saha hesabı ayarları',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
                numberField(
                  'Varsayılan saha ücreti (₺)',
                  'default_fee_total',
                  helper: 'Maç açıldığında saha hesabı için önerilir.',
                ),
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: (settings['fee_recipient'] as String?) ?? '',
                  maxLength: 60,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Alıcı adı (isteğe bağlı)',
                    counterText: '',
                  ),
                  onChanged: (v) => settings['fee_recipient'] = v,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: (settings['fee_iban'] as String?) ?? '',
                  maxLength: 34,
                  textCapitalization: TextCapitalization.characters,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'IBAN (isteğe bağlı)',
                    hintText: 'TR00 0000 0000 0000 0000 0000 00',
                    counterText: '',
                  ),
                  onChanged: (v) => settings['fee_iban'] = v,
                ),
                _gap,
              ],
            ],
          ),
          _section,
          ActionButton('Ayarları kaydet', onPressed: save),
        ],
      ),
    );
  }
}
