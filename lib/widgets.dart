import 'dart:async';

import 'package:flutter/services.dart' show HapticFeedback;

import 'core.dart';

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final inner = Padding(padding: padding, child: child);
    return Material(
      color: context.c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: context.c.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap == null ? inner : InkWell(onTap: onTap, child: inner),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
      ),
      ?trailing,
    ],
  );
}

class PageHead extends StatelessWidget {
  const PageHead(this.title, {super.key, this.trailing, this.subtitle});
  final String title;
  final String? subtitle;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 30,
                  height: 1.15,
                  letterSpacing: -.5,
                ),
              ),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    subtitle!,
                    style: TextStyle(fontSize: 15, color: context.c.secondary),
                  ),
                ),
            ],
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class PersonAvatar extends StatelessWidget {
  const PersonAvatar(
    this.name, {
    super.key,
    this.url,
    this.size = 40,
    this.fallbackColor,
  });
  final String name;
  final String? url;
  final double size;
  final Color? fallbackColor;
  @override
  Widget build(BuildContext context) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final initials = words.isEmpty
        ? '?'
        : (words.first.characters.first +
                  (words.length > 1 ? words.last.characters.first : ''))
              .replaceAll('i', 'İ')
              .toUpperCase();
    final placeholder = ColoredBox(
      color: fallbackColor ?? context.c.pressed,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            initials,
            style: TextStyle(
              fontSize: size * .37,
              fontWeight: FontWeight.w600,
              color: fallbackColor == null
                  ? context.c.ink
                  : kitInk(fallbackColor!),
            ),
          ),
        ),
      ),
    );
    return ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: url?.startsWith('https://') == true
            ? Image.network(
                url!,
                fit: BoxFit.cover,
                cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                    .round(),
                errorBuilder: (_, _, _) => placeholder,
              )
            : placeholder,
      ),
    );
  }
}

class EmptyView extends StatelessWidget {
  const EmptyView(
    this.title, {
    super.key,
    this.detail,
    this.action,
    this.icon,
    this.art,
  });
  final String title;
  final String? detail;
  final Widget? action;
  final IconData? icon;

  /// Illustration shown above the title. Replaces [icon] when both are set.
  final EmptyArt? art;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (art != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: EmptyIllustration(art!),
            )
          else if (icon != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Icon(icon, size: 30, color: context.c.secondary),
            ),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
          ),
          if (detail != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                detail!,
                textAlign: TextAlign.center,
                style: TextStyle(color: context.c.secondary),
              ),
            ),
          if (action != null)
            Padding(padding: const EdgeInsets.only(top: 18), child: action),
        ],
      ),
    ),
  );
}

class LoadError extends StatelessWidget {
  const LoadError(this.retry, {super.key});
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => EmptyView(
    'Bilgiler yüklenemedi',
    detail: 'Bağlantını kontrol edip tekrar dene.',
    action: OutlinedButton(onPressed: retry, child: const Text('Tekrar dene')),
  );
}

/// Reusable tactile press-scale primitive (`0.97`, `120ms`, ease-out).
class PressableScale extends StatefulWidget {
  const PressableScale({
    super.key,
    required this.child,
    this.enabled = true,
    this.scale = 0.97,
    this.haptic = false,
    this.onTap,
  });
  final Widget child;
  final bool enabled;
  final double scale;
  final bool haptic;
  final VoidCallback? onTap;

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final scaled = AnimatedScale(
      scale: _pressed && widget.enabled && !reduce ? widget.scale : 1,
      duration: const Duration(milliseconds: 120),
      curve: const Cubic(0.23, 1, 0.32, 1),
      child: widget.child,
    );
    if (widget.onTap != null) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.enabled ? (_) => _setPressed(true) : null,
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        onTap: widget.enabled
            ? () {
                if (widget.haptic) unawaited(HapticFeedback.lightImpact());
                widget.onTap!();
              }
            : null,
        child: scaled,
      );
    }
    return Listener(
      onPointerDown: (_) {
        if (!widget.enabled) return;
        _setPressed(true);
        if (widget.haptic) unawaited(HapticFeedback.lightImpact());
      },
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: scaled,
    );
  }
}

class _SkeletonPulse extends StatefulWidget {
  const _SkeletonPulse({required this.child});
  final Widget child;

  @override
  State<_SkeletonPulse> createState() => _SkeletonPulseState();
}

