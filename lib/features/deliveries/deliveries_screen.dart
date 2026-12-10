import '../../widgets/common.dart';
import '../../widgets/adaptive.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/delivery_models.dart';
import '../../data/mcp_client.dart';
import '../../data/mission_providers.dart';
import 'decision_flow.dart';
import '../../widgets/swipe_back_route.dart';

const _tool = 'specrails_deliveries';

/// Width from which a delivery shows its files and the open diff side by side.
const deliverySplitWidth = 900.0;

/// The project's deliveries, the ones waiting for a decision first.
class DeliveriesScreen extends ConsumerStatefulWidget {
  final String projectId;
  final String projectName;
  const DeliveriesScreen({super.key, required this.projectId, required this.projectName});
  @override
  ConsumerState<DeliveriesScreen> createState() => _DeliveriesScreenState();
}

class _DeliveriesScreenState extends ConsumerState<DeliveriesScreen> {
  List<DeliverySummary>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    final client = ref.read(mcpClientProvider);
    if (client == null) {
      setState(() => _error = context.tr('Desktop is unreachable. Retry when connected.'));
      return;
    }
    final env = await client.call(_tool, {'action': 'list', 'project': widget.projectId, 'limit': 50});
    if (!mounted) return;
    setState(() {
      if (env.ok) {
        final raw = env.data['items'] is List ? env.data['items'] as List : const [];
        _items = [for (final i in raw) ?DeliverySummary.fromJson(i)];
        _error = null;
      } else {
        _error = mcpFailureText(context, env);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    Widget body;
    if (_error != null && items == null) {
      body = ListView(children: [
        const SizedBox(height: 96),
        Icon(Icons.cloud_off, size: 44, color: context.colors.textMuted),
        const SizedBox(height: 12),
        Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: context.colors.textMuted)),
        const SizedBox(height: 12),
        Center(child: OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: AppText('Retry'))),
      ]);
    } else if (items == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (items.isEmpty) {
      body = ListView(children: [
        const SizedBox(height: 96),
        Icon(Icons.inventory_2_outlined, size: 48, color: context.colors.textMuted),
        const SizedBox(height: 12),
        AppText('No deliveries yet', textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        AppText('When a rail finishes, its work shows up here to review and decide.', textAlign: TextAlign.center, style: TextStyle(color: context.colors.textMuted)),
      ]);
    } else {
      body = ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          for (final (item, attempt) in withAttempts(items))
            DeliveryTile(
              item: item,
              attempt: attempt,
              onTap: () async {
                await Navigator.of(context).push(AppPageRoute(builder: (_) => DeliveryScreen(deliveryRef: item.ref, projectId: widget.projectId)));
                _load();
              },
            ),
        ],
      );
    }
    return Scaffold(
      appBar: AppNavBar(floating: true, title: Text('${context.tr('Deliveries')} · ${widget.projectName}')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: body)),
      ),
    );
  }
}

/// Which attempt each delivery is, when the same specs were delivered more
/// than once: (2, 3) is the second of three, oldest first. Null for a
/// delivery that is the only one of its specs.
List<(DeliverySummary, (int, int)?)> withAttempts(List<DeliverySummary> items) {
  final groups = <String, List<DeliverySummary>>{};
  for (final item in items) {
    if (item.specs.isNotEmpty) groups.putIfAbsent(item.specsKey, () => []).add(item);
  }
  final attempt = <String, (int, int)>{};
  for (final group in groups.values) {
    if (group.length < 2) continue;
    final oldest = [...group]..sort((a, b) => (a.createdAt ?? a.updatedAt ?? DateTime(0)).compareTo(b.createdAt ?? b.updatedAt ?? DateTime(0)));
    for (var i = 0; i < oldest.length; i++) {
      attempt[oldest[i].ref] = (i + 1, oldest.length);
    }
  }
  return [for (final item in items) (item, attempt[item.ref])];
}

