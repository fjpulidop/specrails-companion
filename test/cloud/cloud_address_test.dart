import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/cloud_address.dart';
import 'package:specrails_companion/core/device.dart' show isWebAddress;

void main() {
  CloudPage? page(String address, [String development = '']) => cloudPageOf(Uri.parse(address), developmentServer: development);

  test('only the page of the cloud signs in to it, and always to the same server', () {
    expect(page('https://companion.specrails.dev/'), (address: cloudAppAddress, server: cloudServer));
    // A build that carried a development server ignores it there.
    expect(page('https://companion.specrails.dev/', 'http://127.0.0.1:4000'), (address: cloudAppAddress, server: cloudServer));
    for (final other in [
      'https://specrails.dev/companion/',
      'https://specrails.dev/companion-staging/',
      'http://companion.specrails.dev/',
      'https://companion.specrails.dev:8443/',
      'https://companion.specrails.dev/other/',
      'https://companion.specrails.dev.example.com/',
      'https://user@companion.specrails.dev/',
      'file:///index.html',
      'about:blank',
    ]) {
      expect(page(other), isNull, reason: other);
      expect(page(other, 'http://127.0.0.1:4000'), isNull, reason: other);
    }
  });

  test('a page of this computer signs in only to a cloud of this computer', () {
    expect(page('http://127.0.0.1:8080/', 'http://127.0.0.1:4000'), (address: 'http://127.0.0.1:8080/', server: 'http://127.0.0.1:4000'));
    expect(page('http://localhost:8080/app/', 'http://localhost:4000'), (address: 'http://localhost:8080/app/', server: 'http://localhost:4000'));
    expect(page('http://127.0.0.1:8080/'), isNull);
    for (final server in ['https://cloud.specrails.dev', 'http://example.com', 'https://127.0.0.1:4000', 'http://127.0.0.1:4000/path', 'http://127.0.0.1.example.com', 'nonsense']) {
      expect(page('http://127.0.0.1:8080/', server), isNull, reason: server);
    }
  });

  test('signing in only takes the person to a page of the cloud', () {
    expect(isPageOfCloud('https://cloud.specrails.dev/v1/auth/start?x=1', cloudServer), isTrue);
    for (final other in [
      'https://cloud.specrails.dev.example.com/',
      'https://cloud.specrails.dev@example.com/',
      'https://user@cloud.specrails.dev/',
      'http://cloud.specrails.dev/',
      'https://cloud.specrails.dev:444/',
      'https://github.com/login',
      'javascript:alert(1)',
      'data:text/html,x',
      '//cloud.specrails.dev/',
      '/v1/auth/start',
      '',
    ]) {
      expect(isPageOfCloud(other, cloudServer), isFalse, reason: other);
    }
  });

  test('only the answer of a sign-in is one, whatever else a link carries', () {
    for (final answer in ['#code=c&state=s', '?state=s&code=c', '#error=access_denied&state=s']) {
      expect(isSignInAnswer(answer), isTrue, reason: answer);
    }
    for (final other in ['', '#', '?', '?utm_source=mail', '#state=s', '?code=c', '?xcode=c&state=s', '#/specs?code']) {
      expect(isSignInAnswer(other), isFalse, reason: other);
    }
  });

  test('a link out of the app only leads to a page', () {
    expect(isWebAddress('https://github.com/example/shop/pull/9'), isTrue);
    expect(isWebAddress('http://192.168.1.4:3000/pulls/1'), isTrue);
    for (final other in ['', 'javascript:alert(1)', ' javascript:alert(1)', 'JavaScript:alert(1)', 'data:text/html,<script>', 'file:///etc/hosts', 'blob:https://x/1', '/relative', 'https:', 'https://']) {
      expect(isWebAddress(other), isFalse, reason: other);
    }
  });

  test('an iPhone signs in from its Home Screen, not from a tab', () {
    const here = (address: cloudAppAddress, server: cloudServer);
    CloudPlace place(TargetPlatform platform, {bool installed = false, CloudPage? page = here, bool web = true}) => cloudPlaceOf(page, web: web, platform: platform, installed: installed);
    expect(place(TargetPlatform.iOS), CloudPlace.installFirst);
    expect(place(TargetPlatform.iOS, installed: true), CloudPlace.here);
    expect(place(TargetPlatform.android), CloudPlace.here);
    expect(place(TargetPlatform.macOS), CloudPlace.here);
    expect(place(TargetPlatform.iOS, page: null), CloudPlace.elsewhere);
    expect(place(TargetPlatform.android, web: false), CloudPlace.webOnly);
  });
}
