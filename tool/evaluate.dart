import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:usisa_text_classifier/usisa_text_classifier.dart';

import 'src/jsonl.dart';

const _alphas = [0.01, 0.03, 0.1, 0.3, 1.0, 3.0, 10.0, 30.0];
const _folds = 5;
const _seed = 42;
const _testFraction = 0.2;

/// Reproducible evaluation of TF-IDF Complement Naive Bayes:
///
/// 1. Stratified 80/20 train/test split (seed 42).
/// 2. 5-fold stratified cross-validation on the TRAIN split only to choose
///    the smoothing parameter alpha (the test split is never used for tuning).
/// 3. Retrain on the full train split with the chosen alpha and report
///    held-out test metrics, a majority-class baseline, timing and size.
///
/// Usage: dart run tool/evaluate.dart data/sms_spam.jsonl results [positiveLabel]
Future<void> main(List<String> arguments) async {
  if (arguments.length < 2 || arguments.length > 3) {
    stderr.writeln('Usage: dart run tool/evaluate.dart <data.jsonl> '
        '<results_dir> [positiveLabel]');
    exitCode = 64;
    return;
  }
  final examples = await readJsonlExamples(arguments[0]);
  final outDir = Directory(arguments[1]);
  await outDir.create(recursive: true);
  final positive = arguments.length == 3 ? arguments[2] : 'spam';

  final labelCounts = <String, int>{};
  for (final example in examples) {
    labelCounts.update(example.label, (c) => c + 1, ifAbsent: () => 1);
  }
  if (!labelCounts.containsKey(positive)) {
    throw ArgumentError('Positive label "$positive" not found in data');
  }

  final split =
      stratifiedSplit(examples, testFraction: _testFraction, seed: _seed);
  stdout.writeln('Data: ${examples.length} examples $labelCounts; '
      'train ${split.train.length}, test ${split.test.length}');

  // --- Alpha selection with cross-validation on the train split ---
  final folds = stratifiedKFold(split.train, k: _folds, seed: _seed);
  final sweep = <Map<String, Object>>[];
  double? bestAlpha;
  var bestMacroF1 = -1.0;
  for (final alpha in _alphas) {
    final macro = <double>[];
    final precision = <double>[];
    final recall = <double>[];
    final accuracy = <double>[];
    for (final fold in folds) {
      final model = ComplementNaiveBayes.train(fold.train, alpha: alpha);
      final report = evaluateModel(model, fold.test);
      macro.add(report.macroF1);
      accuracy.add(report.accuracy);
      precision.add(report.metricsFor(positive).precision);
      recall.add(report.metricsFor(positive).recall);
    }
    final row = <String, Object>{
      'alpha': alpha,
      'accuracy': _meanStd(accuracy),
      'macroF1': _meanStd(macro),
      '${positive}Precision': _meanStd(precision),
      '${positive}Recall': _meanStd(recall),
    };
    sweep.add(row);
    final meanMacro = _mean(macro);
    stdout.writeln('alpha=$alpha  CV macro-F1 ${_fmtMs(macro)}  '
        '$positive P ${_fmtMs(precision)}  R ${_fmtMs(recall)}');
    if (meanMacro > bestMacroF1) {
      bestMacroF1 = meanMacro;
      bestAlpha = alpha;
    }
  }
  final alpha = bestAlpha!;
  stdout.writeln('Selected alpha=$alpha');

  // --- Final held-out evaluation ---
  final trainWatch = Stopwatch()..start();
  final model = ComplementNaiveBayes.train(split.train, alpha: alpha);
  trainWatch.stop();

  final predictWatch = Stopwatch()..start();
  final predictions = [for (final e in split.test) model.predict(e.text).label];
  predictWatch.stop();

  final report = ClassificationReport.fromPredictions(
    labels: model.labels,
    actual: [for (final e in split.test) e.label],
    predicted: predictions,
  );

  // Majority-class baseline: always predict the most common training label.
  final trainCounts = <String, int>{};
  for (final e in split.train) {
    trainCounts.update(e.label, (c) => c + 1, ifAbsent: () => 1);
  }
  final majority =
      trainCounts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
  final baseline = ClassificationReport.fromPredictions(
    labels: model.labels,
    actual: [for (final e in split.test) e.label],
    predicted: List.filled(split.test.length, majority),
  );

  final modelJson = jsonEncode(model.toJson());
  final microsPerMessage =
      predictWatch.elapsedMicroseconds / math.max(1, split.test.length);

  final errors = <Map<String, String>>[];
  for (var i = 0; i < split.test.length; i++) {
    if (predictions[i] != split.test[i].label) {
      errors.add({
        'actual': split.test[i].label,
        'predicted': predictions[i] ?? noPredictionLabel,
        'text': split.test[i].text,
      });
    }
  }

  final metrics = <String, Object>{
    'dataset': {
      'file': arguments[0],
      'examples': examples.length,
      'labels': labelCounts,
      'train': split.train.length,
      'test': split.test.length,
      'seed': _seed,
    },
    'alphaSelection': {
      'method': '$_folds-fold stratified CV on train split, maximise macro-F1',
      'sweep': sweep,
      'selectedAlpha': alpha,
    },
    'test': report.toJson(),
    'majorityBaseline': {'predicts': majority, ...baseline.toJson()},
    'performance': {
      'trainMilliseconds': trainWatch.elapsedMilliseconds,
      'predictMicrosecondsPerMessage': microsPerMessage,
      'vocabularySize': model.vocabularySize,
      'modelJsonBytes': utf8.encode(modelJson).length,
    },
    'misclassifiedTestExamples': errors,
  };

  await File('${outDir.path}/metrics.json')
      .writeAsString(const JsonEncoder.withIndent('  ').convert(metrics));
  await File('${outDir.path}/RESULTS.md').writeAsString(_markdown(
    metrics: metrics,
    report: report,
    baseline: baseline,
    majority: majority,
    positive: positive,
    alpha: alpha,
    sweep: sweep,
    errors: errors,
    trainMs: trainWatch.elapsedMilliseconds,
    microsPerMessage: microsPerMessage,
    vocabularySize: model.vocabularySize,
    modelBytes: utf8.encode(modelJson).length,
  ));

  final p = report.metricsFor(positive);
  stdout.writeln('Test accuracy ${_pct(report.accuracy)}, macro-F1 '
      '${report.macroF1.toStringAsFixed(4)}, $positive precision '
      '${_pct(p.precision)}, recall ${_pct(p.recall)}');
  stdout.writeln('Wrote ${outDir.path}/metrics.json and RESULTS.md');
}