/// "Today 12:36", "Yesterday 18:59" or "5 Dec 2026, 09:10".
String deliveryWhen(BuildContext context, DateTime at, {DateTime? now}) {
  final l = MaterialLocalizations.of(context);
  final today = now ?? DateTime.now();
  final time = l.formatTimeOfDay(TimeOfDay.fromDateTime(at), alwaysUse24HourFormat: MediaQuery.maybeAlwaysUse24HourFormatOf(context) ?? false);
  if (DateUtils.isSameDay(at, today)) return '${context.tr('Today')} $time';
  if (DateUtils.isSameDay(at, today.subtract(const Duration(days: 1)))) return '${context.tr('Yesterday')} $time';
  return '${l.formatMediumDate(at)}, $time';
}

class DeliveryTile extends StatelessWidget {
  final DeliverySummary item;
  /// (n, of) when its specs were delivered more than once.
  final (int, int)? attempt;
  final VoidCallback onTap;
  const DeliveryTile({super.key, required this.item, this.attempt, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final when = item.createdAt ?? item.updatedAt;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: ListTile(
        key: ValueKey('delivery-${item.ref}'),
        onTap: onTap,
        leading: Icon(item.needsYou ? Icons.rate_review_outlined : Icons.inventory_2_outlined, color: item.needsYou ? c.warning : c.textMuted),
        title: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              [item.label, if (item.failed) context.tr('Implementation failed')].join(' · '),
              key: ValueKey('delivery-status-${item.ref}'),
              style: TextStyle(color: item.needsYou ? c.warning : c.textMuted, fontSize: 12),
            ),
            if (attempt != null || when != null)
              Text(
                [
                  if (attempt != null) context.trf('Attempt {n} of {of}', {'n': attempt!.$1, 'of': attempt!.$2}),
                  if (when != null) deliveryWhen(context, when),
                ].join(' · '),
                key: ValueKey('delivery-when-${item.ref}'),
                style: TextStyle(color: c.textMuted, fontSize: 12),
              ),
          ],
        ),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}

/// One delivery: what changed, how it was checked, the diff and CI, and the
/// decisions Desktop offers right now. Phones stack it; a wide screen shows
/// the files next to the open diff.
class DeliveryScreen extends ConsumerStatefulWidget {
  final String deliveryRef;
  final String? projectId;
  const DeliveryScreen({super.key, required this.deliveryRef, this.projectId});
  @override
  ConsumerState<DeliveryScreen> createState() => _DeliveryScreenState();
}

class _DeliveryScreenState extends ConsumerState<DeliveryScreen> {
  DeliveryDetail? _detail;
  ChangesPage? _changes;
  List<ChangedFile> _files = [];
  List<PrCi>? _ci;
  bool _ciFixAvailable = false;
  String? _error;
  bool _busy = false;
  String? _openPath;

  /// The decision just made (its label), told on the screen instead of a toast.
  String? _done;

  /// A decision that failed, with Try again.
  ({String message, VoidCallback? retry})? _failure;

  Map<String, dynamic> get _target => {'ref': widget.deliveryRef, 'project': ?widget.projectId};

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<McpEnvelope?> _get(List<String> fields, [Map<String, dynamic> extra = const {}]) async {
    final client = ref.read(mcpClientProvider);
    if (client == null) return null;
    return client.call(_tool, {'action': 'get', ..._target, if (fields.isNotEmpty) 'fields': fields, ...extra});
  }

