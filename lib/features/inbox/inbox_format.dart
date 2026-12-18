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
      InboxKind.question => 'Agent question',
      InboxKind.review => 'Review ready',
      InboxKind.blocked => 'Run blocked',
      InboxKind.connection => 'Connection lost',
      InboxKind.failed => 'Run failed',
      InboxKind.budget => 'Budget reached',
      InboxKind.jira => 'Jira sync',
      InboxKind.other => 'Needs you',
    });

/// The lamp colour: questions and reviews wait on a decision, failures are red.
Color inboxKindColor(BuildContext context, InboxKind kind) {
  final c = context.colors;
  return switch (kind) {
    InboxKind.question => c.primary,
    InboxKind.review => c.success,
    InboxKind.blocked || InboxKind.connection || InboxKind.budget => c.warning,
    InboxKind.failed => c.danger,
    InboxKind.jira || InboxKind.other => c.textMuted,
  };
}

IconData inboxKindIcon(InboxKind kind) => switch (kind) {
      InboxKind.question => Icons.help_outline,
      InboxKind.review => Icons.rate_review_outlined,
      InboxKind.blocked => Icons.block,
      InboxKind.connection => Icons.wifi_off_rounded,
      InboxKind.failed => Icons.error_outline,
      InboxKind.budget => Icons.savings_outlined,
      InboxKind.jira => Icons.sync_problem_outlined,
      InboxKind.other => Icons.notifications_none,
    };

/// One plain-language line on why a row needs the person: the diagnosis
/// headline when Desktop knows the cause, else its short detail.
String? inboxHeadline(BuildContext context, InboxItem item) {
  final d = item.diagnosis;
  if (d != null && d.confident) {
    switch (d.kind) {
      case 'provider_limit':
        return context.tr("The AI provider's usage limit was reached");
      case 'environment':
        return context.tr("The environment can't run the checks");
      case 'tests_failed':
        return context.tr('Tests failed');
      case 'blocked':
        return context.tr('The run is blocked');
      case 'timeout':
        return context.tr('The run ran out of time');
      case 'tool_inactivity':
        return context.tr('The agent went quiet');
      case 'crash':
        return context.tr('The agent stopped unexpectedly');
    }
  }
  if (item.kind == InboxKind.failed || item.kind == InboxKind.blocked) {
    // A cause Desktop is not sure of stays honest instead of guessing.
    return item.detail ?? (d != null ? context.tr('Unknown cause') : null);
  }
  if (item.kind == InboxKind.budget) return context.tr('Paused until the budget allows the next step');
  return item.detail;
}

String inboxActionLabel(BuildContext context, InboxActionId id) => context.tr(switch (id) {
      InboxActionId.answer => 'Answer',
      InboxActionId.approve => 'Approve',
      InboxActionId.resume => 'Resume',
      InboxActionId.retry => 'Retry',
      InboxActionId.createPr => 'Create draft PR',
    });

IconData inboxActionIcon(InboxActionId id) => switch (id) {
      InboxActionId.answer => Icons.reply,
      InboxActionId.approve => Icons.check,
      InboxActionId.resume => Icons.play_arrow,
      InboxActionId.retry => Icons.refresh,
      InboxActionId.createPr => Icons.merge_type,
    };

String usd(double v) => '\$${v.toStringAsFixed(2)}';

/// A starting point for "raise to": one more cap's worth above what the run spent.
double suggestedRaise(double budgetUsd, double spentUsd) =>
    ((spentUsd * 100).round() + (budgetUsd * 100).round()).ceil() / 100;

/// 8:00 tomorrow, local time.
DateTime tomorrowMorning(DateTime now) => DateTime(now.year, now.month, now.day + 1, 8);
