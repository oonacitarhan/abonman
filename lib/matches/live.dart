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
    this.loadingKind = LoadingKind.general,
  });
  final bool fullScreen;
  final LoadingKind loadingKind;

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
  bool disconnected = false;
  bool reconnecting = false;
  bool foreground = true;
  bool connected = false;
  bool current = true;
  int generation = 0;
  int channelEpoch = 0;
  Timer? deferred;
  RealtimeChannel? channel;
  late final AppLifecycleListener lifecycle;

  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(
      onPause: () => foreground = false,
      onResume: () {
        foreground = true;
        if (current) {
          if (disconnected) {
            unawaited(_reconnect());
          } else {
            refresh();
          }
        }
      },
    );
    _subscribe();
    refresh();
  }

  void _subscribe() {
    final id = widget.matchId;
    final scope = id ?? widget.groupId;
    final epoch = ++channelEpoch;
    final next = db.channel(
      'mobile-matches-$scope-${identityHashCode(this)}-$epoch',
    );
    for (final table in [
      'matches',
      'match_registrations',
      if (id == null) 'match_polls',
      if (id != null) ...[
        'match_activity_log',
        'match_goals',
        'match_drafts',
        'match_carpools',
      ],
    ]) {
      next.onPostgresChanges(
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
    next.subscribe((status, _) {
      if (!mounted || epoch != channelEpoch) return;
      if (status == RealtimeSubscribeStatus.subscribed) {
        final wasDisconnected = disconnected;
        if (wasDisconnected || reconnecting) {
          setState(() {
            disconnected = false;
            reconnecting = false;
          });
        }
        if (connected || wasDisconnected || data != null) schedule();
        connected = true;
      } else if (status == RealtimeSubscribeStatus.timedOut ||
          status == RealtimeSubscribeStatus.channelError) {
        if (!disconnected || reconnecting) {
          setState(() {
            disconnected = true;
            reconnecting = false;
          });
        }
      }
    });
    channel = next;
  }

  Future<void> _reconnect() async {
    if (!mounted || reconnecting) return;
    setState(() => reconnecting = true);
    final old = channel;
    channel = null;
    if (old != null) {
      try {
        await db.removeChannel(old);
      } catch (_) {}
    }
    if (!mounted) return;
    _subscribe();
    await refresh();
    if (mounted && reconnecting) {
      setState(() => reconnecting = false);
    }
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
      final child = failed
          ? LoadError(refresh)
          : LoadingView(kind: widget.loadingKind);
      return widget.fullScreen
          ? Scaffold(
              appBar: AppBar(),
              body: SafeArea(child: child),
            )
          : child;
    }
    final content = widget.builder(data!, refresh);
    if (!disconnected) return content;
    final c = context.c;
    return Stack(
      children: [
        content,
        Positioned(
          left: 16,
          right: 16,
          bottom: 12,
          child: SafeArea(
            top: false,
            child: Center(
              child: Material(
                color: c.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                  side: BorderSide(color: c.warning.withValues(alpha: 0.6)),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.wifiOff, size: 15, color: c.warning),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          reconnecting
                              ? 'Yeniden bağlanılıyor…'
                              : 'Canlı bağlantı koptu',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.ink,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: c.accent,
                          minimumSize: const Size(48, 36),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: reconnecting ? null : _reconnect,
                        child: const Text(
                          'Yeniden bağlan',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    deferred?.cancel();
    lifecycle.dispose();
    final active = channel;
    channel = null;
    if (active != null) {
      unawaited(db.removeChannel(active));
    }
    super.dispose();
  }
}
