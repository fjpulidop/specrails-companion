import 'package:flutter/cupertino.dart' show CupertinoNavigationBarBackButton;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/demo_repository.dart';
import 'package:specrails_companion/features/shell/companion_shell.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/data/mission_providers.dart';
import 'package:specrails_companion/data/mission_repository.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/features/missions/header_pill.dart';
import 'package:specrails_companion/features/missions/missions_screen.dart';
import 'package:specrails_companion/widgets/adaptive.dart';

import 'support/quota_client.dart';

class _MissionWithContext extends DemoMissionRepository {
  static const mission = Mission(
    id: 'm',
    title: 'Checkout across web and API',
    provider: 'claude',
    context: ContextUsage(used: 6, window: 10, percent: 60),
  );

  @override
  Future<MobileCapabilities> capabilities() async => quotaCapabilities;

  @override
  Future<List<Mission>> missions(String pid) async => const [mission];

  @override
  Future<MissionSnapshot> snapshot(String pid, String cid, {MissionSnapshot? known}) async =>
      const MissionSnapshot(mission: mission);
}

QuotaClient _client() => QuotaClient(
  usage: [
    {
      'provider': 'claude',
      'windows': [
        {'label': 'weekly', 'usedPct': 100},
      ],
    },
  ],
);

void main() {
  testWidgets(
    'a landscape cutout counts against the split width, even with the sidebar expanded',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      const inset = 59.0;
      const padding = EdgeInsets.symmetric(horizontal: inset);
      tester.view.physicalSize = const Size(1018, 430);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repoProvider.overrideWithValue(DemoRepository()),
            missionRepositoryProvider.overrideWithValue(_MissionWithContext()),
            mcpClientProvider.overrideWithValue(_client()),
          ],
          child: MaterialApp(
            theme: buildAppTheme(platform: defaultTargetPlatform),
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context).copyWith(viewPadding: padding, padding: padding),
                child: const CompanionShell(),
              ),
            ),
          ),
        ),
      );
      Future<void> wait() async {
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await wait();
      await tester.tap(find.byKey(const ValueKey('menu-project-demo-project')));
      await wait();
      await tester.tap(find.byKey(const ValueKey('toggle-sidebar')).first);
      await wait();
      expect(tester.getSize(find.byKey(const ValueKey('shell-sidebar'))).width, greaterThan(300));

      void check(double width) {
        expect(tester.takeException(), isNull);
        final bar = find.ancestor(of: find.byKey(const ValueKey('context-ring')), matching: find.byType(AppNavBar));
        Finder control(String key) => find.descendant(of: bar, matching: find.byKey(ValueKey(key)));
        final heading = tester.getRect(
          find.descendant(of: bar, matching: find.text(_MissionWithContext.mission.title)),
        );
        final ring = tester.getRect(control('context-ring'));
        final quota = tester.getRect(control('ai-quotas'));
        final menu = tester.getRect(control('mission-actions'));
        expect(heading.left, greaterThanOrEqualTo(inset));
        expect(heading.width, greaterThan(24));
        expect(heading.right, lessThanOrEqualTo(ring.left));
        expect(ring.right, lessThanOrEqualTo(quota.left));
        expect(quota.right, lessThanOrEqualTo(menu.left));
        expect(menu.right, lessThanOrEqualTo(width - inset));
        expect(control('ai-quotas').hitTestable(), findsOneWidget);
      }

      check(1018);
      tester.view.physicalSize = const Size(932, 430);
      await wait();
      expect(find.byKey(const ValueKey('shell-sidebar')), findsNothing);
      check(932);
    },
    variant: const TargetPlatformVariant({TargetPlatform.iOS, TargetPlatform.android}),
  );

  testWidgets(
    'a pushed mission keeps its back button, title and quota separate on a narrow phone',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(320, 800));
      final platform = defaultTargetPlatform;
      const project = '顧客管理システム開発案件';
      final title = _MissionWithContext.mission.title;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            missionRepositoryProvider.overrideWithValue(_MissionWithContext()),
            mcpClientProvider.overrideWithValue(_client()),
          ],
          child: MaterialApp(
            theme: buildAppTheme(platform: platform),
            home: const Scaffold(
              body: MissionsScreen(projectId: 'p', projectName: project),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();

      final back = find.byType(platform == TargetPlatform.iOS ? CupertinoNavigationBarBackButton : BackButton);
      final bar = find.byType(AppNavBar);
      final heading = find.descendant(of: bar, matching: find.text(title));
      final subtitle = find.byKey(const ValueKey('nav-subtitle'));
      final usage = find.byKey(const ValueKey('context-ring'));
      final quota = find.byKey(const ValueKey('ai-quotas'));
      final dots = find.byKey(const ValueKey('mission-actions'));
      expect(tester.takeException(), isNull);
      for (final line in [heading, subtitle]) {
        final rect = tester.getRect(line);
        expect(rect.width, greaterThan(24));
        expect(rect.left, greaterThanOrEqualTo(tester.getRect(back).right));
        expect(rect.right, lessThanOrEqualTo(tester.getRect(usage).left));
      }
      expect(tester.getRect(usage).right, lessThanOrEqualTo(tester.getRect(quota).left));
      expect(tester.getRect(quota).right, lessThanOrEqualTo(tester.getRect(dots).left));
      for (final control in [back, heading, subtitle, usage, quota, dots, find.text('100%')]) {
        expect(control.hitTestable(), findsOneWidget);
      }
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.byType(AppNavBar), findsNothing);
      expect(find.text(title), findsOneWidget);
    },
    variant: const TargetPlatformVariant({TargetPlatform.iOS, TargetPlatform.android}),
  );

  testWidgets(
    'the AI quota has its own hit target between title, context and menu at every header width',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final platform = defaultTargetPlatform;
      final target = platform == TargetPlatform.iOS ? 44 : 48;
      final client = _client();
      const title = 'Una conversación muy larga en un proyecto con muchos repositorios';
      const leading = ValueKey('leading');
      final button = find.byKey(const ValueKey('ai-quotas'));
      final dots = find.byKey(const ValueKey('mission-actions'));
      final ring = find.byKey(const ValueKey('context-ring'));
      int actions = 0, contexts = 0;
      for (final mission in [true, false]) {
        for (final theme in Brightness.values) {
          // At the 900 tablet breakpoint, menu and list can occupy 661 logical
          // pixels. The remaining mission has no menu of its own.
          for (final width in [if (mission) 239, 280, 320, 340, 360, 390, 430, 600, 768, 900, 1280]) {
            final split = width == 239;
            final reason = '$platform $width $theme mission=$mission';
            await tester.binding.setSurfaceSize(Size(width.toDouble(), 600));
            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  mcpClientProvider.overrideWithValue(client),
                  mobileCapabilitiesProvider.overrideWith((ref) async => quotaCapabilities),
                  projectProvidersProvider('p').overrideWith((ref) async => ['claude']),
                ],
                child: MaterialApp(
                  theme: buildAppTheme(platform: platform, brightness: theme),
                  home: Scaffold(
                    appBar: AppNavBar(
                      floating: true,
                      title: const Text(title),
                      leading: split
                          ? const SizedBox(width: 8)
                          : const SizedBox(key: leading, width: 52, child: Icon(Icons.menu)),
                      subtitle: mission ? 'Companion · Claude Sonnet 4.5' : null,
                      onSubtitleTap: mission ? () {} : null,
                      actions: [
                        MissionHeaderPill(
                          born: true,
                          usage: mission ? const ContextUsage(used: 6, window: 10, percent: 60) : null,
                          context: () => contexts++,
                          more: () => actions++,
                          quotaScope: (project: 'p', active: mission ? 'claude' : null, computer: null),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: reason);
            final quota = tester.getRect(button);
            final heading = tester.getRect(find.text(title));
            final menu = tester.getRect(dots);
            final start = mission ? tester.getRect(ring).left : quota.left;
            expect(heading.width, greaterThan(24), reason: reason);
            if (!split) {
              expect(heading.left, greaterThanOrEqualTo(tester.getRect(find.byKey(leading)).right), reason: reason);
            }
            expect(heading.right, lessThanOrEqualTo(start), reason: reason);
            if (mission) {
              expect(
                tester.getRect(find.byKey(const ValueKey('nav-subtitle'))).right,
                lessThanOrEqualTo(start),
                reason: reason,
              );
              expect(tester.getRect(ring).right, lessThanOrEqualTo(quota.left), reason: reason);
            }
            expect(quota.shortestSide, greaterThanOrEqualTo(target), reason: reason);
            expect(quota.right, lessThanOrEqualTo(menu.left), reason: reason);
            expect(menu.right, lessThanOrEqualTo(width), reason: reason);
            expect(find.text('100%').hitTestable(), findsOneWidget, reason: reason);
            expect(button.hitTestable(), findsOneWidget, reason: reason);
            if (width == 320 && mission) {
              await tester.tap(ring);
              await tester.tap(dots);
              expect(actions, contexts);
              expect(actions, theme.index + 1);
              expect(find.byType(BottomSheet), findsNothing);
            }
          }
        }
      }
    },
    variant: const TargetPlatformVariant({TargetPlatform.iOS, TargetPlatform.android}),
  );
}
