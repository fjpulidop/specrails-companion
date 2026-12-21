import 'package:flutter/material.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/inbox_models.dart';

/// "just now", "7 min ago", "2 h ago", "3 d ago": how long a row has waited.
String inboxAge(BuildContext context, DateTime at, {DateTime? now}) {
  final minutes = (now ?? DateTime.now()).difference(at).inMinutes;
  if (minutes < 1) return context.tr('just now');
  if (minutes < 60) return context.trf('{n} min ago', {'n': minutes});
  if (minutes < 60 * 24) return context.trf('{n} h ago', {'n': minutes ~/ 60});
  return context.trf('{n} d ago', {'n': minutes ~/ (60 * 24)});
}

String inboxKindLabel(BuildContext context, InboxKind kind) => context.tr(switch (kind) {
      InboxKind.stopped => 'Spec stopped',
      InboxKind.amendment => 'Amendment asked',
      InboxKind.delivery => 'Ready to deliver',
      InboxKind.chain => 'Chain waiting',
      InboxKind.limit => 'Limit reached',
      InboxKind.jira => 'Jira sync',
      InboxKind.mission => 'Connection lost',
      InboxKind.other => 'Needs you',
    });

/// The lamp colour: a decision that waits, a stop, a failure.
Color inboxKindColor(BuildContext context, InboxKind kind) {
  final c = context.colors;
  return switch (kind) {
    InboxKind.amendment => c.primary,
    InboxKind.delivery => c.success,
    InboxKind.stopped || InboxKind.chain || InboxKind.mission || InboxKind.limit => c.warning,
    InboxKind.jira => c.danger,
    InboxKind.other => c.textMuted,
  };
}

IconData inboxKindIcon(InboxKind kind) => switch (kind) {
      InboxKind.stopped => Icons.pause_circle_outline,
      InboxKind.amendment => Icons.help_outline,
      InboxKind.delivery => Icons.outbox_outlined,
      InboxKind.chain => Icons.link,
      InboxKind.limit => Icons.savings_outlined,
      InboxKind.jira => Icons.sync_problem_outlined,
      InboxKind.mission => Icons.wifi_off_rounded,
      InboxKind.other => Icons.notifications_none,
    };

/// One plain-language line on why a row needs the person: Desktop's own
/// reason, else its short detail.
String? inboxHeadline(BuildContext context, InboxItem item) => item.why ?? item.detail;

/// 8:00 tomorrow, local time.
DateTime tomorrowMorning(DateTime now) => DateTime(now.year, now.month, now.day + 1, 8);
