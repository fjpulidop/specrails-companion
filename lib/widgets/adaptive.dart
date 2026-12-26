import 'dart:async' show Timer;
import 'dart:math' show max;
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsBinding;
import 'package:flutter/services.dart';

import '../core/breakpoints.dart';
import '../core/device.dart';
import '../core/theme.dart';
import 'edge_navigation.dart' show SwipeFixed;
import 'swipe_back_route.dart';

/// The app's chrome in each system's own terms: on Apple devices (native or
/// the web app on them) the iOS navigation bar, tab bar and grouped lists; on
/// Android, Material's. Screens build with these and never pick per platform.

/// One navigation bar per screen. iOS: translucent bar, back chevron with the
/// previous screen's name, centred title (and an optional status line under
/// it, like a chat's "typing…"). Android: a Material top app bar.
class AppNavBar extends StatelessWidget implements PreferredSizeWidget {
  final Widget title;
  final String? subtitle;
  final Color? subtitleColor;
  final List<Widget> actions;

  /// Name of the screen this one came from, shown beside the iOS back chevron.
  final String? previousTitle;

  /// Tapping the title (iOS convention for "details", as in Messages).
  final VoidCallback? onTitleTap;

  /// Tapping the status line under the title (a chat's model): it
  /// then shows a small chevron.
  final VoidCallback? onSubtitleTap;
  final Widget? leading;
  final PreferredSizeWidget? bottom;

  /// No bar of its own: the title and buttons float on the content, which
  /// fades out under them (a chat). The
  /// screen's body runs under it (`extendBodyBehindAppBar`).
  final bool floating;

  const AppNavBar({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    this.actions = const [],
    this.previousTitle,
    this.onTitleTap,
    this.onSubtitleTap,
    this.leading,
    this.bottom,
    this.floating = false,
  });

  /// How far a floating bar fades out under its content: the rest of it, the
  /// status bar and the title line, stays solid.
  static const double fadeBand = 16;

