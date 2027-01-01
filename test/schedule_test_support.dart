import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/mcp_client.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/rpc_channel.dart';

/// A Desktop that answers what a test says, and keeps what it was asked.
class ScheduleTools extends McpClient {
  ScheduleTools(this.answer) : super(RpcChannel((_) {}), language: () => 'en');
  Map<String, dynamic>? Function(String tool, Map<String, dynamic> args) answer;
  final calls = <Map<String, dynamic>>[];

  @override
  Future<McpEnvelope> read(String tool, Map<String, dynamic> args) => call(tool, args);
  @override
  Future<McpEnvelope> call(String tool, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 90)}) async {
    calls.add({'tool': tool, ...args});
    return McpEnvelope.fromJson(answer(tool, args) ?? failed('not_found', 'Not there.'), tool: tool);
  }

  /// What was asked that changes something.
  List<Map<String, dynamic>> get changes => [for (final one in calls) if (one['confirm'] != null || (one['options'] is Map && (one['options'] as Map)['op'] != null) || one['decision'] != null) one];
}

Map<String, dynamic> ok([Map<String, dynamic> data = const {}]) => {'v': 2, 'ok': true, 'summary': 'Done.', 'data': data};
Map<String, dynamic> failed(String code, String message) => {'v': 2, 'ok': false, 'summary': message, 'error': {'code': code, 'message': message}};
Map<String, dynamic> held(Map<String, dynamic> args, {String token = 't1', Map<String, dynamic>? card, bool stale = false}) => {
  'v': 2,
  'ok': false,
  'summary': 'Asks first.',
  'error': {'code': stale ? 'stale' : 'confirmation_required', 'message': 'Asks first.', 'confirmToken': token, 'resend': {'tool': args['action'] == 'schedule' ? 'specrails_specs' : 'specrails_missions', 'args': {...args}..remove('confirm')}, 'preview': {'effect': 'They start at that hour.', 'card': ?card}},
};

Map<String, dynamic> offer(String id, String label, Map<String, dynamic> args, {String tier = 'write', List<String> needs = const []}) => {
  'id': id,
  'label': label,
  'tier': tier,
  'needs': needs,
  'call': {'tool': 'specrails_specs', 'args': {'action': 'schedule', ...args}},
};

const shop = {'id': 'p1', 'name': 'online-shop'};
Map<String, dynamic> row(String ref, String title, {String line = 'online-shop', String mark = 'queued', String? why, bool forYou = false, Map? pr, List offers = const []}) => {
  'ref': ref, 'title': title, 'project': shop, 'mark': mark, 'line': line, 'why': ?why, 'forYou': forYou, 'pr': ?pr, //
  'specs': ref.startsWith('chain:') ? [{'id': 51, 'title': 'One'}, {'id': 52, 'title': 'Two'}] : [{'id': int.parse(ref.split('/').last), 'title': title}],
  'state': {'offers': offers},
};

Map<String, dynamic> startOf(String at, String label, {String? ref, String? aside, int? keepFree = 20, num? spendUsd}) => {'at': at, 'label': label, 'ref': ?ref, 'aside': ?aside, 'until': '07:00', 'untilLabel': '7:00', 'keepFree': keepFree, 'spendUsd': spendUsd};

/// Tonight with a chain and two Specs, one of them short of something, and how last night went.
Map<String, dynamic> night({DateTime? startsAt}) => {
  'lists': [
    {
      'ref': 'schedule:g1',
      'title': 'Tonight, 23:30',
      'moment': 'ahead',
      'aside': 'in 43 min',
      'counts': '3 Specs',
      'where': 'Nothing starts after 7:00',
      'startsAt': (startsAt ?? DateTime.now().add(const Duration(minutes: 43))).toUtc().toIso8601String(),
      'start': startOf('2027-01-01T22:30:00.000Z', 'Tonight, 23:30'),
      'rows': [
        row('chain:shop/K3', 'Order notices', line: 'online-shop · 3 in a chain', offers: [offer('now', 'Launch now', {'refs': ['chain:shop/K3'], 'options': {'op': 'now'}}), offer('remove', 'Take it off', {'refs': ['chain:shop/K3'], 'options': {'op': 'remove'}})]),
        row('spec:shop/54', 'Filter orders by date', why: 'Sign in to Codex', forYou: true, offers: [offer('check', 'Check again', {'ref': 'schedule:g1', 'options': {'op': 'check'}})]),
      ],
      'state': {'offers': [offer('see', 'See it', {'ref': 'schedule:g1'}, tier: 'read'), offer('now', 'Launch now', {'ref': 'schedule:g1', 'options': {'op': 'now'}})]},
    },
  ],
  'last': {
    'title': 'Last night',
    'aside': '2 delivered',
    'rows': [
      row('spec:shop/44', 'Import bookings', mark: 'stopped', why: 'Stopped: the same failure came back', forYou: true),
      row('spec:shop/45', 'Tidy the basket', mark: 'done', line: 'online-shop · can be merged', pr: {'number': 27, 'url': 'https://example.com/27'}),
    ],
    'state': {'offers': [offer('tonight_all', 'Tonight', {'ref': 'schedule:g0', 'options': {'op': 'move', 'at': 'tonight'}})]},
  },
};

Map<String, dynamic> choices({bool withList = false}) => {
  'today': '2027-01-01',
  'ready': [
    {'ref': 'chain:shop/K3', 'title': 'Order notices', 'line': 'online-shop · 3 in a chain', 'count': 3, 'project': shop, 'specs': [51, 52, 53]},
    {'ref': 'spec:shop/54', 'title': 'Filter orders by date', 'line': 'online-shop', 'count': 1, 'project': shop, 'specs': [54], 'why': 'Sign in to Codex'},
  ],
  'notYet': [{'ref': 'spec:shop/60', 'title': 'Pay with a voucher', 'line': 'Its Intent is not saved yet'}],
  'starts': [startOf('tonight', 'Tonight, 23:30', ref: withList ? 'schedule:g1' : null, aside: withList ? '2 Specs' : null, keepFree: withList ? 30 : 20), startOf('tomorrow', 'Tomorrow, 23:30')],
  'days': [{'day': '2027-01-01', 'label': 'Today'}, {'day': '2027-01-02', 'label': 'Tomorrow'}],
  'shares': [{'value': null, 'label': 'Nothing'}, {'value': 20, 'label': '20%', 'text': 'You now have 71% of Claude left this week.'}, {'value': 30, 'label': '30%'}],
  'awake': '',
  'empty': 'No Spec can be given a time yet.',
};

Future<ProviderContainer> pumpSchedule(WidgetTester tester, ScheduleTools tools, Widget home, {List<Override> also = const [], Size size = const Size(390, 1400), String language = 'en', bool serves = true}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      mcpClientProvider.overrideWithValue(tools),
      connectionManagerProvider.overrideWithValue(null),
      mobileCapabilitiesProvider.overrideWith((ref) async => MobileCapabilities(version: 3, missions: true, control: true, mcp: {'specrails_specs': {'record', if (serves) 'schedule'}, 'specrails_missions': {'card_decide'}})),
      ...also,
    ],
    child: MaterialApp(
      theme: buildAppTheme(),
      locale: Locale(language),
      supportedLocales: [for (final one in languageNames.keys) Locale(one)],
      localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      home: home,
    ),
  ));
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
}