  Future<void> _load() async {
    final env = await _get(['changes', 'ci']);
    if (!mounted) return;
    if (env == null || !env.ok) {
      setState(() => _error = env == null ? context.tr('Desktop is unreachable. Retry when connected.') : mcpFailureText(context, env));
      return;
    }
    final ci = env.data['ci'] is Map ? env.data['ci'] as Map : const {};
    setState(() {
      _error = null;
      _detail = DeliveryDetail.fromEnvelope(env);
      _changes = ChangesPage.fromEnvelope(env);
      _files = _changes!.files;
      _ci = [for (final p in (ci['prs'] is List ? ci['prs'] as List : const [])) ?PrCi.fromJson(p)];
      _ciFixAvailable = ci['fixAvailable'] == true;
      // Keep the open file only while the delivery still changes it.
      if (_openPath != null && !_files.any((f) => f.path == _openPath)) _openPath = null;
      if (_openPath == null && _files.isNotEmpty && MediaQuery.sizeOf(context).width >= deliverySplitWidth) _openPath = _files.first.path;
    });
  }

  Future<void> _moreFiles() async {
    final cursor = _changes?.cursor;
    if (cursor == null) return;
    final env = await _get(['changes'], {'cursor': cursor});
    if (!mounted || env == null || !env.ok) return;
    final page = ChangesPage.fromEnvelope(env);
    setState(() {
      _changes = page;
      _files = [..._files, ...page.files];
    });
  }

