import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:specrails_companion/main.dart';

/// Drives the app through Demo mode and captures Play Store screenshots.
///
/// On iOS, takeScreenshot captures the LAST pumped frame, so each screen must
/// have its transition fully advanced (pumpAndSettle) before we shoot — else we
/// catch the splash or a mid-transition frame. Some screens have a repeating
/// animation (the splash mark, the "running" pulse) that would make a normal
/// pumpAndSettle hang, so we bound it and swallow the timeout: by then the
/// one-shot route/fade transition is already complete.
///
/// Run: flutter drive \
///   --driver=test_driver/integration_test.dart \
///   --target=integration_test/screenshots_test.dart \
///   -d `<ios-sim-udid>`
Future<void> main() async {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> settle(WidgetTester tester) async {
    try {
      await tester.pumpAndSettle(
        const Duration(milliseconds: 50),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 4),
      );
    } catch (_) {
      // Repeating animation present (splash / running pulse). The one-shot
      // transition has finished within the timeout; safe to proceed.
    }
  }

  Future<void> tapSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> shot(WidgetTester tester, String name) async {
    if (!kIsWeb && Platform.isAndroid) {
      await binding.convertFlutterSurfaceToImage();
      await tester.pump(const Duration(milliseconds: 200));
    }
    await binding.takeScreenshot(name);
  }

  testWidgets('capture demo-mode screenshots', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: CompanionApp()));

    // The splash gate flips _ready via a real 2.6s timer. Let it fire in real
    // time WITHOUT pumping (pumping the repeating splash mark would hang), then
    // settle to complete the splash → welcome fade.
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 3)));
    await settle(tester);

    if (tester.any(find.byKey(const ValueKey('welcome')))) {
      await shot(tester, '01_welcome.png');
      await tapSettle(tester, find.text('Demo').last);
      await shot(tester, '02_demo_intro.png');
      await tapSettle(tester, find.text('Continue to the demo'));
    }

    // Home (projects overview).
    await settle(tester);
    await shot(tester, '03_projects.png');

    // Project → Specs board (default tab).
    if (tester.any(find.text('acme-storefront'))) {
      await tapSettle(tester, find.text('acme-storefront'));
      await shot(tester, '04_specs.png');
    }

    // Rails control.
    if (tester.any(find.text('Rails'))) {
      await tapSettle(tester, find.text('Rails').last);
      await shot(tester, '05_rails.png');
    }

    // Analytics.
    if (tester.any(find.text('Analytics'))) {
      await tapSettle(tester, find.text('Analytics').last);
      await shot(tester, '06_analytics.png');
    }

    // Live log tail (best-effort, last so it can't disturb earlier shots).
    try {
      if (tester.any(find.text('Rails'))) {
        await tapSettle(tester, find.text('Rails').last);
      }
      final runningCard = find.ancestor(
        of: find.text('running'),
        matching: find.byType(Card),
      );
      if (tester.any(runningCard)) {
        await tapSettle(tester, runningCard.first);
        if (tester.any(find.text('View running job log'))) {
          await tapSettle(tester, find.text('View running job log'));
          await shot(tester, '07_live_log.png');
        }
      }
    } catch (_) {
      // best-effort
    }
  }, timeout: const Timeout(Duration(minutes: 6)));
}
