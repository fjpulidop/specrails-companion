import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/demo_mcp_client.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/mission_repository.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/project/project_settings_screen.dart';
import 'package:specrails_companion/features/settings/settings_screen.dart';
import 'package:specrails_companion/widgets/adaptive.dart';

class _DemoOn extends DemoModeNotifier {
  @override
  bool build() => true;
}

/// [screen], on one tall enough for all of it.
Future<void> _open(WidgetTester tester, Widget screen, {required double width, required double text, required TargetPlatform platform, Brightness brightness = Brightness.dark, List<dynamic> overrides = const []}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, 4000);
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: overrides.cast(),
    child: MaterialApp(theme: buildAppTheme(platform: platform, brightness: brightness), home: screen),
  ));
  await tester.pumpAndSettle();
}

RenderParagraph _words(WidgetTester tester, Finder text) => tester.renderObject<RenderParagraph>(find.descendant(of: text, matching: find.byType(RichText)));

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final (name, screen, key, options) in [
      ('Theme', const SettingsScreen(), 'theme-mode', ['System', 'Light', 'Dark']),
      ('Agent environment', const ProjectSettingsScreen(projectId: 'demo', projectName: 'acme-storefront'), 'ps-env-mode', ['Minimal', 'Inherit']),
    ]) {
      testWidgets('$name: the choice is beside its name, or under it where both do not fit, and no word is cut ($platform)', (tester) async {
        for (final (width, text, isBeside) in [(320.0, 1.0, false), (320.0, 1.5, false), (390.0, 1.5, false), (760.0, 1.0, true)]) {
          await _open(tester, screen, width: width, text: text, platform: platform, overrides: [mcpClientProvider.overrideWithValue(DemoMcpClient(language: () => 'en')), missionRepositoryProvider.overrideWithValue(DemoMissionRepository())]);
          final label = tester.getRect(find.text(name)), choice = tester.getRect(find.byKey(ValueKey(key))), at = '$width $text';
          expect(choice.top >= label.bottom, !isBeside, reason: at);
          expect(choice.width, greaterThan(180), reason: at);
          for (final option in options) {
            expect(_words(tester, find.descendant(of: find.byKey(ValueKey(key)), matching: find.text(option))).didExceedMaxLines, isFalse, reason: '$at $option');
          }
          // It still answers to a tap on each of its words.
          await tester.tap(find.text(options.last));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: at);
        }
      });
    }

    testWidgets('beside its choice a name has its words whole, and two lines at most ($platform)', (tester) async {
      // Japanese can be cut after any letter.
      for (final (name, width, isBeside) in [('Theme', 300.0, false), ('Theme', 340.0, true), ('Agent environment', 340.0, false), ('Agent environment', 440.0, true), ('エージェント環境', 300.0, false), ('エージェント環境', 320.0, true)]) {
        final row = AppChoiceTile(title: name, width: 190, choice: const AppSegmented(segments: {1: '1', 2: '2'}, value: 1));
        await _open(tester, Scaffold(body: Column(children: [row])), width: width, text: 1, platform: platform);
        expect(tester.getRect(find.byWidget(row.choice)).top < tester.getRect(find.text(name)).bottom, isBeside, reason: '$name $width');
      }
    });

    if (platform == TargetPlatform.iOS) {
      testWidgets('the chosen word reads as well beside the name as under it, in both themes', (tester) async {
        for (final brightness in Brightness.values) {
          for (final width in [300.0, 340.0]) {
            const row = AppChoiceTile(title: 'Theme', width: 190, choice: AppSegmented(segments: {1: 'Light', 2: 'Dark'}, value: 1));
            await _open(tester, const Scaffold(body: Column(children: [row])), width: width, text: 1, platform: platform, brightness: brightness);
            final control = find.byType(CupertinoSlidingSegmentedControl<Object>);
            final under = CupertinoDynamicColor.resolve(tester.widget<CupertinoSlidingSegmentedControl<Object>>(control).thumbColor, tester.element(control)).computeLuminance();
            final word = _words(tester, find.text('Light')).text.style!.color!.computeLuminance();
            expect((max(word, under) + .05) / (min(word, under) + .05), greaterThanOrEqualTo(4.5), reason: '$brightness $width');
          }
        }
      });
    }

    testWidgets('on its side a page of lists keeps clear of the notch, and its rows no more than upright ($platform)', (tester) async {
      Rect row() => tester.getRect(find.ancestor(of: find.text('Theme'), matching: find.byType(AppChoiceTile)));
      double inside() => tester.getRect(find.text('Theme')).left - row().left;
      await _open(tester, const SettingsScreen(), width: 390, text: 1, platform: platform);
      final upright = inside();
      tester.view
        ..physicalSize = const Size(812, 4000)
        ..padding = const FakeViewPadding(left: 50, right: 50);
      await tester.pumpAndSettle();
      expect(inside(), upright);
      expect(row().left, greaterThanOrEqualTo(50));
      expect(row().right, lessThanOrEqualTo(812 - 50));
    });

    testWidgets('what is said of the computer leaves its name whole ($platform)', (tester) async {
      for (final text in [1.0, 1.5]) {
        await _open(tester, const SettingsScreen(), width: 320, text: text, platform: platform, overrides: [demoModeProvider.overrideWith(_DemoOn.new)]);
        for (final name in ['Name', 'Instance', 'Device id']) {
          final words = _words(tester, find.text(name));
          expect(words.size.width, greaterThanOrEqualTo(words.getMinIntrinsicWidth(double.infinity)), reason: '$text $name');
        }
      }
    });
  }
}
