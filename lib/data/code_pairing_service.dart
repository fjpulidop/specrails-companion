import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/desktop_connection.dart';
import '../core/pair_code.dart';
import 'pairing_service.dart';
import 'signaling_reconnect.dart';
import 'webrtc_transport.dart';

/// Why a pairing by code ended without a device, for the screen to word.
enum CodePairingFailure {
  /// No Desktop is showing that code (mistyped, expired or already used).
  unknownCode,
  /// The mailbox could not be reached.
  offline,
  /// The connection to Desktop could not be made.
  noConnection,
  /// Desktop did not complete the check (an older Desktop, or not the one that showed the code).
  noCheck,
  /// The person declined on Desktop.
  declined,
  /// Nobody confirmed on Desktop in time.
  unconfirmed,
  /// Too many wrong codes from this network: the mailbox asks to wait.
  tooManyAttempts,
}

class CodePairingException extends PairingException {
  final CodePairingFailure failure;
  CodePairingException(this.failure) : super(failure.name);
}

/// Pairs with the Desktop showing a short code: takes Desktop's offer from the
/// code's mailbox room, answers it, derives the check number with Desktop over
/// the new channel and waits for the person to confirm it there.
class CodePairingSession {
  final String code;
  final String deviceName;
  final String platform;
  final String signalBase;
  final http.Client _client;
  final PeerTransport transport;
  final Future<String> Function(String offerSdp) _accept;
  final Duration offerWait;
  final Duration offerPoll;
  final Duration openWait;
  final Duration confirmWait;
  bool _aborted = false;
  final _cancelled = Completer<Object?>();
  /// The hello is out and Desktop is asking the person.
  bool _waiting = false;

  CodePairingSession._(this.code, this.deviceName, this.platform, this.signalBase, this._client, this.transport, this._accept, this.offerWait, this.offerPoll, this.openWait, this.confirmWait);

  factory CodePairingSession({
    required String code,
    required String deviceName,
    required String platform,
    String signalBase = kSignalBase,
    http.Client? client,
  }) {
    final transport = WebRtcTransport();
    return CodePairingSession.over(transport, transport.accept, code: code, deviceName: deviceName, platform: platform, signalBase: signalBase, client: client);
  }

  /// Over a given transport and the way it answers an offer (tests give fakes).
  CodePairingSession.over(
    PeerTransport transport,
    Future<String> Function(String offerSdp) accept, {
    required String code,
    required String deviceName,
    required String platform,
    String signalBase = kSignalBase,
    http.Client? client,
    // Desktop leaves its offer again every 10 s while nobody answered.
    Duration offerWait = const Duration(seconds: 13),
    Duration offerPoll = const Duration(seconds: 2),
    Duration openWait = const Duration(seconds: 20),
    // Desktop waits two minutes for the person.
    Duration confirmWait = const Duration(seconds: 130),
  }) : this._(code, deviceName, platform, signalBase, client ?? http.Client(), transport, accept, offerWait, offerPoll, openWait, confirmWait);

  Uri _uri(String slot) => Uri.parse('$signalBase?room=${Uri.encodeQueryComponent(pairRoom(code))}&slot=$slot');

