import 'package:intl/intl.dart';
import '../core/localization.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/theme.dart';
import '../data/cloud/cloud_providers.dart';
import '../data/connection_manager.dart';
import '../data/providers.dart';

/// A rail's identity on Desktop. It is NOT its position in the list: Desktop
/// keeps every other rail's index when one is deleted, so the list has gaps.
/// Everything sent back to Desktop (launch, stop, rename, assign…) uses this.
int railIndexOf(Map<String, dynamic> rail) => (rail['railIndex'] as num).toInt();

/// The rail with that Desktop index, or null once it is gone.
Map<String, dynamic>? railAt(List<Map<String, dynamic>> rails, int railIndex) {
  for (final rail in rails) {
    if (railIndexOf(rail) == railIndex) return rail;
  }
  return null;
}

/// Display label for a rail: the user-given name (synced with Specrails Desktop)
/// rendered as "Rail {name}", or the default "Rail N" when unnamed.
String railLabel(Map<String, dynamic> rail) {
  final name = (rail['name'] as String?)?.trim();
  return (name != null && name.isNotEmpty) ? 'Rail $name' : 'Rail ${railIndexOf(rail) + 1}';
}

/// Demo-mode action guard. Call at the top of every mutating action handler:
/// returns true (and shows the demo notice) when the app runs on fake data,
/// in which case the caller must bail out without performing the action.
bool demoGuard(BuildContext context, WidgetRef ref) {
  if (!ref.read(demoModeProvider)) return false;
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: AppText(
        'Demo mode — actions are disabled. Pair with Specrails Desktop to run the real thing.',
      ),
    ),
  );
  return true;
}

/// Small coloured status chip (job/ticket status).
class StatusPill extends StatelessWidget {
  final String status;
  const StatusPill(this.status, {super.key});
  @override
  Widget build(BuildContext context) {
    final c = statusColor(context, status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
      ),
      child: AppText(
        statusLabel(status),
        style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// A run or spec state in words ("In progress", not "in_progress"); an
/// unknown state keeps Desktop's word, with underscores as spaces.
String statusLabel(String status) => switch (status) {
  'todo' || 'to_do' || 'open' => 'To Do',
  'in_progress' || 'in-progress' => 'In progress',
  'done' || 'completed' || 'closed' => 'Done',
  'running' => 'Running',
  'queued' || 'pending' => 'Queued',
  'failed' || 'error' => 'Failed',
  'canceled' || 'cancelled' => 'Cancelled',
  'blocked' => 'Blocked',
  'review' || 'in_review' || 'on_review' => 'In review',
  'paused' => 'Paused',
  _ => status.replaceAll('_', ' '),
};

/// Live connection indicator backed by the ConnectionManager link stream.
/// In demo mode it shows a static amber "Demo" chip instead.
class LinkPill extends ConsumerWidget {
  const LinkPill({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(demoModeProvider)) {
      return Padding(
        padding: EdgeInsets.only(right: 12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.science_outlined,
              size: 13,
              color: context.colors.warning,
            ),
            SizedBox(width: 5),
            AppText(
              'Demo',
              style: TextStyle(color: context.colors.warning, fontSize: 12),
            ),
          ],
        ),
      );
    }
    if (ref.watch(sourceProvider) == DataSource.cloud) {
      return LinkIndicator(state: ref.watch(cloudLinkProvider), onRetry: () => ref.read(cloudProvider.notifier).refresh());
    }
    final mgr = ref.watch(connectionManagerProvider);
    if (mgr == null) return const SizedBox.shrink();
    final state = ref.watch(steadyLinkProvider).asData?.value ?? mgr.currentLink;
    final isSilent = ref.watch(silentLinkProvider).asData?.value ?? mgr.isSilent;
    return LinkIndicator(
      state: isSilent && state == LinkState.online ? LinkState.reconnecting : state,
      onRetry: () => ref.read(reconnectControllerProvider)?.retryNow(verify: true),
    );
  }
}

/// The link to Desktop as a traffic light, no words: a green dot when live,
/// a spinner while it connects, a red dot when it is down (tap to retry).
/// The words stay for VoiceOver and a long press.
class LinkIndicator extends StatelessWidget {
  final LinkState state;
  final VoidCallback? onRetry;
  const LinkIndicator({super.key, required this.state, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (label, color) = switch (state) {
      LinkState.online => ('Live', c.success),
      LinkState.connecting => ('Connecting', c.warning),
      LinkState.reconnecting => ('Reconnecting', c.warning),
      LinkState.offline => ('Offline · tap to reconnect', c.danger),
      LinkState.revoked => ('Revoked', c.danger),
    };
    final busy = state == LinkState.connecting || state == LinkState.reconnecting;
    final retry = state == LinkState.offline ? onRetry : null;
    final Widget mark = busy
        ? SizedBox(
            key: const ValueKey('link-spinner'),
            width: 14,
            height: 14,
            child: isApple(context)
                ? CupertinoActivityIndicator(radius: 7, color: color)
                : CircularProgressIndicator(strokeWidth: 2, color: color),
          )
        : Container(
            key: ValueKey('link-dot-${state.name}'),
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              // A soft halo, so the light reads as lit, not as a stain.
              boxShadow: [BoxShadow(color: color.withValues(alpha: .45), blurRadius: 6)],
            ),
          );
    return Semantics(
      label: context.tr(label),
      button: retry != null,
      excludeSemantics: true,
      child: Tooltip(
        message: context.tr(label),
        triggerMode: retry == null ? TooltipTriggerMode.tap : TooltipTriggerMode.longPress,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: retry,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(scale: Tween(begin: .6, end: 1.0).animate(animation), child: child),
                ),
                child: mark,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String message;
  const EmptyState({super.key, required this.icon, required this.message});
  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 44, color: context.colors.textMuted),
        const SizedBox(height: 12),
        AppText(message, style: TextStyle(color: context.colors.textMuted)),
      ],
    ),
  );
}

