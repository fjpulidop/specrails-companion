import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/demo_repository.dart';
import 'package:specrails_companion/data/desktop_repository.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/rpc_channel.dart';

/// Answers each MCP read with a canned v2 envelope, so DesktopRepository's
/// mapping of the v2 shapes runs without a WebRTC link.
class _FakeMcp extends McpClient {
  final Map<String, dynamic> Function(String tool, Map<String, dynamic> args) handler;
  final calls = <Map<String, dynamic>>[];
  _FakeMcp(this.handler) : super(RpcChannel((_) {}), language: () => 'en');
  @override
  Future<McpEnvelope> read(String tool, Map<String, dynamic> args) async {
    calls.add({'tool': tool, ...args});
    return McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': 'ok', ...handler(tool, args)}, tool: tool);
  }

  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) => read(tool, args);
}

void main() {
  group('rails-as-loops mirror', () {
    test('DesktopRepository.rails folds a rail\'s running loop into the rail (status + loop identity)', () async {
      final mcp = _FakeMcp((tool, args) => {
            'data': {
              'items': [
                {
                  'ref': 'rail:shop/0', 'index': 0, 'label': 'Rail 1', 'availability': 'busy', 'specs': ['spec:shop/1'], 'mode': 'implement', 'engine': null, 'profile': null,
                  'run': 'run:shop/r1', 'runKind': 'loop', 'provider': 'codex', 'model': 'gpt-5.5', 'loop': 'factory:implement', 'loopName': 'Implement', 'iteration': 2, 'hold': 'question',
                },
                {'ref': 'rail:shop/1', 'index': 1, 'label': 'Rail 2 Docs', 'name': 'Docs', 'specs': [], 'mode': 'implement', 'engine': 'claude', 'profile': 'fast', 'run': 'run:shop/j9', 'runKind': 'job'},
                {'ref': 'rail:shop/2', 'index': 2, 'label': 'Rail 3', 'specs': ['spec:shop/7', 'spec:shop/8'], 'mode': 'loop', 'engine': null, 'profile': null},
              ],
            },
          });
      final rails = await DesktopRepository(RpcChannel((_) {}), mcp: mcp).rails('p1');
      expect(mcp.calls.single, containsPair('tool', 'specrails_rails'));
      final rail = rails.first;
      expect(rail['railIndex'], 0);
      expect(rail['ticketIds'], [1]);
      expect(rail['status'], 'running'); // no longer phantom-idle
      expect(rail['loopRunId'], 'r1');
      expect(rail['jobId'], isNull);
      expect(rail['loopName'], 'Implement'); // labels the run instead of stale `mode`
      expect(rail['loopProvider'], 'codex'); // resolved provider, not the null aiEngine
      expect(rail['iteration'], 2);
      expect(rail['hold'], 'question');
      expect(rails[1], containsPair('jobId', 'j9'));
      expect(rails[1], containsPair('name', 'Docs'));
      expect(rails[1], containsPair('aiEngine', 'claude'));
      expect(rails[1], containsPair('profileName', 'fast'));
      expect(rails[2]['status'], isNull);
      expect(rails[2]['ticketIds'], [7, 8]);
    });

    test('loops keep the published ones (built-ins included); factory loops are the built-ins', () async {
      final repo = DesktopRepository(RpcChannel((_) {}), mcp: _FakeMcp((tool, args) => {
            'data': {
              'items': [
                {'ref': 'loop:factory:implement', 'id': 'factory:implement', 'name': 'Implement', 'status': 'published', 'builtin': true},
                {'ref': 'loop:l1', 'id': 'l1', 'name': 'Coverage', 'status': 'published', 'builtin': false},
                {'ref': 'loop:l2', 'id': 'l2', 'name': 'Draft', 'status': 'draft', 'builtin': false},
              ],
            },
          }));
      expect((await repo.loops()).map((l) => l['id']), ['factory:implement', 'l1']);
      expect((await repo.factoryLoops()).map((l) => l['id']), ['factory:implement']);
    });

    test('DemoRepository surfaces the new loop model for App-Review demo mode', () async {
      final demo = DemoRepository();
      final rails = await demo.rails('demo');
      final loopRail = rails.firstWhere((r) => r['loopRunId'] != null);
      expect(loopRail['status'], 'running');
      expect(loopRail['loopName'], 'Coverage Climb');
      expect((await demo.loops()), isNotEmpty);
      // Implement is the only built-in: Batch was folded into it, Freestyle became a gallery loop.
      expect((await demo.factoryLoops()).map((l) => l['id']), ['factory:implement']);
    });
  });
}
