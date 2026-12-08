import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:usisa/features/check/check.dart';
import 'package:usisa/features/check/phone_check.dart' show spamModelThreshold;
import 'package:usisa/features/check/spam_model.dart';
import 'package:usisa/features/check/spam_model_asset.dart';
import 'package:usisa/features/sms/sms_background.dart';

/// A tiny, decisive model (low smoothing) that calls "jackpot" and "lucky" spam.
final _tiny = SpamModel.train(const [
  SpamExample(text: 'lucky jackpot tonight', label: 'spam'),
  SpamExample(text: 'jackpot lucky lucky', label: 'spam'),
  SpamExample(text: 'see you at lunch tomorrow', label: 'ham'),
  SpamExample(text: 'your bill is ready see you', label: 'ham'),
], alpha: 0.01);

/// A model that calls everything ham, to show it can't clear a rule's warning.
final _allHam = SpamModel.train(const [
  SpamExample(text: 'otp link verify account suspended gcash', label: 'ham'),
  SpamExample(text: 'lunch', label: 'spam'),
]);

void main() {
  group('SpamModel', () {
    test('round-trips through JSON with the same predictions', () {
      final copy = SpamModel.fromJson(jsonDecode(jsonEncode(_tiny.toJson())) as Map<String, dynamic>);
      for (final text in ['lucky jackpot', 'see you at lunch', 'nothing known here xyz']) {
        expect(copy.predict(text).label, _tiny.predict(text).label, reason: text);
      }
      expect(copy.predict('qwxz').label, isNull, reason: 'no known words, no label');
    });

    test('rejects a malformed model file', () {
      expect(() => SpamModel.fromJson({'formatVersion': 99}), throwsFormatException);
    });
  });

  group('phone check with the model', () {
    const text = 'lucky jackpot tonight';

    test('without a model the rules alone decide (unchanged behaviour)', () {
      final r = phoneCheck(text);
      expect(r.verdict, Verdict.looksSafe);
      expect(r.signs.map((s) => s.code), isNot(contains('model_match')));
    });

    test('a model match raises Looks safe to Be careful, as a weak sign', () {
      final r = phoneCheck(text, model: _tiny);
      expect(r.verdict, Verdict.beCareful);
      final sign = r.signs.singleWhere((s) => s.code == 'model_match');
      expect(sign.strength, SignStrength.weak);
      expect(r.harmlessPromo, isFalse);
    });

    test('a match below the margin threshold does not count', () {
      const mixed = 'lucky to see you at lunch tomorrow, your bill is ready';
      final margin = _tiny.predict(mixed).margin('spam')!;
      expect(margin, lessThan(spamModelThreshold));
      expect(phoneCheck(mixed, model: _tiny).verdict, Verdict.looksSafe);
    });

    test('the model alone never decides Dangerous', () {
      expect(phoneCheck('jackpot lucky lucky jackpot', model: _tiny).verdict, Verdict.beCareful);
    });

    test('a ham answer never clears a warning the rules gave', () {
      const phishing = 'GCash: your account is suspended. Verify now at gcash-verify-login.xyz';
      expect(phoneCheck(phishing).verdict, Verdict.dangerous);
      expect(phoneCheck(phishing, model: _allHam).verdict, Verdict.dangerous);
    });

    test('a public scam warning is not flagged by the model', () {
      const warning = 'Babala: lucky jackpot texts are a scam. Huwag maniwala.';
      expect(phoneCheck(warning, model: _tiny).signs.map((s) => s.code), isNot(contains('model_match')));
    });

    test('the pipeline passes its model to the phone check', () async {
      final r = await CheckPipeline(spamModel: _tiny).run(const CheckInput(text, source: CheckSource.message));
      expect(r.verdict, Verdict.beCareful);
      expect(r.reasons, contains('model_match'));
    });

    test('a low AI answer cannot clear the model match (rule 4)', () {
      final r = decideVerdict(
        text: text,
        phone: phoneCheck(text, model: _tiny),
        links: const [],
        aiScan: true,
        ai: const AiAnswer(AiLevel.low),
      );
      expect(r.verdict, Verdict.beCareful);
    });
  });

  group('background SMS check', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('uses the model it is given and notifies on a model-only match', () async {
      const worker = MethodChannel('usisa/sms_worker');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      Map<String, dynamic>? done;
      messenger.setMockMethodCallHandler(worker, (call) async {
        if (call.method == 'takeEvent') return {'id': 'sms-1', 'body': 'lucky jackpot tonight', 'sender': 'X'};
        done = Map<String, dynamic>.from(call.arguments as Map);
        return null;
      });
      await runSmsBackground(channel: worker, loadModel: () async => _tiny);
      messenger.setMockMethodCallHandler(worker, null);

      expect(done!['risk'], 'caution');
      final findings = (done!['result'] as Map)['findings'] as List;
      expect(findings.map((f) => (f as Map)['code']), contains('model_match'));
    });
  });

  group('shipped model (assets/spam_model.json)', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('loads, and separates a gambling text from a bank promo', () async {
      final model = await loadSpamModel();
      expect(model, isNotNull);
      expect(model!.labels, ['ham', 'spam']);
      // Written for this test, not taken from the training data or the Quality bar set.
      expect(
        model.predict('Congrats! Nanalo ka ng P5,000 bonus. Mag-register at mag-deposit ng P100 para ma-claim').label,
        'spam',
      );
      expect(model.predict('Get 20% OFF at Jollibee with your Metrobank Credit Card until Sept 30. T&Cs apply.').label, 'ham');
    });
  });
}
