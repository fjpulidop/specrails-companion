import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_order_providers.dart' show missionComputerProvider;
import '../../data/cloud/cloud_orders.dart' show OrderPlace;
import '../../data/mcp_client.dart';
import '../../data/schedule_models.dart';
import '../../data/schedule_providers.dart';
import '../../data/spec_repository.dart' show SpecRepository;
import '../../widgets/adaptive.dart';
import '../../widgets/common.dart';
import '../../widgets/decision_flow.dart';
import '../cloud/order_words.dart' show orderComputer, placeSeenWords;
import 'schedule_screen.dart' show ScheduleBox, unreadWords;

enum _Act { add, change, move, proposal }

/// What the form is opened for.
class ScheduleForm {
  final _Act _act;

  /// The ones that are chosen already.
  final List<String> refs;

  /// The Spec that it was opened from: it, or the chain that it goes with, is chosen.
  final ({String projectId, int specId})? about;
  final ScheduleStart? start;
  final ScheduleList? _list;
  final ScheduleRow? _row;

  /// The card that is being accepted with changes.
  final ({String mission, String card})? _card;

  /// Leaves Specs for an hour; from a list, for its own.
  const ScheduleForm.add({this.refs = const [], this.about, this.start}) : _act = _Act.add, _list = null, _row = null, _card = null;

  /// The hour and the limits of a whole list.
  const ScheduleForm.change(ScheduleList list, ScheduleStart this.start) : _act = _Act.change, refs = const [], about = null, _list = list, _row = null, _card = null;

  /// One of them, to another hour.
  const ScheduleForm.move(ScheduleRow row, ScheduleStart this.start) : _act = _Act.move, refs = const [], about = null, _list = null, _row = row, _card = null;

  /// What the agent of a mission proposed, with something else in it.
  const ScheduleForm.proposal({required String mission, required String card, required this.refs, this.start}) : _act = _Act.proposal, about = null, _list = null, _row = null, _card = (mission: mission, card: card);

  String get _title => switch (_act) { _Act.change => 'Change time and limits', _Act.move => 'Move to another time', _ => 'Schedule' };
  bool get _choosesSpecs => _act == _Act.add || _act == _Act.proposal;
}

/// True when it was done.
Future<bool> openScheduleForm(BuildContext context, ScheduleForm form) async => await pushScreen<bool>(context, (_) => ScheduleFormScreen(form)) == true;

class ScheduleFormScreen extends ConsumerStatefulWidget {
  final ScheduleForm form;
  const ScheduleFormScreen(this.form, {super.key});

  @override
  ConsumerState<ScheduleFormScreen> createState() => _ScheduleFormScreenState();
}

class _ScheduleFormScreenState extends ConsumerState<ScheduleFormScreen> {
  late final Set<String> _chosen = {...widget.form.refs};
  late ScheduleStart? _start = widget.form.start;
  late bool _hasSpend = _start?.spendUsd != null;
  late final _spend = TextEditingController(text: _start?.spendUsd == null ? '' : _amount(_start!.spendUsd!));
  final _query = TextEditingController();
  bool _busy = false, _seesNotYet = false, _isAbout = false;

  ScheduleForm get _form => widget.form;
  static String _amount(double value) => value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toStringAsFixed(2);
  double? get _spendUsd => double.tryParse(_spend.text.trim().replaceAll(',', '.'));

  @override
  void dispose() {
    _spend.dispose();
    _query.dispose();
    super.dispose();
  }

  void _set(ScheduleStart start, {bool withLimits = false}) => setState(() {
    _start = start;
    if (!withLimits) return;
    _hasSpend = start.spendUsd != null;
    _spend.text = start.spendUsd == null ? '' : _amount(start.spendUsd!);
  });

