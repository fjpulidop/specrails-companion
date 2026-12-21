import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/spec_models.dart';
import 'package:specrails_companion/features/specs/spec_panel.dart';
import 'spec_test_support.dart';

/// The project's repositories a Spec can be built in, as Desktop sends them with the Spec.
const _repositories = [
  {'id': 'r-desktop', 'name': 'desktop'},
  {'id': 'r-web', 'name': 'web'},
];

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Future<FakeSpecMcp> _panel(WidgetTester tester, Map<String, dynamic> Function() now, {Map<String, dynamic> Function(String op, Map<String, dynamic> args)? change}) async {
  tester.view.physicalSize = const Size(430, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final mcp = FakeSpecMcp((op, args) => op == 'state' ? now() : (change?.call(op!, args) ?? {}));
  await tester.pumpWidget(specApp(mcp, const SpecPanel(projectId: 'p1', specId: 7)));
  await _settle(tester);
  return mcp;
}

bool _chosen(WidgetTester tester, String id) => tester.widget<FilterChip>(find.byKey(ValueKey('spec-repository-$id'))).selected;

void main() {
  test('an Intent names its repositories only in a project with several', () {
    final record = SpecRecord.fromJson(recordJson(state: 'intent'));
    expect(intentGaps(record).map((g) => g.kind), isEmpty);
    expect(intentGaps(record, buildable: 1).map((g) => g.kind), isEmpty);
    expect(intentGaps(record, buildable: 2).map((g) => g.kind), ['repositories']);
    expect(intentGaps(SpecRecord.fromJson(recordJson(state: 'intent', over: {'repositoryIds': ['r-web']})), buildable: 2), isEmpty);
  });

  testWidgets('the person chooses the repositories of an Intent, and Save waits for them', (tester) async {
    var record = recordJson(state: 'intent');
    final mcp = await _panel(tester, () => standingJson(record, over: {'repositories': _repositories}), change: (op, args) {
      if (op == 'repositories') record = recordJson(state: 'intent', over: {'repositoryIds': (args['options'] as Map)['repositories']});
      return {};
    });
    expect(find.text('It does not say which repositories its work changes.'), findsOneWidget);
    expect(find.byKey(const ValueKey('spec-repositories-none')), findsOneWidget);
    expect(tester.widget<FilledButton>(find.descendant(of: find.byKey(const ValueKey('spec-intent-save')), matching: find.byType(FilledButton))).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('spec-repository-r-web')));
    await _settle(tester);
    expect(mcp.changes, [{'op': 'repositories', 'repositories': ['r-web'], 'ref': '7'}]);
    expect(_chosen(tester, 'r-web'), isTrue);
    expect(_chosen(tester, 'r-desktop'), isFalse);
    expect(find.text('It does not say which repositories its work changes.'), findsNothing);
    expect(find.byKey(const ValueKey('spec-repositories-none')), findsNothing);
  });

  testWidgets('a saved Spec keeps at least one, and one being built only shows them', (tester) async {
    await _panel(tester, () => standingJson(recordJson(over: {'repositoryIds': ['r-desktop']}), over: {'repositories': _repositories}));
    expect(_chosen(tester, 'r-desktop'), isTrue);
    // The last one stays: a Spec is built somewhere.
    expect(tester.widget<FilterChip>(find.byKey(const ValueKey('spec-repository-r-desktop'))).onSelected, isNull);
    expect(tester.widget<FilterChip>(find.byKey(const ValueKey('spec-repository-r-web'))).onSelected, isNotNull);

    await _panel(tester, () => standingJson(recordJson(state: 'building', over: {'mode': 'alone', 'repositoryIds': ['r-desktop', 'r-web']}), over: {'repositories': _repositories}));
    expect(find.byType(FilterChip), findsNothing);
    expect(find.text('desktop, web'), findsOneWidget);
  });

  testWidgets('a project with one repository has nothing to choose', (tester) async {
    await _panel(tester, () => standingJson(recordJson(state: 'intent')));
    expect(find.byKey(const ValueKey('spec-repositories')), findsNothing);
  });

  testWidgets('a start refused for want of them says which Spec to choose them on', (tester) async {
    await _panel(tester, () => standingJson(recordJson(over: {'conversationId': 'conv-1'}), over: {'repositories': _repositories}), change: (op, args) => op == 'start'
        ? {'error': {'code': 'conflict', 'message': 'specrails_specs(record): no-repository: Spec #7 does not say which repositories it is built in: desktop, web. 7'}}
        : {});
    await tester.tap(find.byKey(const ValueKey('spec-build-live')));
    await _settle(tester);
    expect(find.text('#7 does not say which repositories it is built in. Choose them on the Spec.'), findsOneWidget);
  });
}
