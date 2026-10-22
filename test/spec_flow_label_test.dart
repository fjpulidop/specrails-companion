import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/demo_repository.dart';
import 'package:specrails_companion/data/models.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/board/spec_detail_screen.dart';
import 'package:specrails_companion/features/board/specs_zone.dart';

Ticket _ticket(Map<String, dynamic>? metadata, {String? source = 'flow'}) =>
    Ticket.fromJson({
      'id': 42,
      'title': 'Onboarding checklist',
      'status': 'in_progress',
      'source': ?source,
      'metadata': ?metadata,
    });

Map<String, dynamic> _flow(Object? state) => {
  'flow': {
    'conversationId': 'c1',
    'flowId': 'f1',
    'startedAt': '2026-10-22T10:00:00Z',
    'state': state,
  },
};

Widget _host(Widget child) => ProviderScope(
  overrides: [repoProvider.overrideWithValue(DemoRepository())],
  child: MaterialApp(home: Scaffold(body: child)),
);

void main() {
  group('Ticket.fromJson metadata.flow', () {
    test('active and paused are in Flow', () {
      expect(_ticket(_flow('active')).inFlow, isTrue);
      expect(_ticket(_flow('active')).flowPaused, isFalse);
      expect(_ticket(_flow('paused')).inFlow, isTrue);
      expect(_ticket(_flow('paused')).flowPaused, isTrue);
      expect(_ticket(_flow('active')).source, 'flow');
    });

    test('settled, unknown, missing or malformed states are not', () {
      for (final state in [
        'handed_off',
        'delivered',
        'discarded',
        'needs-review',
        'something-new',
        '',
        null,
        7,
      ]) {
        expect(_ticket(_flow(state)).inFlow, isFalse, reason: '$state');
      }
      expect(_ticket(null, source: null).inFlow, isFalse);
      expect(_ticket({'flow': 'active'}).inFlow, isFalse);
      expect(_ticket({'flow': null}).inFlow, isFalse);
      expect(_ticket({'other': 1}).inFlow, isFalse);
      expect(
        Ticket.fromJson({'id': 1, 'title': 't', 'metadata': 'oops'}).inFlow,
        isFalse,
      );
    });
  });

  group('spec list row', () {
    testWidgets('shows In Flow for an active Flow', (tester) async {
      await tester.pumpWidget(
        _host(SpecTicketTile(projectId: 'p', ticket: _ticket(_flow('active')))),
      );
      expect(find.text('In Flow'), findsOneWidget);
      expect(
        find.byTooltip('Being built interactively on Desktop'),
        findsOneWidget,
      );
    });

    testWidgets('shows In Flow · paused for a paused Flow', (tester) async {
      await tester.pumpWidget(
        _host(SpecTicketTile(projectId: 'p', ticket: _ticket(_flow('paused')))),
      );
      expect(find.text('In Flow · paused'), findsOneWidget);
    });

    for (final metadata in [_flow('delivered'), _flow('mystery'), null]) {
      testWidgets('hides the label for $metadata', (tester) async {
        await tester.pumpWidget(
          _host(SpecTicketTile(projectId: 'p', ticket: _ticket(metadata))),
        );
        expect(find.byKey(const ValueKey('flow-pill')), findsNothing);
        expect(find.textContaining('In Flow'), findsNothing);
      });
    }
  });

  group('spec detail', () {
    testWidgets('shows chip and subtitle while in Flow', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [repoProvider.overrideWithValue(DemoRepository())],
          child: MaterialApp(
            home: SpecDetailScreen(
              projectId: 'p',
              ticket: _ticket(_flow('paused')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('In Flow · paused'), findsOneWidget);
      expect(find.text('Being built interactively on Desktop'), findsOneWidget);
    });

    testWidgets('shows nothing once the Flow handed off', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [repoProvider.overrideWithValue(DemoRepository())],
          child: MaterialApp(
            home: SpecDetailScreen(
              projectId: 'p',
              ticket: _ticket(_flow('handed_off')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('flow-pill')), findsNothing);
      expect(find.text('Being built interactively on Desktop'), findsNothing);
    });
  });

  test('demo mode includes a spec in an active Flow', () async {
    final tickets = await DemoRepository().tickets('demo');
    expect(tickets.where((t) => t.inFlow), isNotEmpty);
  });
}
