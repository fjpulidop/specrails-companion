import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/desktop_repository.dart';
import 'package:specrails_companion/data/inbox_models.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/models.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/rpc_channel.dart';

/// A Desktop offer as `state.offers` carries it.
McpOffer offerOf(String id, String label, String tool, Map<String, dynamic> args, {String tier = 'write', List<String> needs = const [], bool off = false, bool needsConfirm = false}) =>
    McpOffer(id: id, label: label, tool: tool, args: args, tier: tier, needs: needs, off: off, needsConfirm: needsConfirm);

/// A stopped Spec's offers, as Desktop projects them (core/decision-sources.ts).
List<McpOffer> stoppedOffers(String spec) => [
  offerOf('build.alone', 'Build it alone again', 'specrails_specs', {'action': 'record', 'ref': spec, 'options': {'op': 'start', 'mode': 'alone'}}, tier: 'ai-spawn'),
  offerOf('build.live', 'Build it with me', 'specrails_specs', {'action': 'record', 'ref': spec, 'options': {'op': 'start', 'mode': 'live'}}, tier: 'ai-spawn'),
  offerOf('discard', 'Discard the Spec', 'specrails_specs', {'action': 'record', 'ref': spec, 'options': {'op': 'discard'}}),
  offerOf('open', 'Open the Spec', 'specrails_specs', {'action': 'record', 'ref': spec}, tier: 'read'),
];

InboxItem inboxItem(
  String id, {
  String projectId = 'p1',
  String projectName = 'Project One',
  InboxKind kind = InboxKind.stopped,
  String title = 'Add dark mode',
  String? detail,
  String? why = 'Stopped by its limit.',
  Duration age = const Duration(minutes: 7),
  String version = 'v1',
  String? subject = 'spec:one/12',
  List<McpOffer>? offers,
  String? recommended,
  InboxLimit? limit,
  InboxEngine? engine,
}) => InboxItem(
  id: id,
  projectId: projectId,
  projectName: projectName,
  kind: kind,
  title: title,
  detail: detail,
  why: why,
  at: DateTime.now().subtract(age),
  version: version,
  subject: subject,
  offers: offers ?? stoppedOffers(subject ?? 'spec:one/12'),
  recommended: recommended,
  limit: limit,
  engine: engine,
);

/// Desktop stand-in: serves a scripted inbox and records every dismissal.
class FakeInboxRepo extends DesktopRepository {
  FakeInboxRepo() : super(RpcChannel((_) {}));

  List<InboxItem> items = [];
  Object? inboxError;
  final calls = <String>[];

  @override
  Future<InboxSnapshot> inbox() async {
    calls.add('inbox');
    if (inboxError != null) throw inboxError!;
    return InboxSnapshot(List.of(items), DateTime.now());
  }

  @override
  Future<List<Project>> listProjects() async => [Project(id: 'p1', name: 'Project One', providers: const ['claude'])];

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

/// Desktop's MCP for the inbox: answers `open` with an item's state, and every
/// other call (an offer run) with [next], recording what it was asked.
class FakeInboxMcp extends McpClient {
  FakeInboxMcp() : super(RpcChannel((_) {}), language: () => 'en');
  final calls = <(String, Map<String, dynamic>)>[];

  /// What `specrails_inbox(open)` answers, by item ref.
  final opened = <String, McpEnvelope>{};
  final queued = <McpEnvelope>[];
  McpEnvelope next = const McpEnvelope(ok: true, summary: 'Done.');

  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    calls.add((tool, args));
    if (tool == 'specrails_inbox' && args['action'] == 'open') return opened['${args['ref']}'] ?? McpEnvelope.failure('not_found', 'That no longer waits for you.');
    return queued.isNotEmpty ? queued.removeAt(0) : next;
  }

  /// The calls that ran an offer (everything but opening an item).
  List<(String, Map<String, dynamic>)> get ran => [for (final c in calls) if (!(c.$1 == 'specrails_inbox' && c.$2['action'] == 'open')) c];
}

/// What a paired phone may call, as Desktop's gateway lists it.
const phoneCaps = MobileCapabilities(version: 3, missions: true, control: true, mcp: {
  'specrails_inbox': {'list', 'open', 'snooze', 'done'},
  'specrails_specs': {'record', 'get'},
  'specrails_missions': {'get', 'network_wait'},
  'specrails_insights': {'limits', 'limits_set'},
});

/// A MaterialApp in [language] wrapping [home], with the inbox repository wired in.
Widget inboxApp({
  required FakeInboxRepo repo,
  required Widget home,
  FakeInboxMcp? mcp,
  MobileCapabilities? caps,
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
    overrides: [
      repoProvider.overrideWithValue(repo),
      // The screens that run Desktop's offers: its MCP and what it lets the phone call.
      if (mcp != null || caps != null) ...[
        mcpClientProvider.overrideWithValue(mcp ?? FakeInboxMcp()),
        mobileCapabilitiesProvider.overrideWith((ref) async => caps ?? phoneCaps),
      ],
      ...overrides,
    ],
    child: app,
  );
}