  Future<void> _decide(McpOffer offer) async {
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      // Desktop asks for its own yes (a PR, a merge, a discard) and for the
      // note a change request needs; the outcome shows here, not in a toast.
      final env = await runMcpOffer(context, ref, offer, quiet: true, onFailure: (message, retry) {
        if (mounted) setState(() => _failure = (message: message, retry: retry == null ? null : () => _decide(offer)));
      });
      if (env != null && env.ok) {
        HapticFeedback.mediumImpact();
        setState(() => _done = offer.label);
      }
      if (env != null) await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The rest of the decisions, in the system's sheet; destructive ones in red.
  Future<void> _more(List<McpOffer> offers) async {
    final apple = isApple(context);
    final c = context.colors;
    McpOffer? picked;
    if (apple) {
      picked = await showCupertinoModalPopup<McpOffer>(
        context: context,
        builder: (ctx) => CupertinoActionSheet(
          actions: [
            for (final o in offers)
              CupertinoActionSheetAction(
                key: ValueKey('more-${o.id}'),
                isDestructiveAction: o.weighty && (o.decision == 'discard' || o.decision.contains('discard')),
                onPressed: () => Navigator.pop(ctx, o),
                child: Text(o.label),
              ),
          ],
          cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: Text(context.tr('Cancel'))),
        ),
      );
    } else {
      picked = await showModalBottomSheet<McpOffer>(
        context: context,
        backgroundColor: c.surface,
        builder: (ctx) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final o in offers)
              ListTile(
                key: ValueKey('more-${o.id}'),
                title: Text(o.label, style: TextStyle(color: o.decision.contains('discard') ? c.danger : null)),
                subtitle: o.effect == null ? null : Text(o.effect!),
                onTap: () => Navigator.pop(ctx, o),
              ),
          ]),
        ),
      );
    }
    if (picked != null && mounted) await _decide(picked);
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    final wide = MediaQuery.sizeOf(context).width >= deliverySplitWidth;
    Widget body;
    if (_error != null && detail == null) {
      body = Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)));
    } else if (detail == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (wide) {
      body = Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(width: 400, child: RefreshIndicator(onRefresh: _load, child: ListView(children: [..._summary(detail), ..._fileList(selectable: true)]))),
        const VerticalDivider(width: 1),
        Expanded(
          child: _openPath == null
              ? Center(child: AppText('Select a file to see its changes.', style: TextStyle(color: context.colors.textMuted)))
              : FileDiffView(key: ValueKey(_openPath), deliveryRef: widget.deliveryRef, projectId: widget.projectId, path: _openPath!),
        ),
      ]);
    } else {
      body = RefreshIndicator(
        onRefresh: _load,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: ListView(padding: const EdgeInsets.only(bottom: 180), children: [..._summary(detail), ..._fileList(selectable: false)])),
        ),
      );
    }
    final c = context.colors;
    final tone = detail == null ? null : switch (detail.variant) { 'success' => c.success, 'failed' => c.danger, 'partial' => c.warning, _ => c.info };
    return Scaffold(
      appBar: AppNavBar(floating: true, 
        title: Text(detail?.title ?? context.tr('Delivery')),
        subtitle: detail?.label,
        subtitleColor: tone,
        actions: [
          if (detail?.prUrl != null)
            IconButton(
              tooltip: context.tr('Open the pull request'),
              onPressed: () => launchUrl(Uri.parse(detail!.prUrl!), mode: LaunchMode.externalApplication),
              icon: Icon(isApple(context) ? CupertinoIcons.arrow_up_right_square : Icons.open_in_new),
            ),
        ],
      ),
      body: Stack(children: [
        Positioned.fill(child: body),
        if (detail != null && (detail.offers.isNotEmpty || _done != null || _failure != null))
          Positioned(left: 0, right: 0, bottom: 0, child: _offerBar(detail)),
      ]),
    );
  }

  /// The decision dock, floating over the review like the chat's composer:
  /// Desktop's first offer as the one big button, a change request beside
  /// it, the rest under "More options". After a decision it says what was
  /// done and leads back to the mission.
  Widget _offerBar(DeliveryDetail detail) {
    final c = context.colors;
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final offers = detail.offers;
    final primary = offers.firstOrNull;
    final changes = offers.skip(1).where((o) => o.needsNote).firstOrNull;
    final rest = [for (final o in offers.skip(1)) if (o != changes) o];
    final failure = _failure;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [bg.withValues(alpha: 0), bg.withValues(alpha: .96), bg], stops: const [0, .3, 1]),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_done != null)
              Padding(
                key: const ValueKey('delivery-done'),
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(children: [
                  Icon(isApple(context) ? CupertinoIcons.checkmark_circle_fill : Icons.check_circle, color: c.success, size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_done!, style: TextStyle(fontWeight: FontWeight.w600, color: c.textPrimary))),
                  TextButton(onPressed: () => Navigator.maybePop(context), child: AppText('Back to the mission')),
                ]),
              ),
            if (failure != null)
              Padding(
                key: const ValueKey('delivery-failure'),
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(children: [
                  Icon(isApple(context) ? CupertinoIcons.exclamationmark_circle : Icons.error_outline, color: c.danger, size: 18),
                  const SizedBox(width: 8),
                  Expanded(child: Text(failure.message, style: TextStyle(fontSize: 14, color: c.textMuted))),
                  if (failure.retry != null) TextButton(onPressed: failure.retry, child: AppText('Try again')),
                ]),
              ),
            if (primary != null)
              SizedBox(
                height: 50,
                child: FilledButton(
                  key: ValueKey('offer-${primary.id}'),
                  onPressed: _busy ? null : () => _decide(primary),
                  style: FilledButton.styleFrom(shape: const StadiumBorder()),
                  // Disabled while Desktop answers (or asks for its yes).
                  child: Text(primary.label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
              ),
            if (changes != null || rest.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(children: [
                  if (changes != null)
                    Expanded(
                      child: OutlinedButton(
                        key: ValueKey('offer-${changes.id}'),
                        onPressed: _busy ? null : () => _decide(changes),
                        style: OutlinedButton.styleFrom(shape: const StadiumBorder(), minimumSize: const Size.fromHeight(44)),
                        child: Text(changes.label),
                      ),
                    ),
                  if (changes != null && rest.isNotEmpty) const SizedBox(width: 8),
                  if (rest.isNotEmpty)
                    Expanded(
                      child: OutlinedButton(
                        key: const ValueKey('delivery-more'),
                        onPressed: _busy ? null : () => _more(rest),
                        style: OutlinedButton.styleFrom(shape: const StadiumBorder(), minimumSize: const Size.fromHeight(44)),
                        child: AppText('More options'),
                      ),
                    ),
                ]),
              ),
          ]),
        ),
      ),
    );
  }

  List<Widget> _summary(DeliveryDetail d) {
    final c = context.colors;
    final checks = [for (final f in d.checks) ?reviewFactText(context, f)];
    final watchOut = [for (final f in d.watchOut) ?reviewFactText(context, f)];
    final tone = switch (d.variant) { 'success' => c.success, 'failed' => c.danger, 'partial' => c.warning, _ => c.textMuted };
    Widget section(String title, List<Widget> children) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AppText(title, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .4, color: c.textMuted)),
        const SizedBox(height: 6),
        ...children,
      ]),
    );
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        child: Row(children: [
          Icon(Icons.circle, size: 10, color: tone),
          const SizedBox(width: 8),
          Expanded(child: Text(d.label, key: const ValueKey('delivery-label'), style: TextStyle(fontWeight: FontWeight.w700, color: tone))),
          if (d.total > 0) Text('${d.succeeded}/${d.total}', style: TextStyle(color: c.textMuted)),
        ]),
      ),
      if (d.branch != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: Text('${d.branch} → ${d.base ?? ''}', style: TextStyle(fontFamily: monoFont, fontFamilyFallback: monoFallback, fontSize: 12, color: c.textMuted)),
        ),
      if (d.specs.isNotEmpty)
        section('Specs', [for (final s in d.specs) Text('• ${s.title ?? s.ref.split('/').last}')]),
      if (d.whatChanged.isNotEmpty) section('What changed', [for (final w in d.whatChanged) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(w))]),
      if (checks.isNotEmpty) section('How it was checked', [for (final v in checks) Text('• $v')]),
      if (watchOut.isNotEmpty || d.humanChecks > 0)
        section('Look at', [
          for (final w in watchOut) Text('• $w'),
          if (d.humanChecks > 0) Text(d.humanChecks == 1 ? context.tr('One check needs human eyes') : context.trf('{count} checks need human eyes', {'count': d.humanChecks})),
        ]),
      section('Merge', [
        Row(children: [
          Icon(d.conflictFiles > 0 ? Icons.warning_amber_rounded : Icons.merge_type, size: 16, color: d.conflictFiles > 0 ? c.warning : c.textMuted),
          const SizedBox(width: 6),
          Expanded(child: Text(d.conflictFiles > 0 ? context.trf('{count} files conflict with the base', {'count': d.conflictFiles}) : context.tr(mergeStatusText(d.mergeStatus)))),
        ]),
      ]),
      if (_ci != null && (_ci!.isNotEmpty || d.prUrl != null))
        section('CI', [
          for (final pr in _ci!) _CiRow(pr: pr),
          if (_ci!.isEmpty) AppText('No CI reported yet.', style: TextStyle(color: c.textMuted)),
          if (_ciFixAvailable && _ci!.any((p) => p.state == 'red')) AppText('Desktop can fix the failing checks: pick it from the options below.', style: TextStyle(fontSize: 12, color: c.textMuted)),
        ]),
      if (d.costUsd != null) section('Cost', [Text(formatUsd(context, d.costUsd!))]),
    ];
  }

  List<Widget> _fileList({required bool selectable}) {
    final c = context.colors;
    final changes = _changes;
    if (changes == null) return const [];
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
        child: Text(
          '${context.tr('Files changed')} · ${changes.fileCount}  +${changes.additions} −${changes.deletions}',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .4, color: c.textMuted),
        ),
      ),
      if (!changes.available) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: AppText('The changes are not available on Desktop right now.', style: TextStyle(color: c.textMuted))),
      for (final f in _files)
        ListTile(
          key: ValueKey('file-${f.path}'),
          dense: true,
          selected: selectable && f.path == _openPath,
          leading: Icon(fileStatusIcon(f.status), size: 18),
          title: Text(f.path, style: const TextStyle(fontFamily: monoFont, fontFamilyFallback: monoFallback, fontSize: 12.5)),
          trailing: Text('+${f.additions} −${f.deletions}', style: TextStyle(fontSize: 12, color: c.textMuted)),
          onTap: () {
            if (selectable) {
              setState(() => _openPath = f.path);
            } else {
              pushScreen(context, (_) => Scaffold(
                appBar: AppNavBar(floating: true, title: Text(f.path.split('/').last), subtitle: f.path),
                body: FileDiffView(deliveryRef: widget.deliveryRef, projectId: widget.projectId, path: f.path),
              ));
            }
          },
        ),
      if (changes.cursor != null)
        Padding(padding: const EdgeInsets.all(12), child: OutlinedButton(onPressed: _moreFiles, child: AppText('Show more files'))),
      const SizedBox(height: 24),
    ];
  }
}

