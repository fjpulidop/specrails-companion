import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mission_providers.dart';
import '../../data/preview_repository.dart';
import '../../data/providers.dart';
import 'preview_geometry.dart';
import 'preview_session.dart';

/// Full-screen remote view of an app a mission started on Desktop. Desktop
/// renders the page in its own browser and streams frames; taps, scrolls and
/// typing are sent back as browser input.
class PreviewScreen extends ConsumerStatefulWidget {
  final String projectId, missionId, processId;

  /// Announced URLs of the process, latest first (the first one opens).
  final List<String> urls;
  const PreviewScreen({
    super.key,
    required this.projectId,
    required this.missionId,
    required this.processId,
    required this.urls,
  });

  @override
  ConsumerState<PreviewScreen> createState() => _PreviewScreenState();
}

class _PreviewScreenState extends ConsumerState<PreviewScreen> {
  PreviewSessionController? _session;
  Size? _viewSize;
  Timer? _resizeDebounce;
  PreviewZoom _zoom = PreviewZoom.none;
  double _scaleStart = 1;
  Offset? _lastFocal;
  bool _keyboard = false;
  final _keyboardFocus = FocusNode();
  static const _sentinel = '​';
  final _keyboardText = TextEditingController(text: _sentinel);
  final _path = TextEditingController();
  late String _origin = widget.urls.first;
  int _seenRejections = 0;

  @override
  void initState() {
    super.initState();
    final repository = ref.read(previewRepositoryProvider);
    final manager = ref.read(connectionManagerProvider);
    if (repository == null || manager == null) return;
    _session = PreviewSessionController(
      repository: repository,
      takeChannel: manager.takePreviewChannel,
      linkStates: manager.linkState,
      projectId: widget.projectId,
      missionId: widget.missionId,
      processId: widget.processId,
      initialUrl: widget.urls.first,
    )..addListener(_onSession);
    _syncPath(widget.urls.first);
  }

