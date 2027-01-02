import 'package:flutter/material.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/inbox_models.dart';
import '../../widgets/common.dart' show formatUsd;
import '../cloud/order_words.dart' show orderComputer;
import '../missions/pending_cards.dart' show cardKindTitle;
import '../specs/spec_actions.dart' show heldText, notStartedText;
import '../specs/spec_words.dart' show countWords, reasonWords, stopDetail;

/// "just now", "7 min ago", "2 h ago", "3 d ago": how long a row has waited.
String inboxAge(BuildContext context, DateTime at, {DateTime? now}) {
  final minutes = (now ?? DateTime.now()).difference(at).inMinutes;
  if (minutes < 1) return context.tr('just now');
  if (minutes < 60) return context.trf('{n} min ago', {'n': minutes});
  if (minutes < 60 * 24) return context.trf('{n} h ago', {'n': minutes ~/ 60});
  return context.trf('{n} d ago', {'n': minutes ~/ (60 * 24)});
}

/// What a row waits for, in the words that Desktop has for the same.
String inboxKindLabel(BuildContext context, InboxItem item) => switch (item.kind) {
  InboxKind.intent when item.lapsed == null && item.questions > 0 => countWords(context, item.questions, 'One question waits for you', '{count} questions wait for you'),
  InboxKind.engine => context.tr(item.engine?.needs ?? 'Needs you'),
  InboxKind.left when item.schedule?.isOver == false => context.tr('Work paused'),
  InboxKind.left when (item.schedule?.count ?? 1) > 1 => countWords(context, item.schedule!.count, '{count} Spec did not start', '{count} Specs did not start'),
  final kind => context.tr(switch (kind) {
    InboxKind.stopped => 'Spec stopped',
    InboxKind.amendment => 'Change to a criterion asked',
    InboxKind.delivery => (item.delivery ?? item.waits) == 'findings' ? 'Review findings still block it' : 'Ready: waits for your word',
    InboxKind.intent => item.lapsed != null ? 'Your yes did not go ahead' : item.chainId != null ? 'A plan waits for your word' : 'An Intent waits for your word',
    InboxKind.start => 'It could not start',
    InboxKind.chain => item.chain?.isHeld == true ? 'Chain held' : 'Chain waiting on a stopped Spec',
    InboxKind.finished => 'Plan finished',
    InboxKind.abandoned => 'Nobody is building it any more',
    InboxKind.limit => 'Work paused',
    InboxKind.mission => 'Connection lost · waiting for you',
    InboxKind.question => 'Decision',
    InboxKind.missing => 'Something is missing before it starts',
    InboxKind.left => 'It did not start and waits for you',
    InboxKind.engine || InboxKind.other => 'Needs you',
  }),
};

/// What it waits for is done on the screen that it opens, with all of it in front.
bool isDoneOnItsScreen(InboxItem item) => item.kind == InboxKind.intent || item.kind == InboxKind.finished;

/// What starts by itself at an hour waits for it: that is done where the whole night is.
bool isOfSchedule(InboxItem item) => item.kind == InboxKind.missing || item.kind == InboxKind.left;

/// The screen that a row opens, as Desktop's own button to it says. Null when it has none here.
String? inboxOpens(BuildContext context, InboxItem item) => switch (item) {
  InboxItem(kind: InboxKind.missing || InboxKind.left) => context.tr('Open Scheduled'),
  InboxItem(kind: InboxKind.chain, chainId: _?) => context.tr('Open chain'),
  InboxItem(kind: InboxKind.intent, specId: _?) => context.tr('Open Intent'),
  InboxItem(specId: _?) => context.tr('Open Spec'),
  InboxItem(chainId: _?) => context.tr('Open plan'),
  InboxItem(mission: _?) => context.tr('Open mission'),
  _ => null,
};

String inboxTitle(BuildContext context, InboxItem item) => switch (item.limit) {
  null => item.title.isEmpty ? context.tr('Untitled mission') : item.title,
  InboxLimit(:final scope, :final period) => context.tr(switch ((scope, period)) {
    ('project', 'day') => 'Project daily limit reached',
    ('project', 'week') => 'Project weekly limit reached',
    ('project', _) => 'Project monthly limit reached',
    (_, 'day') => 'App-wide daily limit reached',
    (_, 'week') => 'App-wide weekly limit reached',
    _ => 'App-wide monthly limit reached',
  }),
};

/// How much of a limit is spent.
String limitSpentText(BuildContext context, InboxLimit limit) => context.trf('{spent} of {limit} spent', {'spent': formatUsd(context, limit.spentUsd), 'limit': formatUsd(context, limit.limitUsd)});