  /// What is pressed is what was read here: nothing more is asked, unless it changed meanwhile.
  Future<void> _send(ScheduleStart start) async {
    if (demoGuard(context, ref)) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    final form = _form, isHourKept = form._act == _Act.change && start.at == form.start?.at, on = ref.read(schedulePlaceProvider)?.id;
    final options = {if (!isHourKept) 'at': start.at, 'until': start.until, 'keepFree': start.keepFree, 'spendUsd': _hasSpend ? _spendUsd : null};
    final args = switch (form._act) {
      _Act.proposal => {'action': 'card_decide', 'ref': 'mission:${form._card!.mission}', 'cardId': form._card.card, 'decision': 'approve', 'options': {...options, 'refs': _chosen.toList()}},
      _Act.add => {'action': 'schedule', 'refs': _chosen.toList(), 'options': {'op': 'add', ...options}, 'on': ?on},
      _Act.change => {'action': 'schedule', 'ref': form._list!.ref, 'options': {'op': 'set', ...options}, 'on': ?on},
      _Act.move => {'action': 'schedule', 'refs': [form._row!.ref], 'options': {'op': 'move', ...options}, 'on': ?on},
    };
    try {
      final offer = McpOffer(id: 'schedule.${form._act.name}', label: context.tr(form._title), tool: form._act == _Act.proposal ? 'specrails_missions' : SpecRepository.tool, args: args);
      final done = await runMcpOffer(context, ref, offer, sure: true);
      if (done?.ok == true && mounted) Navigator.pop(context, true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickStart(ScheduleChoices choices, ScheduleStart current) async {
    final picked = await _pickOne(context, context.tr('Starts'), [
      for (final start in choices.starts) (label: start.label, under: start.aside, isIt: start.at == current.at),
      (label: context.tr('Another day or time…'), under: null, isIt: !choices.starts.any((start) => start.at == current.at)),
    ]);
    if (picked == null || !mounted) return;
    // A list brings its limits: what joins it goes with them.
    if (picked < choices.starts.length) return _set(choices.starts[picked], withLimits: choices.starts[picked].ref != null || _form._choosesSpecs);
    final day = choices.days.length < 2 ? 0 : await _pickOne(context, context.tr('Day'), [for (final day in choices.days) (label: day.label, under: null, isIt: false)]);
    if (day == null || !mounted || choices.days.isEmpty) return;
    final time = await _pickTime(context.tr('Start time'), const TimeOfDay(hour: 23, minute: 30));
    if (time == null || !mounted) return;
    _set(current.copyWith(at: '${choices.days[day].day}T${_typed(time)}', label: '${choices.days[day].label}, ${time.format(context)}'));
  }

  Future<void> _pickUntil(ScheduleStart current) async {
    final parts = current.until.split(':').map(int.tryParse).toList();
    final time = await _pickTime(context.tr('Nothing starts after'), TimeOfDay(hour: parts.firstOrNull ?? 7, minute: parts.elementAtOrNull(1) ?? 0));
    if (time != null && mounted) _set(current.copyWith(until: _typed(time), untilLabel: time.format(context)));
  }

  Future<void> _pickShare(ScheduleChoices choices, ScheduleStart current) async {
    final picked = await _pickOne(context, context.tr('Leave free of my plan'), [for (final share in choices.shares) (label: share.label, under: null, isIt: share.value == current.keepFree)]);
    if (picked != null && mounted) _set(current.copyWith(keepFree: () => choices.shares[picked].value));
  }

  Future<void> _pickPlace(List<OrderPlace> places, OrderPlace current) async {
    if (!await pickSchedulePlace(context, ref, places, current) || !mounted) return;
    // What can be chosen, and the hours with something already, are of each computer.
    setState(() {
      _chosen.clear();
      _start = null;
    });
  }

  static String _typed(TimeOfDay time) => '${'${time.hour}'.padLeft(2, '0')}:${'${time.minute}'.padLeft(2, '0')}';

  Future<TimeOfDay?> _pickTime(String title, TimeOfDay from) {
    if (!isApple(context)) return showTimePicker(context: context, initialTime: from, helpText: title);
    var time = from;
    return showModalBottomSheet<TimeOfDay>(
      context: context,
      useSafeArea: true,
      backgroundColor: context.colors.surface,
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
            child: Row(children: [
              Expanded(child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))),
              TextButton(onPressed: () => Navigator.pop(ctx, time), child: Text(context.tr('Done'))),
            ]),
          ),
          SizedBox(
            height: 216,
            child: CupertinoDatePicker(
              mode: CupertinoDatePickerMode.time,
              use24hFormat: MediaQuery.alwaysUse24HourFormatOf(context),
              initialDateTime: DateTime(2000, 1, 1, from.hour, from.minute),
              onDateTimeChanged: (at) => time = TimeOfDay(hour: at.hour, minute: at.minute),
            ),
          ),
        ]),
      ),
    );
  }

  List<Widget> _specs(ScheduleChoices choices) {
    final c = context.colors, said = _query.text.trim().toLowerCase();
    final shown = [for (final one in choices.ready) if (said.isEmpty || '${one.name} ${one.line}'.toLowerCase().contains(said)) one];
    return [
      _Label(context.tr('Which Specs')),
      if (choices.ready.length > 8)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: TextField(key: const ValueKey('schedule-search'), controller: _query, onChanged: (_) => setState(() {}), decoration: InputDecoration(hintText: context.tr('Search by number or title'), prefixIcon: const Icon(Icons.search, size: 20))),
        ),
      if (choices.ready.isEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Text(choices.empty, style: TextStyle(fontSize: 15, height: 1.4, color: c.textMuted))),
      if (shown.isNotEmpty)
        ScheduleBox([
          for (final one in shown)
            CheckboxListTile(
              key: ValueKey('schedule-choice-${one.ref}'),
              value: _chosen.contains(one.ref),
              onChanged: _busy ? null : (on) => setState(() => on == true ? _chosen.add(one.ref) : _chosen.remove(one.ref)),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              horizontalTitleGap: 6,
              title: Text(one.name, style: TextStyle(fontSize: 16, height: 1.3, color: c.textPrimary)),
              subtitle: Text.rich(
                TextSpan(text: one.line, children: [if (one.why != null) TextSpan(text: '\n${one.why}', style: TextStyle(color: c.warning))]),
                style: TextStyle(fontSize: 13.5, height: 1.35, color: c.textMuted),
              ),
            ),
        ]),
      if (choices.notYet.isNotEmpty) ...[
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const ValueKey('schedule-not-yet'),
            onPressed: () => setState(() => _seesNotYet = !_seesNotYet),
            icon: Icon(_seesNotYet ? Icons.expand_less : Icons.expand_more, size: 18),
            iconAlignment: IconAlignment.end,
            style: TextButton.styleFrom(foregroundColor: c.textMuted, padding: const EdgeInsets.symmetric(horizontal: 4)),
            label: Text(context.trf('Not yet: {count}', {'count': choices.notYet.length})),
          ),
        ),
        if (_seesNotYet)
          for (final one in choices.notYet)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
              child: Text.rich(TextSpan(text: one.name, children: [TextSpan(text: '\n${one.line}', style: TextStyle(fontSize: 13, color: c.textMuted))]), style: TextStyle(fontSize: 14, height: 1.35, color: c.textPrimary)),
            ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(scheduleChoicesProvider), c = context.colors;
    final places = ref.watch(schedulePlacesProvider).value ?? const <OrderPlace>[], place = ref.watch(schedulePlaceProvider);
    // What another computer said is not of the one that they chose now.
    final isOfAnother = place != null && ref.watch(scheduleToldProvider).at != place.id, choices = isOfAnother ? null : read.value;
    ref.watch(missionComputerProvider);
    final start = _start ?? choices?.starts.firstOrNull;
    if (_start == null && start?.spendUsd != null && !_hasSpend) {
      _hasSpend = true;
      _spend.text = _amount(start!.spendUsd!);
    }
    if (_form.about case final about? when choices != null && !_isAbout) {
      _isAbout = true;
      final it = choices.ready.where((one) => one.projectId == about.projectId && one.specs.contains(about.specId)).firstOrNull;
      // Without it, why not is what they look for.
      it == null ? _seesNotYet = true : _chosen.add(it.ref);
    }
    // What was proposed and can no longer be given an hour is not sent.
    if (choices != null && _form._choosesSpecs) _chosen.removeWhere((ref) => !choices.ready.any((one) => one.ref == ref));
    final isWhole = start != null && (!_form._choosesSpecs || _chosen.isNotEmpty) && (!_hasSpend || (_spendUsd ?? 0) > 0);
    // Which Specs can be chosen is of each computer: it goes first. The card of a mission is answered where the mission is.
    final where = [
      if (place != null && _form._act == _Act.add) ...[
        _Label(context.tr('Where')),
        _Field(orderComputer(context, place.name), key: const ValueKey('schedule-place'), onTap: _busy || places.length < 2 ? null : () => _pickPlace(places, place)),
      ],
    ];
    final Widget body;
    if (choices == null || read.isLoading && _start == null && places.length > 1) {
      final why = read.hasError && !(isOfAnother && read.isLoading) ? unreadWords(context, read.error) : null;
      body = why == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(24, 80, 24, 24), children: [
              EmptyState(icon: Icons.cloud_off, message: why.words),
              if (why.again) Center(child: TextButton(onPressed: () => ref.invalidate(scheduleChoicesProvider), child: Text(context.tr('Try again')))),
              ...where,
            ]);
    } else {
      final share = choices.shares.where((one) => one.value == start?.keepFree).firstOrNull;
      body = ListView(key: const ValueKey('schedule-form'), padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        ...where,
        if (_form._choosesSpecs) ..._specs(choices),
        if (_form._row case final row?) ...[_Label(context.tr('Which Specs')), _Field(row.name)],
        if (start != null) ...[
          if (_form._act != _Act.change || _form._list!.isAhead) ...[
            _Label(context.tr('Starts')),
            _Field(start.label, key: const ValueKey('schedule-start'), onTap: _busy ? null : () => _pickStart(choices, start)),
          ],
          _Label(context.tr('Nothing starts after')),
          _Field(start.untilLabel.isEmpty ? start.until : start.untilLabel, key: const ValueKey('schedule-until'), onTap: _busy ? null : () => _pickUntil(start)),
          _Label(context.tr('Leave free of my plan')),
          _Field(share?.label ?? '${start.keepFree} %', key: const ValueKey('schedule-share'), onTap: _busy ? null : () => _pickShare(choices, start), under: share?.text),
          if (_hasSpend) ...[
            _Label(context.tr('Limit in dollars')),
            Row(children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('schedule-spend'),
                  controller: _spend,
                  enabled: !_busy,
                  onChanged: (_) => setState(() {}),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(suffixText: context.tr('USD in all')),
                ),
              ),
              TextButton(onPressed: _busy ? null : () => setState(() { _start = start.copyWith(spendUsd: () => null); _hasSpend = false; _spend.clear(); }), child: Text(context.tr('Remove|limit'))),
            ]),
          ] else
            Align(alignment: AlignmentDirectional.centerStart, child: TextButton(key: const ValueKey('schedule-add-spend'), onPressed: _busy ? null : () => setState(() { _start = start; _hasSpend = true; }), style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)), child: Text(context.tr('Add a limit in dollars too')))),
        ],
        if (choices.awake.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(4, 18, 4, 0), child: Text(choices.awake, style: TextStyle(fontSize: 13, height: 1.4, color: c.textMuted))),
      ]);
    }
    return Scaffold(
      appBar: AppNavBar(title: AppText(_form._title)),
      body: ReadableWidth(child: body),
      bottomNavigationBar: choices == null
          ? null
          : SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + MediaQuery.viewInsetsOf(context).bottom),
                child: FilledButton(
                  key: const ValueKey('schedule-send'),
                  onPressed: isWhole && !_busy ? () => _send(start) : null,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  child: _busy ? SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: c.textMuted)) : Text(context.tr(_form._choosesSpecs ? 'Schedule' : 'Save the changes')),
                ),
              ),
            ),
    );
  }
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.fromLTRB(4, 18, 4, 8), child: Text(text, style: TextStyle(fontSize: 14, color: context.colors.textMuted)));
}

