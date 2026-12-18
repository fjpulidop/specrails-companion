import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import '../core/pair_code.dart';
import 'webrtc_transport.dart';
import 'reconnect_controller.dart';

/// The public signaling mailbox (companion-signal.php on specrails.dev). It only
/// relays the ~5s WebRTC handshake; it never sees app data.
const kSignalBase = String.fromEnvironment('SPECRAILS_SIGNAL_URL', defaultValue: 'https://specrails.dev/companion-signal.php');

/// This running copy of the app, so Desktop can retire the connection it
/// replaces without touching another copy on the same pairing (a second tab).
final appInstance = List.generate(12, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')).join();

/// Re-establishes the WebRTC link to a paired desktop after a reload / cold
/// start, WITHOUT re-scanning a QR. Drops a "reconnect request" in the mailbox,
/// waits for the desktop's fresh offer, answers it, and authenticates with the
/// stored device token (re-using the existing device — no new pairing). Returns
/// a connected transport (the caller adopts it), or null if the desktop didn't
/// answer in time (it's off / not reachable).
class SignalingReconnect {
  final String signalBase;
  final String room; // = deviceId
  final String deviceName;
  final String platform;
  final String token;

  /// This Desktop has proved who it is before: a reconnect where it cannot is refused.
  final bool requireProof;

  /// The Desktop reached says it proves who it is (remember it for next time).
  final void Function()? onVerifies;
  final http.Client _client;
  bool _closed = false;
  WebRtcTransport? _pendingTransport;

  SignalingReconnect({
    required this.room,
    required this.deviceName,
    required this.platform,
    required this.token,
    this.requireProof = false,
    this.onVerifies,
    this.signalBase = kSignalBase,
    http.Client? client,
  }) : _client = client ?? http.Client();

  Uri _uri(String slot) => Uri.parse(
    '$signalBase?room=${Uri.encodeQueryComponent(room)}&slot=$slot',
  );

  Future<String?> _get(String slot) async {
    try {
      final r = await _client
          .get(_uri(slot))
          .timeout(const Duration(seconds: 8));
      return r.statusCode == 200 && r.body.isNotEmpty ? r.body : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _post(String slot, String body) async {
    if (_closed) throw StateError('Reconnect canceled');
    final response = await _client
        .post(_uri(slot), body: body)
        .timeout(const Duration(seconds: 8));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('Signaling request failed (${response.statusCode})');
    }
  }

  Future<WebRtcTransport?> attempt({
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final requestId = List.generate(
      18,
      (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    await _post('req', jsonEncode({'requestId': requestId}));

    Map<String, dynamic>? offer;
    final deadline = DateTime.now().add(timeout);
    final soon = DateTime.now().add(const Duration(seconds: 8));
    while (!_closed && DateTime.now().isBefore(deadline)) {
      final body = await _get('offer');
      if (body != null) {
        try {
          final m = jsonDecode(body);
          if (m is Map<String, dynamic> &&
              m['sdp'] is String &&
              (m['requestId'] == null || m['requestId'] == requestId)) {
            offer = m;
            break;
          }
        } catch (_) {
          /* malformed — keep polling */
        }
      }
      // Desktop answers within a couple of seconds when it is there: look often
      // at first, then ease off.
      await Future<void>.delayed(Duration(milliseconds: DateTime.now().isBefore(soon) ? 400 : 1000));
    }
    if (_closed || offer == null) {
      return null; // desktop didn't answer → stay offline (cached)
    }

    final transport = WebRtcTransport();
    _pendingTransport = transport;
    try {
      final answerSdp = await transport.accept(offer['sdp'] as String);
      if (_closed) {
        await transport.dispose();
        return null;
      }
      await _post(
        'answer',
        jsonEncode({'sdp': answerSdp, 'requestId': requestId}),
      );
      final ok = await reconnectHandshake(
        transport,
        token: token,
        deviceName: deviceName,
        platform: platform,
        secret: (offer['sec'] ?? '') as String,
        offerSdp: offer['sdp'] as String,
        answerSdp: answerSdp,
        requireProof: requireProof,
        onVerifies: onVerifies,
      );
      if (!ok) {
        await transport.dispose();
        return null;
      }
      if (_closed) {
        await transport.dispose();
        return null;
      }
      _pendingTransport = null;
      return transport;
    } on ReconnectDenied {
      await transport.dispose();
      rethrow;
    } catch (_) {
      await transport.dispose();
      return null;
    }
  }

  void close() {
    _closed = true;
    _client.close();
    _pendingTransport?.dispose();
    _pendingTransport = null;
  }
}

/// The Desktops that proved who they are since the app started (by
/// `hubInstanceId`), besides what each stored pairing remembers.
final verifiedDesktops = <String>{};

/// Authenticates a reconnect on a channel that just opened: asks the other side
/// to prove it is the paired Desktop, and only then sends the device token.
///
/// - A valid proof → the token goes out, and Desktop's welcome completes it.
/// - A wrong proof → nothing is sent: that is not our Desktop.
/// - No proof (an older Desktop says so, or does not answer): the token goes
///   out as before, unless this Desktop proved itself in the past
///   ([requireProof]), in which case someone is in the middle and it does not.
///
/// True once Desktop welcomes us; false when the reconnect did not happen.
/// Throws [ReconnectDenied] when Desktop no longer knows this device.
Future<bool> reconnectHandshake(
  PeerTransport t, {
  required String token,
  required String deviceName,
  required String platform,
  required String secret,
  required String offerSdp,
  required String answerSdp,
  bool requireProof = false,
  void Function()? onVerifies,
  Duration legacyWait = const Duration(seconds: 2),
  Duration proofWait = const Duration(seconds: 8),
  Duration welcomeWait = const Duration(seconds: 15),
}) async {
  final completer = Completer<bool>();
  var asked = false;
  var helloSent = false;
  String? phoneNonce;
  Timer? waiting;

  void refuse() {
    waiting?.cancel();
    if (!completer.isCompleted) completer.complete(false);
  }

  void sendHello() {
    waiting?.cancel();
    if (helloSent || !t.isOpen || completer.isCompleted) return;
    helloSent = true;
    t.send({
      'type': 'hello',
      'sec': secret,
      'token': token, // re-auth: re-use the existing device, don't create a new one
      'deviceName': deviceName,
      'platform': platform,
      'instance': appInstance,
    });
  }

  void ask() {
    if (asked || !t.isOpen) return;
    asked = true;
    phoneNonce = newPairNonce();
    t.send({'type': 'auth_start', 'n': phoneNonce});
    // An older Desktop ignores the question: after a moment, go on as before.
    waiting = Timer(requireProof ? proofWait : legacyWait, () => requireProof ? refuse() : sendHello());
  }

  final msgSub = t.messages.listen((m) {
    switch (m['type']) {
      case 'auth_proof':
        if (helloSent || phoneNonce == null) return;
        if (isReconnectProof(m['p'], token: token, offerSdp: offerSdp, answerSdp: answerSdp, phoneNonce: phoneNonce!, desktopNonce: m['n'])) {
          sendHello();
        } else {
          refuse();
        }
      case 'auth_none':
        if (helloSent) return;
        requireProof ? refuse() : sendHello();
      case 'welcome':
        if (!helloSent || completer.isCompleted) return;
        final features = m['features'];
        if (features is List && features.contains('auth')) onVerifies?.call();
        completer.complete(true);
      case 'pair_denied':
        if (helloSent && !completer.isCompleted) completer.completeError(ReconnectDenied());
    }
  });
  final stateSub = t.state.listen((s) {
    if (s == PeerState.connected) ask();
    if ((s == PeerState.closed || s == PeerState.failed) && !completer.isCompleted) completer.complete(false);
  });
  ask();

  try {
    return await completer.future.timeout(welcomeWait, onTimeout: () => false);
  } finally {
    waiting?.cancel();
    await msgSub.cancel();
    await stateSub.cancel();
  }
}
