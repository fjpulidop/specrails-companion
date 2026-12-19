import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/desktop_repository.dart';
import 'package:specrails_companion/data/inbox_models.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/rpc_channel.dart';

/// Desktop's MCP surface as the inbox reaches it: canned v2 envelopes per
/// call, every call recorded with whether it may come from the offline cache.
class _Mcp extends McpClient {
  Map<String, dynamic> Function(String tool, Map<String, dynamic> args) reply;
  final calls = <Map<String, dynamic>>[];
  _Mcp(this.reply) : super(RpcChannel((_) {}), language: () => 'en');

  @override
  Future<McpEnvelope> read(String tool, Map<String, dynamic> args) => _answer(tool, args, cached: true);
  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) => _answer(tool, args, cached: false);

  Future<McpEnvelope> _answer(String tool, Map<String, dynamic> args, {required bool cached}) async {
    calls.add({'tool': tool, 'cached': cached, ...args});
    return McpEnvelope.fromJson({'v': 2, 'ok': true, 'summary': 'ok', ...reply(tool, args)}, tool: tool);
  }

  Map<String, dynamic> get last => calls.last;
}

Map<String, dynamic> _offer(String id, String tool, Map<String, dynamic> args, {String tier = 'write'}) => {'id': id, 'label': id, 'tier': tier, 'call': {'tool': tool, 'args': args}};

/// A detail row of `specrails_inbox(list, view: detail)`.
Map<String, dynamic> _row(String id, String kind, {String? subject, List<Map<String, dynamic>> offers = const []}) => {
      'ref': 'inbox:$id',
      'kind': kind,
      'project': 'shop',
      'projectId': 'p1',
      'projectName': 'Shop',
      'title': 'T $id',
      'at': '2026-10-25T10:00:00Z',
      'subject': ?subject,
      'state': {'status': 'needs_you', 'version': 'v-$id', 'offers': offers},
    };

final _stoppedRow = _row('p1:stopped:12', 'stopped', subject: 'spec:shop/12', offers: [
  _offer('build.alone', 'specrails_specs', {'action': 'record', 'ref': 'spec:shop/12', 'options': {'op': 'start', 'mode': 'alone'}}, tier: 'ai-spawn'),
  _offer('open', 'specrails_specs', {'action': 'record', 'ref': 'spec:shop/12'}, tier: 'read'),
]);
final _deliveryRow = _row('p1:delivery:14', 'delivery', subject: 'spec:shop/14', offers: [
  _offer('deliver', 'specrails_specs', {'action': 'record', 'ref': 'spec:shop/14', 'options': {'op': 'deliver'}}),
]);

InboxItem _item(Map<String, dynamic> row) => InboxItem.fromMcp(row)!;

void main() {
  test('inbox reads every page of specrails_inbox(list, detail), never from the offline cache', () async {
    final mcp = _Mcp((tool, args) => args['cursor'] == null
        ? {'data': {'items': [_stoppedRow]}, 'page': {'cursor': 'c2', 'truncated': true}}
        : {'data': {'items': [_deliveryRow]}, 'page': {'cursor': null}});
    final snap = await DesktopRepository(RpcChannel((_) {}), mcp: mcp).inbox();
    expect(mcp.calls.map((c) => [c['tool'], c['action'], c['view'], c['limit'], c['cached']]).toList(), [
      ['specrails_inbox', 'list', 'detail', 100, false],
      ['specrails_inbox', 'list', 'detail', 100, false],
    ]);
    expect(mcp.last['cursor'], 'c2');
    expect(snap.items.map((i) => i.id), ['p1:delivery:14', 'p1:stopped:12']);
    expect(snap.items.last.offers.first.args['options'], {'op': 'start', 'mode': 'alone'});
  });

  test('a failed read throws so the screen shows an error instead of an empty inbox', () async {
    final mcp = _Mcp((_, _) => {'ok': false, 'error': {'code': 'internal', 'message': 'boom'}});
    await expectLater(DesktopRepository(RpcChannel((_) {}), mcp: mcp).inbox(), throwsException);
  });

  test('opening an item asks Desktop for it by its ref, fresh (never from the cache)', () async {
    final mcp = _Mcp((_, _) => {'data': {}, 'state': {'offers': [_offer('deliver', 'specrails_specs', {'action': 'record'})]}});
    final env = await DesktopRepository(RpcChannel((_) {}), mcp: mcp).openInboxItem(_item(_deliveryRow));
    expect([mcp.last['tool'], mcp.last['action'], mcp.last['ref'], mcp.last['cached']], ['specrails_inbox', 'open', 'inbox:p1:delivery:14', false]);
    expect(env.offers.single.id, 'deliver');
  });

  test('snooze and done carry the ref (done the version the person saw); undo brings it back', () async {
    final mcp = _Mcp((_, _) => {'data': {}});
    final repo = DesktopRepository(RpcChannel((_) {}), mcp: mcp);
    final item = _item(_stoppedRow);
    expect(await repo.dismissInboxItem(item, until: DateTime.utc(2026, 10, 25, 11)), isTrue);
    expect(mcp.last, {'tool': 'specrails_inbox', 'cached': false, 'action': 'snooze', 'ref': 'inbox:p1:stopped:12', 'until': '2026-10-25T11:00:00.000Z'});
    expect(await repo.dismissInboxItem(item), isTrue);
    expect(mcp.last, {'tool': 'specrails_inbox', 'cached': false, 'action': 'done', 'ref': 'inbox:p1:stopped:12', 'options': {'version': 'v-p1:stopped:12'}});
    expect(await repo.restoreInboxItem('p1:stopped:12'), isTrue);
    expect(mcp.last, {'tool': 'specrails_inbox', 'cached': false, 'action': 'done', 'ref': 'inbox:p1:stopped:12', 'options': {'undo': true}});
    mcp.reply = (_, _) => {'ok': false, 'error': {'code': 'stale', 'message': 'changed'}};
    expect(await repo.dismissInboxItem(item), isFalse);
  });
}
