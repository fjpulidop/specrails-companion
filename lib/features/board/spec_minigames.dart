import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';

/// Little time-killers shown while a Quick spec is generating. Pure fun, no deps.
class SpecMinigames extends StatefulWidget {
  const SpecMinigames({super.key});
  @override
  State<SpecMinigames> createState() => _SpecMinigamesState();
}

class _SpecMinigamesState extends State<SpecMinigames> {
  int _game = Random().nextInt(2);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, icon: Icon(Icons.bubble_chart), label: AppText('Bubbles')),
              ButtonSegment(value: 1, icon: Icon(Icons.fitness_center), label: AppText('Lifting')),
            ],
            selected: {_game},
            onSelectionChanged: (s) => setState(() => _game = s.first),
            showSelectedIcon: false,
          ),
        ),
        const SizedBox(height: 8),
        Expanded(child: _game == 0 ? const BubblePopGame() : const WeightLiftGame()),
      ],
    );
  }
}

// ─── Bubble popper ───────────────────────────────────────────────────────────

class _Bubble {
  final int id;
  final double fx, fy, size;
  final bool bad;
  final int bornMs;
  _Bubble(this.id, this.fx, this.fy, this.size, this.bad, this.bornMs);
}

class BubblePopGame extends StatefulWidget {
  const BubblePopGame({super.key});
  @override
  State<BubblePopGame> createState() => _BubblePopGameState();
}

class _BubblePopGameState extends State<BubblePopGame> {
  final _rng = Random();
  final List<_Bubble> _bubbles = [];
  int _score = 0;
  int _best = 0;
  int _nextId = 0;
  Timer? _tick;
  static const _lifetimeMs = 2200;

  int get _now => DateTime.now().millisecondsSinceEpoch;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(milliseconds: 90), (_) => _onTick());
  }

  void _onTick() {
    final now = _now;
    _bubbles.removeWhere((b) => now - b.bornMs > _lifetimeMs);
    if (_bubbles.length < 7 && _rng.nextDouble() < 0.45) {
      _bubbles.add(_Bubble(
        _nextId++,
        0.04 + _rng.nextDouble() * 0.84,
        0.04 + _rng.nextDouble() * 0.82,
        38 + _rng.nextDouble() * 30,
        _rng.nextDouble() < 0.18, // ~1 in 6 is a trap
        now,
      ));
    }
    if (mounted) setState(() {});
  }

  void _pop(_Bubble b) {
    setState(() {
      _bubbles.remove(b);
      _score += b.bad ? -5 : 1;
      if (_score < 0) _score = 0;
      if (_score > _best) _best = _score;
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      _scoreBar(context, _score, _best, context.tr('Pop cyan · avoid red ✕')),
      Expanded(
        child: LayoutBuilder(
          builder: (context, c) => Stack(
            children: [
              for (final b in _bubbles)
                Positioned(
                  left: b.fx * (c.maxWidth - b.size),
                  top: b.fy * (c.maxHeight - b.size),
                  child: GestureDetector(
                    onTap: () => _pop(b),
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey(b.id),
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 160),
                      curve: Curves.easeOutBack,
                      builder: (_, v, child) => Transform.scale(scale: v, child: child),
                      child: Container(
                        width: b.size,
                        height: b.size,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: b.bad
                                ? [context.colors.danger.withValues(alpha: 0.9), context.colors.danger.withValues(alpha: 0.45)]
                                : [context.colors.info.withValues(alpha: 0.9), context.colors.primary.withValues(alpha: 0.4)],
                          ),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                        ),
                        child: b.bad ? const Icon(Icons.close, color: Colors.white, size: 20) : null,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ]);
  }
}

// ─── Weight lifting ──────────────────────────────────────────────────────────

class WeightLiftGame extends StatefulWidget {
  const WeightLiftGame({super.key});
  @override
  State<WeightLiftGame> createState() => _WeightLiftGameState();
}

class _WeightLiftGameState extends State<WeightLiftGame> with SingleTickerProviderStateMixin {
  int _level = 1;
  int _reps = 0;
  int _kg = 20;
  int _score = 0;
  int _best = 0;
  late final AnimationController _lift = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));

  // Exponential: each level needs more reps than the last.
  int get _repsNeeded => (4 * pow(1.6, _level - 1)).ceil();

  void _tap() {
    _lift.forward(from: 0);
    setState(() {
      _reps++;
      if (_reps >= _repsNeeded) {
        _score += _kg;
        if (_score > _best) _best = _score;
        _level++;
        _kg += 10;
        _reps = 0;
      }
    });
  }

  @override
  void dispose() {
    _lift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      _scoreBar(context, _score, _best, context.trf('Level {level} · {kg} kg', {'level': _level, 'kg': _kg})),
      Expanded(
        child: GestureDetector(
          onTap: _tap,
          behavior: HitTestBehavior.opaque,
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              AnimatedBuilder(
                animation: _lift,
                builder: (_, child) {
                  final t = _lift.value;
                  final dy = -36 * sin(t * pi); // up then down
                  return Transform.translate(offset: Offset(0, dy), child: child);
                },
                child: Icon(Icons.fitness_center, size: 96, color: context.colors.primary),
              ),
              const SizedBox(height: 28),
              SizedBox(
                width: 220,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: _reps / _repsNeeded,
                    minHeight: 12,
                    backgroundColor: context.colors.surfaceAlt,
                    color: context.colors.success,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(context.trf('{reps} / {needed} reps', {'reps': _reps, 'needed': _repsNeeded}), style: TextStyle(color: context.colors.textMuted, fontSize: 12)),
              const SizedBox(height: 16),
              const AppText('TAP to lift! 💪', style: TextStyle(fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      ),
    ]);
  }
}

// ─── Shared score bar ────────────────────────────────────────────────────────

Widget _scoreBar(BuildContext context, int score, int best, String hint) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(children: [
        Text(context.trf('Score {n}', {'n': score}), style: TextStyle(fontWeight: FontWeight.w700, color: context.colors.primary)),
        const SizedBox(width: 12),
        Text(context.trf('Best {n}', {'n': best}), style: TextStyle(fontSize: 12, color: context.colors.textMuted)),
        const Spacer(),
        Flexible(child: Text(hint, textAlign: TextAlign.right, style: TextStyle(fontSize: 11, color: context.colors.textMuted), overflow: TextOverflow.ellipsis)),
      ]),
    );
