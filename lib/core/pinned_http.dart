import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';

/// HTTP client that trusts EXACTLY the gateway's self-signed cert, identified by
/// the sha256 of its DER (the value carried in the pairing QR). System CAs are
/// ignored for the desktop host — this is the Syncthing/LocalSend pin model, and the
/// only trust check. iOS: with `NSAllowsLocalNetworking=YES`, dart:io's
/// HttpClient runs this callback in-Dart, so the self-signed + IP combination
/// works without an ATS exception domain.
class PinnedHttp {
  final String fingerprint; // sha256 hex, lowercase
  final String? token; // device bearer token (null during pairing)

  PinnedHttp({required this.fingerprint, this.token});

  HttpClient newClient() {
    final client = HttpClient(context: SecurityContext(withTrustedRoots: false));
    client.badCertificateCallback = (X509Certificate cert, String host, int port) {
      final digest = sha256.convert(cert.der).toString();
      return digest == fingerprint.toLowerCase();
    };
    client.connectionTimeout = const Duration(seconds: 8);
    return client;
  }

  Future<HttpResult> request(
    String method,
    String url, {
    Object? body,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final client = newClient();
    try {
      final req = await client.openUrl(method, Uri.parse(url));
      if (token != null) req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(jsonEncode(body)));
      }
      final resp = await req.close().timeout(timeout);
      final text = await resp.transform(utf8.decoder).join();
      dynamic json;
      try {
        json = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
      } catch (_) {
        json = null;
      }
      return HttpResult(resp.statusCode, json, text);
    } finally {
      client.close(force: true);
    }
  }

  Future<HttpResult> getJson(String url) => request('GET', url);
  Future<HttpResult> postJson(String url, [Object? body]) => request('POST', url, body: body ?? <String, dynamic>{});
  Future<HttpResult> patchJson(String url, Object body) => request('PATCH', url, body: body);
  Future<HttpResult> putJson(String url, Object body) => request('PUT', url, body: body);
  Future<HttpResult> deleteJson(String url) => request('DELETE', url);
}

class HttpResult {
  final int status;
  final dynamic json;
  final String raw;
  HttpResult(this.status, this.json, this.raw);
  bool get ok => status >= 200 && status < 300;
  Map<String, dynamic> get map => (json is Map<String, dynamic>) ? json as Map<String, dynamic> : <String, dynamic>{};
}
