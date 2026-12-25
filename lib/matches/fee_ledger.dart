import 'package:abonman/core.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:intl/intl.dart' show NumberFormat;

import 'fixture.dart';
import 'live.dart';

final _tlFormat = NumberFormat('#,##0.##', 'tr_TR');
String _formatTl(num amount) => '${_tlFormat.format(amount)} ₺';

/// Offline pitch-fee split calculator and paid/unpaid checklist (zero payment processing).
class FeeLedgerPanel extends StatefulWidget {
  const FeeLedgerPanel({
    super.key,
    required this.fixture,
    required this.refresh,
  });

  final Fixture fixture;
  final Refresh refresh;

  @override
  State<FeeLedgerPanel> createState() => _FeeLedgerPanelState();
}

class _FeeLedgerPanelState extends State<FeeLedgerPanel> {
  bool _expanded = false;
  String? _togglingMemberId;

  bool _isKeeper(Json reg) {
    // Use the same match snapshot as the fee split, even after a profile edit.
    if (reg['was_keeper'] case final bool wasKeeper) return wasKeeper;
    if (reg['slot_type'] == 'gk') return true;
    final member = reg['group_members'] as Json?;
    final primary =
        member?['profiles']?['primary_position'] ?? member?['guest_position'];
    return primary == 'KL';
  }

