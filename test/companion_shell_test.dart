import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/widgets/adaptive.dart' show AppNavBar;
import 'package:specrails_companion/widgets/menu_back_icon.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/core/translations.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/mission_repository.dart';
import 'package:specrails_companion/data/models.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/rpc_channel.dart';
import 'package:specrails_companion/features/inbox/inbox_screen.dart';
import 'package:specrails_companion/features/shell/companion_shell.dart';
import 'package:specrails_companion/features/specs/spec_screen.dart';
import 'package:specrails_companion/features/missions/mission_actions.dart' show missionsGone;
import 'package:specrails_companion/widgets/common.dart';
import 'connection_manager_test.dart' show FakeTransport;
import 'support/said_twice.dart';

/// The missions of a computer that may be out of reach.
class _AwayMissions extends MissionRepository {
  _AwayMissions() : super(RpcChannel((_) {}));
  bool isAway = true;
  @override
  Future<MobileCapabilities> capabilities() async => const MobileCapabilities(version: 3, missions: true, control: true);
  @override
  Future<List<Mission>> missions(String pid) async => isAway ? throw MissionRequestException(0, 'offline') : const [Mission(id: 'mission-1', title: 'Cancellations')];
}

class _DemoOn extends DemoModeNotifier {
  @override
  bool build() => true;
}

/// The missions of two projects, by their titles, and which were read.
class _Missions extends DemoMissionRepository {
  final titles = {'shop': ['Checkout across web and API'], 'blog': <String>[]};
  final read = <String>[];
  @override
  Future<List<Mission>> missions(String pid) async {
    read.add(pid);
    return [for (final title in titles[pid]!) Mission(id: title, title: title, running: title == titles[pid]!.last)];
  }
}

/// The missions of each project, as they are.
class _Dated extends DemoMissionRepository {
  _Dated(this.of);
  final Map<String, List<Mission>> of;
  @override
  Future<List<Mission>> missions(String pid) async => of[pid]!;
}

