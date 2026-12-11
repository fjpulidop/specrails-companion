import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mission_models.dart';
import 'mission_cards.dart';
import 'mission_content.dart' show MissionMarkdown;
import 'mission_protocol.dart';
import 'model_picker.dart' show providerLabel;

/// The cards Desktop writes into a mission on its own: a PR whose checks can
/// be watched, a usage limit, what an Intent delivered or what came back, a
/// run that failed, the app's tests. What they hold is Desktop's
/// (`mobile-view.ts`), what they decide goes through its MCP tools.
class MissionEventCard extends StatelessWidget {
  /// The card as the snapshot carries it (`kind` and its facts).
  final Map<String, dynamic> card;

  /// The decisions it takes now, as buttons.
  final List<CardAction> actions;


  /// Opens the delivery it speaks of.
  final VoidCallback? onReview;

  /// Opens the spec it speaks of.
  final ValueChanged<int>? onOpenSpec;
  const MissionEventCard({super.key, required this.card, this.actions = const [], this.onReview, this.onOpenSpec});

  /// The kinds this draws as a card (the others are lines, or nothing).
  static const kinds = {'pr-ci-offer', 'usage-limit', 'flow-delivered', 'flow-return-briefing', 'mobile-tests', 'mobile-test-offer'};

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final d = card;
    final body = <Widget>[];
    final links = <Widget>[];
    void gap([double h = 12]) => body.add(SizedBox(height: h));
    void prose(String text) {
      if (text.trim().isEmpty) return;
      gap();
      body.add(MissionMarkdown(text: text));
    }

    void muted(String text) {
      if (text.trim().isEmpty) return;
      gap(10);
      body.add(Text(text, style: TextStyle(fontSize: 13, height: 1.4, color: c.textMuted)));
    }

