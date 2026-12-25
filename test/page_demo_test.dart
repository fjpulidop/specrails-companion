import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:specrails_companion/core/localization.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/core/theme_preference.dart';
import 'package:specrails_companion/data/cloud/cloud_providers.dart';
import 'package:specrails_companion/data/connection_manager.dart';
import 'package:specrails_companion/data/providers.dart';
import 'package:specrails_companion/data/webrtc_transport.dart';
import 'package:specrails_companion/demo_page/page_app.dart';
import 'package:specrails_companion/demo_page/page_transport.dart';
import 'package:specrails_companion/features/settings/settings_screen.dart';
import 'package:specrails_companion/features/shell/companion_shell.dart';
import 'package:specrails_companion/main.dart';

/// The Desktop on the other side of the page: answers hello and every request.
class _Desktop {
  final frames = StreamController<String>.broadcast(sync: true);
  final heard = <Map<String, dynamic>>[];
  bool open = true;

  void receive(String frame) {
    final message = jsonDecode(frame) as Map<String, dynamic>;
    heard.add(message);
    if (!open) return;
    if (message['type'] == 'hello') say({'type': 'hello'});
    if (message['type'] == 'rpc') say({'type': 'rpc_result', 'id': message['id'], 'status': 200, 'json': {'protocolVersion': 3, 'ok': true, 'data': {'items': []}}});
  }

  void say(Map<String, dynamic> message) => frames.add(jsonEncode(message));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the phone says hello until the Desktop on the page is there, and then it is a link like any other', () async {
    final desktop = _Desktop()..open = false;
    final link = PagePeerTransport(desktop.receive, desktop.frames.stream, every: const Duration(milliseconds: 5));
    final states = <PeerState>[], messages = <Map<String, dynamic>>[];
    link.state.listen(states.add);
    link.messages.listen(messages.add);

    link.send({'type': 'subscribe'});
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(link.isOpen, isFalse);
    expect(link.lastHeard, isNull);
    expect(desktop.heard.length, greaterThan(1));
    // Nothing is lost in a page that is not listening yet: it is not sent.
    expect(desktop.heard.map((m) => m['type']).toSet(), {'hello'});

    desktop.open = true;
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(states, [PeerState.connected]);
    final greetings = desktop.heard.length;
    desktop.frames.add('not a frame');
    desktop.say({'type': 'spec_record_updated'});
    link.send({'type': 'subscribe'});
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(messages, [{'type': 'spec_record_updated'}]);
    expect(link.lastHeard, isNotNull);
    expect(desktop.heard.skip(greetings).map((m) => m['type']), ['subscribe']);
    await link.dispose();
    expect(link.isOpen, isFalse);
  });

  testWidgets('opens paired with the page, in its language and theme, and keeps nothing', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(402, 820);
    addTearDown(tester.view.reset);
    final desktop = _Desktop();
    final container = ProviderContainer(
      overrides: pageOverrides(
        address: Uri.parse('https://example.com/companion-demo/?theme=light&lang=es'),
        connect: () => PagePeerTransport(desktop.receive, desktop.frames.stream),
      ),
    );
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const CompanionApp(surround: touchedByMouse)));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(CompanionShell), findsOneWidget);
    expect(container.read(desktopSessionProvider).currentLink, LinkState.online);
    expect(container.read(languageProvider), 'es');
    expect(container.read(themeModeProvider), ThemeMode.light);
    // Inside a frame of another page there is nobody to sign in to the cloud.
    expect(container.read(cloudOfferedProvider), isFalse);
    // The visitor's own preferences do not reach the demo, nor the other way round.
    container.read(themeModeProvider.notifier).sync(ThemeMode.dark);
    container.read(languageProvider.notifier).sync('fr');
    expect(container.read(themeModeProvider), ThemeMode.light);
    expect(container.read(languageProvider), 'es');
    await container.read(themeModeProvider.notifier).set(ThemeMode.dark);
    await container.read(languageProvider.notifier).set('en');
    await container.read(languageProvider.notifier).set('xx');
    expect(container.read(themeModeProvider), ThemeMode.dark);
    expect(container.read(languageProvider), 'en');
    // There is one Desktop here, and it is not forgotten.
    expect(await container.read(pairedDesktopsProvider.future), [PageDesktopNotifier.connection]);
    await container.read(desktopProvider.notifier).unpair();
    await container.read(desktopProvider.notifier).forget(PageDesktopNotifier.connection);
    await container.read(desktopProvider.notifier).switchTo(PageDesktopNotifier.connection);
    expect(container.read(desktopProvider), PageDesktopNotifier.connection);
    expect((await SharedPreferences.getInstance()).getKeys().where((key) => key.contains('theme') || key == languageKey), isEmpty);
    // So the settings offer neither to forget it nor to look for another one, which would leave the page.
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: MaterialApp(theme: buildAppTheme(), home: const SettingsScreen())));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('paired-page')), findsOneWidget);
    expect(find.byKey(const ValueKey('pair-another')), findsNothing);
    expect(find.text('Unpair this device'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 40));
  });
}
