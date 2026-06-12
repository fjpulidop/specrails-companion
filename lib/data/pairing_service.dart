import '../core/desktop_connection.dart';
import '../core/pinned_http.dart';
import '../core/qr_payload.dart';

class PairingException implements Exception {
  final String message;
  PairingException(this.message);
  @override
  String toString() => message;
}

/// Drives the QR pairing handshake: pin the cert, claim the secret on the first
/// reachable address, then poll until the desktop approves (or denies/expires).
class PairingService {
  Future<DesktopConnection> pair(
    QrPayload qr, {
    required String deviceName,
    required String platform,
    void Function(String status)? onStatus,
    int pollAttempts = 90,
  }) async {
    if (qr.addrs.isEmpty) throw PairingException('QR carried no addresses');

    Object? lastError;
    for (final addr in qr.addrs) {
      final base = 'https://$addr:${qr.port}';
      final http = PinnedHttp(fingerprint: qr.fingerprint);
      try {
        final claim = await http.postJson('$base/pair/claim', {
          'secret': qr.secret,
          'deviceName': deviceName,
          'platform': platform,
        });
        if (claim.status == 403) throw PairingException('Wrong pairing code');
        if (!claim.ok) {
          lastError = PairingException('Specrails Desktop rejected the claim (${claim.status})');
          continue; // try next address
        }
        onStatus?.call('waiting');

        for (var i = 0; i < pollAttempts; i++) {
          await Future<void>.delayed(const Duration(seconds: 2));
          final st = await http.getJson('$base/pair/status?claimId=${Uri.encodeComponent(qr.claimId)}');
          final m = st.map;
          if (m['approved'] == true && (m['deviceToken'] as String?)?.isNotEmpty == true) {
            return DesktopConnection(
              baseUrl: base,
              wsUrl: 'wss://$addr:${qr.port}/mws',
              token: m['deviceToken'] as String,
              fingerprint: qr.fingerprint,
              // FROZEN: 'hubName'/'hubInstanceId' response field names — desktop pairing wire contract, do not rename
              hubName: (m['hubName'] ?? qr.hubName).toString(),
              hubInstanceId: (m['hubInstanceId'] ?? qr.hubInstanceId).toString(),
              deviceId: (m['deviceId'] ?? '').toString(),
            );
          }
          final status = m['status']?.toString();
          if (status == 'denied') throw PairingException('Pairing denied on the desktop');
          if (status == 'expired') throw PairingException('Pairing expired — generate a new QR');
        }
        throw PairingException('Timed out waiting for desktop approval');
      } on PairingException {
        rethrow;
      } catch (e) {
        lastError = e; // connection failure → try the next address
      }
    }
    throw PairingException('Could not reach Specrails Desktop. ${lastError ?? ''}'.trim());
  }
}
