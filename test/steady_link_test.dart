import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/providers.dart';

void main() {
  testWidgets('a short drop never shows; a long one does, and coming back shows at once', (tester) async {
    final states = StreamController<LinkState>.broadcast();
    final shown = <LinkState>[];
    final sub = steadyLink(states.stream, LinkState.online).listen(shown.add);
    await tester.pump();
    states.add(LinkState.offline);
    await tester.pump(const Duration(seconds: 1));
    states.add(LinkState.reconnecting);
    await tester.pump(const Duration(seconds: 2));
    states.add(LinkState.online);
    await tester.pump(const Duration(seconds: 10));
    expect(shown, [LinkState.online]);
    states.add(LinkState.offline);
    await tester.pump(const Duration(milliseconds: 200));
    states.add(LinkState.reconnecting);
    await tester.pump(const Duration(seconds: 5));
    expect(shown, [LinkState.online, LinkState.reconnecting]);
    states.add(LinkState.online);
    await tester.pump();
    expect(shown.last, LinkState.online);
    states.add(LinkState.revoked);
    await tester.pump();
    expect(shown.last, LinkState.revoked);
    unawaited(sub.cancel());
    unawaited(states.close());
    await tester.pump();
  });
}
