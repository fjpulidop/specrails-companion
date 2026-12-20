import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/spec_models.dart';
import 'package:specrails_companion/features/specs/spec_panel.dart';
import 'spec_test_support.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Map<String, dynamic> _round(String kind, String at) => {'round': 1, 'kind': kind, 'at': at, 'candidateHash': 'h1', 'approved': false, 'summary': 's'};

/// A Spec delivered live with R11 still blocking, after all three reviews.
Map<String, dynamic> _delivered() => recordJson(state: 'delivered', over: {
  'mode': 'live',
  'conversationId': 'conv-1',
  'delivery': {'deliveredAt': '2026-12-20T18:52:00.000Z', 'commits': ['c'], 'candidateHash': 'h1', 'prUrl': 'https://example.test/pr/39', 'withOpenFindings': true},
  'reviews': [_round('full', '2026-12-20T17:11:00.000Z'), _round('check', '2026-12-20T17:15:00.000Z'), _round('check', '2026-12-20T17:17:00.000Z')],
  'findings': [{'id': 'R11', 'blocking': true, 'about': 'defect', 'text': 'A late answer reuses its id.', 'state': 'open', 'openedIn': 3}],
});

void main() {
  test('a delivery opens one more check: the reviews are not used up after it', () {
    final standing = SpecStanding.fromJson(standingJson(_delivered()));
    expect(standing.record.reviewsExhausted, isFalse);
    final before = recordJson(state: 'building', over: {'reviews': _delivered()['reviews']});
    expect(SpecRecord.fromJson(before).reviewsExhausted, isTrue);
  });

  testWidgets('what was put right after a live delivery is delivered again, to the same pull request', (tester) async {
    tester.view.physicalSize = const Size(430, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var undelivered = false;
    final mcp = FakeSpecMcp((op, args) => op == 'state'
        ? standingJson(_delivered(), over: {'gaps': [{'kind': 'findings', 'refs': ['R11']}], 'undelivered': undelivered})
        : op == 'deliver' ? {'delivered': true} : {});
    await tester.pumpWidget(specApp(mcp, const SpecPanel(projectId: 'p1', specId: 7)));
    await _settle(tester);
    // Nothing changed since it went out: nothing to deliver.
    expect(find.byKey(const ValueKey('spec-redeliver')), findsNothing);

    undelivered = true;
    await tester.pumpWidget(specApp(mcp, const SpecPanel(projectId: 'p1', specId: 7, key: ValueKey('again'))));
    await _settle(tester);
    expect(find.text('There is work since the delivery that is not in the pull request yet.'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('spec-redeliver')));
    await tester.tap(find.byKey(const ValueKey('spec-redeliver')));
    await _settle(tester);
    expect(mcp.changes.where((c) => c['op'] == 'deliver'), isNotEmpty);
  });
}
