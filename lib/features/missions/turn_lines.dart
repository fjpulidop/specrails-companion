import 'dart:async';
import 'dart:math';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/clock.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mission_models.dart';
import '../../widgets/technical_details.dart';
import 'agent_activity.dart';
import 'model_picker.dart' show providerLabel;
import 'status_pills.dart' show LiveDot, shortDuration;

/// Builds again on each second that goes by from [since], and never while it
/// is null or the page is not seen.
class EverySecond extends StatefulWidget {
  final DateTime? since;

  /// With the whole seconds that have gone by.
  final Widget Function(BuildContext context, Duration? gone) builder;
  const EverySecond({super.key, required this.since, required this.builder});
  @override
  State<EverySecond> createState() => _EverySecondState();
}

class _EverySecondState extends State<EverySecond> with WidgetsBindingObserver {
  Timer? _next;

  /// The computer that says when it began may be a little ahead of this phone.
  Duration? get _gone {
    final since = widget.since;
    if (since == null) return null;
    final gone = timeNow().difference(since);
    return gone.isNegative ? Duration.zero : gone;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _wait();
  }

  @override
  void didUpdateWidget(EverySecond old) {
    super.didUpdateWidget(old);
    if (widget.since != old.since) _wait();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (mounted) setState(_wait);
  }