class _CiRow extends StatelessWidget {
  final PrCi pr;
  const _CiRow({required this.pr});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (icon, color, text) = switch (pr.state) {
      'green' => (Icons.check_circle_outline, c.success, context.tr('Checks passed')),
      'red' => (Icons.cancel_outlined, c.danger, context.trf('{count} checks failing', {'count': pr.failing.length})),
      'pending' => (Icons.timelapse, c.warning, context.trf('{count} checks running', {'count': pr.pending})),
      'conflict' => (Icons.warning_amber_rounded, c.warning, context.tr('The PR has conflicts')),
      'closed' => (Icons.block, c.textMuted, context.tr('The PR is closed')),
      'none' => (Icons.remove_circle_outline, c.textMuted, context.tr('No checks configured')),
      _ => (Icons.help_outline, c.textMuted, context.tr('CI status unknown')),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(child: Text('${pr.prNumber != null ? 'PR #${pr.prNumber} · ' : ''}$text${pr.repository != null ? ' · ${pr.repository}' : ''}')),
          if (pr.prUrl != null)
            IconButton(
              tooltip: context.tr('Open the pull request'),
              icon: const Icon(Icons.open_in_new, size: 18),
              onPressed: () => launchUrl(Uri.parse(pr.prUrl!), mode: LaunchMode.externalApplication),
            ),
        ]),
        for (final f in pr.failing.take(6)) Padding(padding: const EdgeInsets.only(left: 22), child: Text('• $f', style: TextStyle(fontSize: 12, color: c.textMuted))),
      ]),
    );
  }
}