/// Wraps an AsyncValue with consistent loading/error/empty handling and pull-to-
/// refresh by invalidating the supplied provider.
class AsyncList<T> extends StatelessWidget {
  final AsyncValue<List<T>> value;
  final Widget Function(List<T> items) builder;
  final Future<void> Function() onRefresh;
  final String emptyMessage;
  final IconData emptyIcon;
  const AsyncList({
    super.key,
    required this.value,
    required this.builder,
    required this.onRefresh,
    this.emptyMessage = 'Nothing here yet',
    this.emptyIcon = Icons.inbox_outlined,
  });
  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: value.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(
          children: [
            const SizedBox(height: 120),
            EmptyState(icon: Icons.cloud_off, message: '${context.tr('Could not load.')}\n$e'),
          ],
        ),
        data: (items) => items.isEmpty
            ? ListView(
                children: [
                  const SizedBox(height: 120),
                  EmptyState(icon: emptyIcon, message: emptyMessage),
                ],
              )
            : builder(items),
      ),
    );
  }
}

String shortCost(double? usd) =>
    usd == null ? '—' : '\$${usd.toStringAsFixed(usd < 1 ? 3 : 2)}';


/// What goes over something that scrolls: it clears in its first points, and from there it is solid.
class FadesOut extends CustomPainter {
  final Color color;
  const FadesOut(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final fade = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color.withValues(alpha: 0), color]);
    canvas.drawRect(Offset.zero & size, Paint()..shader = fade.createShader(Rect.fromLTWH(0, 0, size.width, 20)));
  }

  @override
  bool shouldRepaint(FadesOut old) => old.color != color;
}

/// What goes by over something that stays: while there is more of it below, it fades there. [color]: what is behind.
class GoesBy extends StatefulWidget {
  final Color color;
  final Widget child;
  const GoesBy({super.key, required this.color, required this.child});

  @override
  State<GoesBy> createState() => _GoesByState();
}

class _GoesByState extends State<GoesBy> {
  bool _hasMore = false;

  bool _reads(ScrollMetrics now) {
    final hasMore = now.extentAfter > 1;
    if (hasMore != _hasMore) setState(() => _hasMore = hasMore);
    return false;
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (told) => told.depth == 0 && _reads(told.metrics),
          child: NotificationListener<ScrollUpdateNotification>(
            onNotification: (told) => told.depth == 0 && _reads(told.metrics),
            child: SingleChildScrollView(primary: false, child: widget.child),
          ),
        ),
        if (_hasMore) Positioned(left: 0, right: 0, bottom: 0, height: 20, child: IgnorePointer(child: CustomPaint(painter: FadesOut(widget.color)))),
      ]);
}

