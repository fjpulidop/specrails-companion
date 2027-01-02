import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ai_quotas.dart';
import 'cloud/cloud_order_providers.dart';
import 'cloud/cloud_orders.dart';
import 'cloud/cloud_providers.dart';
import 'connection_manager.dart';
import 'mcp_client.dart';
import 'mission_providers.dart';
import 'providers.dart';

/// Whose plans: null for the computer the phone is connected to. Through the
/// cloud, the one that has the mission, or the one where a new one would begin:
/// each computer has its own. Without a [computer], when none can take it, the
/// one last heard of among those with the project open.
typedef QuotaSource = ({String? computer, String project});

/// Subscription meters belong to a computer. A split view and its sheet share
/// the same pair of reads, even when their highlighted providers differ.
final quotaReadsProvider = NotifierProvider.autoDispose.family<QuotaReads, QuotaSnapshot?, QuotaSource?>(QuotaReads.new);

class QuotaSnapshot {
  final McpEnvelope usage, quota;
  final bool usageFailed, quotaFailed;
  const QuotaSnapshot(this.usage, this.quota, this.usageFailed, this.quotaFailed);
}

class QuotaReads extends Notifier<QuotaSnapshot?> {
  final QuotaSource? source;
  QuotaReads(this.source);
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
        return await client.call(tool, {'action': action, if (source case final source?) ...{'project': source.project, 'on': ?source.computer}}, timeout: const Duration(seconds: 12));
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

typedef QuotaScope = ({String project, String? active, String? computer});

final _quotaSourceProvider = Provider.autoDispose.family<QuotaSource?, QuotaScope>((ref, scope) {
  if (ref.watch(sourceProvider) != DataSource.cloud) return null;
  if (scope.computer != null) return (computer: scope.computer, project: scope.project);
  final places = ref.watch(missionPlacesProvider(scope.project)).value ?? const <OrderPlace>[];
  return (computer: missionPlaceOf(places, ref.watch(missionComputerProvider))?.id, project: scope.project);
});

/// The reads behind the quotas of [scope].
final scopedQuotaReadsProvider = Provider.autoDispose.family<QuotaSnapshot?, QuotaScope>((ref, scope) {
  // Until it is known which computer they are of, they are not read: first one's and then another's would show.
  if (ref.watch(sourceProvider) == DataSource.cloud && scope.computer == null) {
    final places = ref.watch(missionPlacesProvider(scope.project));
    if (places.isLoading && !places.hasValue) return null;
  }
  return ref.watch(quotaReadsProvider(ref.watch(_quotaSourceProvider(scope))));
});

/// The computer that the quotas of [scope] are of, through the cloud and when it is known.
final quotaPlaceProvider = Provider.autoDispose.family<OrderPlace?, QuotaScope>((ref, scope) {
  final computer = ref.watch(_quotaSourceProvider(scope))?.computer;
  if (computer == null) return null;
  return ref.watch(missionPlacesProvider(scope.project)).value?.where((place) => place.id == computer).firstOrNull;
});

void refreshQuotas(WidgetRef ref, QuotaScope scope) => ref.read(quotaReadsProvider(ref.read(_quotaSourceProvider(scope))).notifier).refresh();

/// Whether there is a place for the quotas. A computer whose Specrails does not
/// leave them in the cloud has none, rather than one that is always empty.
final quotasOfferedProvider = Provider.autoDispose.family<bool, QuotaScope>((ref, scope) {
  if (ref.watch(sourceProvider) != DataSource.cloud) return true;
  final reads = ref.watch(scopedQuotaReadsProvider(scope));
  bool has(McpEnvelope? read) => read != null && read.ok && read.data['providers'] is List && (read.data['providers'] as List).isNotEmpty;
  return has(reads?.usage) || has(reads?.quota);
});

final aiQuotasProvider = Provider.autoDispose.family<List<AiQuota>, QuotaScope>((ref, scope) {
  final snapshot = ref.watch(scopedQuotaReadsProvider(scope));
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
