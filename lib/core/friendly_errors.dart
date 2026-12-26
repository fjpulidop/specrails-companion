import 'package:flutter/widgets.dart';

import 'localization.dart';

/// A failure told to the person: what happened in plain words, in their
/// language, and whether trying again can help.
class FriendlyError {
  final String message;
  final bool retryable;
  const FriendlyError(this.message, {this.retryable = true});
}

/// Turns what Desktop, the link or the app raised into a sentence the person
/// can act on. Known causes get their own words; anything else keeps Desktop's
/// text without its technical wrapping ("Exception: ", "tool(action): ",
/// "invalid-state: ").
FriendlyError friendlyError(BuildContext context, Object error) {
  final raw = '$error'
      .replaceFirst(RegExp(r'^(Exception|StateError|Bad state|FormatException):\s*'), '')
      .replaceFirst(RegExp(r'^specrails_\w+\(\w+\):\s*'), '')
      .replaceFirst(RegExp(r'^[a-z]+(-[a-z]+)+:\s*'), '')
      .trim();
  final lower = raw.toLowerCase();
  String t(String key) => context.tr(key);

  if (lower.contains('core sessions are unavailable') || lower.contains('flow_sessions_unavailable') || lower.contains('core agent sessions')) {
    return FriendlyError(t("Desktop can't start the agent's session right now. Restarting Specrails Desktop usually fixes it."));
  }
  if (lower.contains('desktop is unreachable') || lower == 'offline' || lower.contains('not connected') || lower.contains('connection closed')) {
    return FriendlyError(t("Can't reach Desktop. Check it is open and on the same network, then try again."));
  }
  if (lower.contains('timed out') || lower.contains('timeout')) {
    return FriendlyError(t('Desktop took too long to answer. Try again.'));
  }
  if (lower.contains('demo is read-only') || lower == 'demo') {
    return FriendlyError(t('The demo is read-only. Pair Desktop to do this.'), retryable: false);
  }
  if (lower.contains('turned off in desktop settings') || lower.contains('tier_disabled')) {
    return FriendlyError(t(raw), retryable: false);
  }
  if (lower.contains('usage limit') || lower.contains('rate limit')) {
    return FriendlyError(t("The AI provider's usage limit was reached. Try again when it resets."), retryable: false);
  }
  return FriendlyError(raw.isEmpty ? t('Something went wrong. Try again.') : t(raw));
}
