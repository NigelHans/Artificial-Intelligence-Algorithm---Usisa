import 'package:test/test.dart';
import 'package:usisa_text_classifier/usisa_text_classifier.dart';

void main() {
  group('ClassificationReport', () {
    final report = ClassificationReport.fromPredictions(
      labels: ['ham', 'spam'],
      actual: ['ham', 'ham', 'ham', 'spam', 'spam', 'ham'],
      predicted: ['ham', 'ham', 'spam', 'spam', 'ham', null],
    );

    test('computes accuracy and confusion counts', () {
      expect(report.total, 6);
      expect(report.correct, 3);
      expect(report.accuracy, closeTo(0.5, 1e-9));
      expect(report.confusion['ham']!['spam'], 1);
      expect(report.confusion['spam']!['ham'], 1);
      expect(report.noPredictionCount, 1);
    });

    test('computes per-class precision, recall and F1', () {
      final spam = report.metricsFor('spam');
      expect(spam.precision, closeTo(0.5, 1e-9)); // 1 of 2 predicted spam
      expect(spam.recall, closeTo(0.5, 1e-9)); // 1 of 2 actual spam
      expect(spam.f1, closeTo(0.5, 1e-9));
      expect(spam.support, 2);

      final ham = report.metricsFor('ham');
      expect(ham.precision, closeTo(2 / 3, 1e-9));
      expect(ham.recall, closeTo(0.5, 1e-9)); // null counts as a miss
      expect(report.macroF1, closeTo((spam.f1 + ham.f1) / 2, 1e-9));
    });
  });

  group('splits', () {
    final examples = [
      for (var i = 0; i < 90; i++)
        TrainingExample(text: 'normal message $i', label: 'ham'),
      for (var i = 0; i < 10; i++)
        TrainingExample(text: 'prize offer $i', label: 'spam'),
    ];

    test('stratifiedSplit keeps label proportions and is deterministic', () {
      final split = stratifiedSplit(examples, testFraction: 0.2, seed: 7);
      expect(split.test.where((e) => e.label == 'ham').length, 18);
      expect(split.test.where((e) => e.label == 'spam').length, 2);
      expect(split.train.length + split.test.length, examples.length);
      expect(
        split.test.toSet().intersection(split.train.toSet()),
        isEmpty,
      );

      final again = stratifiedSplit(examples, testFraction: 0.2, seed: 7);
      expect(again.test.map((e) => e.text), split.test.map((e) => e.text));
    });

    test('stratifiedKFold test folds partition the data', () {
      final folds = stratifiedKFold(examples, k: 5, seed: 1);
      expect(folds, hasLength(5));
      final allTest = folds.expand((f) => f.test).toList();
      expect(allTest.toSet(), examples.toSet());
      expect(allTest.length, examples.length);
      for (final fold in folds) {
        expect(fold.test.where((e) => e.label == 'spam').length, 2);
        expect(fold.train.length + fold.test.length, examples.length);
      }
    });
  });

  test('evaluateModel scores a trained model', () {
    final train = [
      const TrainingExample(text: 'win a free prize now', label: 'spam'),
      const TrainingExample(text: 'claim your cash reward', label: 'spam'),
      const TrainingExample(text: 'see you at lunch', label: 'ham'),
      const TrainingExample(text: 'call me when home', label: 'ham'),
    ];
    final model = ComplementNaiveBayes.train(train);
    final report = evaluateModel(model, [
      const TrainingExample(text: 'free cash prize', label: 'spam'),
      const TrainingExample(text: 'lunch at home', label: 'ham'),
    ]);
    expect(report.accuracy, 1.0);
  });
}
