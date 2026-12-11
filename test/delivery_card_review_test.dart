import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/theme.dart';
import 'package:specrails_companion/features/missions/mission_cards.dart';
import 'package:specrails_companion/features/missions/mission_protocol.dart';

Widget _card(Map<String, dynamic> data, {VoidCallback? onReview}) => MaterialApp(
  theme: buildAppTheme(),
  home: Scaffold(body: SingleChildScrollView(child: MissionCard(part: MissionPart('delivery', data: data), onReview: onReview))),
);

void main() {
  testWidgets('a delivery ready for review is decided from the phone; without access it says Desktop', (tester) async {
    var opened = 0;
    await tester.pumpWidget(_card({'decision': 'on_review', 'prDeliveryId': 'd1'}, onReview: () => opened++));
    await tester.tap(find.byKey(const ValueKey('delivery-card-review')));
    expect(opened, 1);
    expect(find.text('Review and decide'), findsOneWidget);
    expect(find.text('Update Specrails Desktop to decide it here.'), findsNothing);

    await tester.pumpWidget(_card({'decision': 'building', 'prDeliveryId': 'd1'}, onReview: () {}));
    expect(find.byKey(const ValueKey('delivery-card-review')), findsNothing, reason: 'nothing to review while it builds');

    await tester.pumpWidget(_card({'decision': 'on_review', 'prDeliveryId': 'd1'}));
    expect(find.text('Update Specrails Desktop to decide it here.'), findsOneWidget);
  });
}
