import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/connection_manager.dart';
import '../../data/providers.dart';
import '../../data/spec_providers.dart';

/// Keeps one project live while [child] shows it: subscribes the link to the
/// project's topics and refreshes its data as events arrive, so every view of
/// the project (missions, a mission's chat, board, analytics) stays fresh
/// without polling.
class ProjectLive extends ConsumerStatefulWidget {
  final String projectId;
  final Widget child;
  const ProjectLive({super.key, required this.projectId, required this.child});

  @override
  ConsumerState<ProjectLive> createState() => _ProjectLiveState();
}

class _ProjectLiveState extends ConsumerState<ProjectLive> {
  StreamSubscription? _sub;
  StreamSubscription? _linkSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _wireLiveUpdates();
    });
  }

  @override
  void didUpdateWidget(ProjectLive oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.projectId != widget.projectId) {
      _sub?.cancel();
      _linkSub?.cancel();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _wireLiveUpdates();
      });
    }
  }

  void _wireLiveUpdates() {
    final mgr = ref.read(connectionManagerProvider);
    if (mgr == null) return;
    mgr.subscribe(
      {widget.projectId},
      {'tickets', 'rails', 'spending', 'missions'},
    );
    // Re-fetch this project's snapshot on the (re)connect edge — the data
    // fetched at mount can fail before the gateway is reachable after a restart,
    // and the WS only delivers DELTAS, not a fresh snapshot.
    LinkState lastLink = mgr.currentLink;
    _linkSub = mgr.linkState.listen((s) {
      if (s == LinkState.online && lastLink != LinkState.online) {
        ref.invalidate(ticketsProvider(widget.projectId));
        refreshSpecs(ref, widget.projectId);
      }
      lastLink = s;
    });
    _sub = mgr.messages.listen((m) {
      final pid = m['projectId'];
      final type = (m['type'] ?? '').toString();
      // FROZEN: hub.* WS types — desktop gateway v1 wire contract
      if (pid != null && pid != widget.projectId && !type.startsWith('hub.')) {
        return;
      }
      if (type == 'spec_record_updated' || type == 'spec_chain_updated') {
        // The Spec of a card moved (accepted, saved, started, stopped, delivered…).
        refreshSpecs(ref, widget.projectId);
      } else if (type.startsWith('ticket_')) {
        ref.invalidate(ticketsProvider(widget.projectId));
      } else if (type == 'spending.invalidated') {
        ref.invalidate(spendingProvider); // whole family (all engine filters)
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _linkSub?.cancel();
    super.dispose();
  }


  @override
  Widget build(BuildContext context) => widget.child;
}
