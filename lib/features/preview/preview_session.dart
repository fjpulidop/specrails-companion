import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../../data/connection_manager.dart';
import '../../data/preview_channel.dart';
import '../../data/preview_repository.dart';

/// Honest viewer states. `live` is set only once a real frame arrived.
enum PreviewPhase { connecting, live, reconnecting, closed, targetGone, failed }

typedef PreviewViewport = ({
  double width,
  double height,
  double deviceScaleFactor,
});

/// Lifecycle of one app preview: open the Desktop session, adopt its
/// DataChannel, decode frames/control, forward input, and re-attach to the
/// same session after the link drops (or report that it ended).
class PreviewSessionController extends ChangeNotifier {
  PreviewSessionController({
    required this.repository,
    required this.takeChannel,
    required Stream<LinkState> linkStates,
    required this.projectId,
    required this.missionId,
    required this.processId,
    required this.initialUrl,
  }) {
    _linkSub = linkStates.listen(_onLink);
  }

  final PreviewRepository repository;
  final Future<PreviewPipe?> Function(String label) takeChannel;
  final String projectId, missionId, processId, initialUrl;

  StreamSubscription<LinkState>? _linkSub;
  StreamSubscription<Object>? _messageSub;
  StreamSubscription<bool>? _openSub;
  PreviewPipe? _pipe;
  final _frames = FrameReassembler();
  bool _disposed = false;
  bool _ending = false;
  int _generation = 0;

  PreviewPhase phase = PreviewPhase.connecting;
  String? sessionId;
  String? errorCode;
  String? errorMessage;
  Uint8List? frame;
  Size pageSize = Size.zero;
  String? url;
  String? title;
  bool popupActive = false;
  String? popupUrl;

  /// Bumped when Desktop refuses a manual navigation, so the address field can
  /// restore the current URL.
  int navRejections = 0;
  PreviewViewport? _viewport;

  bool get isLive => phase == PreviewPhase.live;

  Future<void> start(PreviewViewport viewport) async {
    _viewport = viewport;
    pageSize = Size(viewport.width, viewport.height);
    _set(PreviewPhase.connecting);
    final generation = ++_generation;
    try {
      final info = await repository.open(
        projectId,
        missionId: missionId,
        processId: processId,
        url: initialUrl,
        viewport: viewport,
      );
      if (_disposed) {
        // The viewer closed while the session was opening: end it on Desktop.
        await repository.close(projectId, info.sessionId).catchError((_) {});
        return;
      }
      if (generation != _generation) return;
      sessionId = info.sessionId;
      url = initialUrl;
      await _adopt(info, generation);
    } on PreviewException catch (error) {
      if (error.code == 'offline') {
        // No link yet: the next online edge opens the session.
        _set(PreviewPhase.reconnecting);
        return;
      }
      _fail(error);
    }
  }

  Future<void> _adopt(PreviewSessionInfo info, int generation) async {
    final pipe = await takeChannel(info.channel);
    if (_disposed || generation != _generation) {
      await pipe?.close();
      return;
    }
    if (pipe == null) {
      // The session exists but its stream never arrived: keep the session so
      // Retry re-attaches to it instead of opening another one.
      errorCode = 'preview_stream_unavailable';
      errorMessage = null;
      _set(PreviewPhase.failed);
      return;
    }
    errorCode = null;
    errorMessage = null;
    _bind(pipe);
  }

  void _bind(PreviewPipe pipe) {
    _unbind();
    _pipe = pipe;
    _frames.reset();
    _messageSub = pipe.messages.listen(_onMessage);
    _openSub = pipe.openChanges.listen((open) {
      if (open) {
        _sendViewport();
        return;
      }
      if (_pipe != pipe) return;
      _pipe = null;
      if (!_disposed && !_ending && _isActive) _set(PreviewPhase.reconnecting);
    });
    if (pipe.isOpen) _sendViewport();
  }

  bool get _isActive =>
      phase == PreviewPhase.connecting ||
      phase == PreviewPhase.live ||
      phase == PreviewPhase.reconnecting;

  void _unbind() {
    _messageSub?.cancel();
    _messageSub = null;
    _openSub?.cancel();
    _openSub = null;
    final pipe = _pipe;
    _pipe = null;
    pipe?.close();
  }

