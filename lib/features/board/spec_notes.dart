import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mission_models.dart' show MobileCapabilities;
import '../../data/mission_providers.dart';
import '../../widgets/common.dart';
import '../deliveries/decision_flow.dart' show mcpFailureText;

/// One note on a spec for its next launch (an addendum), as Desktop keeps it.
class SpecNote {
  final String ref;
  final String body;
  final String? title;

  /// open (rides into the next launch), applied (a launch took it), dismissed.
  final String status;
  const SpecNote({required this.ref, required this.body, required this.status, this.title});

  static SpecNote? fromMcp(Object? raw) {
    if (raw is! Map || raw['ref'] is! String) return null;
    return SpecNote(ref: raw['ref'] as String, body: '${raw['body'] ?? ''}', status: '${raw['status'] ?? 'open'}', title: raw['title'] is String ? raw['title'] as String : null);
  }
}

/// A spec's notes for its next launch (`specrails_specs` addenda): what to
/// change or keep in mind, read by the agent when the spec runs again. Add
/// one, set one aside (dismiss) or bring it back (reopen). Applied notes
/// stay listed, quieter, as history.
class SpecNotes extends ConsumerStatefulWidget {
  final String projectId;
  final int specId;
  const SpecNotes({super.key, required this.projectId, required this.specId});
  @override
  ConsumerState<SpecNotes> createState() => _SpecNotesState();
}

class _SpecNotesState extends ConsumerState<SpecNotes> {
  List<SpecNote>? _notes;
  bool _busy = false;

  Map<String, dynamic> get _spec => {'ref': '${widget.specId}', 'project': widget.projectId};

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    final client = ref.read(mcpClientProvider);
    if (client == null) return;
    final env = await client.read('specrails_specs', {'action': 'get', ..._spec, 'fields': ['addenda']});
    if (!mounted) return;
    final raw = env.data['addenda'];
    setState(() => _notes = [for (final n in (raw is List ? raw : const [])) ?SpecNote.fromMcp(n)]);
  }

  Future<void> _run(Map<String, dynamic> args, String done) async {
    final client = ref.read(mcpClientProvider);
    if (client == null || _busy) return;
    setState(() => _busy = true);
    final env = await client.call('specrails_specs', args);
    if (!mounted) return;
    setState(() => _busy = false);
    HapticFeedback.selectionClick();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(env.ok ? context.tr(done) : mcpFailureText(context, env))));
    if (env.ok) await _load();
  }

  Future<void> _add() async {
    if (demoGuard(context, ref)) return;
    final body = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.surface,
      builder: (_) => const _NoteSheet(),
    );
    if (body == null || !mounted) return;
    await _run({'action': 'addendum_add', ..._spec, 'body': body}, 'Note added for the next launch');
  }

  @override
  Widget build(BuildContext context) {
    final caps = ref.watch(mobileCapabilitiesProvider).value;
    final canAdd = caps?.canMcp('specrails_specs', 'addendum_add') ?? false;
    final notes = _notes;
    if (notes == null || (notes.isEmpty && !canAdd)) return const SizedBox.shrink();
    final c = context.colors;
    final open = notes.where((n) => n.status == 'open').toList();
    final past = notes.where((n) => n.status != 'open').toList();
    return Column(
      key: const ValueKey('spec-notes'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 32),
        Row(children: [
          Expanded(child: Text(context.tr('Notes for the next launch').toUpperCase(), style: TextStyle(fontSize: 11, color: c.textMuted, letterSpacing: .6))),
          if (canAdd)
            TextButton.icon(
              key: const ValueKey('spec-note-add'),
              onPressed: _busy ? null : _add,
              icon: const Icon(Icons.add, size: 18),
              label: AppText('Add a note'),
            ),
        ]),
        if (notes.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: AppText('Tell the agent what to change the next time this spec runs.', style: TextStyle(color: c.textMuted, fontSize: 14)),
          ),
        for (final n in open) _note(context, n, caps),
        for (final n in past) _note(context, n, caps),
      ],
    );
  }

  Widget _note(BuildContext context, SpecNote n, MobileCapabilities? caps) {
    final c = context.colors;
    final open = n.status == 'open';
    final canDismiss = open && (caps?.canMcp('specrails_specs', 'addendum_dismiss') ?? false);
    final canReopen = !open && (caps?.canMcp('specrails_specs', 'addendum_reopen') ?? false);
    final status = switch (n.status) { 'applied' => 'Applied', 'dismissed' => 'Set aside', _ => null };
    return Container(
      key: ValueKey('spec-note-${n.ref}'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
      decoration: BoxDecoration(color: c.surfaceAlt, borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (n.title != null) Text(n.title!, style: TextStyle(fontWeight: FontWeight.w600, color: open ? c.textPrimary : c.textMuted)),
            Text(n.body, style: TextStyle(fontSize: 15, height: 1.35, color: open ? c.textPrimary : c.textMuted)),
            if (status != null) Padding(padding: const EdgeInsets.only(top: 4), child: AppText(status, style: TextStyle(fontSize: 12, color: c.textMuted))),
          ]),
        ),
        if (canDismiss)
          IconButton(
            key: ValueKey('spec-note-dismiss-${n.ref}'),
            tooltip: context.tr('Set aside'),
            icon: Icon(Icons.close, size: 18, color: c.textMuted),
            onPressed: _busy ? null : () => _run({'action': 'addendum_dismiss', 'ref': n.ref, 'project': widget.projectId}, 'Note set aside'),
          )
        else if (canReopen)
          IconButton(
            key: ValueKey('spec-note-reopen-${n.ref}'),
            tooltip: context.tr('Use again'),
            icon: Icon(Icons.undo, size: 18, color: c.textMuted),
            onPressed: _busy ? null : () => _run({'action': 'addendum_reopen', 'ref': n.ref, 'project': widget.projectId}, 'Note back for the next launch'),
          ),
      ]),
    );
  }
}

/// The note's words (the sheet owns its field while it slides away).
class _NoteSheet extends StatefulWidget {
  const _NoteSheet();
  @override
  State<_NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends State<_NoteSheet> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppText('Note for the next launch', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        AppText('The agent reads it the next time this spec runs.', style: TextStyle(color: context.colors.textMuted)),
        const SizedBox(height: 14),
        TextField(
          key: const ValueKey('spec-note-text'),
          controller: _text,
          autofocus: true,
          minLines: 3,
          maxLines: 8,
          maxLength: 4000,
          decoration: InputDecoration(hintText: context.tr('What should change?')),
        ),
        const SizedBox(height: 8),
        ValueListenableBuilder(
          valueListenable: _text,
          builder: (_, value, _) => FilledButton(
            key: const ValueKey('spec-note-save'),
            onPressed: value.text.trim().isEmpty ? null : () => Navigator.pop(context, value.text.trim()),
            child: AppText('Add note'),
          ),
        ),
      ],
    ),
  );
}
