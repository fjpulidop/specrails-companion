import 'package:flutter/material.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_door.dart' show CloudNews;
import '../../data/inbox_models.dart' show InboxKind;
import 'inbox_format.dart';

/// What happened, in the words of its notice.
String newsWords(BuildContext context, CloudNews one) => context.tr(switch (one.kind) {
  'ready_chain' => 'A chain is ready',
  'ended' => 'A Spec ended without passing its checks',
  'ended_limit' => 'A Spec reached its limit after delivering',
  'answers' => 'Your agent has answered',
  _ => 'A Spec is ready',
});

String newsTitle(BuildContext context, CloudNews one) => one.title.isEmpty ? context.tr('Untitled mission') : one.title;

/// All of it in a line.
String newsLine(BuildContext context, CloudNews one) {
  final title = newsTitle(context, one);
  return one.waits ? context.trf('Waiting for you: {title}', {'title': title}) : context.trf('{what}: {title}', {'what': newsWords(context, one), 'title': title});
}

/// What waits is drawn as its row of Needs you.
InboxKind _kindOf(CloudNews one) => switch (one.kind) {
  'waits_change' => InboxKind.amendment,
  'waits_card' => InboxKind.question,
  'waits_delivery' => InboxKind.delivery,
  _ => InboxKind.stopped,
};

IconData newsIcon(CloudNews one) => switch (one.kind) {
  'ready' => Icons.task_alt,
  'ready_chain' => Icons.link,
  'ended' || 'ended_limit' => Icons.error_outline,
  'answers' => Icons.chat_bubble_outline,
  _ => inboxKindIcon(_kindOf(one)),
};

Color newsColor(BuildContext context, CloudNews one) => switch (one.kind) {
  'ready' || 'ready_chain' => context.colors.success,
  'ended' || 'ended_limit' => context.colors.warning,
  'answers' => context.colors.info,
  _ => inboxKindColor(context, _kindOf(one)),
};
