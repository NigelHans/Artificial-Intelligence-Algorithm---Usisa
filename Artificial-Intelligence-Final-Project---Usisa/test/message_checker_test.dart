import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:usisa_text_classifier/usisa_text_classifier.dart';

import '../example/lib/message_checker.dart';

/// Exercises the demo app's integration layer with the real shipped model.
///
/// The messages below are written for the tests in the style of the
/// collected Philippine SMS data. They are not copied from the dataset.
void main() {
  late MessageChecker checker;

  setUpAll(() {
    final raw = File('example/assets/model.json').readAsStringSync();
    checker = MessageChecker(
      ComplementNaiveBayes.fromJson(jsonDecode(raw) as Map<String, dynamic>),
    );
  });

  test('flags a gambling bonus scam as likely spam', () {
    final result = checker.check(
      'Congrats! Nanalo ka ng P5,000 bonus. Mag-register at mag-deposit ng '
      'P100 para ma-claim: luckyspin77.xyz',
    );
    expect(result.verdict, Verdict.likelySpam);
    expect(result.modelLabel, 'spam');
    expect(result.reasons.any((r) => r.contains('link')), isTrue);
    expect(result.reasons.any((r) => r.contains('money')), isTrue);
  });

  test('flags an e-wallet phishing text as likely spam', () {
    final result = checker.check(
      'GCash Advisory: Your account will be deactivated today. '
      'Verify here: gcash-verify.online',
    );
    expect(result.verdict, Verdict.likelySpam);
    expect(result.reasons.any((r) => r.contains('link')), isTrue);
  });

  test('a legitimate bank promo looks normal', () {
    final result = checker.check(
      'Get 20% OFF at Jollibee with your Metrobank Credit Card until '
      'Sept 30. T&Cs apply.',
    );
    expect(result.modelLabel, 'ham');
    expect(result.verdict, Verdict.looksNormal);
  });

  test('a rule hit is never cleared by a normal model prediction', () {
    final result = checker.check(
      'hey its me, check this out www.example-site.xyz see you later',
    );
    expect(result.modelLabel, isNot('spam'));
    expect(result.verdict, Verdict.caution);
    expect(result.reasons.any((r) => r.contains('link')), isTrue);
  });

  test('unknown vocabulary without rule hits is reported as unknown', () {
    final result = checker.check('xyzqv qwrtpl');
    expect(result.modelLabel, isNull);
    expect(result.verdict, Verdict.unknown);
  });
}
