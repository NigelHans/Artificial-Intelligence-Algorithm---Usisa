import 'dart:collection';
import 'dart:math' as math;

import 'complement_naive_bayes.dart';

/// Label used in confusion matrices when the model returns no prediction
/// (the input contained no vocabulary seen during training).
const String noPredictionLabel = '(none)';

/// Precision, recall, F1 and support for one class.
class ClassMetrics {
  const ClassMetrics({
    required this.precision,
    required this.recall,
    required this.f1,
    required this.support,
  });

  final double precision;
  final double recall;
  final double f1;

  /// Number of test examples whose true label is this class.
  final int support;

  Map<String, Object> toJson() => {
        'precision': precision,
        'recall': recall,
        'f1': f1,
        'support': support,
      };
}

/// Classification metrics computed from true and predicted labels.
class ClassificationReport {
  ClassificationReport._({
    required this.labels,
    required Map<String, Map<String, int>> confusion,
    required this.total,
  }) : confusion = UnmodifiableMapView({
          for (final entry in confusion.entries)
            entry.key: UnmodifiableMapView(entry.value),
        });

  /// Builds a report from parallel lists of true and predicted labels.
  /// A null prediction is recorded as [noPredictionLabel] and counts as wrong.
  factory ClassificationReport.fromPredictions({
    required List<String> labels,
    required List<String> actual,
    required List<String?> predicted,
  }) {
    if (actual.length != predicted.length) {
      throw ArgumentError('actual and predicted must have the same length');
    }
    final columns = [...labels, noPredictionLabel];
    final confusion = <String, Map<String, int>>{
      for (final row in labels) row: {for (final column in columns) column: 0},
    };
    for (var i = 0; i < actual.length; i++) {
      final row = confusion[actual[i]];
      if (row == null) {
        throw ArgumentError('Unknown true label "${actual[i]}"');
      }
      final column = predicted[i] ?? noPredictionLabel;
      row.update(column, (count) => count + 1, ifAbsent: () => 1);
    }
    return ClassificationReport._(
      labels: List.unmodifiable(labels),
      confusion: confusion,
      total: actual.length,
    );
  }

  final List<String> labels;

  /// confusion[actual][predicted] = count. Columns include [noPredictionLabel].
  final Map<String, Map<String, int>> confusion;
  final int total;

  int get correct =>
      labels.fold(0, (sum, label) => sum + (confusion[label]![label] ?? 0));

  double get accuracy => total == 0 ? 0 : correct / total;

  int get noPredictionCount => labels.fold(
      0, (sum, label) => sum + (confusion[label]![noPredictionLabel] ?? 0));

  ClassMetrics metricsFor(String label) {
    final truePositives = confusion[label]![label] ?? 0;
    final support =
        confusion[label]!.values.fold<int>(0, (sum, count) => sum + count);
    final predictedPositives =
        labels.fold<int>(0, (sum, row) => sum + (confusion[row]![label] ?? 0));
    final precision =
        predictedPositives == 0 ? 0.0 : truePositives / predictedPositives;
    final recall = support == 0 ? 0.0 : truePositives / support;
    final f1 = precision + recall == 0
        ? 0.0
        : 2 * precision * recall / (precision + recall);
    return ClassMetrics(
      precision: precision,
      recall: recall,
      f1: f1,
      support: support,
    );
  }

  /// Unweighted mean F1 across classes (treats minority classes equally).
  double get macroF1 =>
      labels.map((label) => metricsFor(label).f1).reduce((a, b) => a + b) /
      labels.length;

  Map<String, Object> toJson() => {
        'total': total,
        'accuracy': accuracy,
        'macroF1': macroF1,
        'noPrediction': noPredictionCount,
        'perClass': {
          for (final label in labels) label: metricsFor(label).toJson(),
        },
        'confusion': confusion,
      };
}

/// Classifies every example with [model] and returns the resulting report.
ClassificationReport evaluateModel(
  ComplementNaiveBayes model,
  List<TrainingExample> examples,
) {
  return ClassificationReport.fromPredictions(
    labels: model.labels,
    actual: [for (final example in examples) example.label.trim()],
    predicted: [
      for (final example in examples) model.predict(example.text).label
    ],
  );
}

/// A train/test pair produced by [stratifiedSplit] or [stratifiedKFold].
class DataSplit {
  const DataSplit(this.train, this.test);

  final List<TrainingExample> train;
  final List<TrainingExample> test;
}

Map<String, List<TrainingExample>> _shuffledByLabel(
  List<TrainingExample> examples,
  int seed,
) {
  final random = math.Random(seed);
  final byLabel = SplayTreeMap<String, List<TrainingExample>>();
  for (final example in examples) {
    byLabel.putIfAbsent(example.label.trim(), () => []).add(example);
  }
  for (final group in byLabel.values) {
    group.shuffle(random);
  }
  return byLabel;
}

/// Splits [examples] so each label keeps the same proportion in both parts.
/// The split is deterministic for a given [seed].
DataSplit stratifiedSplit(
  List<TrainingExample> examples, {
  double testFraction = 0.2,
  int seed = 42,
}) {
  if (testFraction <= 0 || testFraction >= 1) {
    throw ArgumentError.value(
        testFraction, 'testFraction', 'Must be in (0, 1)');
  }
  final train = <TrainingExample>[];
  final test = <TrainingExample>[];
  for (final group in _shuffledByLabel(examples, seed).values) {
    final testCount = (group.length * testFraction).round();
    test.addAll(group.take(testCount));
    train.addAll(group.skip(testCount));
  }
  return DataSplit(train, test);
}

/// Produces [k] stratified folds; each fold's test set is disjoint and
/// together they cover every example exactly once.
List<DataSplit> stratifiedKFold(
  List<TrainingExample> examples, {
  int k = 5,
  int seed = 42,
}) {
  if (k < 2) throw ArgumentError.value(k, 'k', 'Must be at least 2');
  final foldMembers = List.generate(k, (_) => <TrainingExample>[]);
  for (final group in _shuffledByLabel(examples, seed).values) {
    for (var i = 0; i < group.length; i++) {
      foldMembers[i % k].add(group[i]);
    }
  }
  return [
    for (var fold = 0; fold < k; fold++)
      DataSplit(
        [
          for (var other = 0; other < k; other++)
            if (other != fold) ...foldMembers[other],
        ],
        foldMembers[fold],
      ),
  ];
}