double _mean(List<double> values) =>
    values.reduce((a, b) => a + b) / values.length;

double _std(List<double> values) {
  final mean = _mean(values);
  final variance =
      values.map((v) => (v - mean) * (v - mean)).reduce((a, b) => a + b) /
          values.length;
  return math.sqrt(variance);
}

Map<String, double> _meanStd(List<double> values) =>
    {'mean': _mean(values), 'std': _std(values)};

String _fmtMs(List<double> values) =>
    '${_mean(values).toStringAsFixed(4)} ± ${_std(values).toStringAsFixed(4)}';

String _pct(double value) => '${(value * 100).toStringAsFixed(2)}%';

String _markdown({
  required Map<String, Object> metrics,
  required ClassificationReport report,
  required ClassificationReport baseline,
  required String majority,
  required String positive,
  required double alpha,
  required List<Map<String, Object>> sweep,
  required List<Map<String, String>> errors,
  required int trainMs,
  required double microsPerMessage,
  required int vocabularySize,
  required int modelBytes,
}) {
  final dataset = metrics['dataset'] as Map<String, Object>;
  final b = StringBuffer()
    ..writeln('# Evaluation results')
    ..writeln()
    ..writeln(
        'Generated by `dart run tool/evaluate.dart`. Do not edit by hand.')
    ..writeln()
    ..writeln('## Data')
    ..writeln()
    ..writeln('- File: `${dataset['file']}`')
    ..writeln('- Examples: ${dataset['examples']} ${dataset['labels']}')
    ..writeln('- Stratified split (seed ${dataset['seed']}): '
        '${dataset['train']} train / ${dataset['test']} test')
    ..writeln()
    ..writeln('## Hyperparameter selection (alpha)')
    ..writeln()
    ..writeln('$_folds-fold stratified cross-validation on the training split '
        'only. Values are mean ± standard deviation across folds.')
    ..writeln()
    ..writeln('| alpha | CV accuracy | CV macro-F1 | CV $positive precision '
        '| CV $positive recall |')
    ..writeln('|---:|---:|---:|---:|---:|');
  for (final row in sweep) {
    String cell(String key) {
      final v = row[key] as Map<String, double>;
      return '${v['mean']!.toStringAsFixed(4)} ± ${v['std']!.toStringAsFixed(4)}';
    }

    final a = row['alpha'] as double;
    final mark = a == alpha ? ' **(selected)**' : '';
    b.writeln('| $a$mark | ${cell('accuracy')} | ${cell('macroF1')} | '
        '${cell('${positive}Precision')} | ${cell('${positive}Recall')} |');
  }

  b
    ..writeln()
    ..writeln('## Held-out test set (alpha = $alpha)')
    ..writeln()
    ..writeln('| Model | Accuracy | Macro-F1 | $positive precision '
        '| $positive recall | $positive F1 |')
    ..writeln('|---|---:|---:|---:|---:|---:|');
  void modelRow(String name, ClassificationReport r) {
    final m = r.metricsFor(positive);
    b.writeln('| $name | ${_pct(r.accuracy)} | ${r.macroF1.toStringAsFixed(4)} '
        '| ${_pct(m.precision)} | ${_pct(m.recall)} | ${m.f1.toStringAsFixed(4)} |');
  }

  modelRow('TF-IDF Complement Naive Bayes', report);
  modelRow('Majority baseline (always "$majority")', baseline);

  b
    ..writeln()
    ..writeln('### Per-class metrics')
    ..writeln()
    ..writeln('| Class | Precision | Recall | F1 | Support |')
    ..writeln('|---|---:|---:|---:|---:|');
  for (final label in report.labels) {
    final m = report.metricsFor(label);
    b.writeln('| $label | ${_pct(m.precision)} | ${_pct(m.recall)} | '
        '${m.f1.toStringAsFixed(4)} | ${m.support} |');
  }

  final columns = [...report.labels, noPredictionLabel];
  b
    ..writeln()
    ..writeln('### Confusion matrix (rows = actual, columns = predicted)')
    ..writeln()
    ..writeln('| actual \\ predicted | ${columns.join(' | ')} |')
    ..writeln('|---|${columns.map((_) => '---:').join('|')}|');
  for (final row in report.labels) {
    b.writeln('| **$row** | '
        '${columns.map((c) => report.confusion[row]![c] ?? 0).join(' | ')} |');
  }

  b
    ..writeln()
    ..writeln('## Size and speed')
    ..writeln()
    ..writeln('Measured on the machine that ran the script (Dart VM, JIT).')
    ..writeln()
    ..writeln('- Training time: $trainMs ms for ${dataset['train']} messages')
    ..writeln('- Prediction time: ${microsPerMessage.toStringAsFixed(1)} µs '
        'per message (average over the test set)')
    ..writeln('- Vocabulary: $vocabularySize tokens')
    ..writeln('- Model JSON: ${(modelBytes / 1024).toStringAsFixed(0)} KiB')
    ..writeln()
    ..writeln('## Misclassified test messages (${errors.length})')
    ..writeln()
    ..writeln('| Actual | Predicted | Message |')
    ..writeln('|---|---|---|');
  for (final e in errors) {
    final text = e['text']!.replaceAll('|', r'\|').replaceAll('\n', ' ');
    b.writeln('| ${e['actual']} | ${e['predicted']} | $text |');
  }
  return b.toString();
}
