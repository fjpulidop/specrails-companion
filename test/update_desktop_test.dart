import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/data/mission_models.dart';
import 'package:specrails_companion/features/welcome/welcome_flow.dart';

void main() {
  test('a Desktop before the MCP gateway (protocol < 3) is too old; unknown is not', () {
    expect(desktopTooOld(const MobileCapabilities(version: 2)), isTrue, reason: 'Desktop 3.8 answers protocol 2');
    expect(desktopTooOld(const MobileCapabilities(reason: 'Update Specrails Desktop to use Missions here.')), isTrue, reason: 'no capabilities route at all');
    expect(desktopTooOld(const MobileCapabilities(version: 3)), isFalse);
    expect(desktopTooOld(null), isFalse, reason: 'offline or not read yet: the app shows what it has');
  });

  testWidgets('the update screen says what to do and checks again', (tester) async {
    await tester.pumpWidget(ProviderScope(child: MaterialApp(theme: buildAppTheme(), home: const UpdateDesktopScreen())));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Update Specrails Desktop'), findsOneWidget);
    expect(find.byKey(const ValueKey('update-desktop-check')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('update-desktop-check')));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