  Future<void> _editFee() async {
    final club = context.clubRead;
    final existingFee = widget.fixture.row['fee_total'] as num?;
    final defaultFee = club.settings['default_fee_total'] as num?;
    String rawAmount = (existingFee ?? defaultFee)?.toString() ?? '';
    bool gkExempt = widget.fixture.row['gk_fee_exempt'] == true;

    final saved = await sheet<bool>(
      context,
      StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionTitle('Saha ücreti'),
              const SizedBox(height: 8),
              Text(
                'Bu tutar payını hesaplamak ve ödemeleri takip etmek içindir. Uygulama üzerinden ödeme alınmaz.',
                style: TextStyle(color: ctx.c.secondary, fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: rawAmount.replaceAll('.', ','),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Toplam saha ücreti (₺)',
                  hintText: 'Örn. 3500',
                ),
                onChanged: (v) => rawAmount = v,
              ),
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Kaleciler muaf'),
                subtitle: const Text(
                  'Kişi başı ücret yalnızca saha oyuncuları arasında bölünür.',
                ),
                value: gkExempt,
                onChanged: (v) => setSheetState(() => gkExempt = v),
              ),
              const SizedBox(height: 12),
              ActionButton(
                'Kaydet',
                onPressed: () async {
                  final cleaned = rawAmount.trim().replaceAll(',', '.');
                  final num? parsed = cleaned.isEmpty
                      ? null
                      : num.tryParse(cleaned);
                  if (cleaned.isNotEmpty &&
                      (parsed == null || !parsed.isFinite || parsed < 0)) {
                    throw const FormatException('Geçerli bir tutar gir.');
                  }
                  await db.rpc(
                    'rpc_set_match_fee',
                    params: {
                      'p_match_id': widget.fixture.id,
                      'p_fee_total': parsed,
                      'p_gk_fee_exempt': gkExempt,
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
    toast(context, 'Saha ücreti güncellendi.');
    await widget.refresh();
  }

  Future<void> _togglePaid(Json reg) async {
    final memberId = reg['member_id'] as String;
    if (_togglingMemberId != null) return;
    final nextPaid = reg['fee_paid'] != true;
    setState(() => _togglingMemberId = memberId);
    try {
      await db.rpc(
        'rpc_toggle_fee_paid',
        params: {
          'p_match_id': widget.fixture.id,
          'p_member_id': memberId,
          'p_paid': nextPaid,
        },
      );
      if (mounted) await widget.refresh();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _togglingMemberId = null);
    }
  }

  // Let the amount or action move below the text when it needs more room.
  Widget _line({required Widget detail, Widget? trailing}) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    runSpacing: 4,
    children: [detail, ?trailing],
  );

  Widget _myPayment(Json reg) {
    final c = context.c;
    final busy = _togglingMemberId == reg['member_id'];
    if (reg['fee_paid'] != true) {
      return ActionButton(
        'Ödedim',
        icon: LucideIcons.circleCheck,
        loading: busy,
        onPressed: () => _togglePaid(reg),
      );
    }

    final reported = reg['fee_self_reported'] == true;
    return _line(
      detail: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.circleCheck, size: 19, color: c.success),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              reported ? 'Ödediğini bildirdin.' : 'Yönetici ödemeni kaydetti.',
              style: TextStyle(color: c.success, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
      trailing: reported
          ? TextButton(
              onPressed: busy ? null : () => _togglePaid(reg),
              child: busy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Geri al'),
            )
          : null,
    );
  }

  Widget _playerRow(Json reg, {required bool exempt}) {
    final club = context.club;
    final c = context.c;
    final member = (reg['group_members'] as Json?) ?? const {};
    final name = playerName(member);
    final isMe = reg['member_id'] == club.memberId;
    final paid = reg['fee_paid'] == true;
    final editable = club.isAdmin && !exempt;
    final busy = editable && _togglingMemberId == reg['member_id'];
    final color = exempt
        ? c.info
        : paid
        ? c.success
        : c.warning;
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: c.tint(color),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!exempt) ...[
            if (busy)
              SizedBox.square(
                dimension: 13,
                child: CircularProgressIndicator(strokeWidth: 2, color: color),
              )
            else
              Icon(
                paid ? LucideIcons.circleCheck : LucideIcons.clock,
                size: 13,
                color: color,
              ),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              exempt
                  ? 'Kaleci · Muaf'
                  : paid
                  ? 'Ödedi'
                  : 'Bekliyor',
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          PersonAvatar(name, url: member['profiles']?['avatar_url'], size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: _line(
              detail: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isMe ? '$name · Sen' : name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (editable && paid && reg['fee_self_reported'] == true)
                    Text(
                      'Kendisi bildirdi',
                      style: TextStyle(color: c.secondary, fontSize: 13),
                    ),
                ],
              ),
              trailing: editable
                  ? TextButton(
                      style: TextButton.styleFrom(padding: EdgeInsets.zero),
                      onPressed: _togglingMemberId == null
                          ? () => _togglePaid(reg)
                          : null,
                      child: badge,
                    )
                  : badge,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _copyIban(String iban) async {
    try {
      await Clipboard.setData(ClipboardData(text: iban));
      if (mounted) toast(context, 'IBAN kopyalandı.');
    } catch (_) {
      if (mounted) toast(context, 'IBAN kopyalanamadı.');
    }
  }

  Future<void> _remindUnpaid({
    required List<Json> unpaid,
    required num? perPlayer,
    required String? iban,
    required String? recipient,
  }) async {
    final names = unpaid
        .map((r) => playerName((r['group_members'] as Json?) ?? const {}))
        .join(', ');
    final msg = [
      '*${widget.fixture.title}* (${widget.fixture.date}) — Saha hesabı',
      if (perPlayer != null) 'Kişi başı: ${_formatTl(perPlayer)}',
      if (recipient != null && recipient.isNotEmpty) 'Alıcı: $recipient',
      if (iban != null && iban.isNotEmpty) 'IBAN: $iban',
      '',
      'Henüz ödeme bekleyenler: $names',
    ].join('\n');
    try {
      await Clipboard.setData(ClipboardData(text: msg));
      if (mounted) toast(context, 'Hatırlatma mesajı kopyalandı.');
    } catch (_) {
      if (mounted) await shareText(context, msg);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final club = context.club;
    final m = widget.fixture;
    final num? feeTotal = m.row['fee_total'] as num?;
    final bool gkExempt = m.row['gk_fee_exempt'] == true;
    final iban = (club.settings['fee_iban'] as String?)?.trim();
    final recipient = (club.settings['fee_recipient'] as String?)?.trim();
    final paying = m.main.where((r) => !gkExempt || !_isKeeper(r)).toList();
    final mine = paying
        .where((r) => r['member_id'] == club.memberId)
        .firstOrNull;
    final unpaid = paying.where((r) => r['fee_paid'] != true).toList();
    final paidCount = paying.length - unpaid.length;
    final num? perPlayer = feeTotal != null && paying.isNotEmpty
        ? feeTotal / paying.length
        : null;

    final subtitle = switch (feeTotal) {
      null => club.isAdmin ? 'Toplam ücreti belirle' : 'Henüz ücret girilmedi',
      _ when m.main.isEmpty => 'Kadro henüz boş',
      _ when paying.isEmpty => 'Herkes muaf',
      _ => '$paidCount/${paying.length} ödedi',
    };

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
                  Icon(LucideIcons.wallet, size: 19, color: c.accent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _line(
                      detail: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Saha hesabı',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            subtitle,
                            style: TextStyle(color: c.secondary, fontSize: 13),
                          ),
                        ],
                      ),
                      trailing: perPlayer == null
                          ? null
                          : Text(
                              '${_formatTl(perPlayer)} / kişi',
                              style: board(20, color: c.ink),
                            ),
                    ),
                  ),
                  const SizedBox(width: 8),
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
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: c.field,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: _line(
                      detail: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            feeTotal != null
                                ? 'Toplam ${_formatTl(feeTotal)}'
                                : 'Ücret belirlenmedi',
                            style: board(24, color: c.ink),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              '${paying.length} kişi',
                              if (gkExempt) 'Kaleciler muaf',
                            ].join(' · '),
                            style: TextStyle(color: c.secondary, fontSize: 13),
                          ),
                        ],
                      ),
                      trailing: club.isAdmin
                          ? TextButton(
                              onPressed: _editFee,
                              child: Text(
                                feeTotal == null ? 'Ücret gir' : 'Düzenle',
                              ),
                            )
                          : null,
                    ),
                  ),
                  if (iban != null && iban.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                      decoration: BoxDecoration(
                        color: c.field,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: _line(
                        detail: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (recipient != null && recipient.isNotEmpty)
                              Text(
                                recipient,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            SelectableText(
                              iban,
                              style: TextStyle(
                                color: c.secondary,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                        trailing: TextButton.icon(
                          onPressed: () => _copyIban(iban),
                          icon: const Icon(LucideIcons.copy, size: 15),
                          label: const Text('IBAN’ı kopyala'),
                        ),
                      ),
                    ),
                  ],
                  if (!club.isAdmin && mine != null) ...[
                    const SizedBox(height: 12),
                    _myPayment(mine),
                  ],
                  if (m.main.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    for (final reg in m.main)
                      _playerRow(reg, exempt: gkExempt && _isKeeper(reg)),
                  ],
                  if (club.isAdmin && unpaid.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    ActionButton(
                      'Ödemeyenleri hatırlat (${unpaid.length})',
                      secondary: true,
                      icon: LucideIcons.copy,
                      onPressed: () => _remindUnpaid(
                        unpaid: unpaid,
                        perPlayer: perPlayer,
                        iban: iban,
                        recipient: recipient,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