/// The lamp colour: a decision that waits, a stop, a failure.
Color inboxKindColor(BuildContext context, InboxKind kind) {
  final c = context.colors;
  return switch (kind) {
    InboxKind.amendment || InboxKind.question || InboxKind.intent => c.primary,
    InboxKind.delivery || InboxKind.finished => c.success,
    InboxKind.stopped || InboxKind.start || InboxKind.chain || InboxKind.abandoned || InboxKind.mission || InboxKind.engine || InboxKind.missing || InboxKind.left || InboxKind.limit => c.warning,
    InboxKind.other => c.textMuted,
  };
}

IconData inboxKindIcon(InboxKind kind) => switch (kind) {
      InboxKind.stopped => Icons.pause_circle_outline,
      InboxKind.amendment => Icons.help_outline,
      InboxKind.delivery => Icons.outbox_outlined,
      InboxKind.intent => Icons.fact_check_outlined,
      InboxKind.start => Icons.play_disabled_outlined,
      InboxKind.chain => Icons.link,
      InboxKind.finished => Icons.task_alt,
      InboxKind.abandoned => Icons.desktop_access_disabled_outlined,
      InboxKind.limit => Icons.savings_outlined,
      InboxKind.mission => Icons.wifi_off_rounded,
      InboxKind.engine => Icons.power_off_outlined,
      InboxKind.missing => Icons.rule_outlined,
      InboxKind.left => Icons.schedule_outlined,
      InboxKind.question => Icons.question_answer_outlined,
      InboxKind.other => Icons.notifications_none,
    };

/// One plain-language line on why a row needs the person, as Desktop's own
/// inbox has it: what an Intent asks, why something stopped or did not start,
/// how much of a limit is spent. Null when what it waits for ([inboxKindLabel])
/// says it all. Of what another computer has, which one.
String? inboxHeadline(BuildContext context, InboxItem item) {
  if (item.waits case final waits?) {
    // Not known which computer yet: the reason of the row says who has it.
    final where = item.computer.isEmpty && item.why != null ? item.why! : context.trf(item.asks ? 'It is on {computer}.' : 'It is on {computer}. Here you only read it.', {'computer': orderComputer(context, item.computer)});
    return switch (waits) {
      'word' || 'findings' => where,
      'workspace-plan' => '${context.tr(cardKindTitle(waits))} · $where',
      _ => '${context.tr('The mission asks you something.')} $where',
    };
  }
  if (item.elsewhere) return item.why ?? item.detail;
  if (item.limit case final limit?) return limitSpentText(context, limit);
  if (item.kind == InboxKind.abandoned && item.computer.isNotEmpty) return context.trf('{computer} was building it and is no longer one of your computers. You can continue it on the computer.', {'computer': item.computer});
  if (item.lapsed case final lapsed?) {
    return switch (lapsed.why) {
      // What it asks says it.
      'asks' => item.detail,
      'marks' => context.tr('Auto Check would still change something in it'),
      'unread' => context.tr('It could not be read. Say yes again to have it read once more'),
      'refused' when lapsed.refusal.code == 'to-decide' => context.tr('There is something to decide before it can start'),
      'refused' when lapsed.refusal.code == 'being-built' => context.tr('Its mission is building another Spec'),
      'refused' => notStartedText(context, lapsed.refusal),
      _ => context.tr('It has changed since. Read it again and decide'),
    };
  }
  if (item.notStarted case final failed?) return notStartedText(context, failed);
  // Its reason comes only with the whole of the row.
  if (item.stop case final stop? when stopDetail(context, stop).isNotEmpty) return stopDetail(context, stop);
  if (item.chain?.start case final start?) return heldText(context, '', start);
  // What its provider answered is told in the mission: here, as its card says it.
  if (item.kind == InboxKind.mission) return context.tr('Waiting ended. Retry when the network is back.');
  final progress = switch (item.chain) {
    (:final done, :final total, isHeld: _, start: _) when total > 0 => context.trf('{done} of {total} Specs done', {'done': done > total ? total : done, 'total': total}),
    _ => null,
  };
  if (item.kind == InboxKind.finished) return [?progress, context.tr('not merged yet')].join(' · ');
  if (item.detail case final detail?) return reasonWords(context, detail);
  // Desktop says there only what the row says already: that it is ready, or that it waits for their word.
  return progress ?? (item.kind == InboxKind.delivery || item.kind == InboxKind.intent ? null : item.why);
}

/// What an engine, or git, asks of the person on [computer]. What it said itself only where nothing says better what to do: one that
/// fails, a key of git. [where] says who has it when it is not the computer that this phone is connected to.
String engineWords(BuildContext context, InboxItem item, {String? computer, String? where}) {
  final engine = item.engine!, isGit = engine.of == 'git';
  if (computer == null || engine.why != 'signin' || isGit && engine.command == null) return [?item.detail, ?where].join(' ');
  return context.trf('Sign in to {engine} on {computer}. The Specs that wait for it go on by themselves.', {'engine': isGit ? 'GitHub' : item.title, 'computer': orderComputer(context, computer)});
}

/// 8:00 tomorrow, local time.
DateTime tomorrowMorning(DateTime now) => DateTime(now.year, now.month, now.day + 1, 8);
