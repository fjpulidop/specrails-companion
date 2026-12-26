import 'dart:async';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import '../../core/clock.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import 'agent_activity.dart';
import 'mission_feed.dart';
import 'mission_stage.dart';
import 'status_pills.dart' show shortDuration;
import 'turn_lines.dart' show EverySecond;

/// What a turn says of itself: an interface text with its values, and in how
/// long it would be another one if nothing else happened.
typedef TurnSays = ({String key, Map<String, Object> values, Duration? until});

/// What is said of a turn while it runs: the truth of now, and not the last
/// tool that was called, each word for long enough to be read. (The same as
/// Desktop's, held by the same cases.)
class TurnWatch {
  /// After a call it goes on working, and after a text writing: a model takes most of a second to begin what comes next.
  static const _lingers = Duration(seconds: 1), _quiet = Duration(seconds: 45), _arrives = Duration(seconds: 2);

  /// What it was at when it was last asked, and the last of the two that is over.
  bool _writing = false, _working = false;
  ({String key, DateTime at})? _over;
  final _said = ReadableWord();

  /// Some words came, and were seen at once.
  void wrote(DateTime at) => _over = (key: 'Writing…', at: at);

  /// [sentAt]: when the message that it answers left, while nobody has said that it arrived.
  TurnSays says(MissionFeed feed, {required bool writing, bool stopping = false, bool away = false, DateTime? sentAt, required DateTime now}) =>
      _said.after(_now(feed, writing: writing, stopping: stopping, away: away, sentAt: sentAt, now: now), now);

  TurnSays _now(MissionFeed feed, {required bool writing, required bool stopping, required bool away, required DateTime? sentAt, required DateTime now}) {
    TurnSays say(String key, [Duration? until, Map<String, Object> values = const {}]) => (key: key, values: values, until: until);
    final turn = feed.turn, works = turn?.works ?? false;
    if (_writing && !writing) _over = (key: 'Writing…', at: now);
    if (_working && !works) _over = (key: 'Working…', at: now);
    _writing = writing;
    _working = works;
    if (stopping) return say('Stopping…');
    if (away || feed.retrying) return say('Connection lost. Trying again…');
    // Nobody thinks about what has not arrived yet.
    if (sentAt != null && !(feed.lastNews?.isAfter(sentAt) ?? false)) {
      final left = _arrives - now.difference(sentAt);
      return left <= Duration.zero ? say('Sending…') : say('Thinking…', left);
    }
    final quiet = writing || feed.lastNews == null ? null : _quiet - now.difference(feed.lastNews!);
    if (quiet != null && quiet <= Duration.zero) return say(works ? 'Still working…' : 'Still thinking…');
    if (works) {
      // Where the work has no line of its own, this is the only place that says what it is.
      final activity = turn!.call == null ? null : agentActivity(turn.call!.tool);
      return activity == null ? say('Working…', quiet) : say(activity.key, quiet, activity.values);
    }
    if (writing) return say('Writing…');
    // Between two calls, or two pieces of text, it does not go to another word and back.
    if (_over case (:final key, :final at)? when now.difference(at) < _lingers) return say(key, _lingers - now.difference(at));
    // Nobody asked it anything: its sub-agents finished, and it looks at what they bring.
    return say(turn == null || turn.mine ? 'Thinking…' : 'Agent is reviewing background results…', quiet);
  }
}

/// What comes and goes before the word that is there could be read is not said.
class ReadableWord {
  static const _read = Duration(milliseconds: 700);

  /// What the person has just asked for, or has to know at once.
  static const _atOnce = {'Stopping…', 'Connection lost. Trying again…'};
  ({TurnSays word, DateTime since})? _there;

  /// What is said at [at], when [now] is what is true.
  TurnSays after(TurnSays now, DateTime at) {
    final there = _there;
    if (there != null && there.word.key == now.key && mapEquals(there.word.values, now.values)) return now;
    final left = there == null ? Duration.zero : there.since.add(_read).difference(at);
    if (left <= Duration.zero || _atOnce.contains(now.key)) {
      _there = (word: now, since: at);
      return now;
    }
    final until = now.until;
    return (key: there!.word.key, values: there.word.values, until: until == null || until > left ? left : until);
  }
}

/// The state of the turn and how long it has been, as one line.
class TurnStatus extends StatefulWidget {
  final MissionFeed feed;
  final MissionStage stage;

  /// The person asked it to stop, and it has not yet; the link with the
  /// computer is lost.
  final bool stopping, away;

  /// When the message that it answers left, while nobody has said that it arrived.
  final DateTime? sentAt;
  final TextStyle style;
  const TurnStatus({super.key, required this.feed, required this.stage, required this.style, this.stopping = false, this.away = false, this.sentAt});
  @override
  State<TurnStatus> createState() => _TurnStatusState();
}

class _TurnStatusState extends State<TurnStatus> {
  final _watch = TurnWatch();
  Timer? _next;

  /// Its last words come out when the turn is already over: the clock goes on until then.
  DateTime? _since;

  @override
  void initState() {
    super.initState();
    widget.stage.cameAtOnce.addListener(_wrote);
  }

  void _wrote() => setState(() => _watch.wrote(timeNow()));

  @override
  void dispose() {
    widget.stage.cameAtOnce.removeListener(_wrote);
    _next?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(valueListenable: widget.stage.writing, builder: (context, writing, _) => _line(context, writing: writing));

  Widget _line(BuildContext context, {required bool writing}) {
    _since = widget.feed.turn?.since ?? _since;
    final says = _watch.says(widget.feed, writing: writing, stopping: widget.stopping, away: widget.away, sentAt: widget.sentAt, now: timeNow());
    _next?.cancel();
    _next = says.until == null
        ? null
        : Timer(says.until! + const Duration(milliseconds: 1), () {
            if (mounted) setState(() {});
          });
    final words = context.trf(says.key, says.values);
    return Semantics(
      label: words,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Flexible(child: Text(words, maxLines: 2, overflow: TextOverflow.ellipsis, style: widget.style)),
          EverySecond(
            since: _since,
            builder: (context, gone) => gone == null || gone.inSeconds < 1
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(shortDuration(gone), style: widget.style.copyWith(fontWeight: FontWeight.w400, color: context.colors.textMuted, fontFeatures: const [FontFeature.tabularFigures()])),
                  ),
          ),
        ],
      ),
    );
  }
}
