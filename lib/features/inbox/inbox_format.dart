import 'package:flutter/material.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/inbox_models.dart';
import '../cloud/order_words.dart' show orderComputer;
import '../missions/pending_cards.dart' show cardKindTitle;

/// "just now", "7 min ago", "2 h ago", "3 d ago": how long a row has waited.
String inboxAge(BuildContext context, DateTime at, {DateTime? now}) {
  final minutes = (now ?? DateTime.now()).difference(at).inMinutes;
  if (minutes < 1) return context.tr('just now');
  if (minutes < 60) return context.trf('{n} min ago', {'n': minutes});
  if (minutes < 60 * 24) return context.trf('{n} h ago', {'n': minutes ~/ 60});
  return context.trf('{n} d ago', {'n': minutes ~/ (60 * 24)});
}

String inboxKindLabel(BuildContext context, InboxItem item) => context.tr(item.engine?.needs ?? switch (item.kind) {
      InboxKind.stopped => 'Spec stopped',
      InboxKind.amendment => 'Amendment asked',
      InboxKind.delivery => 'Ready to deliver',
      InboxKind.intent => 'Intent',
      InboxKind.chain => 'Chain waiting',
      InboxKind.limit => 'Limit reached',
      InboxKind.jira => 'Jira sync',
      InboxKind.mission => 'Connection lost',
      InboxKind.question => 'Decision',
      InboxKind.engine || InboxKind.other => 'Needs you',
    });

String inboxTitle(BuildContext context, InboxItem item) => item.title.isEmpty ? context.tr('Untitled mission') : item.title;

/// The lamp colour: a decision that waits, a stop, a failure.
Color inboxKindColor(BuildContext context, InboxKind kind) {
  final c = context.colors;
  return switch (kind) {
    InboxKind.amendment || InboxKind.question || InboxKind.intent => c.primary,
    InboxKind.delivery => c.success,
    InboxKind.stopped || InboxKind.chain || InboxKind.mission || InboxKind.engine || InboxKind.limit => c.warning,
    InboxKind.jira => c.danger,
    InboxKind.other => c.textMuted,
  };
}

IconData inboxKindIcon(InboxKind kind) => switch (kind) {
      InboxKind.stopped => Icons.pause_circle_outline,
      InboxKind.amendment => Icons.help_outline,
      InboxKind.delivery => Icons.outbox_outlined,
      InboxKind.intent => Icons.fact_check_outlined,
      InboxKind.chain => Icons.link,
      InboxKind.limit => Icons.savings_outlined,
      InboxKind.jira => Icons.sync_problem_outlined,
      InboxKind.mission => Icons.wifi_off_rounded,
      InboxKind.engine => Icons.power_off_outlined,
      InboxKind.question => Icons.question_answer_outlined,
      InboxKind.other => Icons.notifications_none,
    };

/// One plain-language line on why a row needs the person: Desktop's own
/// reason, else its short detail. What waits in the cloud's copy is worded
/// here as Desktop words it, with the computer that has it.
String? inboxHeadline(BuildContext context, InboxItem item) {
  // What an Intent asks says more than that it asks something.
  if (item.kind == InboxKind.intent) return item.detail ?? item.why;
  final waits = item.waits;
  if (waits == null) return item.why ?? item.detail;
  // Not known which computer yet: the reason of the row says who has it.
  final where = item.computer.isEmpty && item.why != null ? item.why! : context.trf(item.asks ? 'It is on {computer}.' : 'It is on {computer}. Here you only read it.', {'computer': orderComputer(context, item.computer)});
  return switch (waits) {
    'word' => '${context.tr('Everything passes; publishing waits for your word.')} $where',
    'findings' => '${context.tr('The reviews ran out and findings still block; only you can let it out as it is.')} $where',
    'workspace-plan' => '${context.tr(cardKindTitle(waits))} · $where',
    _ => '${context.tr('The mission asks you something.')} $where',
  };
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
