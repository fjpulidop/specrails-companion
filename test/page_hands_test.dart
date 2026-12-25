import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/translations.dart';
import 'package:specrails_companion/demo_page/page_hands.dart';
import 'package:specrails_companion/demo_page/page_links.dart';

void main() {
  Element root() => WidgetsBinding.instance.rootElement!;
  Rect? find(PageTarget target, [String language = 'en']) => findOnScreen(root(), target, language);

  Future<void> page(WidgetTester tester, Widget body) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: body)));
  }

  testWidgets('finds a thing by its key, its text or its label in the language of the app', (tester) async {
    final label = translations['es']!.entries.firstWhere((entry) => !entry.value.contains('{') && entry.value != translations['en']![entry.key]);
    await page(
      tester,
      Column(children: [
        FilledButton(key: const ValueKey('save'), onPressed: () {}, child: const Text('Save the Spec')),
        const Text('3 of 4 checks'),
        const Text('Twice'),
        const Text('Twice'),
        Text(label.value),
        const TextField(decoration: InputDecoration(hintText: 'Your answer')),
        const Tooltip(message: 'More', child: SizedBox(width: 40, height: 40, child: ColoredBox(color: Colors.red))),
      ]),
    );
    expect(find(const PageTarget(key: 'save')), tester.getRect(findKey('save')));
    // The button's words and the button are one thing.
    expect(find(const PageTarget(text: 'Save the Spec', nth: 1)), isNull);
    expect(find(const PageTarget(text: '{n} of', match: 'starts', vars: {'n': '3'})), isNotNull);
    expect(find(const PageTarget(text: 'checks', match: 'has')), isNotNull);
    expect(find(const PageTarget(text: 'checks')), isNull);
    expect(find(const PageTarget(text: 'Twice', nth: -1))!.top, greaterThan(find(const PageTarget(text: 'Twice'))!.top));
    expect(find(PageTarget(key: label.key), 'es'), isNotNull);
    expect(find(const PageTarget(text: 'Your answer')), isNotNull);
    expect(find(const PageTarget(text: 'More')), isNotNull);
  });

  testWidgets('goes back to the start from whatever is open', (tester) async {
    await page(tester, Builder(builder: (context) => FilledButton(key: const ValueKey('under'), onPressed: () => showDialog<void>(context: context, builder: (_) => const Dialog.fullscreen(child: Text('Over'))), child: const Text('Open'))));
    await tester.tap(findKey('under'));
    await tester.pumpAndSettle();
    expect(find(const PageTarget(key: 'under')), isNull);
    backToStart(root());
    await tester.pumpAndSettle();
    expect(find(const PageTarget(key: 'under')), isNotNull);
    expect(find(const PageTarget(text: 'Over')), isNull);
  });

  testWidgets('says that it opens no other page, once however many times it is asked', (tester) async {
    await page(tester, const SizedBox());
    sayNoOtherPages(root(), 'es');
    sayNoOtherPages(root(), 'es');
    await tester.pumpAndSettle();
    expect(find(const PageTarget(text: 'La demo no abre otras páginas.')), isNotNull);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find(const PageTarget(text: 'La demo no abre otras páginas.')), isNull);
  });

  testWidgets('does not find what is under another page', (tester) async {
    await page(tester, Builder(builder: (context) => FilledButton(key: const ValueKey('under'), onPressed: () => showDialog<void>(context: context, builder: (_) => const Dialog.fullscreen(child: Text('Over'))), child: const Text('Open'))));
    expect(find(const PageTarget(key: 'under')), isNotNull);
    await tester.tap(findKey('under'));
    await tester.pumpAndSettle();
    expect(find(const PageTarget(key: 'under')), isNull);
    expect(find(const PageTarget(text: 'Over')), isNotNull);
  });

  testWidgets('goes down a list to what it has not built yet', (tester) async {
    await page(tester, ListView.builder(itemCount: 80, itemBuilder: (_, index) => SizedBox(height: 60, child: TextButton(key: ValueKey('row-$index'), onPressed: () {}, child: Text('Row $index')))));
    const target = PageTarget(key: 'row-70');
    expect(find(target), isNull);
    var asked = 0;
    while (find(target) == null && asked++ < 40) {
      revealOnScreen(root(), target, 'en');
      // Asked again while it moves: it goes on as it was going.
      revealOnScreen(root(), target, 'en');
      await tester.pump(const Duration(milliseconds: 250));
      revealOnScreen(root(), target, 'en');
      await tester.pumpAndSettle();
    }
    expect(find(target), isNotNull);
    // Once it is there it is brought to the middle.
    revealOnScreen(root(), target, 'en');
    await tester.pumpAndSettle();
    expect(find(target)!.center.dy, closeTo(400, 60));
  });

  testWidgets('nothing to go down to leaves the page as it is', (tester) async {
    await page(tester, ListView(children: const [Text('Only this')]));
    revealOnScreen(root(), const PageTarget(key: 'nowhere'), 'en');
    await tester.pumpAndSettle();
    expect(find(const PageTarget(text: 'Only this')), isNotNull);
  });

  testWidgets('writes in the field with the focus, as typed', (tester) async {
    final typed = <String>[];
    await page(tester, TextField(key: const ValueKey('field'), onChanged: typed.add));
    writeInFocus('nobody listens');
    expect(typed, isEmpty);
    await tester.tap(findKey('field'));
    await tester.pump();
    writeInFocus('A date');
    await tester.pump();
    expect(typed, ['A date']);
    expect(tester.widget<EditableText>(findType()).controller.selection.baseOffset, 6);
  });
}

Finder findKey(String key) => find.byKey(ValueKey(key));
Finder findType() => find.byType(EditableText);
