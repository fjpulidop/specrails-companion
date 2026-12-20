import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mcp_client.dart';
import '../../data/mission_providers.dart';
import '../../data/models.dart' show refId;
import '../../widgets/decision_flow.dart' show runMcpOffer;

/// What a Desktop restart left waiting (`specrails_system(continuity)`): the
/// mission turns it interrupted.
class ContinuityState {
  /// The interrupted missions' titles, and their ids (what Dismiss settles).
  final List<String> missions;
  final List<String> missionIds;
  const ContinuityState({this.missions = const [], this.missionIds = const []});
  bool get isEmpty => missions.isEmpty;

  factory ContinuityState.of(McpEnvelope env) {
    if (!env.ok) return const ContinuityState();
    final offers = env.data['offers'] is List ? env.data['offers'] as List : const [];
    return ContinuityState(
      missions: [for (final o in offers) if (o is Map) '${o['title'] ?? o['mission'] ?? ''}'],
      missionIds: [for (final o in offers) if (o is Map && o['mission'] is String) refId(o['mission'])],
    );
  }
}

/// Read once per pairing; reloaded after the person acts on it.
final continuityProvider = FutureProvider.autoDispose<ContinuityState>((ref) async {
  final client = ref.watch(mcpClientProvider);
  final caps = await ref.watch(mobileCapabilitiesProvider.future);
  if (client == null || caps == null || !caps.canMcp('specrails_system', 'continuity')) return const ContinuityState();
  return ContinuityState.of(await client.call('specrails_system', {'action': 'continuity'}));
});

/// After Desktop restarted: what it interrupted, with Resume (Desktop says
/// what it will cost first) and Dismiss, on the home screen above Needs you.
class ContinuityBanner extends ConsumerWidget {
  const ContinuityBanner({super.key});

  Future<void> _run(BuildContext context, WidgetRef ref, McpOffer offer) async {
    final env = await runMcpOffer(context, ref, offer);
    if (env != null && env.ok) ref.invalidate(continuityProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(continuityProvider).asData?.value;
    if (state == null || state.isEmpty) return const SizedBox.shrink();
    final c = context.colors;
    final apple = isApple(context);
    final n = state.missions.length;
    final title = context.trf(n == 1 ? 'Desktop restarted: 1 mission was interrupted' : 'Desktop restarted: {n} missions were interrupted', {'n': n});
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Container(
        key: const ValueKey('continuity-banner'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        decoration: BoxDecoration(
          color: c.warning.withValues(alpha: .1),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: c.warning.withValues(alpha: .3)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(apple ? CupertinoIcons.arrow_clockwise : Icons.restart_alt, color: c.warning, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(title, style: TextStyle(fontWeight: FontWeight.w600, color: c.textPrimary))),
          ]),
          Padding(
              padding: const EdgeInsets.only(top: 6, left: 30),
              child: Text(state.missions.take(3).join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.textMuted)),
            ),
          Wrap(spacing: 8, children: [
            TextButton(
                key: const ValueKey('continuity-resume'),
                onPressed: () => _run(context, ref, McpOffer(id: 'continuity.resume', label: context.tr('Resume missions'), tier: 'ai-spawn', needsConfirm: true, tool: 'specrails_system', args: {'action': 'continuity', 'op': 'resume'})),
                child: AppText('Resume missions'),
              ),
            TextButton(
              key: const ValueKey('continuity-settle'),
              onPressed: () => _run(context, ref, McpOffer(id: 'continuity.settle', label: context.tr('Dismiss'), tool: 'specrails_system', args: {'action': 'continuity', 'op': 'settle', 'options': {'ids': state.missionIds}})),
              child: AppText('Dismiss', style: TextStyle(color: c.textMuted)),
            ),
          ]),
        ]),
      ),
    );
  }
}
