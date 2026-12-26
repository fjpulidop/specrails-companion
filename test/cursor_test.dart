import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/cursor.dart';

void main() {
  testWidgets('a box that the page took the cursor from is written in again when it is pressed', (tester) async {
    final writing = FocusNode();
    addTearDown(writing.dispose);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: TextField(focusNode: writing))));
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(writing.hasFocus, isTrue);
    leaveTextBox();
    await tester.pump();
    expect(writing.hasFocus, isFalse);
    expect(tester.testTextInput.hasAnyClients, isFalse);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isTrue);
  });

  testWidgets('and what else has it keeps it', (tester) async {
    final button = FocusNode();
    addTearDown(button.dispose);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [const TextField(), TextButton(focusNode: button, onPressed: () {}, child: const Text('Save'))]))));
    button.requestFocus();
    await tester.pump();
    leaveTextBox();
    await tester.pump();
    expect(button.hasFocus, isTrue);
  });
}