/// Keeps reading content at a comfortable width on tablets (centred, top-aligned),
/// and clear of the notch of a phone on its side.
class ReadableWidth extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  const ReadableWidth({super.key, required this.child, this.maxWidth = 760});
  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
        ),
      );
}


/// US dollars in the app language's number format (\$4.50, 4,50 US\$…).
String formatUsd(BuildContext context, num value) =>
    NumberFormat.simpleCurrency(name: 'USD', locale: Localizations.localeOf(context).languageCode).format(value);

/// How long something took, in whole seconds as Desktop rounds them: both say the same.
Duration nearestSecond(int ms) => Duration(seconds: ms < 0 ? 0 : (ms / 1000).round());

/// The link to Desktop as a halo around a capsule (the mission header's
/// pill): green when live, red when down, and while it connects an amber
/// light runs round the edge like a spinner. A change of state sends one
/// pulse out from the edge, so the eye catches it. [state] null: no halo.
class LinkHalo extends StatefulWidget {
  final LinkState? state;

  /// The agent is at work, which a screen reader hears here; it is seen by the halo of the message box.
  final bool working;
  final Widget child;
  const LinkHalo({super.key, required this.state, this.working = false, required this.child});
  @override
  State<LinkHalo> createState() => _LinkHaloState();
}

class _LinkHaloState extends State<LinkHalo> with TickerProviderStateMixin {
  late final AnimationController _spin;
  late final AnimationController _pulse;

  bool get _busy => widget.state == LinkState.connecting || widget.state == LinkState.reconnecting;

  /// With less motion the light is steady, and no picture is made for nothing.
  bool? _still;

  @override
  void initState() {
    super.initState();
    _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
    _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (still == _still) return;
    _still = still;
    _sync();
  }

  @override
  void didUpdateWidget(covariant LinkHalo old) {
    super.didUpdateWidget(old);
    if (old.state != widget.state) _sync();
  }

  void _sync() {
    if (_busy && !_still!) {
      if (!_spin.isAnimating) _spin.repeat();
    } else {
      _spin.stop();
    }
    // On arrival too: the status dot of the screen before grows into the halo.
    if (widget.state != null && !_still!) _pulse.forward(from: 0);
  }

