import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mcp_client.dart';
import '../../data/mission_providers.dart';
import '../deliveries/decision_flow.dart';

/// Why a failed run stopped (Desktop's diagnosis and AI analysis, through
/// `specrails_runs(diagnose)`), with the run's own next steps. Asking for a
/// fresh AI analysis costs a turn, so it goes through Desktop's confirmation.
Future<void> showRunDiagnosis(BuildContext context, WidgetRef ref, {required String projectId, required String jobId}) async {
  final client = ref.read(mcpClientProvider);
  if (client == null) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.colors.surface,
    builder: (_) => _DiagnosisSheet(client: client, projectId: projectId, jobId: jobId),
  );
}

class _DiagnosisSheet extends ConsumerStatefulWidget {
  final McpClient client;
  final String projectId, jobId;
  const _DiagnosisSheet({required this.client, required this.projectId, required this.jobId});
  @override
  ConsumerState<_DiagnosisSheet> createState() => _DiagnosisSheetState();
}

class _DiagnosisSheetState extends ConsumerState<_DiagnosisSheet> {
  McpEnvelope? _env;
  bool _busy = false;

  Map<String, dynamic> get _args => {'action': 'diagnose', 'ref': widget.jobId, 'project': widget.projectId};

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    final env = await widget.client.call('specrails_runs', _args);
    if (mounted) setState(() => _env = env);
  }

  Future<void> _analyze() async {
    setState(() => _busy = true);
    final env = await runMcpOffer(
      context,
      ref,
      McpOffer(id: 'diagnose.generate', label: context.tr('Analyze with AI'), tool: 'specrails_runs', args: {..._args, 'options': {'generate': true}}),
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (env != null && env.ok) _env = env;
    });
  }

  @override
  Widget build(BuildContext context) {
    final env = _env;
    final c = context.colors;
    final diagnosis = env?.data['diagnosis'] is Map ? env!.data['diagnosis'] as Map : null;
    final analysis = env?.data['analysis'] is Map ? env!.data['analysis'] as Map : null;
    List<String> strings(Object? v) => [for (final x in (v is List ? v : const [])) if (x is String && x.isNotEmpty) x];
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .8),
        child: env == null
            ? const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
            : ListView(
                key: const ValueKey('run-diagnosis'),
                shrinkWrap: true,
                padding: const EdgeInsets.all(20),
                children: [
                  const AppText('Why it stopped', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  Text(env.ok ? env.summary : mcpFailureText(context, env)),
                  if (analysis != null) ...[
                    if (analysis['cause'] is String) ...[const SizedBox(height: 12), Text('${analysis['cause']}')],
                    for (final s in strings(analysis['nextSteps'])) Padding(padding: const EdgeInsets.only(top: 6), child: Text('→ $s')),
                  ] else if (diagnosis != null) ...[
                    if (diagnosis['detail'] is String) ...[const SizedBox(height: 12), Text('${diagnosis['detail']}')],
                    for (final t in strings(diagnosis['failingTests'])) Padding(padding: const EdgeInsets.only(top: 4), child: Text('• $t', style: TextStyle(fontFamily: monoFont, fontFamilyFallback: monoFallback, fontSize: 12, color: c.textMuted))),
                  ],
                  if (env.ok && analysis == null && diagnosis != null && (ref.watch(mobileCapabilitiesProvider).value?.canMcp('specrails_runs', 'diagnose') ?? false)) ...[
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      key: const ValueKey('diagnose-generate'),
                      onPressed: _busy ? null : _analyze,
                      icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                      label: const AppText('Analyze with AI'),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}
