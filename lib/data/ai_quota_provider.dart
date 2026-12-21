import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ai_quotas.dart';
import 'connection_manager.dart';
import 'mcp_client.dart';
import 'mission_providers.dart';
import 'providers.dart';

/// Subscription meters belong to Desktop. A split view and its sheet share
/// the same pair of reads, even when their highlighted providers differ.
final quotaReadsProvider = NotifierProvider.autoDispose<QuotaReads, QuotaSnapshot?>(QuotaReads.new);

class QuotaSnapshot {
  final McpEnvelope usage, quota;
  final bool usageFailed, quotaFailed;
  const QuotaSnapshot(this.usage, this.quota, this.usageFailed, this.quotaFailed);
}

class QuotaReads extends Notifier<QuotaSnapshot?> {
  bool _reading = false;

  @override
  QuotaSnapshot? build() {
    final client = ref.watch(mcpClientProvider);
    const empty = McpEnvelope(ok: true);
    if (client == null) return const QuotaSnapshot(empty, empty, false, false);

    _reading = false;
    final lifecycle = AppLifecycleListener(onResume: refresh);
    final timer = Timer.periodic(const Duration(minutes: 1), (_) => refresh());
    ref.onDispose(() {
      timer.cancel();
      lifecycle.dispose();
    });
    // Desktop re-advertises its capabilities on reconnect.
    final owner = ref;
    ref.listen(mobileCapabilitiesProvider, (_, next) {
      if (!next.isLoading) {
        scheduleMicrotask(() {
          if (owner.mounted) refresh();
        });
      }
    }, fireImmediately: true);
    return null;
  }

  Future<void> refresh() async {
    final owner = ref;
    final client = ref.read(mcpClientProvider);
    final caps = ref.read(mobileCapabilitiesProvider);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (_reading || client == null || caps.isLoading || (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
      return;
    }
    _reading = true;

    Future<McpEnvelope> read(String action) async {
      const tool = 'specrails_insights';
      if (caps.value?.canMcp(tool, action) != true) return const McpEnvelope(ok: true);
      try {
        return await client.call(tool, {'action': action}, timeout: const Duration(seconds: 12));
      } catch (_) {
        return McpEnvelope.failure('offline', '');
      }
    }

    final [usage, quota] = await Future.wait([read('usage'), read('quota')]);
    if (!owner.mounted) return;
    _reading = false;
    state = QuotaSnapshot(
      usage.ok ? usage : state?.usage ?? usage,
      quota.ok ? quota : state?.quota ?? quota,
      !usage.ok,
      !quota.ok,
    );
  }
}

typedef QuotaScope = ({String project, String? active});

final aiQuotasProvider = Provider.autoDispose.family<List<AiQuota>, QuotaScope>((ref, scope) {
  final snapshot = ref.watch(quotaReadsProvider);
  // The project read can have completed offline without a cached list.
  // Only retry projects currently displayed, even if a sheet stays open.
  final engines = projectProvidersProvider(scope.project);
  ref.listen(linkStateProvider, (previous, next) {
    if (previous?.value != LinkState.online && next.value == LinkState.online) {
      ref.invalidate(engines);
    }
  });
  final configured = ref.watch(engines).value ?? const <String>[];
  const empty = McpEnvelope(ok: true);
  return aiQuotas(
    usage: snapshot?.usage ?? empty,
    quota: snapshot?.quota ?? empty,
    configured: configured,
    active: scope.active,
    now: DateTime.now(),
    usageFailed: snapshot?.usageFailed ?? false,
    quotaFailed: snapshot?.quotaFailed ?? false,
  );
});
