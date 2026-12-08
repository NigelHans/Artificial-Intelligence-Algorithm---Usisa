import 'dart:convert';

import 'package:test/test.dart';
import 'package:usisa_text_classifier/usisa_text_classifier.dart';

void main() {
  final examples = [
    const TrainingExample(text: 'claim your prize now', label: 'scam'),
    const TrainingExample(text: 'verify account payment today', label: 'scam'),
    const TrainingExample(text: 'family lunch this weekend', label: 'normal'),
    const TrainingExample(
        text: 'meeting with family tomorrow', label: 'normal'),
    const TrainingExample(text: 'casino bonus jackpot', label: 'gambling'),
    const TrainingExample(text: 'betting bonus spins', label: 'gambling'),
  ];

  test('learns class-specific vocabulary', () {
    final model = ComplementNaiveBayes.train(examples);

    expect(model.predict('claim your prize').label, 'scam');
    expect(model.predict('family lunch').label, 'normal');
    expect(model.predict('casino bonus').label, 'gambling');
  });

  test('returns no label for text with no known words', () {
    final model = ComplementNaiveBayes.train(examples);

    final prediction = model.predict('xyzqv 849201');

    expect(prediction.label, isNull);
    expect(prediction.hasKnownTokens, isFalse);
  });

  test('JSON round-trip preserves predictions', () {
    final model = ComplementNaiveBayes.train(examples);
    final serialized = jsonEncode(model.toJson());
    final restored = ComplementNaiveBayes.fromJson(
      jsonDecode(serialized) as Map<String, dynamic>,
    );

    expect(restored.labels, model.labels);
    expect(restored.predict('verify account').label, 'scam');
  });

  test('rejects invalid training data and malformed models', () {
    expect(
      () => ComplementNaiveBayes.train(const []),
      throwsArgumentError,
    );
    expect(
      () => ComplementNaiveBayes.train([
        const TrainingExample(text: 'only one class', label: 'one'),
      ]),
      throwsArgumentError,
    );
    expect(
      () => ComplementNaiveBayes.fromJson({'formatVersion': 99}),
      throwsFormatException,
    );
  });
}
