import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/desktop_repository.dart';
import 'package:specrails_companion/data/inbox_models.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/models.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/rpc_channel.dart';

InboxItem inboxItem(
  String id, {
  String projectId = 'p1',
  String projectName = 'Project One',
  InboxKind kind = InboxKind.question,
  String title = 'Add dark mode · #12',
  String? detail,
  Duration age = const Duration(minutes: 7),
  String version = 'v1',
  InboxDiagnosis? diagnosis,
  List<InboxAction> actions = const [InboxAction(InboxActionId.answer)],
  String? subject,
  String? decision,
}) => InboxItem(
  id: id,
  projectId: projectId,
  projectName: projectName,
  kind: kind,
  title: title,
  detail: detail,
  at: DateTime.now().subtract(age),
  version: version,
  diagnosis: diagnosis,
  actions: actions,
  subject: subject,
  decision: decision,
);

/// Desktop stand-in: serves a scripted inbox and records every decision.
class FakeInboxRepo extends DesktopRepository {
  FakeInboxRepo() : super(RpcChannel((_) {}));

  List<InboxItem> items = [];
  Object? inboxError;
  String? question = 'Which database should this use?';
  final calls = <String>[];
  InboxOutcome nextOutcome = const InboxDone();
  final queuedOutcomes = <InboxOutcome>[];

  InboxOutcome _next() => queuedOutcomes.isNotEmpty ? queuedOutcomes.removeAt(0) : nextOutcome;

  @override
  Future<InboxSnapshot> inbox() async {
    calls.add('inbox');
    if (inboxError != null) throw inboxError!;
    return InboxSnapshot(List.of(items), DateTime.now());
  }

  @override
  Future<List<Project>> listProjects() async => [Project(id: 'p1', name: 'Project One', providers: const ['claude'])];

  @override
  Future<QueueSnapshot> queue(String pid) async => QueueSnapshot(jobs: const [], paused: false, activeJobId: null);

  @override
  Future<String?> inboxQuestion(InboxItem item) async {
    calls.add('question ${item.id}');
    return question;
  }

  @override
  Future<InboxOutcome> answerQuestion(InboxItem item, String answer) async {
    calls.add('answer ${item.id} $answer');
    return _next();
  }

  @override
  Future<InboxOutcome> resumeRun(InboxItem item, {bool ignoreCap = false, double? raiseTo}) async {
    calls.add('resume ${item.id} ignore=$ignoreCap raise=$raiseTo');
    return _next();
  }

  @override
  Future<InboxOutcome> retryRun(InboxItem item) async {
    calls.add('retry ${item.id}');
    return _next();
  }

  @override
  Future<InboxOutcome> createDraftPr(InboxItem item) async {
    calls.add('create-pr ${item.id}');
    return _next();
  }

  @override
  Future<InboxOutcome> confirmInboxAction(McpConfirmation confirmation) async {
    calls.add('confirm ${confirmation.token}');
    return _next();
  }

  /// Whether Desktop records a snooze / done (false: an older Desktop).
  bool dismissalsSupported = true;

  @override
  Future<bool> dismissInboxItem(InboxItem item, {DateTime? until}) async {
    calls.add(until == null ? 'done ${item.id} ${item.version}' : 'snooze ${item.id} ${item.version}');
    return dismissalsSupported;
  }

  @override
  Future<bool> restoreInboxItem(String itemId) async {
    calls.add('restore $itemId');
    return dismissalsSupported;
  }
}

/// Desktop holding an action for a yes (its preview), as [FakeInboxRepo] can answer.
InboxConfirm heldFor(String effect, {String token = 't1', bool irreversible = false}) => InboxConfirm(
      McpConfirmation(effect: effect, irreversible: irreversible, token: token, tool: 'specrails_runs', resendArgs: const {}),
    );

/// A MaterialApp in [language] wrapping [home], with the inbox repository wired in.
Widget inboxApp({
  required FakeInboxRepo repo,
  required Widget home,
  String language = 'en',
  Brightness brightness = Brightness.dark,
  List<Override> overrides = const [],
  Size? size,
}) {
  Widget app = MaterialApp(
    locale: Locale(language),
    supportedLocales: languageNames.keys.map(Locale.new).toList(),
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: buildAppTheme(brightness: brightness),
    home: Scaffold(body: home),
  );
  if (size != null) {
    app = MediaQuery(data: MediaQueryData(size: size), child: app);
  }
  return ProviderScope(
    overrides: [repoProvider.overrideWithValue(repo), ...overrides],
    child: app,
  );
}
