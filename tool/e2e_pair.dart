// End-to-end pairing proof: drives the REAL Dart transport (pinned TLS + pairing
// + allow-list) against a running Node Mobile Gateway. Self-approves via the
// loopback admin API so the whole flow is automated.
//
// Env: GW_ADDR GW_PORT GW_FP GW_SECRET GW_CLAIMID ADMIN_URL ADMIN_TOKEN
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';
import 'package:specrails_companion/core/pinned_http.dart';

Future<void> main() async {
  final addr = Platform.environment['GW_ADDR']!;
  final port = Platform.environment['GW_PORT']!;
  final fp = Platform.environment['GW_FP']!;
  final secret = Platform.environment['GW_SECRET']!;
  final claimId = Platform.environment['GW_CLAIMID']!;
  final adminUrl = Platform.environment['ADMIN_URL']!;
  final adminToken = Platform.environment['ADMIN_TOKEN']!;
  final base = 'https://$addr:$port';
  final pinned = PinnedHttp(fingerprint: fp);

  // 1. Claim with the QR secret (pinned TLS).
  final claim = await pinned.postJson('$base/pair/claim', {'secret': secret, 'deviceName': 'e2e-device', 'platform': 'ios'});
  _assert(claim.ok, 'claim should succeed, got ${claim.status} ${claim.raw}');
  print('✓ claim accepted (pinned TLS handshake OK)');

  // 2. Approve on the "desktop" via the loopback admin API (plain HTTP).
  final admin = HttpClient();
  final areq = await admin.postUrl(Uri.parse('$adminUrl/api/hub/mobile/pairing-session/approve'));
  areq.headers.set('authorization', 'Bearer $adminToken');
  final aresp = await areq.close();
  _assert(aresp.statusCode == 200, 'approve should be 200, got ${aresp.statusCode}');
  await aresp.drain<void>();
  print('✓ desktop approved');

  // 3. Poll status → receive the device token exactly once.
  String? token;
  for (var i = 0; i < 10; i++) {
    final st = await pinned.getJson('$base/pair/status?claimId=${Uri.encodeComponent(claimId)}');
    if (st.map['approved'] == true) {
      token = st.map['deviceToken'] as String;
      break;
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }
  _assert(token != null && token.isNotEmpty, 'should receive a device token');
  print('✓ device token issued');

  // 4. Use the token to read /v1/projects through the gateway (pinned + auth).
  final authed = PinnedHttp(fingerprint: fp, token: token);
  final projects = await authed.getJson('$base/v1/projects');
  _assert(projects.status == 200, '/v1/projects should be 200, got ${projects.status}');
  print('✓ GET /v1/projects → 200 via gateway: ${jsonEncode(projects.json)}');

  // 5. A wrong fingerprint must be rejected by the pin.
  var pinRejected = false;
  try {
    final badPin = PinnedHttp(fingerprint: 'deadbeef' * 8, token: token);
    await badPin.getJson('$base/v1/projects');
  } catch (_) {
    pinRejected = true;
  }
  _assert(pinRejected, 'a wrong cert fingerprint MUST be rejected by the pin');
  print('✓ wrong fingerprint rejected by the pin');

  print('E2E_PAIR_SUCCESS');
  exit(0);
}

void _assert(bool cond, String msg) {
  if (!cond) {
    stderr.writeln('E2E_PAIR_FAILED: $msg');
    exit(1);
  }
}
