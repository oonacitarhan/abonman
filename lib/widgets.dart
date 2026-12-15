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
  const PersonAvatar(this.name, {super.key, this.url, this.size = 40});
  final String name;
  final String? url;
  final double size;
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
      color: context.c.pressed,
      child: Center(
        child: Text(
          initials,
          style: TextStyle(
            fontSize: size * .37,
            fontWeight: FontWeight.w600,
            color: context.c.ink,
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
  const EmptyView(this.title, {super.key, this.detail, this.action, this.icon});
  final String title;
  final String? detail;
  final Widget? action;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null)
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

class LoadingView extends StatelessWidget {
  const LoadingView({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Yükleniyor',
    child: SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 28,
            width: 148,
            margin: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: context.c.field,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
          for (int i = 0; i < 5; i++)
            Container(
              height: i == 0 ? 150 : 58,
              margin: const EdgeInsets.only(top: 12),
              decoration: BoxDecoration(
                color: context.c.surface,
                borderRadius: BorderRadius.circular(14),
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
  });
  final String label;
  final Future<void> Function()? onPressed;
  final IconData? icon;
  final bool secondary, danger;
  @override
  State<ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<ActionButton> {
  bool busy = false, pressed = false;
  Future<void> run() async {
    if (busy || widget.onPressed == null) return;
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
    final active = widget.onPressed != null && !busy;
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (busy || widget.icon != null) ...[
          busy
              ? SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(
                    color: c.secondary,
                    strokeWidth: 2,
                  ),
                )
              : Icon(widget.icon, size: 19),
          const SizedBox(width: 8),
        ],
        Flexible(child: Text(widget.label, textAlign: TextAlign.center)),
      ],
    );
    return Listener(
      onPointerDown: (_) {
        if (active) setState(() => pressed = true);
      },
      onPointerUp: (_) => setState(() => pressed = false),
      onPointerCancel: (_) => setState(() => pressed = false),
      child: AnimatedScale(
        scale: pressed && !MediaQuery.disableAnimationsOf(context) ? .97 : 1,
        duration: const Duration(milliseconds: 120),
        curve: const Cubic(.23, 1, .32, 1),
        child: SizedBox(
          width: double.infinity,
          child: widget.secondary
              ? OutlinedButton(
                  style: widget.danger
                      ? OutlinedButton.styleFrom(foregroundColor: c.danger)
                      : null,
                  onPressed: active ? run : null,
                  child: child,
                )
              : FilledButton(
                  style: widget.danger
                      ? FilledButton.styleFrom(
                          backgroundColor: c.danger,
                          foregroundColor: c.dark ? c.ground : Colors.white,
                        )
                      : null,
                  onPressed: active ? run : null,
                  child: child,
                ),
        ),
      ),
    );
  }
}