  void _onSession() {
    final session = _session;
    if (session == null || !mounted) return;
    if (session.navRejections != _seenRejections) {
      _seenRejections = session.navRejections;
      _syncPath(session.url);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: AppText('Desktop refused that address.')),
      );
    }
    setState(() {});
  }

  void _syncPath(String? url) {
    final uri = url == null ? null : Uri.tryParse(url);
    if (uri == null) return;
    final query = uri.hasQuery ? '?${uri.query}' : '';
    _path.text = '${uri.path.isEmpty ? '/' : uri.path}$query';
  }

  @override
  void dispose() {
    _resizeDebounce?.cancel();
    final session = _session;
    if (session != null) {
      session.removeListener(_onSession);
      // Leaving the viewer ends the Desktop session (the phone shows one
      // preview at a time; Desktop also reclaims idle ones).
      unawaited(session.end().whenComplete(session.dispose));
    }
    _keyboardFocus.dispose();
    _keyboardText.dispose();
    _path.dispose();
    super.dispose();
  }

  void _onViewSize(Size size) {
    if (_viewSize == size) return;
    final first = _viewSize == null;
    _viewSize = size;
    final viewport = previewViewportFor(
      size,
      MediaQuery.devicePixelRatioOf(context),
    );
    if (first) {
      unawaited(_session?.start(viewport));
      return;
    }
    _resizeDebounce?.cancel();
    _resizeDebounce = Timer(const Duration(milliseconds: 250), () {
      _session?.resize(viewport);
      if (mounted) setState(() => _zoom = PreviewZoom.none);
    });
  }

  Offset? _toPage(Offset local) {
    final session = _session, view = _viewSize;
    if (session == null || view == null) return null;
    return previewToPage(local, view, session.pageSize, zoom: _zoom);
  }

  void _tap(Offset local, {bool secondary = false}) {
    final point = _toPage(local);
    if (point == null) return;
    _session?.sendInputs(previewClick(point, secondary: secondary));
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    final session = _session, view = _viewSize;
    if (session == null || view == null) return;
    if (details.pointerCount >= 2) {
      final factor = details.scale / _scaleStart;
      _scaleStart = details.scale;
      final last = _lastFocal ?? details.localFocalPoint;
      setState(() {
        _zoom = _zoom
            .zoomed(factor, details.localFocalPoint, view)
            .panned(details.localFocalPoint - last, view);
      });
      _lastFocal = details.localFocalPoint;
      return;
    }
    final point = _toPage(details.localFocalPoint);
    if (point == null) return;
    final delta = previewWheelDelta(
      details.focalPointDelta,
      view,
      session.pageSize,
      _zoom,
    );
    if (delta == Offset.zero) return;
    session.sendInput({
      'type': 'wheel',
      'x': point.dx,
      'y': point.dy,
      'deltaX': delta.dx,
      'deltaY': delta.dy,
    });
  }

  void _toggleKeyboard() {
    setState(() => _keyboard = !_keyboard);
    if (_keyboard) {
      _keyboardText.value = const TextEditingValue(
        text: _sentinel,
        selection: TextSelection.collapsed(offset: _sentinel.length),
      );
      _keyboardFocus.requestFocus();
    } else {
      _keyboardFocus.unfocus();
    }
  }

  /// The hidden field always holds one sentinel character: a shorter value
  /// is a Backspace, anything after the sentinel is typed text.
  void _onKeyboardChanged(String value) {
    final session = _session;
    if (session == null) return;
    if (value.length < _sentinel.length) {
      session.sendInputs(previewPressKey('Backspace'));
    } else {
      final typed = value.replaceFirst(_sentinel, '');
      if (typed.isNotEmpty) session.sendInputs(previewTypeText(typed));
    }
    _keyboardText.value = const TextEditingValue(
      text: _sentinel,
      selection: TextSelection.collapsed(offset: _sentinel.length),
    );
  }

  void _go() {
    final target = previewUrlOnOrigin(_origin, _path.text);
    if (target == null) {
      _syncPath(_session?.url);
      return;
    }
    FocusScope.of(context).unfocus();
    _session?.navigate('goto', target);
  }

  String _host(String? url) {
    final uri = url == null ? null : Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return url ?? '';
    return uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final title = session?.title?.trim();
    return Scaffold(
      backgroundColor: context.colors.backgroundDeep,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title == null || title.isEmpty
                  ? context.tr('App preview')
                  : title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              _host(session?.url ?? widget.urls.first),
              style: TextStyle(fontSize: 12, color: context.colors.textMuted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: context.tr(_keyboard ? 'Hide keyboard' : 'Show keyboard'),
            onPressed: session?.isLive == true ? _toggleKeyboard : null,
            icon: Icon(_keyboard ? Icons.keyboard_hide : Icons.keyboard),
          ),
        ],
      ),
      body: session == null
          ? _StateMessage(
              icon: Icons.link_off,
              message: context.tr('Reconnect to Desktop to preview apps.'),
            )
          : Column(
              children: [
                if (session.popupActive) _PopupBanner(url: session.popupUrl),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final size = constraints.biggest;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _onViewSize(size);
                      });
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          _viewer(session),
                          _overlay(session),
                          // Taps go straight to the page (no double-tap
                          // delay), so zoom resets from this chip instead.
                          if (_zoom.scale > 1)
                            Positioned(
                              right: 12,
                              top: 12,
                              child: ActionChip(
                                avatar: const Icon(
                                  Icons.zoom_out_map,
                                  size: 16,
                                ),
                                label: AppText('Reset zoom'),
                                onPressed: () =>
                                    setState(() => _zoom = PreviewZoom.none),
                              ),
                            ),
                          Positioned(
                            left: 0,
                            bottom: 0,
                            width: 1,
                            height: 1,
                            child: Opacity(
                              opacity: 0,
                              child: TextField(
                                focusNode: _keyboardFocus,
                                controller: _keyboardText,
                                autocorrect: false,
                                enableSuggestions: false,
                                onChanged: _onKeyboardChanged,
                                onSubmitted: (_) {
                                  session.sendInputs(previewPressKey('Enter'));
                                  _keyboardFocus.requestFocus();
                                },
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                _toolbar(session),
              ],
            ),
    );
  }

  Widget _viewer(PreviewSessionController session) {
    final frame = session.frame;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) => _tap(d.localPosition),
      onLongPressStart: (d) => _tap(d.localPosition, secondary: true),
      onScaleStart: (d) {
        _scaleStart = 1;
        _lastFocal = d.localFocalPoint;
      },
      onScaleUpdate: _onScaleUpdate,
      onScaleEnd: (_) => _lastFocal = null,
      child: ClipRect(
        child: Transform(
          transform: Matrix4.identity()
            ..translateByDouble(_zoom.offset.dx, _zoom.offset.dy, 0, 1)
            ..scaleByDouble(_zoom.scale, _zoom.scale, 1, 1),
          child: frame == null
              ? const SizedBox.expand()
              : Image.memory(
                  frame,
                  gaplessPlayback: true,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                  width: double.infinity,
                  height: double.infinity,
                  semanticLabel: context.tr('App preview'),
                ),
        ),
      ),
    );
  }

  Widget _overlay(PreviewSessionController session) {
    switch (session.phase) {
      case PreviewPhase.live:
        return const SizedBox.shrink();
      case PreviewPhase.connecting:
        return _StateMessage(
          busy: true,
          message: context.tr('Opening preview…'),
        );
      case PreviewPhase.reconnecting:
        return _StateMessage(
          busy: true,
          dim: session.frame != null,
          message: context.tr('Reconnecting…'),
        );
      case PreviewPhase.closed:
        return _StateMessage(
          icon: Icons.stop_screen_share_outlined,
          dim: session.frame != null,
          message: context.tr('The preview session ended.'),
          action: context.tr('Open again'),
          onAction: session.reopen,
        );
      case PreviewPhase.targetGone:
        return _StateMessage(
          icon: Icons.power_settings_new,
          message: context.tr('The app stopped running on Desktop.'),
          action: context.tr('Back'),
          onAction: () => Navigator.of(context).maybePop(),
        );
      case PreviewPhase.failed:
        return _StateMessage(
          icon: Icons.error_outline,
          dim: session.frame != null,
          message: _errorText(session),
          action: context.tr('Retry'),
          onAction: session.retry,
        );
    }
  }

  String _errorText(PreviewSessionController session) {
    switch (session.errorCode) {
      case 'preview_limit':
        return context.tr(
          'Up to two phones can preview this project at once. Close another preview and retry.',
        );
      case 'preview_url_not_announced':
        return context.tr('Only URLs announced by this app can be opened.');
      case 'preview_unavailable':
        return context.tr('App preview is unavailable on this Desktop.');
      case 'preview_requires_webrtc':
      case 'offline':
        return context.tr('Reconnect to Desktop to preview apps.');
      case 'preview_stream_unavailable':
        return context.tr(
          'Desktop could not stream the preview. Check the connection and retry.',
        );
      default:
        return context.tr('Desktop could not open the preview.');
    }
  }

  Widget _toolbar(PreviewSessionController session) {
    final live = session.isLive;
    final origins = <String, String>{};
    for (final url in widget.urls) {
      final origin = previewOriginOf(url);
      if (origin != null) origins.putIfAbsent(origin, () => url);
    }
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(4, 6, 8, 6),
        decoration: BoxDecoration(
          color: context.colors.surface,
          border: Border(top: BorderSide(color: context.colors.border)),
        ),
        child: Row(
          children: [
            IconButton(
              tooltip: context.tr('Back'),
              onPressed: live ? () => session.navigate('back') : null,
              icon: const Icon(Icons.arrow_back_ios_new, size: 18),
            ),
            IconButton(
              tooltip: context.tr('Forward'),
              onPressed: live ? () => session.navigate('forward') : null,
              icon: const Icon(Icons.arrow_forward_ios, size: 18),
            ),
            IconButton(
              tooltip: context.tr('Reload'),
              onPressed: live ? () => session.navigate('reload') : null,
              icon: const Icon(Icons.refresh),
            ),
            if (origins.length > 1)
              PopupMenuButton<String>(
                tooltip: context.tr('App address'),
                initialValue: _origin,
                onSelected: (url) => setState(() => _origin = url),
                itemBuilder: (_) => [
                  for (final url in origins.values)
                    PopupMenuItem(value: url, child: Text(_host(url))),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    _host(_origin),
                    style: TextStyle(
                      fontSize: 12,
                      color: context.colors.primary,
                    ),
                  ),
                ),
              ),
            Expanded(
              child: TextField(
                controller: _path,
                enabled: live,
                keyboardType: TextInputType.url,
                autocorrect: false,
                textInputAction: TextInputAction.go,
                onSubmitted: (_) => _go(),
                style: const TextStyle(fontSize: 14),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: context.tr('Path'),
                  prefixText: origins.length > 1 ? null : _host(_origin),
                  prefixStyle: TextStyle(
                    fontSize: 14,
                    color: context.colors.textMuted,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: context.tr('Go'),
              onPressed: live ? _go : null,
              icon: const Icon(Icons.arrow_circle_right_outlined),
            ),
          ],
        ),
      ),
    );
  }
}