    void bullet(String text, {IconData icon = Icons.circle, Color? color, double size = 6}) {
      gap(8);
      body.add(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: EdgeInsets.only(top: size < 10 ? 7 : 2), child: Icon(icon, size: size, color: color ?? c.textMuted)),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 14.5, height: 1.35))),
      ]));
    }

    void link(Key key, String label, IconData icon, VoidCallback onTap) => links.add(
      OutlinedButton.icon(key: key, onPressed: onTap, style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)), icon: Icon(icon, size: 18), label: Text(label)),
    );
    void openUrl(String label, Object? url) {
      final uri = Uri.tryParse('${url ?? ''}');
      if (uri == null || !const {'https', 'http'}.contains(uri.scheme)) return;
      link(ValueKey('card-link-$uri'), label, Icons.open_in_new, () => launchUrl(uri, mode: LaunchMode.externalApplication));
    }

    final String title;
    final IconData icon;
    var tone = c.info;
    switch (d['kind']) {
      case 'pr-ci-offer':
        icon = Icons.fact_check_outlined;
        final number = d['prNumber'] is num ? '#${d['prNumber']}' : '${d['repository'] ?? ''}'.trim();
        final pr = number.isEmpty ? context.tr('this PR') : number;
        switch (d['state']) {
          case 'offered':
            title = context.trf('Watch and fix the CI of PR {pr}', {'pr': pr});
            prose(context.tr('Specrails waits for the PR’s checks, fixes failing ones, resolves merge conflicts with the base branch and pushes the fixes to the same PR until it is green. It runs on its own; you decide when.'));
            muted(context.tr('It never force-pushes, merges, publishes or closes the PR, and never weakens a check.'));
          case 'started':
            title = context.trf('Fixing the CI of PR {pr}', {'pr': pr});
          case 'green':
            tone = c.success;
            title = context.trf('PR {pr}: all checks are green', {'pr': pr});
          case 'no-ci':
            tone = c.textMuted;
            title = context.trf('PR {pr} has no CI checks', {'pr': pr});
          case 'needs-attention':
            tone = c.warning;
            title = context.trf('PR {pr} is pushed; its CI is not green yet', {'pr': pr});
            prose(cardString(d['reason']));
          default:
            tone = c.textMuted;
            title = context.trf('CI watch for PR {pr} not started.', {'pr': pr});
        }
        final prs = d['prs'] is List ? (d['prs'] as List).whereType<Map>().toList() : const <Map>[];
        if (prs.length > 1) {
          for (final p in prs) {
            openUrl(context.trf('Open PR {pr}', {'pr': p['repository'] ?? (p['prNumber'] is num ? '#${p['prNumber']}' : '')}), p['prUrl']);
          }
        } else {
          openUrl(context.trf('Open PR {pr}', {'pr': pr}), d['prUrl']);
        }
      case 'usage-limit':
        icon = Icons.speed_outlined;
        tone = c.warning;
        final provider = providerLabel('${d['provider'] ?? ''}');
        title = context.trf('{provider} usage limit reached', {'provider': provider});
        final at = parseDesktopTime(d['resumeAt']);
        prose(at == null
            ? context.trf('{provider} refuses requests until its limit resets.', {'provider': provider})
            : context.trf('{provider} refuses requests until {time}.', {'provider': provider, 'time': cardTime(context, at)}));
      case 'flow-delivered':
        icon = Icons.celebration_outlined;
        tone = c.success;
        title = context.tr('Intent delivered');
        if (cardString(d['specTitle']).isNotEmpty) {
          gap(14);
          body.add(Text('${d['ticketId'] is num ? '#${d['ticketId']} · ' : ''}${d['specTitle']}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, height: 1.3)));
        }
        final integration = d['integration'] is Map ? d['integration'] as Map : const {};
        muted([
          if (integration['kind'] == 'local')
            context.trf('Integrated locally into {branch}', {'branch': integration['baseBranch'] ?? ''})
          else if (integration['kind'] == 'pr')
            context.tr(integration['merged'] == true
                ? 'Integrated: pull request merged'
                : integration['draft'] == true
                ? 'Draft: pull request'
                : 'Open for review: pull request'),
          ?_diff(d['diff']),
        ].join(' · '));
        final repositories = d['repositories'] is List ? (d['repositories'] as List).whereType<Map>().toList() : const <Map>[];
        if (d['ticketId'] is num && onOpenSpec != null) link(const ValueKey('card-open-spec'), context.tr('Open the spec'), Icons.description_outlined, () => onOpenSpec!((d['ticketId'] as num).toInt()));
        if (repositories.length > 1) {
          for (final r in repositories) {
            openUrl(context.trf('Open PR {pr}', {'pr': r['name'] ?? ''}), r['prUrl']);
          }
        } else {
          openUrl(context.tr('View the pull request'), d['prUrl']);
        }
      case 'flow-return-briefing':
        icon = Icons.rate_review_outlined;
        tone = c.warning;
        final issues = cardStrings(d['issues']);
        final checks = d['failingChecks'] is List ? (d['failingChecks'] as List).whereType<Map>().toList() : const <Map>[];
        title = context.tr(issues.isEmpty && checks.isEmpty ? 'Why the hand-off stopped' : 'What the reviewer asked for');
        prose(cardString(d['summary']));
        if (issues.isEmpty && checks.isEmpty && cardString(d['summary']).isEmpty) prose(context.tr('The hand-off stopped before delivery; your changes are back in this Intent, intact.'));
        for (final issue in issues) {
          bullet(issue);
        }
        for (final check in checks) {
          bullet('${check['command'] ?? ''}', icon: Icons.highlight_off, color: c.danger, size: 16);
        }
      case 'mobile-tests':
        icon = Icons.phone_iphone;
        final suites = d['suites'] is List ? (d['suites'] as List).whereType<Map>().toList() : const <Map>[];
        num sum(String key) => suites.fold<num>(0, (n, s) => n + (s[key] is num ? s[key] as num : 0));
        switch (d['state']) {
          case 'passed':
            tone = c.success;
            title = context.trf('App tests: all {n} pass', {'n': sum('total')});
          case 'failed':
            tone = c.danger;
            title = context.trf('App tests: {n} of {total} fail', {'n': sum('failed'), 'total': sum('total')});
          case 'error':
            tone = c.warning;
            title = context.tr('The app\'s tests could not run');
            prose(cardString(d['detail']));
          default:
            title = context.tr('Running the app\'s tests…');
        }
        for (final s in suites) {
          final failed = s['failed'] is num ? (s['failed'] as num) : 0;
          bullet('${s['label'] ?? ''} · ${context.trf('{done} of {total}', {'done': s['passed'] ?? 0, 'total': s['total'] ?? 0})}', icon: failed > 0 ? Icons.highlight_off : Icons.check_circle_outline, color: failed > 0 ? c.danger : c.success, size: 16);
        }
      case 'mobile-test-offer':
        icon = Icons.phone_iphone;
        final devices = d['devices'] is List ? (d['devices'] as List).whereType<Map>().map((x) => '${x['name'] ?? ''}').where((x) => x.isNotEmpty).join(', ') : '';
        switch (d['state']) {
          case 'started':
            title = context.tr('Building and installing on the device…');
          case 'launched':
            tone = c.success;
            title = context.trf('Running {devices}', {'devices': devices});
          case 'failed':
            tone = c.danger;
            title = context.tr('The mobile test did not finish');
            prose(cardString(d['reason']));
          case 'expired':
            tone = c.textMuted;
            title = context.tr('Mobile test no longer available');
          case 'dismissed':
            tone = c.textMuted;
            title = context.tr('Mobile test skipped for this delivery.');
          default:
            title = context.tr('Test in Mobile Device');
            // Its simulators and devices are the computer's.
            muted(context.tr('It runs on the devices of your computer: start it there.'));
        }
      default:
        title = context.tr('Card unavailable');
        icon = Icons.info_outline;
        tone = c.textMuted;
    }
    if (onReview != null) link(const ValueKey('card-review'), context.tr('See the changes'), Icons.difference_outlined, onReview!);
    for (final l in links) {
      gap(10);
      body.add(l);
    }
    if (actions.isNotEmpty) {
      gap(14);
      for (final a in actions) {
        body.add(Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: a.quiet
              ? TextButton(onPressed: a.onTap, style: TextButton.styleFrom(minimumSize: const Size.fromHeight(40), foregroundColor: c.textMuted), child: Text(a.label, textAlign: TextAlign.center))
              : a.primary
              ? FilledButton(onPressed: a.onTap, style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)), child: Text(a.label, textAlign: TextAlign.center))
              : OutlinedButton(onPressed: a.onTap, style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)), child: Text(a.label, textAlign: TextAlign.center)),
        ));
      }
    }
    return MissionCardFrame(
      icon: icon,
      title: title,
      tone: tone,
      busy: (d['kind'] == 'pr-ci-offer' && d['state'] == 'started') || (d['kind'] == 'mobile-tests' && d['state'] == 'running') || (d['kind'] == 'mobile-test-offer' && d['state'] == 'started'),
      child: body.isEmpty ? null : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body),
    );
  }

  static String? _diff(Object? raw) {
    if (raw is! Map) return null;
    num? n(List<String> keys) => keys.map((k) => raw[k]).whereType<num>().firstOrNull;
    final added = n(['additions', 'insertions']), removed = n(['deletions']);
    return added == null && removed == null ? null : '+${added ?? 0} −${removed ?? 0}';
  }
}

