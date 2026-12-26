import 'dart:convert';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

/// The commit of the page that is at this address now, or null when it is not known.
Future<String?> servedCommit() async {
  try {
    final answer = await web.window.fetch('build-info.json'.toJS, web.RequestInit(cache: 'no-store')).toDart;
    final info = answer.ok ? jsonDecode((await answer.text().toDart).toDart) : null;
    return info is Map ? info['sourceCommit'] as String? : null;
  } catch (_) {
    return null;
  }
}

void loadPage() => web.window.location.reload();