class _SkeletonPulseState extends State<_SkeletonPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  late final Animation<double> _opacity = Tween<double>(
    begin: 0.45,
    end: 0.85,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return Opacity(opacity: 0.7, child: widget.child);
    }
    return FadeTransition(opacity: _opacity, child: widget.child);
  }
}

class _SkeletonBar extends StatelessWidget {
  const _SkeletonBar({
    this.width,
    required this.height,
    this.radius = 8,
    this.circle = false,
  });
  final double? width;
  final double height;
  final double radius;
  final bool circle;

  @override
  Widget build(BuildContext context) => Container(
    width: circle ? height : width,
    height: height,
    decoration: BoxDecoration(
      color: context.c.field,
      shape: circle ? BoxShape.circle : BoxShape.rectangle,
      borderRadius: circle ? null : BorderRadius.circular(radius),
    ),
  );
}

enum LoadingKind { general, matches, roster, pitch, stats }

class LoadingView extends StatelessWidget {
  const LoadingView({super.key, this.kind = LoadingKind.general});
  final LoadingKind kind;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Yükleniyor',
    child: switch (kind) {
      LoadingKind.matches => const SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SkeletonPulse(child: _SkeletonBar(width: 140, height: 28)),
            SizedBox(height: 16),
            MatchCardSkeleton(),
            SizedBox(height: 14),
            MatchCardSkeleton(),
          ],
        ),
      ),
      LoadingKind.roster => const RosterListSkeleton(),
      LoadingKind.pitch => const PitchSkeleton(),
      LoadingKind.stats => const StatsSkeleton(),
      LoadingKind.general => _SkeletonPulse(
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: _SkeletonBar(width: 148, height: 28, radius: 6),
              ),
              for (int i = 0; i < 5; i++)
                Container(
                  height: i == 0 ? 150 : 58,
                  margin: const EdgeInsets.only(top: 12),
                  decoration: BoxDecoration(
                    color: context.c.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: context.c.line),
                  ),
                ),
            ],
          ),
        ),
      ),
    },
  );
}

class MatchCardSkeleton extends StatelessWidget {
  const MatchCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) => _SkeletonPulse(
    child: Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Expanded(child: _SkeletonBar(height: 22)),
              SizedBox(width: 12),
              _SkeletonBar(width: 78, height: 24, radius: 999),
            ],
          ),
          const SizedBox(height: 10),
          const _SkeletonBar(width: 210, height: 15),
          const SizedBox(height: 16),
          const _SkeletonBar(height: 8, radius: 999),
          const SizedBox(height: 14),
          Row(
            children: [
              for (int i = 0; i < 6; i++)
                const Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: _SkeletonBar(height: 30, circle: true),
                ),
            ],
          ),
          const SizedBox(height: 16),
          const _SkeletonBar(height: 48, radius: 10),
        ],
      ),
    ),
  );
}

class RosterListSkeleton extends StatelessWidget {
  const RosterListSkeleton({super.key, this.count = 6});
  final int count;

  @override
  Widget build(BuildContext context) => _SkeletonPulse(
    child: SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SkeletonBar(width: 130, height: 28, radius: 6),
          const SizedBox(height: 14),
          const Row(
            children: [
              _SkeletonBar(width: 68, height: 34, radius: 999),
              SizedBox(width: 8),
              _SkeletonBar(width: 68, height: 34, radius: 999),
              SizedBox(width: 8),
              _SkeletonBar(width: 82, height: 34, radius: 999),
            ],
          ),
          const SizedBox(height: 16),
          for (int i = 0; i < count; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Panel(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    const _SkeletonBar(height: 40, circle: true),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _SkeletonBar(width: 140, height: 16),
                          SizedBox(height: 6),
                          _SkeletonBar(width: 86, height: 12),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    for (int j = 0; j < 3; j++)
                      const Padding(
                        padding: EdgeInsets.only(right: 4),
                        child: _SkeletonBar(width: 22, height: 22, radius: 5),
                      ),
                    const SizedBox(width: 6),
                    const _SkeletonBar(width: 34, height: 24, radius: 6),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class PitchSkeleton extends StatelessWidget {
  const PitchSkeleton({super.key});

  @override
  Widget build(BuildContext context) => _SkeletonPulse(
    child: SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Expanded(child: _SkeletonBar(height: 44, radius: 10)),
              SizedBox(width: 10),
              Expanded(child: _SkeletonBar(height: 44, radius: 10)),
            ],
          ),
          const SizedBox(height: 14),
          AspectRatio(
            aspectRatio: 0.78,
            child: Panel(
              padding: EdgeInsets.zero,
              child: Center(
                child: Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: context.c.strong, width: 1.5),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          const Row(
            children: [
              Expanded(child: _SkeletonBar(height: 96, radius: 14)),
              SizedBox(width: 12),
              Expanded(child: _SkeletonBar(height: 96, radius: 14)),
            ],
          ),
        ],
      ),
    ),
  );
}

class StatsSkeleton extends StatelessWidget {
  const StatsSkeleton({super.key, this.count = 6});
  final int count;