/// A moment as the person reads it: the time today, the day too otherwise.
String cardTime(BuildContext context, DateTime at) {
  final l = MaterialLocalizations.of(context);
  final time = l.formatTimeOfDay(TimeOfDay.fromDateTime(at), alwaysUse24HourFormat: MediaQuery.of(context).alwaysUse24HourFormat);
  return DateUtils.isSameDay(at, DateTime.now()) ? time : '${l.formatShortMonthDay(at)}, $time';
}

/// What a card row reads as when it is a line of the conversation, not a
/// card: a tool call a rule stopped, what an MCP client did. Null: neither.
({String text, IconData Function(bool apple) icon, bool alert})? missionEventLine(BuildContext context, Map<String, dynamic> card) => switch (card['kind']) {
  // When a run failed, in plain words: its card above carries the way out.
  'run-failure' => (
    text: 'Rail ${(card['railIndex'] is num ? (card['railIndex'] as num).toInt() : 0) + 1} · ${context.tr(runFailureLabel(cardString(card['code'])))}',
    icon: (a) => const {'cancelled', 'run_stopped'}.contains(card['code']) ? Icons.stop_circle_outlined : Icons.error_outline,
    alert: !const {'cancelled', 'run_stopped'}.contains(card['code']),
  ),
  'policy-denied' => (
    text: '${card['tool'] ?? ''} · ${context.tr('Blocked by a rule')}${cardString(card['reason']).isEmpty ? '' : ': ${card['reason']}'}',
    icon: (a) => a ? CupertinoIcons.shield : Icons.shield_outlined,
    alert: false,
  ),
  'mcp-action' => (
    text: '${card['client'] ?? 'MCP'} · ${'${card['tool'] ?? ''}'.replaceFirst('specrails_', '')}.${card['action'] ?? ''}${card['ok'] == false ? ' · ${context.tr('Failed')}' : ''}',
    icon: (a) => Icons.power_outlined,
    alert: false,
  ),
  _ => null,
};
