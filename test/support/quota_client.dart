import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/rpc_channel.dart';

const quotaCapabilities = MobileCapabilities(
  version: 2,
  missions: true,
  control: true,
  mcp: {
    'specrails_missions': {'update'},
    'specrails_insights': {'usage', 'quota'},
  },
);

/// Desktop's usage windows and provider blocks, which can change between reads.
class QuotaClient extends McpClient {
  QuotaClient({required this.usage, this.quota = const []})
    : super(RpcChannel((_) {}), language: () => 'en');

  List<Map<String, dynamic>> usage, quota;
  int usageCalls = 0, quotaCalls = 0;
  bool quotaFailed = false;

  @override
  Future<McpEnvelope> read(String tool, Map<String, dynamic> args) =>
      call(tool, args);

  @override
  Future<McpEnvelope> call(
    String tool,
    Map<String, dynamic> args, {
    Duration timeout = const Duration(seconds: 90),
  }) async {
    switch ((tool, args['action'])) {
      case ('specrails_insights', 'usage'):
        usageCalls++;
        return McpEnvelope(ok: true, data: {'providers': usage});
      case ('specrails_insights', 'quota'):
        quotaCalls++;
        if (quotaFailed) return McpEnvelope.failure('offline', '');
        return McpEnvelope(ok: true, data: {'providers': quota});
      default:
        return McpEnvelope.failure('unavailable', 'Unsupported call');
    }
  }
}