  /// The backdrop a floating bar lays over the content: solid where the status
  /// bar, the title and its status line sit, clearing only in the last
  /// [fadeBand] points. Measured, not a fixed share of the height: with no
  /// status bar above it (a browser tab on Android) a share left the title
  /// line half see-through, the conversation's text showing under it. Large
  /// letters fill the bar, and only the half of the band under it clears.
  static Widget floatingFade(BuildContext context) {
    final b = context.colors.background;
    final band = MediaQuery.textScalerOf(context).scale(1) > 1.1 ? fadeBand / 2 : fadeBand;
    return LayoutBuilder(builder: (context, box) {
      final h = box.maxHeight;
      final solid = h.isFinite && h > band ? (h - band) / h : .62;
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [b, b, b.withValues(alpha: 0)],
            stops: [0, solid, 1],
          ),
        ),
        child: const SizedBox.expand(),
      );
    });
  }

  static bool get _appleBar => appPlatform == TargetPlatform.iOS || appPlatform == TargetPlatform.macOS;

  /// iOS: a 44 pt bar (52 with a status line); Material: 56 (64).
  double get _barHeight => _appleBar ? (subtitle != null ? 52 : 44) : (subtitle != null ? 64 : 56);

  @override
  Size get preferredSize => Size.fromHeight(_barHeight + (floating ? 8 : 0) + (bottom?.preferredSize.height ?? 0));

  Widget _title(BuildContext context, {required bool apple}) {
    final c = context.colors;
    final heading = DefaultTextStyle.merge(
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: apple ? TextAlign.center : TextAlign.start,
      style: TextStyle(fontSize: apple ? 17 : 20, fontWeight: apple ? FontWeight.w600 : FontWeight.w500, color: c.textPrimary, letterSpacing: apple ? -0.4 : 0),
      child: title,
    );
    final body = subtitle == null
        ? heading
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: apple ? CrossAxisAlignment.center : CrossAxisAlignment.start,
            children: [
              heading,
              _subtitleLine(context, apple: apple),
            ],
          );
    if (onTitleTap == null) return body;
    return Semantics(
      button: true,
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTitleTap, child: body),
    );
  }

  Widget _subtitleLine(BuildContext context, {required bool apple}) {
    final c = context.colors;
    final color = subtitleColor ?? c.textMuted;
    final line = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w400)),
        ),
        if (onSubtitleTap != null) ...[
          const SizedBox(width: 2),
          Icon(apple ? CupertinoIcons.chevron_down : Icons.expand_more, size: 11, color: color),
        ],
      ],
    );
    if (onSubtitleTap == null) return line;
    return Semantics(
      button: true,
      child: GestureDetector(
        key: const ValueKey('nav-subtitle'),
        behavior: HitTestBehavior.opaque,
        onTap: onSubtitleTap,
        child: Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: line),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final apple = isApple(context);
    final c = context.colors;
    if (!apple) {
      final appBar = AppBar(
        leading: leading,
        // A split chat has only a small inset here. Material otherwise
        // reserves a full menu button even when it lives in the next pane.
        leadingWidth: switch (leading) {
          SizedBox(:final width) when floating => width,
          _ => null,
        },
        titleSpacing: floating ? 8 : null,
        title: floating ? SwipeFixed(fade: true, child: _title(context, apple: false)) : _title(context, apple: false),
        actions: actions,
        bottom: bottom,
        toolbarHeight: _barHeight,
        backgroundColor: floating ? Colors.transparent : null,
        surfaceTintColor: floating ? Colors.transparent : null,
        elevation: floating ? 0 : null,
        scrolledUnderElevation: floating ? 0 : null,
        flexibleSpace: floating ? floatingFade(context) : null,
      );
      // A floating bar stays put while the screen under it is swiped.
      return floating ? SwipeFixed(child: appBar) : appBar;
    }
    final canPop = ModalRoute.of(context)?.canPop ?? false;
    final toolbar = SafeArea(
      bottom: false,
      // As tall as it is, whatever the size of the text: it grows as far as Material's does.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.34,
        child: SizedBox(
          height: _barHeight,
          child: NavigationToolbar(
            middleSpacing: 8,
            leading: leading ??
                (canPop
                    ? LayoutBuilder(builder: (context, box) {
                        // The toolbar measures Back before it reserves the pill.
                        // A wide project name can otherwise leave no title at all.
                        final compact = floating && actions.isNotEmpty && box.maxWidth < Breakpoints.tabletShortestSide;
                        return CupertinoNavigationBarBackButton(
                          color: c.primary,
                          previousPageTitle: compact ? null : previousTitle,
                          onPressed: () => Navigator.maybePop(context),
                        );
                      })
                    : null),
            middle: floating ? SwipeFixed(fade: true, child: _title(context, apple: true)) : _title(context, apple: true),
            trailing: actions.isEmpty
                ? null
                : Row(mainAxisSize: MainAxisSize.min, children: actions),
          ),
        ),
      ),
    );
    // One group for a screen reader, as Material's bar: it is read before the
    // screen, also when that runs under it.
    final bar = Semantics(container: true, explicitChildNodes: true, child: toolbar);
    if (floating) {
      // It stays put while the screen under it is swiped (as a system bar).
      return SwipeFixed(
        child: Stack(children: [
        Positioned.fill(child: floatingFade(context)),
        IconTheme.merge(
          data: IconThemeData(color: c.primary),
          // A touch lower than a system bar: the fade needs room under the title.
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [bar, ?bottom]),
          ),
        ),
        ]),
      );
    }
    return ClipRect(
      child: BackdropFilter(
        // The system bar material: content scrolls under a frosted bar.
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: c.background.withValues(alpha: .86),
            border: Border(bottom: BorderSide(color: c.border, width: 0.5)),
          ),
          child: IconTheme.merge(
            data: IconThemeData(color: c.primary),
            child: Column(mainAxisSize: MainAxisSize.min, children: [bar, ?bottom]),
          ),
        ),
      ),
    );
  }
}

/// A destination of [AppTabBar].
class AppTab {
  final IconData icon;
  final IconData? activeIcon;
  final String label;
  final int badge;
  final Key? key;
  const AppTab({required this.icon, this.activeIcon, required this.label, this.badge = 0, this.key});
}

/// The bottom tab bar. iOS: thin translucent bar, tinted icon and label for
/// the current tab, no indicator pill. Android: Material navigation bar.
class AppTabBar extends StatelessWidget {
  final List<AppTab> tabs;
  final int index;
  final ValueChanged<int> onSelect;
  const AppTabBar({super.key, required this.tabs, required this.index, required this.onSelect});

