import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mcp_client.dart';
import '../../data/mission_models.dart';
import '../../data/mission_providers.dart';
import '../../widgets/adaptive.dart';
import '../../widgets/common.dart';
import '../deliveries/decision_flow.dart';

/// A project's own settings, as Desktop's project Settings shows them, read
/// and changed through Desktop's MCP (`specrails_settings`, one project at a
/// time). Changes that lower safety or raise a spending cap confirm, as they
/// do for any MCP client. App-wide settings live in the app's Settings.
class ProjectSettingsScreen extends ConsumerStatefulWidget {
  final String projectId, projectName;
  const ProjectSettingsScreen({super.key, required this.projectId, required this.projectName});
  @override
  ConsumerState<ProjectSettingsScreen> createState() => _ProjectSettingsScreenState();
}

/// The sections a phone reads, in Desktop's order. `get` reads up to 8 at
/// once; guardrails read alone (a project without the runtime has none, and
/// that must not hide the rest).
const _batches = [
  ['general', 'agent_instructions', 'runtime', 'verification', 'subagents', 'branch', 'env', 'budget'],
  ['telemetry'],
  ['guardrails'],
];

class _ProjectSettingsScreenState extends ConsumerState<ProjectSettingsScreen> {
  Map<String, Map<String, dynamic>> _sections = const {};
  List<ProjectRepositoryInfo> _repositories = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final client = ref.read(mcpClientProvider);
    final repo = ref.read(missionRepositoryProvider);
    if (client == null) {
      setState(() {
        _loading = false;
        _error = 'Desktop is unreachable. Retry when connected.';
      });
      return;
    }
    final results = await Future.wait(_batches.map((sections) => client.call('specrails_settings', {
          'action': 'get',
          'project': widget.projectId,
          'options': {'sections': sections},
        })));
    final repositories = await repo?.repositories(widget.projectId).catchError((_) => <ProjectRepositoryInfo>[]) ?? const <ProjectRepositoryInfo>[];
    if (!mounted) return;
    final sections = <String, Map<String, dynamic>>{};
    String? error;
    for (final env in results) {
      if (!env.ok) {
        error ??= env.errorMessage;
        continue;
      }
      final got = env.data['sections'];
      if (got is Map) {
        for (final e in got.entries) {
          if (e.value is Map) sections['${e.key}'] = Map<String, dynamic>.from(e.value as Map);
        }
      }
    }
    setState(() {
      _sections = sections;
      _repositories = repositories;
      _loading = false;
      _error = sections.isEmpty ? (error ?? 'Settings could not be read.') : null;
    });
  }

  Map<String, dynamic> _values(String section) {
    final v = _sections[section]?['values'];
    return v is Map ? Map<String, dynamic>.from(v) : const {};
  }

  /// Writes [values] to [section] (Desktop asks to confirm what needs it),
  /// then reads the settings again.
  Future<void> _set(String section, Map<String, dynamic> values) async {
    HapticFeedback.selectionClick();
    final env = await runMcpOffer(
      context,
      ref,
      McpOffer(
        id: 'settings.$section',
        label: context.tr('Save'),
        tool: 'specrails_settings',
        args: {'action': 'set', 'project': widget.projectId, 'section': section, 'values': values},
      ),
      quiet: true,
    );
    if (env?.ok == true) {
      HapticFeedback.lightImpact();
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppNavBar(floating: true, title: AppText('Project settings'), subtitle: widget.projectName),
      body: _loading
          ? const Center(child: CircularProgressIndicator.adaptive())
          : _error != null && _sections.isEmpty
          ? EmptyState(icon: isApple(context) ? CupertinoIcons.exclamationmark_circle : Icons.error_outline, message: _error!)
          : RefreshIndicator.adaptive(
              onRefresh: _load,
              child: ReadableWidth(child: ListView(padding: const EdgeInsets.only(bottom: 32), children: _content(context))),
            ),
    );
  }

  List<Widget> _content(BuildContext context) {
    final c = context.colors;
    final general = _values('general');
    final instructions = _values('agent_instructions');
    final runtime = _values('runtime');
    final verification = _values('verification');
    final subagents = _values('subagents');
    final branch = _values('branch');
    final env = _values('env');
    final budget = _values('budget');
    final telemetry = _values('telemetry');
    final guardrails = _values('guardrails');
    Widget muted(String text) => Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: c.textMuted));
    String preview(Object? text, String empty) {
      final s = '${text ?? ''}'.trim();
      return s.isEmpty ? context.tr(empty) : s.split('\n').first;
    }

    return [
      // General: the repositories (added and edited on Desktop, where their folders are) and the pre-prompt.
      AppListSection(
        header: context.tr('General'),
        footer: context.tr('Repositories are added and edited on Desktop, where their folders are.'),
        children: [
          for (final r in _repositories)
            AppListTile(
              navigates: false,
              leading: Icon(isApple(context) ? CupertinoIcons.folder : Icons.folder_outlined),
              title: Text(r.name),
              trailing: r.isPrimary ? muted(context.tr('Primary')) : null,
            ),
          if (_sections.containsKey('general'))
            AppListTile(
              key: const ValueKey('ps-preprompt'),
              title: AppText('Pre-prompt'),
              subtitle: Text(preview(general['prePrompt'], 'None'), maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => _editText(context, title: context.tr('Pre-prompt'), value: '${general['prePrompt'] ?? ''}', onSave: (v) => _set('general', {'prePrompt': v})),
            ),
        ],
      ),
      if (_sections.containsKey('agent_instructions'))
        AppListSection(
          header: context.tr('Agent instructions'),
          footer: context.tr('Empty: the project uses the app-wide instructions.'),
          children: [
            AppListTile(
              key: const ValueKey('ps-instructions'),
              title: AppText('Instructions'),
              subtitle: Text(preview(instructions['instructions'], 'App-wide instructions'), maxLines: 2, overflow: TextOverflow.ellipsis),
              onTap: () => _editText(context, title: context.tr('Agent instructions'), value: '${instructions['instructions'] ?? ''}', onSave: (v) => _set('agent_instructions', {'instructions': v})),
            ),
          ],
        ),
      if (_sections.containsKey('runtime') || _sections.containsKey('guardrails'))
        AppListSection(
          header: context.tr('Agent runtime'),
          children: [
            if (_sections.containsKey('runtime')) ...[
              _switch('ps-runtime', 'Agent runtime', runtime['enabled'] == true, (v) => _set('runtime', {'enabled': v})),
              _switch('ps-archive-approval', 'Approve before archiving', runtime['approvalBeforeArchive'] == true, (v) => _set('runtime', {'approvalBeforeArchive': v})),
            ],
            if (_sections.containsKey('verification'))
              AppListTile(
                key: const ValueKey('ps-verification'),
                title: AppText('Verification commands'),
                trailing: muted('${(verification['verification'] as List?)?.length ?? 0}'),
                onTap: () => _showList(context, context.tr('Verification commands'), [
                  for (final cmd in (verification['verification'] as List? ?? const []))
                    cmd is Map ? '${cmd['command'] ?? cmd['label'] ?? cmd}' : '$cmd',
                ], footer: context.tr('They run on Desktop at every verification; change them on Desktop.')),
              ),
            for (final e in guardrails.entries)
              _switch('ps-guardrail-${e.key}', _words(e.key), e.value == true, (v) => _set('guardrails', {e.key: v}), raw: true),
          ],
        ),
      if (_sections.containsKey('subagents'))
        AppListSection(
          header: context.tr('Sub-agents'),
          children: [
            _switch('ps-subagents', 'Allow sub-agents', subagents['allowSubagents'] != false, (v) => _set('subagents', {'allowSubagents': v})),
          ],
        ),
      if (_sections.containsKey('branch'))
        AppListSection(
          header: context.tr('Branch'),
          children: [
            AppListTile(
              key: const ValueKey('ps-branch'),
              title: AppText('Integration branch'),
              trailing: muted('${branch['integrationBranch'] ?? _sections['branch']?['effectiveBranch'] ?? '—'}'),
              onTap: () => _editLine(context, title: context.tr('Integration branch'), value: '${branch['integrationBranch'] ?? ''}', onSave: (v) => _set('branch', {'integrationBranch': v})),
            ),
          ],
        ),
      if (_sections.containsKey('env'))
        AppListSection(
          header: context.tr('Environment'),
          children: [
            ListTile(
              title: const AppText('Agent environment'),
              trailing: SizedBox(
                width: 190,
                child: AppSegmented<String>(
                  key: const ValueKey('ps-env-mode'),
                  segments: {'minimal': context.tr('Minimal'), 'inherit': context.tr('Inherit')},
                  value: '${env['agentEnvMode'] ?? 'minimal'}',
                  onChanged: (v) => _set('env', {'agentEnvMode': v}),
                ),
              ),
            ),
            _switch('ps-env-files', 'Copy env files into worktrees', env['worktreeEnvFiles'] == true, (v) => _set('env', {'worktreeEnvFiles': v})),
            AppListTile(
              key: const ValueKey('ps-env-names'),
              title: AppText('Passed-through variables'),
              trailing: muted('${(env['worktreeEnvPassthrough'] as List?)?.length ?? 0}'),
              onTap: () => _showList(context, context.tr('Passed-through variables'), [for (final n in (env['worktreeEnvPassthrough'] as List? ?? const [])) '$n'],
                  footer: context.tr('Names only; their values never leave Desktop.')),
            ),
          ],
        ),
      if (_sections.containsKey('budget'))
        AppListSection(
          header: context.tr('Budget'),
          footer: context.tr('Empty: no cap. Raising a cap asks you to confirm.'),
          children: [
            for (final (key, label) in const [
              ('dailyBudgetUsd', 'Daily cap'),
              ('weeklyBudgetUsd', 'Weekly cap'),
              ('monthlyBudgetUsd', 'Monthly cap'),
              ('runCapUsd', 'Per-run cap'),
              ('jobCostThresholdUsd', 'Per-run cost alert'),
            ])
              _number('ps-budget-$key', label, budget[key], money: true, onSave: (v) => _set('budget', {key: v})),
            _number('ps-review-wip', 'Review limit', budget['reviewWipLimit'], onSave: (v) => _set('budget', {'reviewWipLimit': v})),
          ],
        ),
      if (_sections.containsKey('telemetry'))
        AppListSection(
          header: context.tr('Telemetry'),
          children: [
            _switch('ps-telemetry', 'Pipeline telemetry', telemetry['pipelineTelemetryEnabled'] == true, (v) => _set('telemetry', {'pipelineTelemetryEnabled': v})),
            _number('ps-audit-days', 'Agent audit retention (days)', telemetry['agentAuditRetentionDays'], onSave: (v) => _set('telemetry', {'agentAuditRetentionDays': v})),
          ],
        ),
      if (_sections.containsKey('general'))
        AppListSection(
          header: context.tr('Rules'),
          children: [
            _switch('ps-baseline', 'Baseline on touch', general['baselineOnTouch'] == true, (v) => _set('general', {'baselineOnTouch': v})),
            _switch('ps-jira', 'Post clarifications to Jira', general['jiraPostClarifications'] == true, (v) => _set('general', {'jiraPostClarifications': v})),
          ],
        ),
    ];
  }

  Widget _switch(String key, String label, bool value, ValueChanged<bool> onChanged, {bool raw = false}) => SwitchListTile.adaptive(
    key: ValueKey(key),
    title: raw ? Text(label) : AppText(label),
    value: value,
    onChanged: onChanged,
  );

  Widget _number(String key, String label, Object? value, {bool money = false, required ValueChanged<num?> onSave}) {
    final shown = value is num ? (money ? '\$${value % 1 == 0 ? value.toInt() : value.toStringAsFixed(2)}' : '$value') : '—';
    return AppListTile(
      key: ValueKey(key),
      title: AppText(label),
      trailing: Text(shown, style: TextStyle(color: context.colors.textMuted, fontFeatures: const [FontFeature.tabularFigures()])),
      onTap: () => _editLine(
        context,
        title: context.tr(label),
        value: value is num ? '$value' : '',
        number: true,
        onSave: (text) {
          final t = text.trim();
          onSave(t.isEmpty ? null : num.tryParse(t.replaceAll(',', '.')));
        },
      ),
    );
  }

  Future<void> _editLine(BuildContext context, {required String title, required String value, bool number = false, required ValueChanged<String> onSave}) async {
    final controller = TextEditingController(text: value);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          key: const ValueKey('ps-edit-field'),
          controller: controller,
          autofocus: true,
          keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: AppText('Cancel')),
          FilledButton(key: const ValueKey('ps-edit-save'), onPressed: () => Navigator.pop(ctx, controller.text), child: AppText('Save')),
        ],
      ),
    );
    if (result != null && result.trim() != value.trim()) onSave(result.trim());
  }

  Future<void> _editText(BuildContext context, {required String title, required String value, required ValueChanged<String> onSave}) async {
    final controller = TextEditingController(text: value);
    final result = await pushScreen<String>(
      context,
      (ctx) => Scaffold(
        appBar: AppNavBar(floating: true, 
          title: Text(title),
          actions: [
            TextButton(key: const ValueKey('ps-text-save'), onPressed: () => Navigator.pop(ctx, controller.text), child: AppText('Save')),
          ],
        ),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            key: const ValueKey('ps-text-field'),
            controller: controller,
            autofocus: true,
            maxLines: null,
            expands: true,
            textAlignVertical: TextAlignVertical.top,
            decoration: const InputDecoration(border: InputBorder.none),
          ),
        ),
      ),
    );
    if (result != null && result != value) onSave(result);
  }

  Future<void> _showList(BuildContext context, String title, List<String> items, {String? footer}) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (ctx) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        if (items.isEmpty) Text(ctx.tr('None'), style: TextStyle(color: ctx.colors.textMuted)),
        for (final item in items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: SelectableText(item, style: const TextStyle(fontFamily: monoFont, fontFamilyFallback: monoFallback, fontSize: 13.5)),
          ),
        if (footer != null) ...[
          const SizedBox(height: 12),
          Text(footer, style: TextStyle(fontSize: 13, color: ctx.colors.textMuted)),
        ],
      ],
    ),
  );
}

/// `noSecretsInDiff` → "No secrets in diff".
String _words(String id) {
  final spaced = id.replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}').replaceAll(RegExp(r'[_\-]+'), ' ').trim().toLowerCase();
  return spaced.isEmpty ? id : spaced[0].toUpperCase() + spaced.substring(1);
}