  @override
  void dispose() {
    _spin.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    if (state == null) return widget.child;
    final c = context.colors;
    final color = switch (state) {
      LinkState.online => c.success,
      LinkState.connecting || LinkState.reconnecting => c.warning,
      LinkState.offline || LinkState.revoked => c.danger,
    };
    final label = switch (state) {
      LinkState.online => widget.working ? 'Live · the agent is working' : 'Live',
      LinkState.connecting => 'Connecting',
      LinkState.reconnecting => 'Reconnecting',
      LinkState.offline => 'Offline',
      LinkState.revoked => 'Revoked',
    };
    final reduce = MediaQuery.of(context).disableAnimations;
    return Semantics(
      label: context.tr(label),
      child: Tooltip(
        message: context.tr(label),
        triggerMode: TooltipTriggerMode.manual,
        excludeFromSemantics: true,
        child: AnimatedBuilder(
          animation: Listenable.merge([_spin, _pulse]),
          child: widget.child,
          builder: (context, child) => CustomPaint(
            foregroundPainter: _HaloPainter(
              color: color,
              spin: _busy && !reduce ? _spin.value : null,
              pulse: reduce ? 0 : _pulse.value,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _HaloPainter extends CustomPainter {
  final Color color;

  /// 0…1 while connecting (where the running light is); null when steady.
  final double? spin;
  final double pulse;

  /// 0…1 while a question is out (how swollen the light is); null when still.
  final double? breath;

  /// The outline's corners; null: a capsule.
  final BorderRadius? radius;

  /// The whole halo's opacity (it fades in and out).
  final double opacity;
  _HaloPainter({required this.color, required this.spin, required this.pulse, this.breath, this.radius, this.opacity = 1});

  @override
  void paint(Canvas canvas, Size size) {
    if (opacity <= 0) return;
    final rect = (Offset.zero & size).deflate(.75);
    final shape = radius == null ? RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2)) : radius!.toRRect(rect);
    Paint stroke(double width, {double alpha = 1, Shader? shader, double blur = 0}) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = color.withValues(alpha: alpha * opacity)
      ..shader = shader
      ..maskFilter = blur > 0 ? MaskFilter.blur(BlurStyle.normal, blur) : null;
    if (spin == null && breath != null) {
      // The light brightens and fades back, like a breath. It stays within
      // ~6 px of what it goes round, so nothing cuts it.
      final b = breath!;
      canvas.drawRRect(shape, stroke(3 + b, alpha: .12 + .26 * b, blur: 1.8 + .8 * b));
      canvas.drawRRect(shape, stroke(1.2 + .3 * b, alpha: .5 + .25 * b));
    } else if (spin == null) {
      canvas.drawRRect(shape, stroke(3, alpha: .16, blur: 2)); // a soft glow
      canvas.drawRRect(shape, stroke(1.2, alpha: .6));
    } else {
      // A faint track, and a light running round it.
      canvas.drawRRect(shape, stroke(1.2, alpha: .18));
      final runner = SweepGradient(
        colors: [color.withValues(alpha: 0), color, color.withValues(alpha: 0)],
        stops: const [0, .5, 1],
        transform: GradientRotation(spin! * 2 * 3.141592653589793),
      ).createShader(rect);
      canvas.drawRRect(shape, stroke(3, alpha: .5, shader: runner, blur: 2));
      canvas.drawRRect(shape, stroke(1.4, shader: runner));
    }
    if (pulse > 0 && pulse < 1) {
      final grown = shape.inflate(6 * pulse);
      canvas.drawRRect(grown, stroke(1.2, alpha: (1 - pulse) * .45));
    }
  }

  @override
  bool shouldRepaint(_HaloPainter old) =>
      old.color != color || old.spin != spin || old.pulse != pulse || old.breath != breath || old.radius != radius || old.opacity != opacity;
}

/// A halo round any shape, in one colour: it fades in, breathes while
/// [breathing], holds still when it stops, and fades out when [visible] turns
/// false.
class BreathingHalo extends StatefulWidget {
  final Color color;
  final bool visible, breathing;
  final BorderRadius radius;
  final Widget child;
  const BreathingHalo({super.key, required this.color, required this.visible, required this.breathing, required this.radius, required this.child});
  @override
  State<BreathingHalo> createState() => _BreathingHaloState();
}

class _BreathingHaloState extends State<BreathingHalo> with TickerProviderStateMixin {
  late final AnimationController _breathe;
  late final AnimationController _fade;

  /// With less motion the light is steady, and no picture is made for nothing.
  bool? _still;

  @override
  void initState() {
    super.initState();
    _breathe = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));
    _fade = AnimationController(vsync: this, duration: const Duration(milliseconds: 380), value: widget.visible ? 1 : 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (still == _still) return;
    _still = still;
    _sync();
  }

  @override
  void didUpdateWidget(covariant BreathingHalo old) {
    super.didUpdateWidget(old);
    if (old.visible != widget.visible || old.breathing != widget.breathing) _sync();
  }

  void _sync() {
    if (widget.visible) {
      _fade.forward();
    } else {
      _fade.reverse();
    }
    if (_still!) {
      _breathe
        ..stop()
        ..value = 0;
    } else if (widget.visible && widget.breathing) {
      if (!_breathe.isAnimating) _breathe.repeat(reverse: true);
    } else {
      // Settle to the steady light rather than stopping mid-breath.
      _breathe.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    }
  }

  @override
  void dispose() {
    _breathe.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.of(context).disableAnimations;
    return AnimatedBuilder(
      animation: Listenable.merge([_breathe, _fade]),
      child: widget.child,
      builder: (context, child) => CustomPaint(
        foregroundPainter: _HaloPainter(
          color: widget.color,
          spin: null,
          pulse: 0,
          breath: reduce ? 0 : Curves.easeInOut.transform(_breathe.value),
          radius: widget.radius,
          opacity: Curves.easeOut.transform(_fade.value),
        ),
        child: child,
      ),
    );
  }
}

/// Whether the person has text selected somewhere (a message, a passage
/// across messages). While it holds, horizontal swipes (the side menu, Back)
/// stay still, so dragging a selection never breaks it.
final textSelectionActive = ValueNotifier<bool>(false);

/// A navigation swipe in progress, for the buttons that show where it goes:
/// toward 1 it is Back (the menu button folds into a back chevron), toward −1
/// Forward (the header pill's "…" folds into a forward one); 0 at rest.
final navigationMorph = ValueNotifier<double>(0);