  Widget _icon(AppTab tab, {required bool active}) {
    final icon = _Bounce(active: active, child: Icon(active ? (tab.activeIcon ?? tab.icon) : tab.icon, key: tab.key));
    if (tab.badge <= 0) return icon;
    return Badge(key: const ValueKey('inbox-badge'), label: Text(tab.badge > 99 ? '99+' : '${tab.badge}'), child: icon);
  }

  @override
  Widget build(BuildContext context) {
    // As in the chat apps people know: a few small icons grouped in the
    // middle, no labels (each is spoken by VoiceOver/TalkBack and shown on a
    // long press), the current one sitting in a soft pill that glides between
    // them. With a home indicator the bar keeps clear of it (a thumb aiming
    // for an icon must not catch the system's swipe-up bar).
    final indicator = MediaQuery.viewPaddingOf(context).bottom;
    // It stays put while the screen above it is swiped, as the header does.
    return SwipeFixed(
      child: ColoredBox(
      // No bar of its own: the icons float on the conversation (a chat's
      // composer dock fades the messages out behind them).
      color: Colors.transparent,
      child: Padding(
        padding: EdgeInsets.only(top: 6, bottom: max(8, indicator - 2)),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < tabs.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: _TabButton(tab: tabs[i], active: i == index, onTap: () => onSelect(i), icon: _icon(tabs[i], active: i == index)),
              ),
          ],
        ),
      ),
    ),
    );
  }
}

/// One icon of [AppTabBar]: it sinks under the finger and springs back, and
/// the current one sits in a pill that fades and grows in.
class _TabButton extends StatefulWidget {
  final AppTab tab;
  final bool active;
  final VoidCallback onTap;
  final Widget icon;
  const _TabButton({required this.tab, required this.active, required this.onTap, required this.icon});
  @override
  State<_TabButton> createState() => _TabButtonState();
}

/// A tap pops the icon — down, overshoot, settle — so the choice is felt even
/// on a quick tap the press-scale alone would not show.
class _TabButtonState extends State<_TabButton> with SingleTickerProviderStateMixin {
  /// The tab just tapped: switching sections opens another screen with its
  /// own bar, so that bar's button finishes the pop the tap started.
  static String? _tapped;

