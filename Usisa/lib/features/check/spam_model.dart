// Pure Dart on purpose: phone_check.dart (and so the background SMS check) runs it without any UI.
//
// TF-IDF Complement Naive Bayes (Rennie et al., 2003), vendored from the Usisa text classifier
// (https://github.com/NigelHans/Artificial-Intelligence-Final-Project---Usisa, lib/src/complement_naive_bayes.dart).
// The trained weights ship as assets/spam_model.json; tool/train_spam_model.dart rebuilds them.
import 'dart:collection';
import 'dart:math' as math;

final RegExp _tokenPattern = RegExp(r'[\p{L}\p{N}]+', unicode: true);

/// One labeled text example used to train [SpamModel].
class SpamExample {
  const SpamExample({required this.text, required this.label});

  final String text;
  final String label;
}

/// The best matching label and its uncalibrated model scores.
///
/// [label] is null when the input contains no tokens seen during training.
/// Scores are useful for comparing classes, but are not calibrated
/// probabilities and should not be treated as a safety guarantee.
class SpamPrediction {
  SpamPrediction({required this.label, required Map<String, double> scores, this.knownWeight = 0})
    : scores = UnmodifiableMapView(scores);

  final String? label;
  final Map<String, double> scores;

  /// Total TF-IDF weight of the words the model knew, used to compare margins across short and long texts.
  final double knownWeight;

  bool get hasKnownTokens => label != null;

  /// How clearly [of] beats every other label, per unit of known word weight: positive when [of] wins, larger
  /// when it wins by more. Null when no known words were found.
  double? margin(String of) {
    if (knownWeight <= 0 || !scores.containsKey(of)) return null;
    final others = [for (final e in scores.entries) if (e.key != of) e.value];
    return (others.reduce((a, b) => a < b ? a : b) - scores[of]!) / knownWeight;
  }
}

/// TF-IDF Complement Naive Bayes for small, sparse text-classification tasks.
///
/// Labels are `spam` (Scams and Gambling ads) and `ham` (Harmless promos and ordinary texts).
/// It has no Flutter dependency and runs offline. Its scores are not calibrated, so phone_check.dart only lets it
/// raise a Verdict to Be careful, never decide Dangerous or Looks safe on its own.
class SpamModel {
  SpamModel._({
    required List<String> labels,
    required Map<String, double> inverseDocumentFrequencies,
    required Map<String, Map<String, double>> complementLogProbabilities,
  }) : labels = List.unmodifiable(labels),
       _inverseDocumentFrequencies = UnmodifiableMapView(
         inverseDocumentFrequencies,
       ),
       _complementLogProbabilities = UnmodifiableMapView({
         for (final entry in complementLogProbabilities.entries)
           entry.key: UnmodifiableMapView(entry.value),
       });

  static const int _formatVersion = 1;

  final List<String> labels;
  final Map<String, double> _inverseDocumentFrequencies;
  final Map<String, Map<String, double>> _complementLogProbabilities;

  /// Number of distinct tokens the model learned during training.
  int get vocabularySize => _inverseDocumentFrequencies.length;

  /// Trains a model from labeled examples.
  ///
  /// [alpha] is the additive smoothing value and must be positive.
  factory SpamModel.train(
    Iterable<SpamExample> examples, {
    double alpha = 1.0,
  }) {
    if (!alpha.isFinite || alpha <= 0) {
      throw ArgumentError.value(alpha, 'alpha', 'Must be positive and finite');
    }

    final documents = examples.toList(growable: false);
    if (documents.isEmpty) {
      throw ArgumentError.value(examples, 'examples', 'Must not be empty');
    }

    final labels = documents.map((example) => example.label.trim()).toSet();
    if (labels.any((label) => label.isEmpty)) {
      throw ArgumentError('Every training example must have a non-empty label');
    }
    if (labels.length < 2) {
      throw ArgumentError('Training requires at least two distinct labels');
    }

    final sortedLabels = labels.toList()..sort();
    final documentTokens = documents
        .map((example) {
          return _termFrequencies(example.text);
        })
        .toList(growable: false);

    final documentFrequency = <String, int>{};
    for (final terms in documentTokens) {
      for (final token in terms.keys) {
        documentFrequency.update(
          token,
          (count) => count + 1,
          ifAbsent: () => 1,
        );
      }
    }
    if (documentFrequency.isEmpty) {
      throw ArgumentError('Training examples must contain at least one word');
    }

    final vocabulary = documentFrequency.keys.toList()..sort();
    final inverseDocumentFrequencies = <String, double>{
      for (final token in vocabulary)
        token:
            math.log((documents.length + 1) / (documentFrequency[token]! + 1)) +
            1,
    };

    final complementCounts = <String, Map<String, double>>{
      for (final label in sortedLabels)
        label: {for (final token in vocabulary) token: 0},
    };

    for (var index = 0; index < documents.length; index++) {
      final exampleLabel = documents[index].label.trim();
      final terms = documentTokens[index];
      for (final label in sortedLabels) {
        if (label == exampleLabel) continue;

        final counts = complementCounts[label]!;
        for (final entry in terms.entries) {
          counts[entry.key] =
              counts[entry.key]! +
              entry.value * inverseDocumentFrequencies[entry.key]!;
        }
      }
    }

    final complementLogProbabilities = <String, Map<String, double>>{};
    for (final label in sortedLabels) {
      final counts = complementCounts[label]!;
      final smoothedTotal =
          counts.values.fold<double>(0, (total, count) => total + count) +
          alpha * vocabulary.length;
      complementLogProbabilities[label] = {
        for (final token in vocabulary)
          token: math.log((counts[token]! + alpha) / smoothedTotal),
      };
    }

    return SpamModel._(
      labels: sortedLabels,
      inverseDocumentFrequencies: inverseDocumentFrequencies,
      complementLogProbabilities: complementLogProbabilities,
    );
  }