class _PopupBanner extends StatelessWidget {
  final String? url;
  const _PopupBanner({this.url});
  @override
  Widget build(BuildContext context) {
    final host = url == null ? null : Uri.tryParse(url!)?.host;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      color: context.colors.surfaceAlt,
      child: Row(
        children: [
          Icon(Icons.open_in_new, size: 16, color: context.colors.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              host == null || host.isEmpty
                  ? context.tr('Login window open')
                  : '${context.tr('Login window open')} · $host',
              style: const TextStyle(fontSize: 13),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _StateMessage extends StatelessWidget {
  final String message;
  final IconData? icon;
  final bool busy, dim;
  final String? action;
  final VoidCallback? onAction;
  const _StateMessage({
    required this.message,
    this.icon,
    this.busy = false,
    this.dim = false,
    this.action,
    this.onAction,
  });
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: dim
        ? context.colors.backgroundDeep.withValues(alpha: 0.72)
        : Colors.transparent,
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy)
              const SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              )
            else if (icon != null)
              Icon(icon, size: 40, color: context.colors.textMuted),
            const SizedBox(height: 14),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.colors.textPrimary),
            ),
            if (action != null && onAction != null) ...[
              const SizedBox(height: 16),
              FilledButton(onPressed: onAction, child: Text(action!)),
            ],
          ],
        ),
      ),
    ),
  );
}

/// Opens the preview for a process's announced URLs.
Future<void> openAppPreview(
  BuildContext context, {
  required String projectId,
  required String missionId,
  required PreviewTarget target,
}) => Navigator.of(context).push(
  MaterialPageRoute(
    builder: (_) => PreviewScreen(
      projectId: projectId,
      missionId: missionId,
      processId: target.processId,
      urls: target.urls,
    ),
  ),
);
