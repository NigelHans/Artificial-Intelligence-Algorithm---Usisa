import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:usisa_demo/main.dart';

/// End-to-end UI test: loads the real bundled model asset, then checks
/// messages through the same widgets a user taps.
Future<void> pumpUntilLoaded(WidgetTester tester) async {
  await tester.pumpWidget(const UsisaDemoApp());
  for (var i = 0; i < 50 && find.byType(TextField).evaluate().isEmpty; i++) {
    // Asset loading is real async work, so let it run outside fake time.
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
  }
  expect(find.byType(TextField), findsOneWidget,
      reason: 'model asset should load');
}

void main() {
  // rootBundle caches loaded assets; a cached future from an earlier test
  // never completes under the next test's fake clock, so start fresh.
  setUp(() => rootBundle.evict('assets/model.json'));

  testWidgets('sample gambling message is shown as likely spam',
      (tester) async {
    await pumpUntilLoaded(tester);
    await tester.tap(find.byType(ActionChip).first);
    await tester.pump();

    expect(find.text('Likely spam'), findsOneWidget);
    expect(find.text('• The AI model classified this text as spam.'),
        findsOneWidget);
  });

  testWidgets('typed bank promo is shown as looks normal', (tester) async {
    await pumpUntilLoaded(tester);
    await tester.enterText(
      find.byType(TextField),
      'Get 20% OFF at Jollibee with your Metrobank Credit Card until '
      'Sept 30. T&Cs apply.',
    );
    await tester.tap(find.text('Check message'));
    await tester.pump();

    expect(find.text('Looks normal'), findsOneWidget);
  });

  testWidgets('typed link from a friend is shown as be careful',
      (tester) async {
    await pumpUntilLoaded(tester);
    await tester.enterText(
      find.byType(TextField),
      'hey its me, check this out www.example-site.xyz see you later',
    );
    await tester.tap(find.text('Check message'));
    await tester.pump();

    expect(find.text('Be careful'), findsOneWidget);
    expect(find.textContaining('Contains a link'), findsOneWidget);
  });
}
