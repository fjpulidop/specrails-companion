import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../data/intent_card.dart';
import '../../data/intent_providers.dart';
import 'intent_card_parts.dart';
import 'spec_ui.dart' show hasLittleRoom;

// What the person has had in front of a card. What went by under their finger, or is further down than what they see,
// they have not.

/// How many things of a card are new where they cannot see them. Around the card, that looks for them, and its gesture, that says it.
class OutOfSight extends InheritedNotifier<ValueNotifier<int>> {
  const OutOfSight({super.key, required super.notifier, required super.child});

  static int of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<OutOfSight>()?.notifier?.value ?? 0;
  static void tell(BuildContext context, int count) => context.getInheritedWidgetOfExactType<OutOfSight>()?.notifier?.value = count;
}

/// Something that a card says of an Intent, or of the order of a plan, and that they have not had in front.
/// [at]: what says it on the card. Null: it is said over the buttons, always in sight.
typedef Unread = ({AgreeTo of, CardPart part, GlobalKey? at});

extension on Unread {
  /// It is new, and where they cannot see it. How many dangers there are is said apart.
  bool get isNewsBelow => !isCareful(part.key) && !isInSight;

  /// Most of it is in sight, or what is seen of it fills half of what there is to see.
  bool get isInSight {
    if (at == null) return true;
    final box = at!.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return false;
    final frame = RenderAbstractViewport.maybeOf(box) as RenderBox?;
    if (frame == null) return true;
    final top = box.localToGlobal(Offset.zero, ancestor: frame).dy, height = box.size.height, room = frame.size.height;
    return min(top + height, room) - max(top, 0) >= min(height * .6, room / 2);
  }
}

/// The state of a card: where each part of it is, and what of it they have had in front, which is what has been in sight for a second.
mixin InSight<T extends ConsumerStatefulWidget> on ConsumerState<T> implements AgreeCard {
  static const _every = Duration(milliseconds: 250), _aLook = 4;
  final _places = <String, GlobalKey>{};
  Timer? _eyes;
  var _looks = const <(AgreeTo, CardPart), int>{};

  GlobalKey placeOf(String part) => _places.putIfAbsent(part, GlobalKey.new);

  /// What is not as they last had it in front, in the order of the card.
  List<Unread> get unread;

  @override
  void dispose() {
    _eyes?.cancel();
    super.dispose();
  }

  /// Looks for what is new, now and for as long as there is something.
  void look() {
    final left = unread;
    OutOfSight.tell(context, {for (final one in left) if (one.isNewsBelow) one.at}.length);
    if (left.isEmpty) {
      _eyes?.cancel();
      _eyes = null;
    } else {
      _eyes ??= Timer.periodic(_every, (_) => _see());
    }
  }

  void _see() {
    final awake = WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed, looks = <(AgreeTo, CardPart), int>{};
    if (awake == AppLifecycleState.resumed && (ModalRoute.isCurrentOf(context) ?? true)) {
      for (final one in unread.where((one) => one.isInSight)) {
        final looked = (_looks[(one.of, one.part)] ?? 0) + 1;
        looked < _aLook ? looks[(one.of, one.part)] = looked : ref.read(hadInFrontProvider(one.of).notifier).see([one.part]);
      }
    }
    _looks = looks;
    look();
  }

  /// They are told that something of [to] is not as they had it in front, and taken there: from now on it [says] that. A
  /// danger further down still has to be in sight.
  void told(AgreeTo to, CardSays says) {
    final left = {for (final one in unread) if (one.of == to && isCareful(one.part.key) && one.at != null) one.part.key};
    ref.read(hadInFrontProvider(to).notifier).now({for (final MapEntry(:key, :value) in says.entries) if (!left.contains(key)) key: value});
  }

  @override
  void goToLater() {}

  @override
  void goToUnseen() {
    if (unread.where((one) => one.isNewsBelow).firstOrNull?.at case final at?) showPlace(at);
  }

  @override
  void goToCareful() {
    final all = [for (final MapEntry(key: part, value: place) in _places.entries) if (isCareful(part) && place.currentContext != null) place];
    if (unread.where((one) => isCareful(one.part.key)).firstOrNull?.at ?? all.firstOrNull case final at?) showPlace(at);
  }
}

/// Letters of the gesture at the foot of a card are never larger than this: it shares the screen with the card.
const mostGestureLetters = 1.5;

/// Whether all there is to be [careful] with fits over the buttons, and what the [ways] of building it mean with it, with
/// half of the screen left to read the card. What does not is the last thing on the card, right above them.
bool carefulFits(BuildContext context, Iterable<String> careful, {List<AgreeWay> ways = const []}) {
  final screen = MediaQuery.sizeOf(context), letters = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: mostGestureLetters);
  final width = min<double>(784, screen.width) - MediaQuery.paddingOf(context).horizontal - 46;
  final style = Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 14, height: 1.35);
  // The buttons and a line over them take the rest: in one row where they fit in one.
  var room = screen.height / 2 - (width < 600 ? 160 : 105) * letters.scale(1);
  double heightOf(TextSpan span, double width) {
    final words = TextPainter(text: span, textDirection: Directionality.of(context), textScaler: letters)..layout(maxWidth: width);
    final height = words.height;
    words.dispose();
    return height;
  }

  for (final text in careful) {
    room -= heightOf(TextSpan(text: context.trf('Careful: {text}', {'text': text}), style: style), width - 32) + 10;
  }
  for (final way in ways) {
    room -= heightOf(AgreeWays.span(context, way), width) + 4;
  }
  return room >= 0;
}

/// The same of what the [ways] mean, which give up their place first.
bool waysFit(BuildContext context, Iterable<String> careful, List<AgreeWay> ways) => ways.isNotEmpty && !hasLittleRoom(context) && carefulFits(context, careful, ways: ways);