Future<void> _phone(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _wait(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _size(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('wide iPad: a project nests its places in the menu and opens its newest mission beside the list', (tester) async {
    await _size(tester, const Size(1366, 1024));
    await tester.pumpWidget(ProviderScope(
      overrides: [demoModeProvider.overrideWith(_DemoOn.new)],
      child: MaterialApp(theme: buildAppTheme(platform: TargetPlatform.iOS), home: const CompanionShell()),
    ));
    await _wait(tester);
    await tester.tap(find.byKey(const ValueKey('menu-project-demo-project')));
    await _wait(tester);
    await _wait(tester);
    // The project's places sit under it in the menu; no rail, no tab bar.
    for (var i = 0; i < 3; i++) {
      expect(find.byKey(ValueKey('menu-section-demo-project-$i')), findsOneWidget);
    }
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byKey(const ValueKey('project-sections')), findsNothing);
    // No empty pane: the newest mission opens beside the list.
    expect(find.text('Select a mission to see the conversation and live work.'), findsNothing);
    expect(find.byKey(const ValueKey('mission-composer')), findsOneWidget);
    // Board from the menu, then back to Missions.
    await tester.tap(find.byKey(const ValueKey('menu-section-demo-project-1')));
    await _wait(tester);
    expect(find.text('SPECS'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('menu-section-demo-project-0')));
    await _wait(tester);
    await _wait(tester);
    expect(find.byKey(const ValueKey('mission-composer')), findsOneWidget);
    // The sidebar button folds the menu away and brings it back.
    final sidebar = find.byKey(const ValueKey('shell-sidebar'));
    expect(tester.getSize(sidebar).width, greaterThan(300));
    final reader = tester.ensureSemantics();
    expect(find.byKey(const ValueKey('menu-badge')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('toggle-sidebar')).first);
    await _wait(tester);
    expect(tester.getSize(sidebar).width, 0);
    // Without it, its button says what waits.
    expect(find.bySemanticsLabel(RegExp(r'^Show sidebar, Needs you, \d+$')), findsOneWidget);
    reader.dispose();
    await tester.tap(find.byKey(const ValueKey('toggle-sidebar')).first);
    await _wait(tester);
    expect(tester.getSize(sidebar).width, greaterThan(300));
    expect(tester.takeException(), isNull);
  });

  testWidgets('portrait iPad (narrow): a mission keeps the project\'s places in the bottom tab bar', (tester) async {
    await _size(tester, const Size(834, 1194));
    await tester.pumpWidget(ProviderScope(
      overrides: [demoModeProvider.overrideWith(_DemoOn.new)],
      child: MaterialApp(theme: buildAppTheme(platform: TargetPlatform.iOS), home: const CompanionShell()),
    ));
    await _wait(tester);
    await tester.tap(find.byKey(const ValueKey('open-menu')));
    await _wait(tester);
    await tester.tap(find.text('Checkout across web and API').first);
    await _wait(tester);
    expect(find.byKey(const ValueKey('mission-composer')), findsOneWidget);
    expect(find.byKey(const ValueKey('project-sections')), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('turned on its side, a mission has the height of the project\'s places, and gives it back', (tester) async {
    await _phone(tester);
    await tester.pumpWidget(ProviderScope(
      overrides: [demoModeProvider.overrideWith(_DemoOn.new)],
      child: MaterialApp(theme: buildAppTheme(platform: TargetPlatform.iOS), home: const CompanionShell()),
    ));
    await _wait(tester);
    await tester.tap(find.byKey(const ValueKey('open-menu')));
    await _wait(tester);
    await tester.tap(find.text('Checkout across web and API').first);
    await _wait(tester);
    final places = find.byKey(const ValueKey('project-sections')), box = find.byKey(const ValueKey('mission-composer-pill'));
    expect(places, findsOneWidget);
    tester.view.physicalSize = const Size(844, 390);
    await _wait(tester);
    expect(places, findsNothing);
    expect(tester.getRect(box).bottom, greaterThan(390 - 16));
    // The project is in the menu, and has them.
    await tester.tap(find.byKey(const ValueKey('open-menu')));
    await _wait(tester);
    await tester.tap(find.byKey(const ValueKey('menu-project-demo-project')));
    await _wait(tester);
    expect(places, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('one navigation ($platform): the menu opens a recent mission as the whole screen', (tester) async {
      await _phone(tester);
      await tester.pumpWidget(ProviderScope(
        overrides: [demoModeProvider.overrideWith(_DemoOn.new)],
        child: MaterialApp(theme: buildAppTheme(platform: platform), home: const CompanionShell()),
      ));
      await _wait(tester);
      // A fresh chat first: what waits on the person, then the question and the composer.
      expect(find.byKey(const ValueKey('needs-you')), findsOneWidget);
      // The number on its button moves nothing, and is said with it.
      final reader = tester.ensureSemantics(), menu = find.byKey(const ValueKey('open-menu'));
      void isInItsPlace({double bar = 56}) {
        final number = tester.widget<Text>(find.descendant(of: find.byKey(const ValueKey('menu-badge')), matching: find.byType(Text))).data;
        expect(tester.getRect(menu), Rect.fromLTWH(8, (bar - 48) / 2, 48, 48));
        expect(find.bySemanticsLabel('Menu, Needs you, $number'), findsOneWidget);
        expect(find.bySemanticsLabel('$number'), findsNothing);
      }

      isInItsPlace();
      expect(find.text('What shall we work on?'), findsOneWidget);
      expect(find.byKey(const ValueKey('compose-field')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('open-menu')));
      await _wait(tester);
      expect(find.text('Projects'), findsOneWidget);
      expect(find.text('Recents'), findsOneWidget);
      await tester.tap(find.text('Checkout across web and API').first);
      await _wait(tester);

      // The chat owns the screen: its title bar, the conversation, the composer.
      expect(find.byKey(const ValueKey('mission-conversation')), findsOneWidget);
      isInItsPlace(bar: 64);
      expect(find.byKey(const ValueKey('mission-composer')), findsOneWidget);
      // The project's places sit under the composer; Board opens the project there.
      expect(find.byKey(const ValueKey('project-sections')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('section-board')));
      await _wait(tester);
      expect(find.text('SPECS'), findsOneWidget);
      expect(find.byKey(const ValueKey('mission-composer')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('section-missions')));
      await _wait(tester);
      expect(find.byKey(const ValueKey('new-mission')), findsOneWidget);
      isInItsPlace();
      expect(tester.takeException(), isNull);
      reader.dispose();
    });
  }

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('a browser says the name of each thing once ($platform)', (tester) async {
      Future<void> tap(Finder what) async {
        await tester.tap(what);
        await _wait(tester);
        expect(saidTwice, findsNothing);
      }

      for (final size in [const Size(390, 844), const Size(1366, 1024)]) {
        await _size(tester, size);
        await tester.pumpWidget(ProviderScope(
          key: UniqueKey(),
          overrides: [demoModeProvider.overrideWith(_DemoOn.new)],
          child: MaterialApp(theme: buildAppTheme(platform: platform, web: true), home: const CompanionShell()),
        ));
        await _wait(tester);
        expect(saidTwice, findsNothing);
        if (size.width < 900) await tap(find.byKey(const ValueKey('open-menu')));
        await tap(find.text('Checkout across web and API').first);
        expect(find.byKey(const ValueKey('mission-composer')), findsOneWidget);
        if (size.width < 900) await tap(find.byKey(const ValueKey('open-menu')));
        await tap(find.byKey(const ValueKey('menu-settings')));
      }
    });
  }

  testWidgets('a swipe from the left edge goes back to the screen seen before, not the flow\'s parent', (tester) async {
    await _phone(tester);
    await tester.pumpWidget(ProviderScope(
      overrides: [demoModeProvider.overrideWith(_DemoOn.new)],
      child: MaterialApp(theme: buildAppTheme(platform: TargetPlatform.iOS), home: const CompanionShell()),
    ));
    await _wait(tester);
    Future<void> back({Offset from = const Offset(4, 420)}) async {
      await tester.dragFrom(from, const Offset(260, 0));
      await _wait(tester);
    }

    // New mission → a mission (from the menu) → its project's Board.
    await tester.tap(find.byKey(const ValueKey('open-menu')));
    await _wait(tester);
    await tester.tap(find.text('Checkout across web and API').first);
    await _wait(tester);
    await tester.tap(find.byKey(const ValueKey('section-board')));
    await _wait(tester);
    expect(find.text('SPECS'), findsOneWidget);

    // While the finger moves, the menu button folds into Back; let go short,
    // the screen settles back and the button turns back into the menu.
    double morph() => tester.widget<MenuBackIcon>(find.byType(MenuBackIcon).first).progress;
    expect(morph(), 0);
    final menuAt = tester.getTopLeft(find.byKey(const ValueKey('open-menu')));
    final tabAt = tester.getTopLeft(find.byKey(const ValueKey('section-board')));
    final gesture = await tester.startGesture(const Offset(4, 420));
    await gesture.moveBy(const Offset(30, 0));
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(morph(), greaterThan(.3));
    // The header stays put while the content follows the finger.
    expect(tester.getTopLeft(find.byKey(const ValueKey('open-menu'))).dx, closeTo(menuAt.dx, .5));
    // And so do the section icons at the bottom.
    expect(tester.getTopLeft(find.byKey(const ValueKey('section-board'))).dx, closeTo(tabAt.dx, .5));
    // Under the leaving screen: the picture of the one it leads to.
    expect(find.byKey(const ValueKey('swipe-underlay')), findsOneWidget);
    await gesture.up();
    await _wait(tester);
    expect(morph(), 0);
    expect(find.text('SPECS'), findsOneWidget);
    // The board's own tabs swipe sideways, so there Back starts at the edge.
    await back(); // the mission the person came from (not the project's list)
    expect(find.byKey(const ValueKey('mission-composer')), findsOneWidget);
    // Forward: a swipe left returns to the screen Back left; while the finger
    // moves the header pill's "…" folds into a forward chevron (the menu
    // button stays the menu: Back is its side).
    final ahead = await tester.startGesture(const Offset(300, 300));
    await ahead.moveBy(const Offset(-30, 0));
    await ahead.moveBy(const Offset(-50, 0));
    await tester.pump();
    expect(morph(), 0);
    expect(navigationMorph.value, lessThan(-.3));
    await ahead.moveBy(const Offset(-180, 0));
    expect(find.byKey(const ValueKey('swipe-underlay')), findsOneWidget);
    await ahead.up();
    await _wait(tester);
    expect(morph(), 0);
    expect(navigationMorph.value, 0);
    expect(find.byKey(const ValueKey('swipe-underlay')), findsNothing);
    expect(find.text('SPECS'), findsOneWidget);
    await back();
    expect(find.byKey(const ValueKey('mission-composer')), findsOneWidget);
    // New mission never entered the history: from the mission, a swipe right
    // (anywhere) is not Back to it but opens the menu.
    final composer = find.byKey(const ValueKey('mission-composer'));
    final x = tester.getTopLeft(composer).dx;
    await tester.dragFrom(const Offset(120, 300), const Offset(300, 0));
    await _wait(tester);
    expect(find.byKey(const ValueKey('compose-field')), findsNothing);
    expect(tester.getTopLeft(composer).dx, greaterThan(x + 100), reason: 'the menu pushed the mission aside');
    expect(tester.takeException(), isNull);
  });

  testWidgets('an archived or trashed mission leaves the navigation: Back never leads to it', (tester) async {
    await _phone(tester);
    await tester.pumpWidget(ProviderScope(
      overrides: [demoModeProvider.overrideWith(_DemoOn.new)],
      child: MaterialApp(theme: buildAppTheme(platform: TargetPlatform.iOS), home: const CompanionShell()),
    ));
    await _wait(tester);
    Future<void> open(String title) async {
      await tester.tap(find.byKey(const ValueKey('open-menu')));
      await _wait(tester);
      await tester.tap(find.text(title).last);
      await _wait(tester);
    }
    // A mission → another → the first again: history holds both.
    await open('Checkout across web and API');
    await open('Review the accessibility spec');
    await open('Checkout across web and API');
    // The one on show goes to the trash: New mission takes its place, and
    // Back leads to the other one, not to the gone mission (twice).
    missionsGone.add('demo-mission');
    await _wait(tester);
    expect(find.byKey(const ValueKey('compose-field')), findsOneWidget);
    await tester.dragFrom(const Offset(4, 420), const Offset(260, 0));
    await _wait(tester);
    expect(find.text('Review the accessibility spec'), findsWidgets);
    expect(find.text('Unknown conversation'), findsNothing);
    // Nothing behind it any more: a swipe right opens the menu, not Back.
    expect(find.byKey(const ValueKey('swipe-underlay')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with text selected, a horizontal swipe leaves the menu shut', (tester) async {
    await _phone(tester);
    await tester.pumpWidget(ProviderScope(
      overrides: [demoModeProvider.overrideWith(_DemoOn.new)],
      child: MaterialApp(theme: buildAppTheme(platform: TargetPlatform.iOS), home: const CompanionShell()),
    ));
    await _wait(tester);
    final compose = find.byKey(const ValueKey('compose-field'));
    final x = tester.getTopLeft(compose).dx;
    textSelectionActive.value = true;
    addTearDown(() => textSelectionActive.value = false);
    await tester.dragFrom(const Offset(60, 400), const Offset(300, 0));
    await _wait(tester);
    expect(tester.getTopLeft(compose).dx, closeTo(x, 1), reason: 'the selection keeps the screen still');
    textSelectionActive.value = false;
    await tester.dragFrom(const Offset(60, 400), const Offset(300, 0));
    await _wait(tester);
    expect(tester.getTopLeft(compose).dx, greaterThan(x + 200));
  });

  testWidgets('a swipe from the left opens the menu and a swipe back closes it', (tester) async {
    await _phone(tester);
    await tester.pumpWidget(ProviderScope(
      overrides: [demoModeProvider.overrideWith(_DemoOn.new)],
      child: MaterialApp(theme: buildAppTheme(platform: TargetPlatform.iOS), home: const CompanionShell()),
    ));
    await _wait(tester);
    final compose = find.byKey(const ValueKey('compose-field'));
    final closedX = tester.getTopLeft(compose).dx;
    // Closed, the menu is not painted at all: nothing of it can show through
    // a strip of the screen (the one a keyboard uncovers on iOS).
    expect(find.text('Recents'), findsNothing);
    await tester.dragFrom(const Offset(20, 400), const Offset(300, 0));
    await _wait(tester);
    expect(tester.getTopLeft(compose).dx, greaterThan(closedX + 200), reason: 'the chat slid aside');
    expect(find.text('Recents'), findsOneWidget);
    await tester.dragFrom(const Offset(360, 400), const Offset(-300, 0));
    await _wait(tester);
    expect(tester.getTopLeft(compose).dx, closeTo(closedX, 1));
    expect(find.text('Recents'), findsNothing);
  });

  testWidgets('a row of the home opens what is decided with all of it in front, and for the rest the list that decides it', (tester) async {
    await _phone(tester);
    Future<void> tap(String row) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(ProviderScope(
        overrides: [demoModeProvider.overrideWith(_DemoOn.new)],
        child: MaterialApp(theme: buildAppTheme(platform: TargetPlatform.iOS), home: const CompanionShell()),
      ));
      await _wait(tester);
      await tester.tap(find.byKey(ValueKey('needs-you-$row')));
      await _wait(tester);
    }

    await tap('demo-project:intent:16');
    expect(tester.widget<SpecScreen>(find.byType(SpecScreen)).specId, 16);
    expect(find.byType(InboxScreen), findsNothing);
    await tap('demo-project:stopped:19');
    expect([tester.any(find.byType(SpecScreen)), tester.any(find.byType(InboxScreen))], [false, true]);
    // Its row is marked for a moment.
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a row of the home says whole what waits, of what project and since when, also on a narrow phone', (tester) async {
    await (FontLoader('Inter')..addFont(rootBundle.load('assets/fonts/inter/Inter-Regular.ttf'))).load();
    await _size(tester, const Size(320, 700));
    for (final language in languageNames.keys) {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(ProviderScope(
        overrides: [demoModeProvider.overrideWith(_DemoOn.new)],
        child: MaterialApp(
          theme: buildAppTheme(platform: TargetPlatform.iOS, web: true),
          locale: Locale(language),
          supportedLocales: languageNames.keys.map(Locale.new).toList(),
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const CompanionShell(),
        ),
      ));
      await _wait(tester);
      final rows = find.byWidgetPredicate((widget) => switch (widget.key) { ValueKey<String>(:final value) => value.startsWith('needs-you-'), _ => false });
      expect(rows, findsWidgets);
      for (final row in rows.evaluate()) {
        final line = find.descendant(of: find.byWidget(row.widget), matching: find.byType(RichText)).last;
        expect(tester.renderObject<RenderParagraph>(line).didExceedMaxLines, isFalse, reason: '$language: ${tester.widget<RichText>(line).text.toPlainText()}');
      }
    }
  });

  testWidgets('a new mission begins in the project they are in, unless they had one half written for another', (tester) async {
    await _phone(tester);
    final missions = _Missions();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        missionRepositoryProvider.overrideWithValue(missions),
        projectsProvider.overrideWith((ref) async => [Project(id: 'shop', name: 'Shop', providers: const ['claude']), Project(id: 'blog', name: 'Blog', providers: const ['claude'])]),
      ],
      child: MaterialApp(theme: buildAppTheme(platform: TargetPlatform.iOS), home: const CompanionShell()),
    ));
    await _wait(tester);
    Future<void> fromMenu(String what) async {
      await tester.tap(find.byKey(const ValueKey('open-menu')));
      await _wait(tester);
      await tester.tap(find.byKey(ValueKey(what)));
      await _wait(tester);
    }

    Finder project(String name) => find.descendant(of: find.byKey(const ValueKey('compose-project')), matching: find.text(name));
    expect(project('Shop'), findsOneWidget);
    await fromMenu('menu-project-blog');
    await fromMenu('menu-new-mission');
    expect(project('Blog'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('compose-field')), 'A post about olives');
    await _wait(tester);
    await fromMenu('menu-project-shop');
    await fromMenu('menu-new-mission');
    expect([tester.any(project('Blog')), tester.any(find.text('A post about olives'))], [true, true]);
  });

  testWidgets('everything that is pressed says its name, on the first screen and in the menu', (tester) async {
    await _phone(tester);
    final heard = tester.ensureSemantics();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        missionRepositoryProvider.overrideWithValue(_Missions()),
        projectsProvider.overrideWith((ref) async => [Project(id: 'shop', name: 'Shop', providers: const ['claude'])]),
      ],
      child: MaterialApp(theme: buildAppTheme(platform: TargetPlatform.iOS), home: const CompanionShell()),
    ));
    await _wait(tester);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.enterText(find.byKey(const ValueKey('compose-field')), 'A post about olives');
    await _wait(tester);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    expect(tester.getSemantics(find.byKey(const ValueKey('compose-send'))), isSemantics(label: 'Send message', isButton: true, isEnabled: true, hasEnabledState: true, hasTapAction: true));
    await tester.tap(find.byKey(const ValueKey('open-menu')));
    await _wait(tester);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    // The screen beside it only closes the menu, and is not read out behind it.
    expect([find.semantics.byLabel('Close the menu').evaluate().length, find.semantics.byLabel('Send message').evaluate().length], [1, 0]);
    expect(find.semantics.byLabel('Settings'), findsOne);
    heard.dispose();
  });

  testWidgets('without a connection the menu says so, and not that there are no missions', (tester) async {
    await _phone(tester);
    final session = ConnectionManager(), missions = _AwayMissions();
    addTearDown(session.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        connectionManagerProvider.overrideWithValue(session),
        missionRepositoryProvider.overrideWithValue(missions),
        projectsProvider.overrideWith((ref) async => [Project(id: 'p', name: 'Shop', providers: const ['claude'])]),
      ],
      child: MaterialApp(theme: buildAppTheme(platform: TargetPlatform.iOS), home: const CompanionShell()),
    ));
    await _wait(tester);
    await tester.dragFrom(const Offset(20, 400), const Offset(300, 0));
    await _wait(tester);
    expect(find.text('Connection lost. Trying again…').hitTestable(), findsOneWidget);
    expect(find.textContaining('No missions yet'), findsNothing);
    // The connection is there: it has them, and keeps them when it goes again.
    missions.isAway = false;
    session.adopt(FakeTransport());
    await _wait(tester);
    await _wait(tester);
    expect(find.text('Cancellations').hitTestable(), findsOneWidget);
    missions.isAway = true;
    session.reset();
    for (var i = 0; i < 12; i++) {
      await _wait(tester);
    }
    expect(find.text('Cancellations').hitTestable(), findsOneWidget);
  });

  testWidgets('the list of the menu goes out of sight before its buttons, and all of it can be reached', (tester) async {
    await _size(tester, const Size(320, 568));
    await tester.pumpWidget(ProviderScope(
      overrides: [demoModeProvider.overrideWith(_DemoOn.new)],
      child: MaterialApp(theme: buildAppTheme(platform: TargetPlatform.iOS), home: const CompanionShell()),
    ));
    await _wait(tester);
    await tester.tap(find.byKey(const ValueKey('open-menu')));
    await _wait(tester);
    final buttons = tester.getRect(find.byKey(const ValueKey('menu-new-mission')));
    final fade = tester.getRect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is FadesOut));
    expect(fade.top, lessThan(buttons.top - 20));
    expect(fade.bottom, greaterThan(buttons.bottom));
    await tester.drag(find.text('Projects'), const Offset(0, -2000));
    await _wait(tester);
    expect(tester.getRect(find.byKey(const ValueKey('menu-all-missions'))).bottom, lessThanOrEqualTo(fade.top));
    expect(tester.takeException(), isNull);
  });

  testWidgets('on a small phone the word of the search is whole, and with large letters its box keeps its curve', (tester) async {
    await (FontLoader('Inter')..addFont(rootBundle.load('assets/fonts/inter/Inter-Regular.ttf'))).load();
    await _size(tester, const Size(320, 568));
    await tester.pumpWidget(ProviderScope(
      overrides: [demoModeProvider.overrideWith(_DemoOn.new)],
      child: MaterialApp(
        locale: const Locale('de'),
        supportedLocales: languageNames.keys.map(Locale.new).toList(),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildAppTheme(platform: TargetPlatform.iOS, web: true),
        home: const CompanionShell(),
      ),
    ));
    await _wait(tester);
    await tester.tap(find.byKey(const ValueKey('open-menu')));
    await _wait(tester);
    final field = find.byKey(const ValueKey('menu-search-field'));
    final word = find.descendant(of: find.descendant(of: field, matching: find.text('Suchen')), matching: find.byType(RichText));
    expect(tester.renderObject<RenderParagraph>(word).didExceedMaxLines, isFalse);
    // A colour of its own would be a rectangle, taller than the straight part of the pill.
    expect(tester.widget<InputDecorator>(find.descendant(of: field, matching: find.byType(InputDecorator))).decoration.filled, isFalse);
  });

  for (final language in languageNames.keys) {
    testWidgets('on a small phone with large letters no word of the menu itself is cut ($language)', (tester) async {
      await (FontLoader('Inter')..addFont(rootBundle.load('assets/fonts/inter/Inter-Regular.ttf'))).load();
      await _size(tester, const Size(320, 568));
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(ProviderScope(
        overrides: [demoModeProvider.overrideWith(_DemoOn.new)],
        child: MaterialApp(
          locale: Locale(language),
          supportedLocales: languageNames.keys.map(Locale.new).toList(),
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: buildAppTheme(platform: TargetPlatform.iOS, web: true),
          home: const CompanionShell(),
        ),
      ));
      await _wait(tester);
      await tester.tap(find.byKey(const ValueKey('open-menu')));
      await _wait(tester);
      for (final (place, said) in [('menu-inbox', 'Needs you'), ('menu-search-field', 'Search')]) {
        final box = find.byKey(ValueKey(place)), word = find.descendant(of: find.descendant(of: box, matching: find.text(translations[language]![said]!)), matching: find.byType(RichText));
        expect(tester.renderObject<RenderParagraph>(word).didExceedMaxLines, isFalse, reason: said);
        expect(tester.getRect(box).inflate(1).intersect(tester.getRect(word)), tester.getRect(word), reason: said);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the menu searches in place: results by kind replace the menu, Clear brings it back', (tester) async {
    await _phone(tester);
    await tester.pumpWidget(ProviderScope(
      overrides: [demoModeProvider.overrideWith(_DemoOn.new)],
      child: MaterialApp(theme: buildAppTheme(platform: TargetPlatform.iOS), home: const CompanionShell()),
    ));
    await _wait(tester);
    await tester.tap(find.byKey(const ValueKey('open-menu')));
    await _wait(tester);
    // Settings, Search and New mission share the bottom line; no search button up top.
    expect(find.byKey(const ValueKey('menu-search')), findsNothing);
    final field = find.byKey(const ValueKey('menu-search-field'));
    expect(tester.getCenter(field).dy, closeTo(tester.getCenter(find.byKey(const ValueKey('menu-new-mission'))).dy, 2));
    await tester.enterText(field, 'acme');
    await tester.pump(const Duration(milliseconds: 350));
    await _wait(tester);
    expect(find.text('Recents'), findsNothing, reason: 'the results take the menu\'s place');
    expect(find.text('Projects'), findsOneWidget);
    expect(find.textContaining('acme-storefront'), findsWidgets);
    // Missions (titles and messages) and specs come from Desktop's search.
    await tester.enterText(field, 'checkout');
    await tester.pump(const Duration(milliseconds: 350));
    await _wait(tester);
    expect(find.byKey(const ValueKey('search-mission-demo-project-demo-mission')), findsOneWidget);
    expect(find.byKey(const ValueKey('search-spec-demo-project-16')), findsOneWidget);
    await tester.enterText(field, 'zzzz-nothing');
    await tester.pump(const Duration(milliseconds: 350));
    await _wait(tester);
    expect(find.byKey(const ValueKey('menu-search-empty')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('menu-search-clear')));
    await _wait(tester);
    expect(find.text('Recents'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the home screen fits lying down and with large letters: what does not is a scroll away', (tester) async {
    for (final (size, text) in [(const Size(844, 390), 2.0), (const Size(320, 568), 2.0), (const Size(390, 844), 1.0)]) {
      await _size(tester, size);
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [demoModeProvider.overrideWith(_DemoOn.new)],
        child: MaterialApp(theme: buildAppTheme(platform: TargetPlatform.iOS), home: const CompanionShell()),
      ));
      await _wait(tester);
      expect(tester.takeException(), isNull, reason: '$size');
      final scroll = find.byKey(const ValueKey('home-scroll'));
      await tester.drag(scroll, const Offset(0, -900));
      await _wait(tester);
      expect(tester.getRect(find.text('What shall we work on?')).bottom, lessThanOrEqualTo(tester.getRect(scroll).bottom), reason: '$size');
      expect(find.byKey(const ValueKey('compose-field')).hitTestable(), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the recents of the menu are the last ones of any project, after the ones at work', (tester) async {
    await _size(tester, const Size(1366, 1024));
    final computer = _Dated({
      'shop': [
        for (var day = 9; day > 0; day--) Mission(id: 's$day', title: 'Shop $day', updatedAt: '2026-12-0$day 10:00:00'),
      ],
      'blog': const [
        Mission(id: 'b1', title: 'Blog, just ended', updatedAt: '2026-12-10T08:00:00.000Z'),
        Mission(id: 'b2', title: 'Blog at work', updatedAt: '2026-12-01 10:00:00', running: true),
        Mission(id: 'b3', title: 'Blog, nobody knows when'),
      ],
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        missionRepositoryProvider.overrideWithValue(computer),
        projectsProvider.overrideWith((ref) async => [Project(id: 'shop', name: 'Shop', providers: const ['claude']), Project(id: 'blog', name: 'Blog', providers: const ['claude'])]),
      ],
      child: MaterialApp(theme: buildAppTheme(platform: TargetPlatform.iOS), home: const CompanionShell()),
    ));
    await _wait(tester);
    final rows = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('menu-mission-'));
    expect([for (final row in rows.evaluate()) (row.widget.key! as ValueKey<String>).value.substring(13)], ['b2', 'b1', 's9', 's8', 's7', 's6', 's5', 's4']);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (name, size) in [('over the home screen', const Size(390, 844)), ('beside it', const Size(1366, 1024))]) {
    testWidgets('a mission that begins on the computer comes into the menu while it is $name', (tester) async {
      await _size(tester, size);
      final link = FakeTransport(open: true), manager = ConnectionManager()..adopt(link), computer = _Missions();
      addTearDown(manager.dispose);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          connectionManagerProvider.overrideWithValue(manager),
          missionRepositoryProvider.overrideWithValue(computer),
          projectsProvider.overrideWith((ref) async => [Project(id: 'shop', name: 'Shop', providers: const ['claude']), Project(id: 'blog', name: 'Blog', providers: const ['claude'])]),
        ],
        child: MaterialApp(theme: buildAppTheme(platform: TargetPlatform.iOS), home: const CompanionShell()),
      ));
      await _wait(tester);
      // Desktop says of a project only what the phone asked to hear.
      final heard = link.sent.lastWhere((frame) => frame['type'] == 'subscribe');
      expect([heard['topics'], heard['projects']], [contains('missions'), containsAll(['shop', 'blog'])]);
      Future<void> says(String event) async {
        link.emit({'type': 'mission.updated', 'projectId': 'blog', 'conversationId': 'm', 'event': event});
        await tester.pump();
      }

      final button = find.byKey(const ValueKey('open-menu'));
      if (button.evaluate().isNotEmpty) {
        // Closed, it is not read: it is when it opens.
        computer.read.clear();
        await says('agent_live');
        await tester.pump(const Duration(seconds: 2));
        expect(computer.read, isEmpty);
        await tester.tap(button);
        await _wait(tester);
      }
      expect(find.text('Checkout across web and API').hitTestable(), findsOneWidget);
      computer.read.clear();
      computer.titles['blog']!.add('A page for the authors');
      for (final event in ['agent_live', 'agent_title', 'agent_message_updated']) {
        await says(event);
      }
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.text('A page for the authors').hitTestable(), findsOneWidget);
      expect(find.text('Checkout across web and API').hitTestable(), findsOneWidget);
      expect(computer.read, ['blog'], reason: 'only the project that says so, and once');
      // What it says and does meanwhile changes no list.
      await says('agent_stream');
      await says('agent_tool');
      await tester.pump(const Duration(seconds: 2));
      expect(computer.read, ['blog']);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });
  }

  testWidgets('connected directly, a waiting decision on the home screen opens the list of what waits, which has the buttons that decide', (tester) async {
    await _phone(tester);
    await tester.pumpWidget(ProviderScope(
      overrides: [demoModeProvider.overrideWith(_DemoOn.new)],
      child: MaterialApp(theme: buildAppTheme(platform: TargetPlatform.iOS), home: const CompanionShell()),
    ));
    await _wait(tester);
    final first = find.descendant(of: find.byKey(const ValueKey('needs-you')), matching: find.byType(InkWell)).at(1);
    await tester.tap(first);
    await _wait(tester);
    expect(find.byKey(const ValueKey('needs-you')), findsNothing, reason: 'the list replaced the home screen');
    expect(find.widgetWithText(AppNavBar, 'Needs you'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // The list keeps a refresh timer: let it run out after unmounting.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });
}
