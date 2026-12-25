import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/spec_models.dart';
import '../../widgets/adaptive.dart';
import 'spec_actions.dart';
import 'spec_ui.dart';
import 'spec_words.dart';
import 'spec_repositories.dart';

/// An Intent in the person's hands, before it is saved as a Spec: they correct
/// it, accept each criterion the agent worded, answer the open questions or
/// leave them to the agent, settle what a fresh reader marked, and save it.
class SpecIntentEditor extends ConsumerStatefulWidget {
  final String projectId;
  final SpecStanding standing;
  const SpecIntentEditor({super.key, required this.projectId, required this.standing});

  @override
  ConsumerState<SpecIntentEditor> createState() => _SpecIntentEditorState();
}

class _SpecIntentEditorState extends ConsumerState<SpecIntentEditor> {
  String? _busy;

  String get _pid => widget.projectId;
  SpecRecord get _record => widget.standing.record;
  int get _id => _record.id;

  Future<void> _run(String name, Future<void> Function() action) async {
    if (_busy != null) return;
    setState(() => _busy = name);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _edit(String name, Map<String, Object?> patch) => _run(name, () => runSpecAction(context, ref, _pid, (repo) => repo.edit(_pid, _id, patch)));

  /// A text that reached the phone with the computer's paths taken out is not
  /// the whole text: changing it here would write it back without them.
  bool _locked(String text) {
    if (!holdsRedaction(text)) return false;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(context.tr('This text names places of your computer that the phone does not see. Change it on Desktop.'))));
    return true;
  }

  Future<void> _item(String name, {String? criterion, String? text, bool? judgement, bool remove = false, int? question, String? answer, bool delegated = false}) => _run(
    name,
    () => runSpecAction(context, ref, _pid, (repo) => repo.item(_pid, _id, criterion: criterion, text: text, judgement: judgement, remove: remove, question: question, answer: answer, delegated: delegated)),
  );

  Future<void> _editText(String field, String title, String current, {String? hint}) async {
    if (_locked(current)) return;
    final text = await askSpecText(context, title: title, initial: current, hint: hint, action: context.tr('Save'), most: field == 'title' ? mostTitle : mostText);
    if (text == null || text == current || !mounted) return;
    await _edit(field, {field: text});
  }

  Future<void> _editLines(String field, String title, List<String> current, {String? hint}) async {
    if (_locked(current.join('\n'))) return;
    final text = await askSpecText(context, title: title, initial: current.join('\n'), hint: hint, action: context.tr('Save'), minLines: 3, allowEmpty: true, most: mostList);
    if (text == null || !mounted) return;
    final lines = {for (final line in text.split('\n')) if (line.trim().isNotEmpty) line.trim()}.toList();
    await _edit(field, {field: lines});
  }

  Future<void> _addCriterion() async {
    final draft = await askSpecCriterion(context, title: context.tr('Add a criterion'), action: context.tr('Add it'));
    if (draft == null || !mounted) return;
    await _item('add', text: draft.text, judgement: draft.judgement);
  }

  /// A coverage mark asks for a criterion that is not there: adding it answers the mark.
  Future<void> _addFromMark(ReaderMark mark) async {
    final suggested = mark.suggestion ?? '';
    final draft = await askSpecCriterion(context, title: context.tr('Add a criterion'), text: holdsRedaction(suggested) ? '' : suggested, action: context.tr('Add it'));
    if (draft == null || !mounted) return;
    await _run('mark:${mark.id}', () async {
      final added = await runSpecAction(context, ref, _pid, (repo) => repo.item(_pid, _id, text: draft.text, judgement: draft.judgement));
      if (added == null || !mounted) return;
      await runSpecAction(context, ref, _pid, (repo) => repo.dismiss(_pid, _id, mark.id));
    });
  }

  Future<void> _editCriterion(SpecCriterion criterion) async {
    if (_locked(criterion.text)) return;
    final draft = await askSpecCriterion(context, title: context.trf('Criterion {id}', {'id': criterion.id}), text: criterion.text, judgement: criterion.judgement, action: context.tr('Save'));
    if (draft == null || !mounted) return;
    final text = draft.text == criterion.text ? null : draft.text;
    final judgement = draft.judgement == criterion.judgement ? null : draft.judgement;
    if (text == null && judgement == null) return;
    await _item(criterion.id, criterion: criterion.id, text: text, judgement: judgement);
  }

  /// A question the reader asked: the person answers it, and it becomes one of the open questions.
  Future<void> _answerMark(ReaderMark mark) async {
    final answer = await askSpecText(context, title: mark.text, initial: '', hint: context.tr('Your answer'), action: context.tr('Save'));
    if (answer == null || answer.trim().isEmpty || !mounted) return;
    await _run('mark:${mark.id}', () => runSpecAction(context, ref, _pid, (repo) => repo.answerMark(_pid, _id, mark.id, answer: answer.trim())));
  }

  Future<void> _answer(int index, SpecQuestion question) async {
    final answer = await askSpecText(context, title: question.question, initial: question.answer ?? '', hint: context.tr('Your answer'), action: context.tr('Save'));
    if (answer == null || !mounted) return;
    await _item('answer', question: index, answer: answer);
  }

  Widget _field(String label, String value, {required String placeholder, required VoidCallback onTap, required String keyName}) {
    final c = context.colors;
    return Pressable(
      key: ValueKey('spec-intent-$keyName'),
      onTap: _busy == null ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(label.toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: .6, color: c.textMuted))),
            Icon(holdsRedaction(value) ? Icons.lock_outline : Icons.edit_outlined, size: 15, color: c.textMuted),
          ]),
          const SizedBox(height: 3),
          Text(value.isEmpty ? placeholder : value, style: TextStyle(fontSize: 15, height: 1.4, color: value.isEmpty ? c.textMuted : c.textPrimary)),
        ]),
      ),
    );
  }

  Widget _mark(ReaderMark mark, {SpecCriterion? criterion}) {
    final c = context.colors;
    final suggestion = mark.suggestion;
    return Container(
      key: ValueKey('spec-mark-${mark.id}'),
      margin: const EdgeInsets.only(top: 6, bottom: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Color.alphaBlend(c.warning.withValues(alpha: .07), c.surface), borderRadius: BorderRadius.circular(12), border: Border.all(color: c.warning.withValues(alpha: .4))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(context.tr("Reader's mark"), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.warning)),
        const SizedBox(height: 3),
        Text(mark.text, style: TextStyle(fontSize: 14, height: 1.35, color: c.textPrimary)),
        if (suggestion != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${context.tr('Suggested:')} $suggestion', style: TextStyle(fontSize: 14, height: 1.35, color: c.textMuted))),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (suggestion != null && criterion != null)
            SpecButton(
              context.tr('Use the suggestion'),
              key: ValueKey('spec-mark-use-${mark.id}'),
              filled: true,
              onPressed: _busy == null && !holdsRedaction(suggestion) ? () => _item(mark.id, criterion: criterion.id, text: suggestion) : null,
            )
          else if (mark.about == 'coverage')
            SpecButton(context.tr('Add as a criterion'), key: ValueKey('spec-mark-add-${mark.id}'), busy: _busy == 'mark:${mark.id}', onPressed: _busy == null ? () => _addFromMark(mark) : null)
          else if (mark.about == 'question') ...[
            SpecButton(context.tr('Answer'), key: ValueKey('spec-mark-answer-${mark.id}'), filled: true, busy: _busy == 'mark:${mark.id}', onPressed: _busy == null ? () => _answerMark(mark) : null),
            SpecButton(
              context.tr('Leave it to the agent'),
              key: ValueKey('spec-mark-delegate-${mark.id}'),
              busy: _busy == 'delegate:${mark.id}',
              onPressed: _busy == null ? () => _run('delegate:${mark.id}', () => runSpecAction(context, ref, _pid, (repo) => repo.answerMark(_pid, _id, mark.id, delegated: true))) : null,
            ),
          ],
          SpecButton(
            context.tr('It is fine as it is'),
            key: ValueKey('spec-mark-dismiss-${mark.id}'),
            busy: _busy == 'dismiss:${mark.id}',
            onPressed: _busy == null ? () => _run('dismiss:${mark.id}', () => runSpecAction(context, ref, _pid, (repo) => repo.dismiss(_pid, _id, mark.id))) : null,
          ),
        ]),
      ]),
    );
  }

  Widget _criterion(SpecCriterion criterion, List<ReaderMark> marks) {
    final c = context.colors;
    return Padding(
      key: ValueKey('spec-intent-criterion-${criterion.id}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 34, child: Padding(padding: const EdgeInsets.only(top: 2), child: Text(criterion.id, style: TextStyle(fontSize: 12, color: c.textMuted, fontFamily: monoFont, fontFamilyFallback: monoFallback)))),
          // A phone is narrow: the wording gets the whole width, and its decision sits under it.
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Pressable(
                onTap: _busy == null ? () => _editCriterion(criterion) : null,
                child: Text(criterion.text, style: TextStyle(fontSize: 15, height: 1.4, color: c.textPrimary)),
              ),
              const SizedBox(height: 4),
              Row(children: [
                Expanded(
                  child: Text(
                    [context.tr(criterion.judgement ? 'For you to judge' : 'Can be checked'), if (!criterion.accepted) context.tr('Worded by the agent')].join(' · '),
                    style: TextStyle(fontSize: 12, height: 1.3, color: c.textMuted),
                  ),
                ),
                const SizedBox(width: 8),
                if (criterion.accepted)
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.check_circle, size: 16, color: c.success),
                    const SizedBox(width: 4),
                    Text(context.tr('Accepted'), style: TextStyle(fontSize: 12, color: c.textMuted)),
                  ])
                else
                  SpecButton(
                    context.tr('Accept'),
                    key: ValueKey('spec-intent-accept-${criterion.id}'),
                    busy: _busy == 'accept:${criterion.id}',
                    onPressed: _busy == null ? () => _run('accept:${criterion.id}', () => runSpecAction(context, ref, _pid, (repo) => repo.accept(_pid, _id, criteria: [criterion.id]))) : null,
                  ),
              ]),
            ]),
          ),
          IconButton(
            key: ValueKey('spec-intent-remove-${criterion.id}'),
            visualDensity: VisualDensity.compact,
            tooltip: context.trf('Remove {id}', {'id': criterion.id}),
            icon: Icon(Icons.close, size: 18, color: c.textMuted),
            onPressed: _busy == null ? () => _item('remove', criterion: criterion.id, remove: true) : null,
          ),
        ]),
        for (final mark in marks) Padding(padding: const EdgeInsets.only(left: 34), child: _mark(mark, criterion: criterion)),
      ]),
    );
  }

  Widget _question(int index, SpecQuestion question) {
    final c = context.colors;
    final answer = question.answer;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 2), child: Icon(question.settled ? Icons.check_circle_outline : Icons.help_outline, size: 16, color: question.settled ? c.success : c.warning)),
          const SizedBox(width: 8),
          Expanded(child: Text(question.question, style: TextStyle(fontSize: 15, height: 1.4, color: c.textPrimary))),
        ]),
        if (answer != null || question.delegated)
          Padding(
            padding: const EdgeInsets.only(left: 24, top: 2),
            child: Text(answer ?? context.tr('Left to the agent: it will decide and record why.'), style: TextStyle(fontSize: 14, height: 1.35, color: c.textMuted)),
          ),
        Padding(
          padding: const EdgeInsets.only(left: 24, top: 6),
          child: Wrap(spacing: 8, children: [
            SpecButton(context.tr(answer == null ? 'Answer' : 'Edit'), key: ValueKey('spec-intent-answer-$index'), filled: !question.settled, onPressed: _busy == null ? () => _answer(index, question) : null),
            if (!question.settled) SpecButton(context.tr('You decide'), key: ValueKey('spec-intent-delegate-$index'), onPressed: _busy == null ? () => _item('delegate', question: index, delegated: true) : null),
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final record = _record;
    final criteria = record.activeCriteria;
    final marks = record.openMarks;
    final loose = [for (final m in marks) if (m.criterionId == null || !criteria.any((cr) => cr.id == m.criterionId)) m];
    final gaps = intentGaps(record, buildable: widget.standing.repositories.length);
    final pending = [for (final cr in criteria) if (!cr.accepted) cr.id];
    return Column(
      key: const ValueKey('spec-intent-editor'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _field(context.tr('Title'), record.title, placeholder: context.tr('One line that names it'), keyName: 'title', onTap: () => _editText('title', context.tr('Title'), record.title, hint: context.tr('One line that names it'))),
        _field(context.tr('Problem'), record.problem, placeholder: context.tr('Why this is worth doing'), keyName: 'problem', onTap: () => _editText('problem', context.tr('Problem'), record.problem, hint: context.tr('Why this is worth doing'))),
        _field(context.tr('Outcome'), record.outcome, placeholder: context.tr('What will be true when it is done'), keyName: 'outcome', onTap: () => _editText('outcome', context.tr('Outcome'), record.outcome, hint: context.tr('What will be true when it is done'))),
        SpecHeading(context.tr('Criteria')),
        Text(context.tr('Each one, something anyone can look at and answer yes or no.'), style: TextStyle(fontSize: 13, color: c.textMuted)),
        if (pending.length > 1)
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SpecButton(
                countWords(context, pending.length, 'Accept the {count} pending', 'Accept the {count} pending|many'),
                key: const ValueKey('spec-intent-accept-all'),
                icon: Icons.done_all,
                busy: _busy == 'accept-all',
                onPressed: _busy == null ? () => _run('accept-all', () => runSpecAction(context, ref, _pid, (repo) => repo.accept(_pid, _id))) : null,
              ),
            ),
          ),
        for (final criterion in criteria) _criterion(criterion, [for (final m in marks) if (m.criterionId == criterion.id) m]),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(key: const ValueKey('spec-intent-add-criterion'), onPressed: _busy == null ? _addCriterion : null, icon: const Icon(Icons.add, size: 18), label: Text(context.tr('Add a criterion'))),
        ),
        if (record.openQuestions.isNotEmpty) ...[
          SpecHeading(context.tr('Open questions')),
          Text(context.tr('Answer each one, or leave it to the agent.'), style: TextStyle(fontSize: 13, color: c.textMuted)),
          for (final (index, question) in record.openQuestions.indexed) _question(index, question),
        ],
        if (loose.isNotEmpty) ...[
          SpecHeading(context.tr('What a fresh reader marked')),
          for (final mark in loose) _mark(mark),
        ],
        const SizedBox(height: 8),
        SpecRepositoriesSection(pid: _pid, standing: widget.standing),
        _field(context.tr('Constraints'), record.constraints.join('\n'), placeholder: context.tr('What has to be respected: technique, compatibility, style'), keyName: 'constraints', onTap: () => _editLines('constraints', context.tr('Constraints'), record.constraints, hint: context.tr('One per line'))),
        _field(context.tr('Out of scope'), record.outOfScope.join('\n'), placeholder: context.tr('What is not to be touched'), keyName: 'out-of-scope', onTap: () => _editLines('outOfScope', context.tr('Out of scope'), record.outOfScope, hint: context.tr('One per line'))),
        const Divider(height: 28),
        if (gaps.isNotEmpty) ...[
          Text(context.tr('Before it can be saved'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.textMuted)),
          const SizedBox(height: 4),
          for (final gap in gaps) SpecLine(key: ValueKey('spec-intent-gap-${gap.kind}'), icon: Icons.radio_button_unchecked, color: c.warning, text: intentGapText(context, gap)),
        ] else
          Text(
            context.tr(!record.read
                ? 'Nothing is missing. Saving it first shows it to a fresh reader, who has not seen this conversation.'
                : widget.standing.unread
                ? 'Nothing is missing. Saving it first shows a fresh reader what changed since it was read.'
                : 'Nothing is missing and a fresh reader has read it.'),
            key: const ValueKey('spec-intent-ready'),
            style: TextStyle(fontSize: 14, height: 1.35, color: c.textMuted),
          ),
        const SizedBox(height: 12),
        Row(children: [
          if (record.read) ...[
            Expanded(
              child: SpecButton(
                context.tr(_busy == 'check' ? 'Reading…' : 'Check with a fresh reader'),
                key: const ValueKey('spec-intent-check'),
                busy: _busy == 'check',
                onPressed: _busy == null && criteria.isNotEmpty ? () => _run('check', () => runSpecAction(context, ref, _pid, (repo) => repo.check(_pid, _id))) : null,
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: SpecButton(
              context.tr(_busy == 'save' ? 'Saving…' : 'Save as Spec'),
              key: const ValueKey('spec-intent-save'),
              filled: true,
              busy: _busy == 'save',
              onPressed: _busy == null && gaps.isEmpty ? () => _run('save', () => runSpecAction(context, ref, _pid, (repo) => repo.save(_pid, _id))) : null,
            ),
          ),
        ]),
      ],
    );
  }
}
