import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/widgets/adaptive.dart';

void main() {
  testWidgets('the message box stays under the finger that presses it, and then goes down to its keyboard', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(platform: TargetPlatform.iOS),
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(padding: const EdgeInsets.only(bottom: 78)), child: child!),
      home: const Scaffold(body: Align(alignment: Alignment.bottomCenter, child: ComposerBottomGap(child: TextField()))),
    ));
    final field = find.byType(TextField), atRest = tester.getRect(field);
    await tester.tapAt(atRest.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus, isTrue);
    expect(tester.getRect(field), atRest);
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getRect(field).bottom, 844);
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    await tester.pump();
    expect(tester.getRect(field), atRest);
  });
}