  @override
  Widget build(BuildContext context) => _SkeletonPulse(
    child: SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Expanded(child: _SkeletonBar(height: 42, radius: 10)),
              SizedBox(width: 10),
              _SkeletonBar(width: 112, height: 42, radius: 10),
            ],
          ),
          const SizedBox(height: 14),
          const Row(
            children: [
              Expanded(child: _SkeletonBar(height: 74, radius: 14)),
              SizedBox(width: 10),
              Expanded(child: _SkeletonBar(height: 74, radius: 14)),
              SizedBox(width: 10),
              Expanded(child: _SkeletonBar(height: 74, radius: 14)),
            ],
          ),
          const SizedBox(height: 16),
          for (int i = 0; i < count; i++)
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Panel(
                padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    _SkeletonBar(width: 24, height: 20, radius: 5),
                    SizedBox(width: 12),
                    _SkeletonBar(height: 36, circle: true),
                    SizedBox(width: 12),
                    Expanded(child: _SkeletonBar(height: 16)),
                    SizedBox(width: 14),
                    _SkeletonBar(width: 44, height: 22, radius: 6),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class ActionButton extends StatefulWidget {
  const ActionButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.icon,
    this.secondary = false,
    this.danger = false,
    this.loading = false,
  });
  final String label;
  final Future<void> Function()? onPressed;
  final IconData? icon;
  final bool secondary, danger, loading;
  @override
  State<ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<ActionButton> {
  bool busy = false;
  Future<void> run() async {
    if (busy || widget.loading || widget.onPressed == null) return;
    if (!widget.secondary) unawaited(HapticFeedback.lightImpact());
    setState(() => busy = true);
    try {
      await widget.onPressed!();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final isBusy = busy || widget.loading;
    final active = widget.onPressed != null && !isBusy;
    final primaryBg = widget.danger ? c.danger : c.accent;
    final primaryFg = widget.danger
        ? (c.dark ? c.ground : Colors.white)
        : c.onAccent;
    final secondaryFg = widget.danger ? c.danger : c.ink;
    final spinnerColor = widget.secondary ? secondaryFg : primaryFg;

    final child = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (isBusy || widget.icon != null) ...[
          isBusy
              ? SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(
                    color: spinnerColor,
                    strokeWidth: 2,
                  ),
                )
              : Icon(widget.icon, size: 19),
          const SizedBox(width: 8),
        ],
        Flexible(child: Text(widget.label, textAlign: TextAlign.center)),
      ],
    );

    return PressableScale(
      enabled: active,
      child: SizedBox(
        width: double.infinity,
        child: widget.secondary
            ? OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: secondaryFg,
                  disabledForegroundColor: isBusy ? secondaryFg : c.muted,
                  side: BorderSide(
                    color: widget.danger && (active || isBusy)
                        ? c.danger.withValues(alpha: 0.6)
                        : c.strong,
                  ),
                ),
                onPressed: active ? run : null,
                child: child,
              )
            : FilledButton(
                style: widget.danger || isBusy
                    ? FilledButton.styleFrom(
                        backgroundColor: primaryBg,
                        foregroundColor: primaryFg,
                        disabledBackgroundColor: isBusy ? primaryBg : c.field,
                        disabledForegroundColor: isBusy ? primaryFg : c.muted,
                      )
                    : null,
                onPressed: active ? run : null,
                child: child,
              ),
      ),
    );
  }
}

/// Keep all ranking choices visible, including on narrow screens.
class RankingOptions<T extends Object> extends StatelessWidget {
  const RankingOptions({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final Map<T, String> options;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final option in options.entries)
          ChoiceChip(
            label: Text(option.value),
            labelStyle: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: c.ink,
            ),
            selected: selected == option.key,
            selectedColor: c.tint(c.accent),
            checkmarkColor: c.accent,
            materialTapTargetSize: MaterialTapTargetSize.padded,
            onSelected: (_) => onSelected(option.key),
          ),
      ],
    );
  }
}