  /// Runs the whole pairing. [onCheck] gets the number to show while the person
  /// confirms on Desktop (and the Desktop's name).
  Future<DesktopConnection> run({required void Function(String check, String hubName) onCheck}) async {
    final offer = await _takeOffer();
    final offerSdp = offer['sdp'] as String;
    final hubName = (offer['name'] ?? 'Specrails Desktop').toString();
    final hubInstanceId = (offer['hub'] ?? '').toString();

    final String answerSdp;
    try {
      answerSdp = await _accept(offerSdp);
    } catch (_) {
      throw CodePairingException(CodePairingFailure.noConnection);
    }
    _checkAborted();
    try {
      final response = await _client.post(_uri('answer'), body: jsonEncode({'sdp': answerSdp})).timeout(const Duration(seconds: 8));
      if (response.statusCode < 200 || response.statusCode >= 300) throw StateError('mailbox ${response.statusCode}');
    } catch (_) {
      throw CodePairingException(CodePairingFailure.offline);
    }

    final frames = StreamController<Map<String, dynamic>>.broadcast();
    final states = StreamController<PeerState>.broadcast();
    final msgSub = transport.messages.listen(frames.add);
    final stateSub = transport.state.listen(states.add);
    try {
      if (!transport.isOpen) {
        try {
          await states.stream.firstWhere((s) => s == PeerState.connected || s == PeerState.failed || s == PeerState.closed).timeout(openWait);
        } on TimeoutException {
          throw CodePairingException(CodePairingFailure.noConnection);
        }
        if (!transport.isOpen) throw CodePairingException(CodePairingFailure.noConnection);
      }
      _checkAborted();

      // Commit to our nonce, then learn Desktop's: neither side can steer the number.
      final phoneNonce = newPairNonce();
      final nonceFrame = frames.stream.firstWhere((m) => m['type'] == 'pair_nonce' || m['type'] == 'pair_denied');
      transport.send({'type': 'pair_start', 'c': pairCommit(phoneNonce)});
      final Map<String, dynamic> nonce;
      try {
        nonce = await nonceFrame.timeout(const Duration(seconds: 10));
      } on TimeoutException {
        throw CodePairingException(CodePairingFailure.noCheck);
      }
      final desktopNonce = nonce['n'];
      final offerFingerprint = sdpFingerprint(offerSdp);
      final answerFingerprint = sdpFingerprint(answerSdp);
      if (nonce['type'] != 'pair_nonce' || desktopNonce is! String || desktopNonce.isEmpty || offerFingerprint == null || answerFingerprint == null) {
        throw CodePairingException(CodePairingFailure.noCheck);
      }
      _checkAborted();
      onCheck(
        pairCheck(offerFingerprint: offerFingerprint, answerFingerprint: answerFingerprint, desktopNonce: desktopNonce, phoneNonce: phoneNonce),
        hubName,
      );

      // Once the person confirms, Desktop asks whether we are still here before
      // it gives us the device: answer at once.
      final stillHere = frames.stream.where((m) => m['type'] == 'pair_confirm').listen((_) => transport.send({'type': 'pair_ack'}));
      _waiting = true;
      final outcome = frames.stream.firstWhere((m) => m['type'] == 'welcome' || m['type'] == 'pair_denied');
      final gone = states.stream.firstWhere((s) => s == PeerState.failed || s == PeerState.closed);
      transport.send({'type': 'hello', 'deviceName': deviceName, 'platform': platform, 'pairNonce': phoneNonce, 'instance': appInstance});
      final Object? result;
      try {
        result = await Future.any<Object?>([outcome, gone, _cancelled.future]).timeout(confirmWait);
      } on TimeoutException {
        throw CodePairingException(CodePairingFailure.unconfirmed);
      } finally {
        _waiting = false;
        await stillHere.cancel();
      }
      // Desktop closes the connection of a phone it does not accept.
      if (result is! Map<String, dynamic> || result['type'] != 'welcome') {
        throw CodePairingException(CodePairingFailure.declined);
      }
      final token = (result['token'] ?? '').toString();
      final deviceId = (result['deviceId'] ?? '').toString();
      if (token.isEmpty || deviceId.isEmpty) throw CodePairingException(CodePairingFailure.declined);
      return DesktopConnection(
        token: token,
        // FROZEN: 'hubName'/'hubInstanceId' response field names — desktop pairing contract.
        hubName: (result['hubName'] ?? hubName).toString(),
        hubInstanceId: (result['hubInstanceId'] ?? hubInstanceId).toString(),
        deviceId: deviceId,
        secret: '',
        verifies: result['features'] is List && (result['features'] as List).contains('auth'),
      );
    } finally {
      await msgSub.cancel();
      await stateSub.cancel();
      await frames.close();
      await states.close();
    }
  }

  /// Desktop's offer, waiting a little for it (Desktop leaves it again every few seconds).
  Future<Map<String, dynamic>> _takeOffer() async {
    final deadline = DateTime.now().add(offerWait);
    var reached = false;
    while (true) {
      _checkAborted();
      try {
        final r = await _client.get(_uri('offer')).timeout(const Duration(seconds: 8));
        if (r.statusCode == 429) throw CodePairingException(CodePairingFailure.tooManyAttempts);
        if (r.statusCode == 200 || r.statusCode == 204) reached = true;
        if (r.statusCode == 200 && r.body.isNotEmpty) {
          final m = jsonDecode(r.body);
          if (m is Map<String, dynamic> && m['sdp'] is String) return m;
        }
      } on CodePairingException {
        rethrow;
      } catch (_) {
        /* the next round tries again */
      }
      if (!DateTime.now().isBefore(deadline)) break;
      // Few looks: the mailbox limits how often an address may ask about empty pairing rooms.
      await Future<void>.delayed(offerPoll);
    }
    throw CodePairingException(reached ? CodePairingFailure.unknownCode : CodePairingFailure.offline);
  }

  void _checkAborted() {
    if (_aborted) throw CodePairingException(CodePairingFailure.declined);
  }

  /// Discard the half-open peer connection (the person cancelled, or it failed).
  /// While Desktop is asking the person, it is told first, so it stops asking.
  Future<void> abort() async {
    _aborted = true;
    // Whatever the transport reports, the wait for Desktop ends now.
    if (!_cancelled.isCompleted) _cancelled.complete(null);
    if (_waiting && transport.isOpen) {
      try {
        transport.send({'type': 'pair_cancel'});
        // A moment for the frame to leave before the channel closes.
        await Future<void>.delayed(const Duration(milliseconds: 150));
      } catch (_) {
        /* closing anyway */
      }
    }
    await transport.dispose();
  }
}
