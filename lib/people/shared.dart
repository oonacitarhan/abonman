import 'package:abonman/core.dart';

import 'data.dart';

typedef ContentBuilder<T> = Widget Function(
  T data,
  Future<void> Function() refresh,
);

class GroupData<T> extends StatefulWidget {
  const GroupData({
    super.key,
    required this.load,
    required this.builder,
    this.period = activePeriod,
    this.loadingKind = LoadingKind.general,
  });
  final Future<T> Function(String groupId) load;
  final ContentBuilder<T> builder;
  final String period;
  final LoadingKind loadingKind;
  @override
  State<GroupData<T>> createState() => _GroupDataState<T>();
}

class _GroupDataState<T> extends State<GroupData<T>> {
  late Future<T> result;
  String? id;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final groupId = context.club.id;
    if (groupId != id) {
      id = groupId;
      result = widget.load(groupId);
    }
  }

  @override
  void didUpdateWidget(GroupData<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.period != oldWidget.period) result = widget.load(id!);
  }

  Future<void> refresh() async {
    setState(() {
      result = widget.load(id!);
    });
    // FutureBuilder owns the error and gives the user a retry action.
    await result.then<void>((_) {}, onError: (Object _) {});
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: result,
    builder: (context, state) {
      if (state.connectionState != ConnectionState.done) {
        return LoadingView(kind: widget.loadingKind);
      }
      if (state.hasError) return LoadError(refresh);
      return RefreshIndicator(
        onRefresh: refresh,
        child: widget.builder(state.requireData, refresh),
      );
    },
  );
}

class PlayerSearch extends StatelessWidget {
  const PlayerSearch(
    this.controller,
    this.changed, {
    super.key,
    this.hint = 'İsim, kullanıcı adı veya mevki ara',
    this.autofocus = false,
  });
  final TextEditingController controller;
  final VoidCallback changed;
  final String hint;
  final bool autofocus;
  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    autofocus: autofocus,
    onChanged: (_) => changed(),
    autocorrect: false,
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      prefixIcon: const Icon(LucideIcons.search, size: 19),
      hintText: hint,
      hintMaxLines: 1,
      suffixIcon: controller.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Aramayı temizle',
              icon: const Icon(LucideIcons.x, size: 18),
              onPressed: () {
                controller.clear();
                changed();
              },
            ),
    ),
  );
}

class SortMenu extends StatelessWidget {
  const SortMenu(this.options, this.selected, this.onSelected, {super.key});
  final Map<String, String> options;
  final String selected;
  final ValueChanged<String> onSelected;
  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    initialValue: selected,
    onSelected: onSelected,
    tooltip: 'Sıralamayı değiştir',
    itemBuilder: (_) => [
      for (final entry in options.entries)
        PopupMenuItem(value: entry.key, child: Text(entry.value)),
    ],
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(LucideIcons.arrowDownWideNarrow, size: 17),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              options[selected]!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    ),
  );
}

class SeasonMenu extends StatelessWidget {
  const SeasonMenu(this.data, this.select, {super.key, this.compact = false});
  final Standings data;
  final ValueChanged<String> select;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final options = <String, String>{
      for (final s in data.seasons)
        s['id']: "${s['name']}${s['is_active'] ? ' · Aktif' : ''}",
      allTime: 'Tüm zamanlar',
    };
    return DropdownButtonFormField<String>(
      key: ValueKey(data.period),
      initialValue: data.period ?? allTime,
      icon: const Icon(LucideIcons.chevronDown, size: 18),
      decoration: InputDecoration(
        labelText: compact ? null : 'Dönem',
        isDense: compact,
        contentPadding: compact
            ? const EdgeInsets.symmetric(horizontal: 10, vertical: 10)
            : null,
        prefixIcon: Icon(LucideIcons.calendarDays, size: compact ? 17 : 19),
      ),
      isExpanded: true,
      items: [
        for (final e in options.entries)
          DropdownMenuItem(
            value: e.key,
            child: Text(e.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (id) {
        if (id != null && id != (data.period ?? allTime)) select(id);
      },
    );
  }
}

class QuickFilter extends StatelessWidget {
  const QuickFilter(this.label, this.selected, this.toggle, {super.key});
  final String label;
  final bool selected;
  final VoidCallback toggle;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return PressableScale(
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => toggle(),
        labelStyle: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: selected ? c.accent : c.secondary,
        ),
        shape: const StadiumBorder(),
        side: BorderSide(
          color: selected ? c.accent.withValues(alpha: .35) : c.line,
        ),
        selectedColor: c.tint(c.accent),
        backgroundColor: c.surface,
        materialTapTargetSize: MaterialTapTargetSize.padded,
      ),
    );
  }
}

class ChipStripFade extends StatelessWidget {
  const ChipStripFade({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => ShaderMask(
    shaderCallback: (bounds) => const LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: [Colors.white, Colors.white, Colors.transparent],
      stops: [0.0, 0.88, 1.0],
    ).createShader(bounds),
    blendMode: BlendMode.dstIn,
    child: child,
  );
}

class ResultMarks extends StatelessWidget {
  const ResultMarks(this.results, {super.key, this.cellWidth});
  final List results;
  final double? cellWidth;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final colors = {'G': c.success, 'B': c.warning, 'M': c.danger};
    const labels = {'G': 'Galibiyet', 'B': 'Beraberlik', 'M': 'Mağlubiyet'};
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final r in results)
          Container(
            width: cellWidth,
            padding: EdgeInsets.symmetric(
              horizontal: cellWidth == null ? 6 : 0,
              vertical: 3,
            ),
            decoration: BoxDecoration(
              color: (colors[r] ?? c.secondary).withValues(
                alpha: c.dark ? 0.14 : 0.08,
              ),
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              r,
              textAlign: TextAlign.center,
              semanticsLabel: labels[r],
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 12,
                color: colors[r] ?? c.secondary,
              ),
            ),
          ),
      ],
    );
  }
}

class DetailWidth extends StatelessWidget {
  const DetailWidth({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: child,
    ),
  );
}

const pagePadding = EdgeInsets.fromLTRB(16, 16, 16, 32);
const gap = SizedBox(height: 12);
const sectionGap = SizedBox(height: 24);
const listPhysics = AlwaysScrollableScrollPhysics();

TextStyle detailText(BuildContext context) => TextStyle(
  fontSize: 13,
  color: context.c.secondary,
  fontFeatures: const [FontFeature.tabularFigures()],
);
