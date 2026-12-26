import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mcp_client.dart' show McpOffer;
import '../../data/mission_models.dart';
import '../../widgets/technical_details.dart';
import 'mission_cards.dart';
import 'mission_content.dart' show MissionMarkdown;
import 'mission_protocol.dart';
import 'model_picker.dart' show providerLabel;

/// The cards Desktop writes into a mission on its own: a usage limit, a lost
/// connection to the provider, the app's tests. What they hold is Desktop's
/// (`mobile-view.ts`), what they decide goes through its MCP tools.
class MissionEventCard extends StatelessWidget {
  /// The card as the snapshot carries it (`kind` and its facts).
  final Map<String, dynamic> card;

  /// The decisions it takes now, as buttons.
  final List<CardAction> actions;

  /// Told when the provider's own words are opened: what is under them moves down.
  final VoidCallback? onOpen;
  const MissionEventCard({super.key, required this.card, this.actions = const [], this.onOpen});

  /// The kinds this draws as a card (the others are lines, or nothing).
  static const kinds = {'usage-limit', 'mobile-tests', 'mission-network-wait'};

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final d = card;
    final body = <Widget>[];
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

    // What the provider said, in its words.
    void details(String text) {
      if (text.trim().isNotEmpty) body.add(TechnicalDetails(text: text.trim(), onOpen: onOpen));
    }

    void bullet(String text, {IconData icon = Icons.circle, Color? color, double size = 6}) {
      gap(8);
      body.add(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: EdgeInsets.only(top: size < 10 ? 7 : 2), child: Icon(icon, size: size, color: color ?? c.textMuted)),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 14.5, height: 1.35))),
      ]));
    }

    final String title;
    final IconData icon;
    var tone = c.info;
    switch (d['kind']) {
      case 'usage-limit':
        icon = Icons.speed_outlined;
        tone = c.warning;
        final provider = providerLabel('${d['provider'] ?? ''}');
        title = whyItWaits(context, d)!;
        final at = parseDesktopTime(d['resumeAt']);
        prose(at == null
            ? context.trf('{provider} refuses requests until its limit resets.', {'provider': provider})
            : context.trf('{provider} refuses requests until {time}.', {'provider': provider, 'time': cardTime(context, at)}));
        details(cardString(d['message']));
      case 'mission-network-wait':
        // The mission waits for its provider's network: `live` is the wait as it stands now.
        icon = Icons.wifi_off_rounded;
        tone = c.warning;
        title = whyItWaits(context, d)!;
        final live = d['live'] is Map ? d['live'] as Map : const {};
        final next = parseDesktopTime(live['nextProbeAt']);
        final mode = '${live['mode'] ?? 'manual'}';
        prose(mode == 'manual'
            ? context.tr('Waiting ended. Retry when the network is back.')
            : live['paused'] == true
            ? context.tr('Waiting is paused: nothing continues until you retry or wait again.')
            : mode == 'auto'
            ? (next == null ? context.tr('The mission continues by itself when the network is back.') : context.trf('The mission continues by itself when the network is back. Next check {time}.', {'time': cardTime(context, next)}))
            : (next == null ? context.tr('It retries once when the network is back.') : context.trf('It retries once when the network is back. Next check {time}.', {'time': cardTime(context, next)})));
        final held = live['queued'] is num ? (live['queued'] as num).toInt() : 0;
        if (held > 0) muted(context.trf(held == 1 ? '{n} message held until it continues' : '{n} messages held until it continues', {'n': held}));
        details(cardString(live['reason']));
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
      default:
        title = context.tr('Card unavailable');
        icon = Icons.info_outline;
        tone = c.textMuted;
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
      busy: d['kind'] == 'mobile-tests' && d['state'] == 'running',
      child: body.isEmpty ? null : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body),
    );
  }
}

/// What keeps the agent from going on, when [card] is about that.
String? whyItWaits(BuildContext context, Map<String, dynamic>? card) {
  final provider = {'provider': providerLabel('${card?['provider'] ?? ''}')};
  return switch (card?['kind']) {
    'usage-limit' => context.trf('{provider} usage limit reached', provider),
    'mission-network-wait' => context.trf('Connection to {provider} lost', provider),
    _ => null,
  };
}

/// [offer] with its moment said as this phone says it: Desktop names the one of
/// going on after a limit as it keeps it.
McpOffer offerHere(BuildContext context, McpOffer offer) {
  final options = offer.args['options'], at = options is Map ? options['at'] : null, moment = parseDesktopTime(at);
  return moment == null ? offer : offer.named(offer.label.replaceAll('$at', cardTime(context, moment)));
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
  'policy-denied' => (
    text: '${card['tool'] ?? ''} · ${context.tr('Blocked by a rule')}${cardString(card['reason']).isEmpty ? '' : ': ${card['reason']}'}',
    icon: (a) => a ? CupertinoIcons.shield : Icons.shield_outlined,
    alert: false,
  ),
  // Waiting for the provider's network (its live card is drawn apart): how it went.
  'mission-network-wait' => (
    text: switch (card['status']) {
      'resumed' => context.tr(card['by'] == 'person' ? 'Continued after the connection was lost' : 'Connection back · continued'),
      'expired' => context.trf('Stopped waiting for the network after {n} min', {'n': card['minutes'] is num ? (card['minutes'] as num).toInt() : 30}),
      'cancelled' => context.tr(card['by'] == 'stop' ? 'Stopped while waiting for the network' : 'Stopped waiting for the network'),
      _ => context.trf('Connection to {provider} lost', {'provider': providerLabel('${card['provider'] ?? ''}')}),
    },
    icon: (a) => card['status'] == 'resumed' ? Icons.wifi_rounded : card['status'] == 'cancelled' ? Icons.block : Icons.wifi_off_rounded,
    alert: card['status'] == 'expired',
  ),
  // An autonomous mission went on by itself after a limit, or reached its daily cap.
  'mission-auto-continue' => (
    text: card['status'] == 'capped'
        ? context.trf('Paused: {n} automatic continuations reached today', {'n': card['max'] is num ? (card['max'] as num).toInt() : 0})
        : card['attempt'] is num && card['max'] is num
        ? context.trf('Continued on its own ({attempt} of {max} today)', {'attempt': (card['attempt'] as num).toInt(), 'max': (card['max'] as num).toInt()})
        : context.tr('Continued on its own'),
    icon: (a) => card['status'] == 'capped' ? Icons.pause_circle_outline : Icons.replay_rounded,
    alert: false,
  ),
  // Specrails healed message delivery (a message that waited behind background work, a turn that looked stuck).
  'mission-healed' => (
    text: context.tr(switch (card['action']) {
      'settled-turn' => 'Mission un-stuck',
      'released-stranded' => 'Released a stuck message',
      'delivered-queue' => 'Delivered waiting messages',
      _ => 'Delivered your message',
    }),
    icon: (a) => Icons.build_outlined,
    alert: false,
  ),
  'mcp-action' => (
    text: '${card['client'] ?? 'MCP'} · ${'${card['tool'] ?? ''}'.replaceFirst('specrails_', '')}.${card['action'] ?? ''}${card['ok'] == false ? ' · ${context.tr('Failed')}' : ''}',
    icon: (a) => Icons.power_outlined,
    alert: false,
  ),
  _ => null,
};
