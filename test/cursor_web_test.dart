@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/cursor.dart';
import 'package:web/web.dart' as web;

/// `flutter test --platform chrome test/cursor_web_test.dart`: the page's own
/// boxes are there only with a screen reader on, and only in a browser.
void main() {
  test('a box of the page that loses the cursor says so, unless another box takes it', () async {
    web.HTMLElement add(String tag, {bool isBox = false}) {
      final one = web.document.createElement(tag) as web.HTMLElement;
      if (isBox) one.setAttribute('data-semantics-role', 'text-field');
      web.document.body!.append(one);
      addTearDown(() => one.remove());
      return one;
    }

    final box = add('textarea', isBox: true), other = add('textarea', isBox: true), button = add('button');
    var taken = 0;
    final heard = cursorTaken().listen((_) => taken++);
    Future<int> after(web.HTMLElement one) async {
      one.focus();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return taken;
    }

    expect(await after(box), 0);
    expect(await after(other), 0);
    expect(await after(button), 1);
    expect(await after(box), 1);
    box.blur();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(taken, 2);
    await heard.cancel();
    expect(await after(box), 2);
    expect(await after(button), 2);
  });
}
