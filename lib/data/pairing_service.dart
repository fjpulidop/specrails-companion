import 'dart:async';
import '../core/desktop_connection.dart';
import '../core/signaling.dart';
import 'webrtc_transport.dart';

class PairingException implements Exception {
  final String message;
  PairingException(this.message);
  @override
  String toString() => message;
}

/// Drives one serverless, double-QR WebRTC pairing handshake:
///  1. [createAnswer] accepts the desktop's scanned offer and produces the
///     answer SDP to render as the second QR (which the desktop scans back).
///  2. [awaitWelcome] waits for the DataChannel to open, sends our hello, and
///     resolves with the paired identity the desktop issues. The live
///     [transport] is then adopted into the app session (via
///     `desktopProvider.notifier.pair`).
class PairingSession {
  final OfferPayload offer;
  final String deviceName;
  final String platform;
  final WebRtcTransport transport = WebRtcTransport();

  PairingSession({required this.offer, required this.deviceName, required this.platform});

  String? answerToken;

  /// Phase 1 — build the answer QR token for the desktop to scan.
  Future<String> createAnswer() async {
    final answerSdp = await transport.accept(offer.sdp);
    final token = AnswerPayload(
      sdp: answerSdp,
      deviceName: deviceName,
      platform: platform,
      secret: offer.secret,
    ).encode();
    answerToken = token;
    return token;
  }

  /// Phase 2 — once the desktop scans the answer and the channel opens, send our
  /// hello and await the desktop's welcome (deviceId + device token).
  Future<DesktopConnection> awaitWelcome({Duration timeout = const Duration(seconds: 90)}) async {
    final completer = Completer<DesktopConnection>();
    var helloSent = false;

    void trySendHello() {
      if (helloSent || !transport.isOpen) return;
      helloSent = true;
      transport.send({
        'type': 'hello',
        'sec': offer.secret,
        'deviceName': deviceName,
        'platform': platform,
      });
    }

    final msgSub = transport.messages.listen((m) {
      switch (m['type']) {
        case 'welcome':
          if (!completer.isCompleted) {
            completer.complete(DesktopConnection(
              token: (m['token'] ?? '') as String,
              // FROZEN: 'hubName'/'hubInstanceId' response field names — desktop pairing contract.
              hubName: (m['hubName'] ?? offer.hubName).toString(),
              hubInstanceId: (m['hubInstanceId'] ?? offer.hubInstanceId).toString(),
              deviceId: (m['deviceId'] ?? '').toString(),
              secret: offer.secret,
              verifies: m['features'] is List && (m['features'] as List).contains('auth'),
            ));
          }
        case 'pair_denied':
          if (!completer.isCompleted) {
            completer.completeError(PairingException('Pairing was declined on the desktop'));
          }
      }
    });
    final stateSub = transport.state.listen((s) {
      if (s == PeerState.connected) trySendHello();
      if (s == PeerState.failed && !completer.isCompleted) {
        completer.completeError(PairingException('Could not establish the peer connection'));
      }
    });
    trySendHello();

    try {
      return await completer.future.timeout(
        timeout,
        onTimeout: () => throw PairingException('Timed out waiting for the desktop to confirm'),
      );
    } finally {
      await msgSub.cancel();
      await stateSub.cancel();
    }
  }

  /// Discard the half-open peer connection (user cancelled / error).
  Future<void> abort() => transport.dispose();
}