  /// Classifies [text]. A null label means no training vocabulary was found.
  SpamPrediction predict(String text) {
    final terms = _termFrequencies(text);
    final knownTerms = <String, double>{
      for (final entry in terms.entries)
        if (_inverseDocumentFrequencies.containsKey(entry.key))
          entry.key: entry.value * _inverseDocumentFrequencies[entry.key]!,
    };

    final scores = <String, double>{};
    for (final label in labels) {
      final probabilities = _complementLogProbabilities[label]!;
      scores[label] = knownTerms.entries.fold<double>(
        0,
        (score, entry) => score + entry.value * probabilities[entry.key]!,
      );
    }

    if (knownTerms.isEmpty) {
      return SpamPrediction(label: null, scores: scores);
    }

    var bestLabel = labels.first;
    for (final label in labels.skip(1)) {
      if (scores[label]! < scores[bestLabel]!) {
        bestLabel = label;
      }
    }
    final weight = knownTerms.values.fold<double>(0, (sum, w) => sum + w);
    return SpamPrediction(label: bestLabel, scores: scores, knownWeight: weight);
  }

  /// Serializes the trained model to JSON-compatible values.
  Map<String, Object> toJson() => {
    'formatVersion': _formatVersion,
    'labels': labels,
    'inverseDocumentFrequencies': _inverseDocumentFrequencies,
    'complementLogProbabilities': _complementLogProbabilities,
  };

  /// Restores a model created by [toJson].
  ///
  /// Throws [FormatException] when the input is malformed or has an
  /// unsupported format version.
  factory SpamModel.fromJson(Map<String, dynamic> json) {
    if (json['formatVersion'] != _formatVersion) {
      throw FormatException(
        'Unsupported model format version: ${json['formatVersion']}',
      );
    }

    final rawLabels = json['labels'];
    if (rawLabels is! List || rawLabels.any((label) => label is! String)) {
      throw const FormatException('Model labels must be a list of strings');
    }
    final labels = rawLabels.cast<String>();
    if (labels.length < 2 ||
        labels.any((label) => label.isEmpty) ||
        labels.toSet().length != labels.length) {
      throw const FormatException('Model labels must be unique and non-empty');
    }

    final inverseDocumentFrequencies = _readNumericMap(
      json['inverseDocumentFrequencies'],
    );
    if (inverseDocumentFrequencies.isEmpty ||
        inverseDocumentFrequencies.values.any((value) => value <= 0)) {
      throw const FormatException('Model vocabulary or IDF values are invalid');
    }

    final rawClassScores = json['complementLogProbabilities'];
    if (rawClassScores is! Map) {
      throw const FormatException('Model class scores must be an object');
    }

    final classScores = <String, Map<String, double>>{};
    for (final label in labels) {
      final rawScores = rawClassScores[label];
      final scores = _readNumericMap(rawScores);
      if (scores.length != inverseDocumentFrequencies.length ||
          !scores.keys.toSet().containsAll(inverseDocumentFrequencies.keys)) {
        throw FormatException('Model scores are incomplete for label "$label"');
      }
      classScores[label] = scores;
    }

    if (rawClassScores.length != labels.length) {
      throw const FormatException('Model has unexpected class scores');
    }

    return SpamModel._(
      labels: labels,
      inverseDocumentFrequencies: inverseDocumentFrequencies,
      complementLogProbabilities: classScores,
    );
  }
}

Map<String, double> _termFrequencies(String text) {
  final frequencies = <String, double>{};
  for (final match in _tokenPattern.allMatches(text.toLowerCase())) {
    final token = match.group(0)!;
    frequencies.update(token, (count) => count + 1, ifAbsent: () => 1);
  }
  return frequencies;
}

Map<String, double> _readNumericMap(Object? value) {
  if (value is! Map) {
    throw const FormatException('Expected an object with numeric values');
  }

  final result = <String, double>{};
  for (final entry in value.entries) {
    if (entry.key is! String || entry.value is! num) {
      throw const FormatException('Model maps must contain numeric values');
    }
    final number = (entry.value as num).toDouble();
    if (!number.isFinite) {
      throw const FormatException('Model values must be finite');
    }
    result[entry.key as String] = number;
  }
  return result;
}
