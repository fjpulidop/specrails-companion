import 'package:flutter/foundation.dart' show TargetPlatform;

import 'device.dart';

/// The only address where Companion signs in to the cloud. It is part of what
/// the server knows about the app, so it does not change with the build.
const cloudAppAddress = 'https://companion.specrails.dev/';

/// The cloud itself.
const cloudServer = 'https://cloud.specrails.dev';

/// What the cloud keeps of the person, for whoever is about to sign in.
const cloudPrivacyNotice = 'https://specrails.dev/privacy';

/// A cloud on this very computer, while developing. It is only obeyed on a
/// page of this computer: a published build that carried it would ignore it.
const _developmentServer = String.fromEnvironment('COMPANION_CLOUD_SERVER');

/// Where the page comes back to after signing in, and the cloud it talks to.
typedef CloudPage = ({String address, String server});

/// What this page is for the cloud.
enum CloudPlace {
  /// Signing in works here.
  here,

  /// The web app at another address: it says which one and opens it.
  elsewhere,

  /// An iPhone or iPad browser tab: what a tab keeps is forgotten after a week
  /// without a visit, and the installed app does not see it.
  installFirst,

  /// Not a web page: the native apps do not do it yet.
  webOnly,
}

bool _loopback(Uri uri) => uri.scheme == 'http' && const {'localhost', '127.0.0.1', '::1'}.contains(uri.host);

/// The cloud [page] may sign in to, or null when it may not.
CloudPage? cloudPageOf(Uri page, {String developmentServer = _developmentServer}) {
  if (!page.isScheme('https') && !page.isScheme('http')) return null;
  if ('${page.origin}${page.path}' == cloudAppAddress && page.userInfo.isEmpty) return (address: cloudAppAddress, server: cloudServer);
  final server = Uri.tryParse(developmentServer);
  if (server == null || !_loopback(page) || !_loopback(server) || server.path.isNotEmpty) return null;
  return (address: '${page.origin}${page.path}', server: server.origin);
}

/// Where the person is, for the first screen and the sign-in one.
CloudPlace cloudPlaceOf(CloudPage? page, {required bool web, required TargetPlatform platform, required bool installed}) => !web
    ? CloudPlace.webOnly
    : page == null
    ? CloudPlace.elsewhere
    : platform == TargetPlatform.iOS && !installed
    ? CloudPlace.installFirst
    : CloudPlace.here;

/// Whether [brought], what the page was opened with after `?` or `#`, is the
/// answer of a sign-in. Any other link may carry something there too.
bool isSignInAnswer(String brought) {
  final said = brought.isEmpty ? const <String>{} : brought.substring(1).split('&').map((part) => part.split('=').first).toSet();
  return said.contains('state') && (said.contains('code') || said.contains('error'));
}

/// Whether [address] is a page of [server], the only place a sign-in may take the person to.
bool isPageOfCloud(String address, String server) {
  final uri = Uri.tryParse(address);
  return uri != null && (uri.scheme == 'https' || uri.scheme == 'http') && uri.host.isNotEmpty && uri.userInfo.isEmpty && uri.origin == server;
}

/// How this phone is called on the person's computers (the name, to be said in their language).
({String name, String platform}) cloudPhone({required bool tablet}) => switch (appPlatform) {
  TargetPlatform.iOS => (name: tablet ? 'iPad' : 'iPhone', platform: 'ios-web'),
  TargetPlatform.android => (name: tablet ? 'Android tablet' : 'Android phone', platform: 'android-web'),
  _ => (name: 'Web browser', platform: 'web'),
};