/// Tactile 1–10 point selector in a one-handed 5×2 grid with WCAG 1.4.1 non-color active state.
class TenPointPicker extends StatelessWidget {
  const TenPointPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.label,
    this.enabled = true,
    this.large = false,
  });

  final int? value;
  final ValueChanged<int> onChanged;
  final String? label;
  final bool enabled;

  /// Taller cells with bigger numerals for the one required rating.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final gapSize = large ? 8.0 : 6.0;
    Widget row(int start) => Row(
      children: [
        for (int n = start; n < start + 5; n++) ...[
          if (n > start) SizedBox(width: gapSize),
          Expanded(
            child: _TenPointCell(
              large: large,
              number: n,
              selected: value == n,
              enabled: enabled,
              label: label,
              onTap: () {
                unawaited(HapticFeedback.selectionClick());
                onChanged(n);
              },
            ),
          ),
        ],
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label!,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: c.ink,
                    ),
                  ),
                ),
                Text(
                  value != null ? '$value / 10' : '–',
                  style: board(
                    21,
                    color: value != null ? c.accent : c.secondary,
                  ),
                ),
              ],
            ),
          ),
        row(1),
        SizedBox(height: gapSize),
        row(6),
      ],
    );
  }
}

class _TenPointCell extends StatelessWidget {
  const _TenPointCell({
    required this.number,
    required this.selected,
    required this.enabled,
    required this.onTap,
    this.label,
    this.large = false,
  });

  final bool large;
  final int number;
  final bool selected;
  final bool enabled;
  final String? label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final semanticLabel = label != null
        ? '$label: $number / 10'
        : '$number / 10';
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: semanticLabel,
      child: PressableScale(
        enabled: enabled,
        scale: 0.95,
        child: Material(
          color: selected ? c.accent : c.field,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: selected ? c.accent : c.strong,
              width: selected ? 2 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? onTap : null,
            child: SizedBox(
              height: large ? 56 : 48,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '$number',
                        style: board(
                          large ? (selected ? 28 : 26) : (selected ? 23 : 22),
                          color: selected
                              ? c.onAccent
                              : (enabled ? c.ink : c.muted),
                        ),
                      ),
                    ),
                  ),
                  if (selected)
                    Container(
                      margin: const EdgeInsets.only(top: 2),
                      width: 14,
                      height: 2.5,
                      decoration: BoxDecoration(
                        color: c.onAccent,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Horizontal 10-segment stadium meter with tabular `0,0` readout.
class TenPointBar extends StatelessWidget {
  const TenPointBar({
    super.key,
    required this.value,
    this.label,
    this.decimals = 1,
    this.height = 8,
    this.showValue = true,
    this.accentColor,
  });

  final double? value;
  final String? label;
  final int decimals;
  final double height;
  final bool showValue;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final clamped = value?.clamp(0.0, 10.0);
    final fill = accentColor ?? c.accent;
    final formatted = clamped == null
        ? '–'
        : clamped.toStringAsFixed(decimals).replaceFirst('.', ',');

    final bar = Row(
      children: [
        for (int i = 0; i < 10; i++) ...[
          if (i > 0) const SizedBox(width: 2),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: height,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: c.pressed),
                    if (clamped != null && clamped > i)
                      FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: (clamped - i).clamp(0.0, 1.0),
                        child: ColoredBox(color: fill),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );

    final semantic = label != null
        ? '$label: $formatted / 10'
        : '$formatted / 10';

    if (label != null) {
      return Semantics(
        label: semantic,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label!,
                    style: TextStyle(fontSize: 14, color: c.secondary),
                  ),
                ),
                if (showValue)
                  Text(
                    formatted,
                    style: board(18, color: clamped == null ? c.muted : c.ink),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            bar,
          ],
        ),
      );
    }

    return Semantics(
      label: semantic,
      child: Row(
        children: [
          Expanded(child: bar),
          if (showValue) ...[
            const SizedBox(width: 10),
            SizedBox(
              width: decimals >= 2 ? 42 : 34,
              child: Text(
                formatted,
                textAlign: TextAlign.right,
                style: board(17, color: clamped == null ? c.muted : c.ink),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