  void _wait() {
    _next?.cancel();
    _next = null;
    final gone = _gone, state = WidgetsBinding.instance.lifecycleState;
    if (gone == null || state == AppLifecycleState.hidden || state == AppLifecycleState.paused) return;
    // When the second is over: none is skipped, and none stays for two.
    _next = Timer(Duration(milliseconds: 1000 - gone.inMilliseconds % 1000), () {
      if (mounted) setState(_wait);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _next?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gone = _gone;
    return widget.builder(context, gone == null ? null : Duration(seconds: gone.inSeconds));
  }
}

/// How far the lines between the bubbles are from the edge: their mark is under
/// the bubbles' own margin, and their words where the words of a bubble begin.
const _mark = 14.0;

/// Some words of a line, in the colour that says what they are.
typedef _Words = List<({String text, Color? tone})>;

/// One kind of work, alone and several.
const workKinds = {
  'read': (one: 'read 1 file', many: 'read {n} files'),
  'search': (one: 'searched 1 time', many: 'searched {n} times'),
  'edit': (one: 'edited 1 file', many: 'edited {n} files'),
  'run': (one: 'ran 1 command', many: 'ran {n} commands'),
  'web': (one: 'checked the web 1 time', many: 'checked the web {n} times'),
  'agent': (one: 'used 1 sub-agent', many: 'used {n} sub-agents'),
  'app': (one: '1 step in Specrails', many: '{n} steps in Specrails'),
  'tool': (one: 'used 1 tool', many: 'used {n} tools'),
};

/// What the agent did between two things it said: `Read 4 files · ran 3
/// commands · 1 failed · 34s`, and while a call runs, which one. It is the same
/// element from the first call to the end of the conversation, as tall open as
/// closed. When it does not fit in two lines some kinds are left out, never
/// what failed nor the time.
class WorkLine extends StatefulWidget {
  final TurnWork work;

  /// The call that runs, the newest of them.
  final MissionCall? now;
  const WorkLine({super.key, required this.work, this.now});
  @override
  State<WorkLine> createState() => _WorkLineState();
}

class _WorkLineState extends State<WorkLine> {
  /// As tall as it has been, at this width and this size of text.
  double _tall = 0;
  (double, TextScaler)? _measured;

  String _count(({String one, String many}) words, int n) => n == 1 ? context.tr(words.one) : context.trf(words.many, {'n': n});

  @override
  Widget build(BuildContext context) => EverySecond(since: widget.work.running > 0 ? widget.now?.since : null, builder: _line);

  Widget _line(BuildContext context, Duration? gone) {
    final c = context.colors, work = widget.work, now = widget.now;
    final running = work.running > 0 && now != null, lasted = work.startedAt == null ? null : work.endedAt?.difference(work.startedAt!);
    final kinds = <_Words>[
      for (final one in work.did)
        [
          (
            text: [
              _count(workKinds[one.kind] ?? workKinds['tool']!, one.n),
              if (one.added > 0) '+${one.added}',
              if (one.removed > 0) '−${one.removed}',
            ].join(' '),
            tone: null,
          ),
        ],
    ];
    final label = running ? agentActivity(now.tool, kind: now.kind) : null;
    final rest = <_Words>[
      if (work.asked > 0) [(text: _count((one: '1 asked for your OK', many: '{n} asked for your OK'), work.asked), tone: null)],
      // The only colour of the line, so what failed is found in a long conversation.
      if (work.failed > 0) [(text: _count((one: '1 failed', many: '{n} failed'), work.failed), tone: c.danger)],
      if (label != null)
        [
          (text: context.trf(label.key, label.values), tone: c.textPrimary),
          if (work.running > 1) (text: ' +${work.running - 1}', tone: null),
          if (gone != null && gone.inSeconds >= 2) (text: '  ${shortDuration(gone)}', tone: null),
        ]
      else if (lasted != null && lasted.inSeconds >= 1)
        [(text: shortDuration(lasted), tone: null)],
    ];
    final said = [
      for (final words in [...kinds, ...rest.take(rest.length - (label == null ? 0 : 1))]) words.map((one) => one.text).join(),
      // The clock of a call is seen, not said each second.
      if (label != null) rest.last.first.text,
    ];
    return Semantics(
      label: _capital(said.join(', ')),
      excludeSemantics: true,
      // What is copied of a conversation is what was said in it.
      child: SelectionContainer.disabled(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Mark(running ? const LiveDot(size: 5) : _Dot(work.failed > 0 ? c.danger : c.textMuted)),
              Expanded(child: LayoutBuilder(builder: (context, box) => _fitted(context, kinds, rest, box.maxWidth))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fitted(BuildContext context, List<_Words> kinds, List<_Words> rest, double width) {
    final painter = TextPainter(textDirection: Directionality.of(context), textScaler: MediaQuery.textScalerOf(context), maxLines: 2);
    var kept = kinds.length;
    late TextSpan span;
    while (true) {
      span = _span(context, [
        ...kinds.take(kept),
        if (kept < kinds.length) [(text: '…', tone: null)],
        ...rest,
      ]);
      painter
        ..text = span
        ..layout(maxWidth: width);
      if (!painter.didExceedMaxLines || kept == 0) break;
      kept--;
    }
    final measured = (width, painter.textScaler);
    _tall = measured == _measured ? max(_tall, painter.height) : painter.height;
    _measured = measured;
    painter.dispose();
    return ConstrainedBox(constraints: BoxConstraints(minHeight: _tall), child: Text.rich(span));
  }

  TextSpan _span(BuildContext context, List<_Words> parts) => TextSpan(
    // As it is drawn: the font and the spacing of what is around it count in how much fits.
    style: DefaultTextStyle.of(context).style.merge(_lineStyle(context)),
    children: [
      for (final (at, words) in parts.indexed) ...[
        if (at > 0) const TextSpan(text: ' · '),
        for (final (index, one) in words.indexed)
          // A kind is read whole: the line is cut between two of them.
          TextSpan(text: (at == 0 && index == 0 ? _capital(one.text) : one.text).replaceAll(' ', '\u00a0'), style: one.tone == null ? null : TextStyle(color: one.tone)),
      ],
    ],
  );
}

String _capital(String text) => text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

TextStyle _lineStyle(BuildContext context) => TextStyle(fontSize: 13, height: 1.35, color: context.colors.textMuted, fontFeatures: const [FontFeature.tabularFigures()]);

/// How a turn ended, in words: `You stopped it`, `Claude could not be started`…
/// A way of ending that this app does not know yet is told by what is sure of it.
String turnEndWords(BuildContext context, TurnEnd end) {
  final isNamed = end.provider != null, provider = {'provider': providerLabel(end.provider ?? '')};
  return switch (end.code) {
    'stopped' => context.tr('You stopped it'),
    'stop_unconfirmed' => context.tr('It did not answer when asked to stop, and may have gone on'),
    'closed' => context.tr('Specrails was closed while the agent was answering'),
    'not_installed' when isNamed => context.trf('{provider} is not installed', provider),
    'not_started' when isNamed => context.trf('{provider} could not be started', provider),
    'exited' when isNamed => context.trf('{provider} closed before it finished', provider),
    'no_network' when isNamed => context.trf('Connection to {provider} lost', provider),
    'service_down' when isNamed => context.trf('{provider}’s service failed. Try again in a while.', provider),
    'signed_out' when isNamed => context.trf('{provider} asks you to sign in', provider),
    'limit' when isNamed => context.trf('{provider} usage limit reached', provider),
    'refused' when isNamed => context.trf('{provider} declined to answer this', provider),
    'no_answer' => context.tr('It ended without an answer'),
    'budget' => context.tr('The time or the spend set for this Spec was used up'),
    'specrails_failure' => context.tr('Specrails itself kept failing'),
    'other_computer' => context.tr('Another computer went on with it'),
    'other_mission' => context.tr('Another mission went on with it'),
    'provider_inactivity' => context.tr('The provider stopped responding for too long, so the turn ended. Send your message again to continue.'),
    'tool_inactivity' => context.tr('A tool ran too long without any provider activity, so the turn ended. Send your message again to continue, or ask the agent to split the step.'),
    'policy_unenforceable' when isNamed => context.trf('{provider} can’t turn sub-agents off. Enable “Allow sub-agents” in this project’s settings, or use another provider for this mission.', provider),
    // Desktop does not know why either.
    'other' when end.failed => context.tr('The agent turn failed.'),
    _ when !end.failed => context.tr('Stopped'),
    _ => context.tr('The agent could not finish'),
  };
}

/// The end of a turn that did not end by itself, with the provider's own words under it, folded.
class TurnEndLine extends StatelessWidget {
  final TurnEnd end;

  /// Told when they are opened: what is under them moves down.
  final VoidCallback? onOpen;
  const TurnEndLine({super.key, required this.end, this.onOpen});

  /// Some of them are whole sentences, with their full stop.
  static final _isSentence = RegExp(r'[.。]$');

  @override
  Widget build(BuildContext context) {
    final c = context.colors, apple = isApple(context), lasted = end.lasted;
    final words = turnEndWords(context, end), isSentence = _isSentence.hasMatch(words);
    final time = lasted != null && lasted.inSeconds >= 1 ? shortDuration(lasted) : null;
    final tone = end.failed ? c.danger : c.textMuted;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Mark(
            // As far from the words as the marks of the other lines, which are smaller.
            Transform.translate(
              offset: const Offset(-3.5, 0),
              child: Icon(
                end.failed ? (apple ? CupertinoIcons.exclamationmark_circle : Icons.error_outline) : (apple ? CupertinoIcons.stop_circle : Icons.stop_circle_outlined),
                size: 13,
                color: tone,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  label: [words, ?time].join(isSentence ? ' ' : ', '),
                  excludeSemantics: true,
                  // What is copied of a conversation is what was said in it.
                  child: SelectionContainer.disabled(child: Text([words, ?time].join(isSentence ? ' ' : ' · '), style: _lineStyle(context).copyWith(color: tone))),
                ),
                if (end.detail case final detail?) TechnicalDetails(text: detail, onOpen: onOpen),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  final Color color;
  const _Dot(this.color);
  @override
  Widget build(BuildContext context) => Container(width: 5, height: 5, decoration: BoxDecoration(color: color, shape: BoxShape.circle));
}

/// The mark of a line, in the middle of its first line whatever the size of the text.
class _Mark extends StatelessWidget {
  final Widget child;
  const _Mark(this.child);
  @override
  Widget build(BuildContext context) => SizedBox(width: _mark, height: MediaQuery.textScalerOf(context).scale(13) * 1.35, child: Center(child: child));
}
