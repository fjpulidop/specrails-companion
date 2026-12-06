import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/data/desktop_repository.dart';
import 'package:specrails_companion/data/demo_repository.dart';

/// Stub RpcChannel: answers getJson with a canned payload per path so we can
/// exercise DesktopRepository's pure response-folding without a WebRTC link.
class _FakeRpc extends RpcChannel {
  final Map<String, dynamic> Function(String path) handler;
  _FakeRpc(this.handler) : super((_) {});
  @override
  Future<RpcResult> getJson(String p) async => RpcResult(200, handler(p));
}

void main() {
  group('rails-as-loops mirror', () {
    test('DesktopRepository.rails folds activeLoopRuns into the rail (status + loop identity)', () async {
      final repo = DesktopRepository(_FakeRpc((p) {
        if (p.endsWith('/rails')) {
          return {
            'rails': [
              {'railIndex': 0, 'ticketIds': [1], 'mode': 'implement', 'aiEngine': null},
            ],
            'activeJobs': {},
            'activeLoopRuns': {
              '0': {'loopRunId': 'r1', 'loopId': 'factory:implement', 'loopName': 'Implement', 'provider': 'codex', 'model': 'gpt-5.5', 'iteration': 2},
            },
          };
        }
        return {};
      }));
      final rails = await repo.rails('p1');
      final rail = rails.first;
      expect(rail['status'], 'running'); // no longer phantom-idle
      expect(rail['loopRunId'], 'r1');
      expect(rail['loopName'], 'Implement'); // labels the run instead of stale `mode`
      expect(rail['loopProvider'], 'codex'); // resolved provider, not the null aiEngine
      expect(rail['iteration'], 2);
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
      expect((await demo.loopRun('demo', 'demo-loop-run-1'))?['loop_name'], 'Coverage Climb');
    });
  });
}