  late final _pop = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: .82).chain(CurveTween(curve: Curves.easeOut)), weight: 25),
    TweenSequenceItem(tween: Tween(begin: .82, end: 1.14).chain(CurveTween(curve: Curves.easeOut)), weight: 35),
    TweenSequenceItem(tween: Tween(begin: 1.14, end: 1.0).chain(CurveTween(curve: Curves.easeInOut)), weight: 40),
  ]).animate(_pop);

  @override
  void initState() {
    super.initState();
    if (widget.active && _tapped == widget.tab.label) {
      _tapped = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _bounce();
      });
    }
  }

  @override
  void didUpdateWidget(covariant _TabButton old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _bounce();
  }

  void _bounce() {
    if (MediaQuery.of(context).disableAnimations) return;
    _pop.forward(from: 0);
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final reduce = MediaQuery.of(context).disableAnimations;
    final active = widget.active;
    return Semantics(
      button: true,
      selected: active,
      label: widget.tab.label,
      excludeSemantics: true,
      child: Tooltip(
        message: widget.tab.label,
        triggerMode: TooltipTriggerMode.longPress,
        child: Pressable(
          onTap: () {
            HapticFeedback.selectionClick();
            if (active) {
              _bounce();
            } else {
              _tapped = widget.tab.label;
            }
            widget.onTap();
          },
          child: AnimatedContainer(
            duration: reduce ? Duration.zero : const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            width: 64,
            height: 40,
            decoration: BoxDecoration(
              color: active ? c.surfaceAlt : c.surfaceAlt.withValues(alpha: 0),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Center(
              child: ScaleTransition(
                scale: _scale,
                child: TweenAnimationBuilder<Color?>(
                  duration: reduce ? Duration.zero : const Duration(milliseconds: 220),
                  tween: ColorTween(end: active ? c.textPrimary : c.textMuted),
                  builder: (context, color, child) => IconTheme.merge(
                    data: IconThemeData(size: 22, color: color),
                    child: child!,
                  ),
                  child: widget.icon,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A group of rows: iOS inset-grouped (rounded section on the grouped
/// background, hairlines inset past the leading icon); Android a plain list
/// under a Material section header.
class AppListSection extends StatelessWidget {
  final String? header;
  final String? footer;
  final List<Widget> children;
  const AppListSection({super.key, this.header, this.footer, required this.children});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final apple = isApple(context);
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      rows.add(children[i]);
      if (i < children.length - 1) {
        rows.add(Divider(height: 0.5, thickness: 0.5, indent: apple ? 56 : 72, color: c.border));
      }
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(apple ? 16 : 0, 8, apple ? 16 : 0, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null)
            Padding(
              padding: EdgeInsets.fromLTRB(apple ? 16 : 16, 8, 16, 6),
              child: Text(
                apple ? header!.toUpperCase() : header!,
                style: apple
                    ? TextStyle(fontSize: 13, color: c.textMuted, letterSpacing: -0.08)
                    : TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: c.primary),
              ),
            ),
          apple
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  // A Material surface, so a row's press highlight shows on it.
                  child: Material(color: c.surface, child: Column(children: rows)),
                )
              : Column(children: rows),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Text(footer!, style: TextStyle(fontSize: 13, color: c.textMuted)),
            ),
        ],
      ),
    );
  }
}

/// A row in an [AppListSection]: 44 pt minimum, disclosure chevron on iOS
/// when it navigates.
class AppListTile extends StatelessWidget {
  final Widget? leading;
  final Widget title;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool navigates;
  final bool selected;
  const AppListTile({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.navigates = true,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final apple = isApple(context);
    return ListTile(
      selected: selected,
      selectedTileColor: c.surfaceAlt,
      selectedColor: c.textPrimary,
      minTileHeight: apple ? 44 : 56,
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: apple ? 2 : 4),
      horizontalTitleGap: apple ? 12 : 16,
      leading: leading,
      title: DefaultTextStyle.merge(style: TextStyle(fontSize: apple ? 17 : 16, letterSpacing: apple ? -0.4 : 0), child: title),
      subtitle: subtitle == null
          ? null
          : DefaultTextStyle.merge(style: TextStyle(fontSize: apple ? 13 : 14, color: c.textMuted), child: subtitle!),
      trailing: trailing ??
          (navigates && apple ? Icon(CupertinoIcons.chevron_forward, size: 17, color: c.textMuted.withValues(alpha: .7)) : null),
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}

/// Pushes a screen with the system's transition; a swipe right from
/// anywhere on it goes back ([AppPageRoute]).
Future<T?> pushScreen<T>(BuildContext context, WidgetBuilder builder, {bool root = false}) =>
    Navigator.of(context, rootNavigator: root).push<T>(AppPageRoute<T>(builder: builder));


/// Springs a tab icon when its tab becomes the current one.
class _Bounce extends StatefulWidget {
  final bool active;
  final Widget child;
  const _Bounce({required this.active, required this.child});
  @override
  State<_Bounce> createState() => _BounceState();
}

class _BounceState extends State<_Bounce> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 420), value: 1);

  @override
  void didUpdateWidget(_Bounce old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active && !MediaQuery.of(context).disableAnimations) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    child: widget.child,
    builder: (context, child) {
      // Up to 1.2× and back, overshooting slightly like a spring.
      final t = Curves.elasticOut.transform(_c.value);
      final scale = _c.value >= 1 ? 1.0 : 0.82 + 0.18 * t;
      return Transform.scale(scale: scale, child: child);
    },
  );
}

/// Anything tappable that should feel physical: it sinks a little under the
/// finger and springs back (Reduce Motion: no scaling). A keyboard reaches it
/// too, with a ring round it.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  const Pressable({super.key, required this.child, this.onTap, this.onLongPress});
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false, _isFocused = false;
  void _set(bool v) {
    if (widget.onTap == null && widget.onLongPress == null) return;
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => FocusableActionDetector(
    enabled: widget.onTap != null,
    onShowFocusHighlight: (shown) => setState(() => _isFocused = shown),
    actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap?.call())},
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: _down && !MediaQuery.of(context).disableAnimations ? 0.88 : 1,
        duration: Duration(milliseconds: _down ? 90 : 220),
        curve: _down ? Curves.easeOut : Curves.easeOutBack,
        child: AnimatedOpacity(
          opacity: _down ? .75 : 1,
          duration: const Duration(milliseconds: 120),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: _isFocused ? Border.all(color: context.colors.primary, width: 2) : null,
            ),
            child: widget.child,
          ),
        ),
      ),
    ),
  );
}