/// One file's diff, paged as Desktop sends it.
class FileDiffView extends ConsumerStatefulWidget {
  final String deliveryRef;
  final String? projectId;
  final String path;
  const FileDiffView({super.key, required this.deliveryRef, required this.path, this.projectId});
  @override
  ConsumerState<FileDiffView> createState() => _FileDiffViewState();
}

class _FileDiffViewState extends ConsumerState<FileDiffView> {
  final List<DiffHunk> _hunks = [];
  String? _cursor;
  bool _binary = false, _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load({String? cursor}) async {
    final client = ref.read(mcpClientProvider);
    if (client == null) return;
    setState(() => _loading = true);
    final env = await client.call(_tool, {
      'action': 'get',
      'ref': widget.deliveryRef,
      'project': ?widget.projectId,
      'fields': ['file_diff'],
      'path': widget.path,
      'cursor': ?cursor,
    });
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (!env.ok) {
        _error = mcpFailureText(context, env);
        return;
      }
      final diff = FileDiff.fromEnvelope(env, widget.path);
      _binary = diff.binary;
      _hunks.addAll(diff.hunks);
      _cursor = diff.cursor;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (_error != null) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)));
    if (_loading && _hunks.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_binary) return Center(child: AppText('Binary file: open it on Desktop.', style: TextStyle(color: c.textMuted)));
    if (_hunks.isEmpty) return Center(child: AppText('No line changes.', style: TextStyle(color: c.textMuted)));
    const mono = TextStyle(fontFamily: monoFont, fontFamilyFallback: monoFallback, fontSize: 12.5, height: 1.45);
    return ListView(
      key: const ValueKey('file-diff'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        for (final hunk in _hunks) ...[
          Container(
            color: c.surfaceAlt,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Text(hunk.header, style: mono.copyWith(color: c.textMuted)),
          ),
          for (final line in hunk.lines)
            Container(
              width: double.infinity,
              color: line.startsWith('+')
                  ? c.success.withValues(alpha: .12)
                  : line.startsWith('-')
                  ? c.danger.withValues(alpha: .12)
                  : null,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Semantics(
                label: line.startsWith('+') ? context.tr('Added line') : line.startsWith('-') ? context.tr('Removed line') : null,
                child: SelectableText(line.isEmpty ? ' ' : line, style: mono),
              ),
            ),
        ],
        if (_cursor != null)
          Padding(padding: const EdgeInsets.all(12), child: OutlinedButton(onPressed: _loading ? null : () => _load(cursor: _cursor), child: AppText('Show more lines'))),
      ],
    );
  }
}

