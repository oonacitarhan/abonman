import 'dart:async';

import 'package:abonman/core.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show
        RealtimeChannel,
        RealtimeSubscribeStatus,
        PostgresChangeEvent,
        PostgresChangeFilter,
        PostgresChangeFilterType;

typedef Refresh = Future<void> Function();

/// Re-fetch a consistent, role-filtered snapshot rather than inferring
/// promotions or partial team updates from the Realtime payload.
class LiveMatches<T extends Object> extends StatefulWidget {
  const LiveMatches({
    super.key,
    required this.groupId,
    this.matchId,
    required this.read,
    required this.builder,
    this.fullScreen = false,
  });
  final bool fullScreen;

  final String groupId;
  final String? matchId;
  final Future<T> Function() read;
  final Widget Function(T data, Refresh refresh) builder;

  @override
  State<LiveMatches<T>> createState() => _LiveMatchesState<T>();
}

class _LiveMatchesState<T extends Object> extends State<LiveMatches<T>> {
  T? data;
  bool failed = false;
  bool foreground = true;
  bool connected = false;
  bool current = true;
  int generation = 0;
  Timer? deferred;
  late final RealtimeChannel channel;
  late final AppLifecycleListener lifecycle;

  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(
      onPause: () => foreground = false,
      onResume: () {
        foreground = true;
        if (current) refresh();
      },
    );
    final id = widget.matchId;
    final scope = id ?? widget.groupId;
    channel = db.channel('mobile-matches-$scope-${identityHashCode(this)}');
    for (final table in [
      'matches',
      'match_registrations',
      if (id != null) 'match_activity_log',
    ]) {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: id == null
              ? 'group_id'
              : table == 'matches'
              ? 'id'
              : 'match_id',
          value: scope,
        ),
        callback: (_) => schedule(),
      );
    }
    channel.subscribe((status, _) {
      if (!mounted) return;
      if (status == RealtimeSubscribeStatus.subscribed) {
        if (connected || data != null) schedule();
        connected = true;
      }
    });
    refresh();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = ModalRoute.isCurrentOf(context) ?? true;
    if (!current && visible) schedule();
    current = visible;
  }

  // Coalesce a burst of joins/promotions without postponing updates indefinitely.
  void schedule() {
    if (!mounted || deferred != null) return;
    deferred = Timer(const Duration(milliseconds: 450), () {
      deferred = null;
      if (current && foreground) refresh();
    });
  }

  Future<void> refresh() async {
    if (!mounted) return;
    deferred?.cancel();
    deferred = null;
    final request = ++generation;
    if (failed && data == null) setState(() => failed = false);
    try {
      final result = await widget.read();
      if (!mounted || request != generation) return;
      setState(() {
        data = result;
        failed = false;
      });
    } catch (_) {
      if (!mounted || request != generation) return;
      if (!failed && data != null) {
        toast(
          context,
          'Maç bilgileri yenilenemedi. Tekrar denemek için aşağı çek.',
        );
      }
      setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (data == null) {
      final child = failed ? LoadError(refresh) : const LoadingView();
      return widget.fullScreen
          ? Scaffold(
              appBar: AppBar(),
              body: SafeArea(child: child),
            )
          : child;
    }
    return widget.builder(data!, refresh);
  }

  @override
  void dispose() {
    deferred?.cancel();
    lifecycle.dispose();
    unawaited(db.removeChannel(channel));
    super.dispose();
  }
}
