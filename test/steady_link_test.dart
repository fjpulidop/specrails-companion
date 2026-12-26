import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/widgets/common.dart' show LinkPill;
import 'connection_manager_test.dart' show FakeTransport;

void main() {
  testWidgets('the light of the link says when nobody answers on it', (tester) async {
    final session = ConnectionManager()..adopt(FakeTransport());
    await tester.pumpWidget(ProviderScope(
      overrides: [connectionManagerProvider.overrideWithValue(session)],
      child: const MaterialApp(home: Scaffold(body: LinkPill())),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('link-dot-online')), findsOneWidget);
    session.markSilent();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('link-spinner')), findsOneWidget);
    session.markHeard();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('link-dot-online')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    session.dispose();
    await tester.pump();
  });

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