IconData fileStatusIcon(String status) => switch (status) {
  'added' => Icons.add_box_outlined,
  'deleted' || 'removed' => Icons.indeterminate_check_box_outlined,
  'renamed' => Icons.drive_file_rename_outline,
  _ => Icons.edit_note,
};

/// Interface key for a merge preview status.
String mergeStatusText(String status) => switch (status) {
  'clean' => 'Merges cleanly into the base',
  'conflicts' => 'Conflicts with the base',
  'already_merged' => 'Already in the base',
  _ => 'Merge check not run yet',
};

/// The review packet's lines, in the words Desktop uses for them. Keyed by code;
/// [_factOne] has the singular of those that count something.
const _fact = {
  'filesChanged': '{files} files changed (+{added} / −{removed} lines)',
  'testFilesChanged': '{count} test files were changed',
  'noTestFilesChanged': 'No test files were changed.',
  'hostCommandPassed': 'The runtime ran {label} itself: exit code {exitCode} ({seconds}s)',
  'hostStaticCheckPassed': 'The runtime ran {label} itself, but it only reads file contents and does not run the code: exit code {exitCode} ({seconds}s)',
  'hostCommandFailed': 'The runtime ran {label} itself and it FAILED: exit code {exitCode} ({seconds}s)',
  'acceptanceCheckPassed': 'Reviewer check passed: {name}',
  'acceptanceCheckFailed': 'Reviewer check FAILED: {name}',
  'verificationPassed': 'The AI reported its checks passed ({count})',
  'verificationFailed': 'The AI reported its checks FAILED ({count})',
  'noVerificationReported': 'The AI did not report any verification.',
  'humanReviewRecommended': 'The AI reviewer scored this {overall}/100 and recommends a person look at it.',
  'lowConfidence': 'The AI reviewer scored this only {overall}/100.',
  'verificationLeftToCi': 'Not verified locally: a check could not run here and verification was left to CI. Check the pull request\'s CI before merging.',
  'noTestsForChangedCode': '{files} code files changed with no test changes.',
};
const _factOne = {
  'filesChanged': '{files} file changed (+{added} / −{removed} lines)',
  'testFilesChanged': '{count} test file was changed',
};

/// A review line as the person reads it; null for a code this app has no words
/// for, or one whose values are missing (never shown raw).
String? reviewFactText(BuildContext context, ReviewFact fact) {
  final count = num.tryParse('${fact.values['count'] ?? fact.values['files']}');
  final template = (count == 1 ? _factOne[fact.code] : null) ?? _fact[fact.code];
  if (template == null) return null;
  final wanted = RegExp(r'\{(\w+)\}').allMatches(template).map((m) => m.group(1));
  if (wanted.any((name) => fact.values[name] == null)) return null;
  return context.trf(template, fact.values);
}
