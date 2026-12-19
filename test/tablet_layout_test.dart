import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/spec_models.dart';
import 'package:specrails_companion/data/spec_providers.dart';
import 'package:specrails_companion/features/specs/spec_chain.dart';
import 'package:specrails_companion/features/specs/spec_screen.dart';
import 'package:specrails_companion/features/project/project_shell.dart';
import 'package:specrails_companion/features/project/tablet_project_shell.dart';

/// Forces demo mode on so [repoProvider] returns the in-memory DemoRepository
/// (fake data, zero network) — lets us smoke-render the shells without pairing.
class _DemoOn extends DemoModeNotifier {
  @override
  bool build() => true;
}

/// [legacy]: a Desktop that does not serve Specs to the phone yet.
Widget _app(Widget home, {bool legacy = false, List<SpecChain>? chains}) => ProviderScope(
  overrides: [
    demoModeProvider.overrideWith(_DemoOn.new),
    if (legacy) specRepositoryProvider.overrideWithValue(null),
    if (chains != null) specChainsProvider('p1').overrideWith((ref) async => chains),
  ],
  child: MaterialApp(theme: buildAppTheme(), home: home),
);

Future<void> _setSize(WidgetTester tester, Size logical) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = logical;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets(
    'selected mission survives phone/tablet resizing and Board navigation',
    (tester) async {
      await _setSize(tester, const Size(390, 844));
      await tester.pumpWidget(
        _app(const ProjectShell(projectId: 'p1', projectName: 'My Project')),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.text('Checkout across web and API'));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('mission-composer')), findsOneWidget);
      tester.view.physicalSize = const Size(1366, 1024);
      await tester.pump();
      expect(find.byKey(const ValueKey('mission-composer')), findsOneWidget);
      // Wide, the list keeps the chat beside it: back to it, open the mission there.
      Navigator.of(tester.element(find.byKey(const ValueKey('mission-composer')))).pop();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('Checkout across web and API'));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('mission-composer')), findsOneWidget);
      // Standalone (pushed), the project keeps its sections in the tab bar,
      // and the open mission survives a trip to the Board.
      await tester.tap(find.byKey(const ValueKey('section-board')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('section-missions')));
      await tester.pump();
      expect(find.byKey(const ValueKey('mission-composer')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  group('TabletProjectShell', () {
    testWidgets('landscape iPad shows SPECS + RAILS zones side-by-side', (
      tester,
    ) async {
      await _setSize(tester, const Size(1366, 1024));
      await tester.pumpWidget(
        _app(
          const TabletProjectShell(projectId: 'p1', projectName: 'My Project'),
        ),
      );
      await tester.pump();

      expect(find.text('SPECS'), findsOneWidget);
      expect(find.text('RAILS'), findsOneWidget);
      // The right-panel trigger is present.
      expect(find.byIcon(Icons.menu_open), findsOneWidget);
      // Side-by-side layout → no Specs|Rails segmented selector.
      expect(find.byType(SegmentedButton<int>), findsNothing);
    });

    testWidgets(
      'portrait iPad (< sideBySide width) uses the Specs|Rails segmented selector',
      (tester) async {
        await _setSize(tester, const Size(744, 1133));
        await tester.pumpWidget(
          _app(
            const TabletProjectShell(
              projectId: 'p1',
              projectName: 'My Project',
            ),
          ),
        );
        await tester.pump();

        expect(find.byType(SegmentedButton<int>), findsOneWidget);
        // Only one zone is shown at a time in narrow mode (Specs by default).
        expect(find.text('SPECS'), findsOneWidget);
        expect(find.text('RAILS'), findsNothing);
      },
    );

    testWidgets('opening the right panel reveals the project options', (
      tester,
    ) async {
      await _setSize(tester, const Size(1366, 1024));
      await tester.pumpWidget(
        _app(
          const TabletProjectShell(projectId: 'p1', projectName: 'My Project'),
        ),
      );
      await tester.pump();

      await tester.tap(find.byIcon(Icons.menu_open));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300)); // drawer slide

      expect(find.text('PROJECT CONTROLS'), findsOneWidget);
      expect(find.text('Queue'), findsOneWidget);
      expect(find.text('Agents'), findsNothing); // locked parity row
    });
  });

  group('phone ProjectShell', () {
    testWidgets(
      'shows its sections in the bottom tab bar, New mission floating, and keeps the options drawer trigger',
      (tester) async {
        await _setSize(tester, const Size(390, 844)); // iPhone logical
        await tester.pumpWidget(
          _app(const ProjectShell(projectId: 'p1', projectName: 'My Project')),
        );
        await tester.pump(); // first frame
        await tester
            .pump(); // postFrameCallback (tab init / WS wiring no-op in demo)

        expect(find.byKey(const ValueKey('project-sections')), findsOneWidget);
        // The options sit in the integrated header's pill, as a mission's do.
        expect(find.descendant(of: find.byKey(const ValueKey('project-header-pill')), matching: find.byKey(const ValueKey('mission-actions'))), findsOneWidget);
        // The pill is born from the link's dot: let it grow before tapping.
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.tap(find.descendant(of: find.byKey(const ValueKey('project-header-pill')), matching: find.byKey(const ValueKey('mission-actions'))));
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.text('PROJECT CONTROLS'), findsOneWidget);
        Navigator.of(tester.element(find.text('PROJECT CONTROLS'))).pop();
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.byKey(const ValueKey('new-mission')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('section-board')));
        await tester.pump();
        expect(find.byType(SegmentedButton<int>), findsOneWidget); // Specs | Rails
        expect(find.text('SPECS'), findsOneWidget);
        await tester.tap(find.text('Rails'));
        await tester.pump();
        expect(find.text('RAILS'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('section-missions')));
        await tester.pump();
        expect(find.byKey(const ValueKey('new-mission')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('the board of a Desktop that serves Specs', () {
    testWidgets('cards say where their Spec stands, the rails are the Specs built alone, and nothing is dragged', (tester) async {
      await _setSize(tester, const Size(1366, 1024));
      await tester.pumpWidget(_app(const TabletProjectShell(projectId: 'p1', projectName: 'My Project')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byType(LongPressDraggable<int>), findsNothing);
      expect(find.text('Drop here to mark Done'), findsNothing);
      // The sample project: one Spec on a rail, one stopped by its limit.
      expect(find.byKey(const ValueKey('spec-rails')), findsOneWidget);
      expect(find.text('2 rails · 1 working of 2 places'), findsOneWidget);
      expect(find.byKey(const ValueKey('spec-rail-15')), findsOneWidget);
      expect(find.text('Stopped: Limit'), findsWidgets);
      // The sample project has one chain: it leads the rails pane, and its Spec on a rail is one of the rails below.
      expect(find.byKey(const ValueKey('spec-chain-K1')), findsOneWidget);
      expect(find.text('Milestone 2'), findsOneWidget);
      expect(find.text('Waits for #15'), findsOneWidget);
      expect(find.text('On a rail'), findsNWidgets(2));
      // A row of the rails list opens its Spec.
      await tester.tap(find.byKey(const ValueKey('spec-rail-15')));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(SpecScreen), findsOneWidget);
      expect(find.text('Fix cart badge not updating after checkout'), findsWidgets);
      expect(find.text('C3 has no proof yet.'), findsOneWidget);
    });

    testWidgets('the chat of a mission shows the pill of its Spec, and opens it', (tester) async {
      await _setSize(tester, const Size(390, 844));
      await tester.pumpWidget(_app(const ProjectShell(projectId: 'p1', projectName: 'My Project')));
      await tester.pump();
      await tester.pump();
      await tester.tap(find.text('Checkout across web and API'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const ValueKey('pill-spec')), findsOneWidget);
      expect(find.textContaining('Working alone · 2/4 shown'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pill-spec')));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(SpecScreen), findsOneWidget);
      expect(find.text('Spec #15'), findsOneWidget);
    });

    testWidgets('a mission that holds a plan leads with the plan, and opens its chain', (tester) async {
      await _setSize(tester, const Size(390, 844));
      // The plan this mission's conversation put together: two Specs, launched, the first one at work.
      final plan = SpecChain.fromJson({
        'id': 'K7',
        'name': 'Milestone 2',
        'state': 'running',
        'standing': 'working',
        'total': 2,
        'done': 0,
        'current': 15,
        'conversationId': 'demo-mission',
        'members': [
          {'id': 15, 'title': 'Fix cart badge not updating after checkout', 'state': 'building', 'mode': 'alone', 'criteria': {'total': 4, 'proven': 2}, 'finished': false},
          {'id': 12, 'title': 'Add dark mode toggle to the settings page', 'state': 'saved', 'criteria': {'total': 2, 'proven': 0}, 'finished': false, 'waitsFor': 15},
        ],
      });
      await tester.pumpWidget(_app(const ProjectShell(projectId: 'p1', projectName: 'My Project'), chains: [plan]));
      await tester.pump();
      await tester.pump();
      await tester.tap(find.text('Checkout across web and API'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const ValueKey('pill-plan')), findsOneWidget);
      expect(find.byKey(const ValueKey('pill-spec')), findsNothing);
      expect(find.textContaining('Milestone 2 · Working · 0/2 finished'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pill-plan')));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(ChainScreen), findsOneWidget);
      expect(find.text('Waits for #15'), findsOneWidget);
    });
  });

  group('drag-and-drop (wide tablet, a Desktop from before Specs)', () {
    testWidgets(
      'wide layout makes spec tiles draggable + shows the Done bucket',
      (tester) async {
        await _setSize(tester, const Size(1366, 1024));
        await tester.pumpWidget(
          _app(
            const TabletProjectShell(
              projectId: 'p1',
              projectName: 'My Project',
            ),
            legacy: true,
          ),
        );
        await tester.pump(); // build
        await tester.pump(
          const Duration(milliseconds: 150),
        ); // demo futures resolve

        expect(find.byType(LongPressDraggable<int>), findsWidgets);
        expect(find.byType(DragTarget<int>), findsWidgets);
        expect(find.text('Drop here to mark Done'), findsOneWidget);
      },
    );

    testWidgets('portrait (single zone) does NOT enable cross-zone drag', (
      tester,
    ) async {
      await _setSize(tester, const Size(744, 1133));
      await tester.pumpWidget(
        _app(
          const TabletProjectShell(projectId: 'p1', projectName: 'My Project'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.byType(LongPressDraggable<int>), findsNothing);
      expect(find.text('Drop here to mark Done'), findsNothing);
    });
  });
}