/// One of a few, in a sheet.
Future<int?> _pickOne(BuildContext context, String title, List<({String label, String? under, bool isIt})> choices) => showModalBottomSheet<int>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: context.colors.background,
  builder: (ctx) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppListSection(header: title, children: [
        for (final (i, choice) in choices.indexed)
          AppListTile(
            navigates: false,
            title: Text(choice.label),
            subtitle: choice.under == null || choice.under!.isEmpty ? null : Text(choice.under!),
            trailing: choice.isIt ? Icon(isApple(context) ? CupertinoIcons.checkmark_alt : Icons.check, size: 20) : null,
            onTap: () => Navigator.pop(ctx, i),
          ),
      ]),
    ),
  ),
);

/// Which computer, of the ones that can be asked. True when it is another one now.
Future<bool> pickSchedulePlace(BuildContext context, WidgetRef ref, List<OrderPlace> places, OrderPlace current) async {
  final older = ref.read(scheduleToldProvider).older;
  final picked = await _pickOne(context, context.tr('Where'), [
    for (final place in places) (label: orderComputer(context, place.name), under: older.contains(place.id) ? context.tr('Update Specrails on that computer to schedule from here.') : placeSeenWords(context, place), isIt: place.id == current.id),
  ]);
  if (picked == null || !context.mounted || places[picked].id == current.id) return false;
  ref.read(scheduleComputerProvider.notifier).choose(places[picked].id);
  return true;
}

/// A value, in its box, that is chosen from others.
class _Field extends StatelessWidget {
  final String value;
  final String? under;
  final VoidCallback? onTap;
  const _Field(this.value, {super.key, this.under, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
        button: onTap != null,
        child: Material(
          color: c.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: c.border)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(children: [
                Expanded(child: Text(value, style: TextStyle(fontSize: 16, color: c.textPrimary))),
                if (onTap != null) Icon(isApple(context) ? CupertinoIcons.chevron_down : Icons.expand_more, size: isApple(context) ? 16 : 20, color: c.textMuted),
              ]),
            ),
          ),
        ),
      ),
      if (under != null && under!.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(4, 8, 4, 0), child: Text(under!, style: TextStyle(fontSize: 13.5, height: 1.4, color: c.textMuted))),
    ]);
  }
}
