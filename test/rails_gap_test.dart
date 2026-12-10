import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/demo_mcp_client.dart';
import 'package:specrails_companion/data/desktop_repository.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/features/board/specs_zone.dart';
import 'package:specrails_companion/features/jobs/rails_zone.dart';

class _Desktop extends DemoMcpClient {
  _Desktop() : super(language: () => 'en');
  final calls = <Map<String, dynamic>>[];
  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    calls.add({'tool': tool, ...args});
    return McpEnvelope.fromJson({'ok': true, 'summary': 'Done.', 'data': {'items': []}}, tool: tool);
  }

  Iterable<Map<String, dynamic>> named(String tool, String action) => calls.where((c) => c['tool'] == tool && c['action'] == action);
}

/// The person deleted Rail 2 on Desktop, which keeps the others' indexes: the
/// second rail of the list is Rail 3 (index 2).
List<Map<String, dynamic>> _rails({bool running = false}) => [
  {'railIndex': 0, 'ticketIds': [1]},
  {'railIndex': 2, 'ticketIds': [7, 8], if (running) ...{'status': 'running', 'jobId': 'j1'}},
];

Future<_Desktop> _pump(WidgetTester tester, List<Map<String, dynamic>> rails, {Widget? child}) async {
  final desktop = _Desktop();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      mcpClientProvider.overrideWithValue(desktop),
      repoProvider.overrideWithValue(DesktopRepository(RpcChannel((_) {}), mcp: desktop)),
      railsProvider('shop').overrideWith((ref) async => rails),
      ticketsProvider('shop').overrideWith((ref) async => const []),
      projectProvidersProvider('shop').overrideWith((ref) async => const []),
      mobileCapabilitiesProvider.overrideWith((ref) async => const MobileCapabilities(version: 2, mcp: {})),
    ],
    child: MaterialApp(theme: buildAppTheme(), home: Scaffold(body: child ?? const SingleChildScrollView(child: RailsZone(projectId: 'shop')))),
  ));
  await tester.pumpAndSettle();
  return desktop;
}

void main() {
  testWidgets('a rail after a deleted one keeps its Desktop name', (tester) async {
    await _pump(tester, _rails());
    expect(find.text('Rail 1'), findsOneWidget);
    expect(find.text('Rail 2'), findsNothing);
    expect(find.text('Rail 3'), findsOneWidget);
  });

  testWidgets('Cancel stops the rail it sits on, not the one at its position', (tester) async {
    final desktop = await _pump(tester, _rails(running: true));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(desktop.named('specrails_runs', 'stop').single['ref'], 'rail:2');
  });

  testWidgets('Launch launches the rail it sits on', (tester) async {
    final desktop = await _pump(tester, _rails());
    await tester.tap(find.text('Launch').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Implement'));
    await tester.pumpAndSettle();
    final launch = desktop.named('specrails_runs', 'launch').single;
    expect('${launch['target']}', contains('2'));
    expect('${launch['target']}', isNot(contains('1')));
  });

  testWidgets('the rail sheet opens the tapped rail and edits that one', (tester) async {
    final desktop = await _pump(tester, _rails());
    await tester.tap(find.text('Rail 3'));
    await tester.pumpAndSettle();
    expect(find.text('spec #7'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.remove_circle_outline).first);
    await tester.pumpAndSettle();
    final set = desktop.named('specrails_rails', 'configure').single;
    expect(set['rail'], 2);
    expect(set['config'], {'specIds': [8]});
  });

  testWidgets('moving a spec to a rail, and off its old one, uses Desktop indexes', (tester) async {
    late WidgetRef widgetRef;
    final desktop = await _pump(tester, _rails(), child: Consumer(builder: (_, ref, _) {
      widgetRef = ref;
      return const SizedBox();
    }));
    expect(await assignTicketToRail(widgetRef, pid: 'shop', target: 0, ticketId: 7, rails: _rails()), isTrue);
    expect([for (final c in desktop.named('specrails_rails', 'configure')) (c['rail'], '${c['config']}')], [(0, '{specIds: [1, 7]}'), (2, '{specIds: [8]}')]);
    expect(await assignTicketToRail(widgetRef, pid: 'shop', target: 1, ticketId: 7, rails: _rails()), isFalse, reason: 'Rail 2 is gone');
  });

  testWidgets('removing a spec from its rail uses the rail index', (tester) async {
    final desktop = await _pump(tester, _rails(), child: RailAssign(projectId: 'shop', ticketId: 8, onClose: () {}));
    expect(find.text('Go to Rail 3'), findsOneWidget);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(desktop.named('specrails_rails', 'configure').single['rail'], 2);
  });
}