  void _onMessage(Object data) {
    if (_disposed) return;
    if (data is Uint8List) {
      final complete = _frames.push(data);
      if (complete == null) return;
      frame = complete;
      if (phase != PreviewPhase.live) phase = PreviewPhase.live;
      notifyListeners();
      return;
    }
    if (data is! String) return;
    Map<String, dynamic> msg;
    try {
      msg = jsonDecode(data) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (msg['type']) {
      case 'ready':
        final viewport = msg['viewport'];
        if (viewport is Map) {
          final w = (viewport['width'] as num?)?.toDouble();
          final h = (viewport['height'] as num?)?.toDouble();
          if (w != null && h != null && w > 0 && h > 0) pageSize = Size(w, h);
        }
        url = msg['url']?.toString() ?? url;
        title = msg['title']?.toString() ?? title;
        notifyListeners();
      case 'nav':
        url = msg['url']?.toString() ?? url;
        title = msg['title']?.toString();
        notifyListeners();
      case 'popup':
        popupActive = msg['active'] == true;
        popupUrl = msg['url']?.toString();
        notifyListeners();
      case 'nav_rejected':
        navRejections++;
        notifyListeners();
      case 'closed':
        sessionId = null;
        _unbind();
        _set(PreviewPhase.closed);
    }
  }

  void _onLink(LinkState state) {
    if (_disposed || !_isActive) return;
    if (state == LinkState.online) {
      if (_pipe != null) return;
      if (sessionId != null) {
        unawaited(_reattach());
      } else if (phase == PreviewPhase.reconnecting) {
        // The link dropped before Desktop created the session: open it now.
        unawaited(reopen());
      }
      return;
    }
    // The channel belongs to the transport that just went away; drop it so
    // the next online edge re-attaches on a fresh one.
    _unbind();
    if (state == LinkState.revoked) {
      _set(PreviewPhase.closed);
      return;
    }
    _set(PreviewPhase.reconnecting);
  }

  /// Re-attach to the same Desktop session on a fresh channel. A session that
  /// ended meanwhile is reported, never silently reopened.
  Future<void> _reattach() async {
    final sid = sessionId;
    if (sid == null) return;
    final generation = ++_generation;
    _set(PreviewPhase.reconnecting);
    try {
      final info = await repository.attach(projectId, sid);
      if (_disposed || generation != _generation) return;
      await _adopt(info, generation);
    } on PreviewException catch (error) {
      if (error.code == 'offline') return; // the next online edge retries
      _fail(error);
    }
  }

  /// Retry after a failure: re-attach to the same session when there is one,
  /// else open it again.
  Future<void> retry() async {
    if (_disposed) return;
    errorCode = null;
    errorMessage = null;
    if (sessionId != null) return _reattach();
    return reopen();
  }

  /// Open a fresh session for the same target (after it ended).
  Future<void> reopen() async {
    if (_disposed) return;
    sessionId = null;
    frame = null;
    errorCode = null;
    errorMessage = null;
    final viewport = _viewport;
    if (viewport != null) await start(viewport);
  }

  void _fail(PreviewException error) {
    errorCode = error.code;
    errorMessage = error.message;
    if (error.sessionGone) sessionId = null;
    _unbind();
    if (error.code == 'preview_target_gone') {
      _set(PreviewPhase.targetGone);
    } else if (error.code == 'preview_session_closed') {
      _set(PreviewPhase.closed);
    } else {
      _set(PreviewPhase.failed);
    }
  }

  void _send(Map<String, Object?> msg) => _pipe?.sendText(jsonEncode(msg));

  void sendInput(Map<String, Object> event) {
    if (!isLive) return;
    _send({'type': 'input', 'event': event});
  }

  void sendInputs(Iterable<Map<String, Object>> events) {
    for (final event in events) {
      sendInput(event);
    }
  }

  void navigate(String action, [String? target]) {
    if (_pipe == null) return;
    _send({'type': 'navigate', 'action': action, 'url': ?target});
  }

  void resize(PreviewViewport viewport) {
    final previous = _viewport;
    if (previous != null &&
        previous.width == viewport.width &&
        previous.height == viewport.height &&
        previous.deviceScaleFactor == viewport.deviceScaleFactor) {
      return;
    }
    _viewport = viewport;
    pageSize = Size(viewport.width, viewport.height);
    _sendViewport();
  }

  void _sendViewport() {
    final viewport = _viewport;
    if (viewport == null) return;
    _send({
      'type': 'input',
      'event': {
        'type': 'resize',
        'width': viewport.width,
        'height': viewport.height,
        'deviceScaleFactor': viewport.deviceScaleFactor,
      },
    });
  }

  /// End the Desktop session (the viewer is closing for good).
  Future<void> end() async {
    _ending = true;
    final sid = sessionId;
    _unbind();
    if (sid != null) {
      try {
        await repository.close(projectId, sid);
      } catch (_) {
        /* Desktop's idle sweep reclaims it */
      }
    }
  }

  void _set(PreviewPhase next) {
    if (_disposed) return;
    phase = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _linkSub?.cancel();
    _unbind();
    super.dispose();
  }
}