/// A choice between a few views or values: iOS's sliding segmented control,
/// Material's segmented button.
class AppSegmented<T extends Object> extends StatelessWidget {
  final Map<T, String> segments;
  final T value;
  final ValueChanged<T>? onChanged;
  const AppSegmented({super.key, required this.segments, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) {
    final control = isApple(context)
        ? CupertinoSlidingSegmentedControl<T>(
            groupValue: value,
            onValueChanged: (v) {
              if (v == null || onChanged == null) return;
              HapticFeedback.selectionClick();
              onChanged!(v);
            },
            children: {
              for (final e in segments.entries)
                e.key: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  // Its own colour: beside the name of a row it would take the quieter one of what goes there.
                  child: Text(e.value, maxLines: 1, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: context.colors.textPrimary)),
                ),
            },
          )
        : SegmentedButton<T>(
            showSelectedIcon: false,
            segments: [for (final e in segments.entries) ButtonSegment(value: e.key, label: Text(e.value, maxLines: 1))],
            selected: {value},
            onSelectionChanged: onChanged == null ? null : (v) => onChanged!(v.first),
          );
    // As wide as there is. Where its words need more, with very large letters, it is all drawn smaller: none is cut.
    return LayoutBuilder(
      builder: (context, room) => FittedBox(
        fit: BoxFit.scaleDown,
        child: ConstrainedBox(constraints: BoxConstraints(minWidth: room.maxWidth), child: control),
      ),
    );
  }
}

/// A row with a choice beside its name, or under it where that would break a
/// word of the name or give it more than two lines.
class AppChoiceTile extends StatelessWidget {
  final String title;

  /// What the choice takes beside the name, with letters of the usual size.
  final double width;
  final AppSegmented choice;
  const AppChoiceTile({super.key, required this.title, required this.width, required this.choice});

  static const _margins = EdgeInsetsDirectional.only(start: 16, end: 24), _gap = 16.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, row) {
      final letters = MediaQuery.textScalerOf(context), taken = width * letters.scale(10) / 10, room = max(0.0, row.maxWidth - _margins.horizontal - _gap - taken);
      final name = TextPainter(text: TextSpan(text: title, style: Theme.of(context).textTheme.bodyLarge), textScaler: letters, textDirection: Directionality.of(context), maxLines: 2)..layout();
      // Laid out in less than its longest word, it would no longer say how long that is.
      final isWhole = name.minIntrinsicWidth <= room, isBeside = isWhole && !(name..layout(maxWidth: room)).didExceedMaxLines;
      name.dispose();
      return ListTile(
        contentPadding: _margins,
        horizontalTitleGap: _gap,
        title: isBeside ? Text(title) : Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [Text(title), choice]),
        trailing: isBeside ? SizedBox(width: taken, child: choice) : null,
      );
    },
  );
}

/// The "more" glyph: iOS's ellipsis, Material's vertical dots.
IconData moreIcon(BuildContext context) => isApple(context) ? CupertinoIcons.ellipsis : Icons.more_vert;

/// The space under a message composer. At rest: the safe area plus [rest].
/// While the iOS keyboard is up: nothing, since iOS keeps its own gap above
/// the keyboard bar — so the field sits as far from the keyboard as from
/// what is above it.
class ComposerBottomGap extends StatefulWidget {
  final Widget child;
  final double rest;
  const ComposerBottomGap({super.key, required this.child, this.rest = 8});
  @override
  State<ComposerBottomGap> createState() => _ComposerBottomGapState();
}

class _ComposerBottomGapState extends State<ComposerBottomGap> {
  bool _focused = false;
  Timer? _goesDown;

  /// With a screen reader on, a browser sends its click after the finger that
  /// put the cursor here: with the field already further down, it would fall on
  /// something else and take the cursor away.
  void _onFocus(bool focused) {
    _goesDown?.cancel();
    if (!focused || !SemanticsBinding.instance.semanticsEnabled) return setState(() => _focused = focused);
    _goesDown = Timer(const Duration(milliseconds: 100), () => setState(() => _focused = true));
  }

  @override
  void dispose() {
    _goesDown?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    // A phone with a field in focus has its on-screen keyboard up.
    final keyboard = isApple(context) && (mq.viewInsets.bottom > 0 || (_focused && hasScreenKeyboard && mq.size.shortestSide < 600));
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: _onFocus,
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard ? 0 : mq.padding.bottom + widget.rest),
        child: widget.child,
      ),
    );
  }
}
