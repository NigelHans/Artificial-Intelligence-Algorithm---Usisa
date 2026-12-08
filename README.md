# Usisa Text Classifier

A standalone, pure-Dart TF-IDF Complement Naive Bayes text-classification
package. It has no Flutter dependency, uses no network services, and can be
embedded in Flutter, server-side Dart, or other Dart applications.

This package classifies text from labels supplied by the integrator. It does
not include Usisa's app-specific safety rules, assess links, or guarantee that
a message is safe.

## Requirements

- Dart SDK 3.3 or later

## Install from a local checkout

Add the package to the consuming app's `pubspec.yaml`:

```yaml
dependencies:
  usisa_text_classifier:
    path: ../usisa_text_classifier
```

For a Git-hosted copy, replace the path dependency with a `git` dependency:

```yaml
dependencies:
  usisa_text_classifier:
    git:
      url: https://github.com/OWNER/usisa_text_classifier.git
```

## Train and use a model

Train on representative, reviewed examples for every class your app needs.
The sample below is illustrative only; it is not a production training set.

```dart
import 'dart:convert';

import 'package:usisa_text_classifier/usisa_text_classifier.dart';

final model = ComplementNaiveBayes.train([
  const TrainingExample(text: 'Example scam text', label: 'scam'),
  const TrainingExample(text: 'Example ordinary text', label: 'normal'),
  const TrainingExample(text: 'Example gambling promotion', label: 'gambling'),
]);

final modelJson = jsonEncode(model.toJson());
final restored = ComplementNaiveBayes.fromJson(
  jsonDecode(modelJson) as Map<String, dynamic>,
);
final prediction = restored.predict('Message text to check');

if (prediction.label == null) {
  // The text has no words the model saw during training; defer to other checks.
} else {
  print('Predicted category: ${prediction.label}');
}
```

Persist `modelJson` as an app asset or fetch it through your own trusted
distribution process. Load it with `jsonDecode`, then pass the resulting
`Map<String, dynamic>` to `fromJson`. The model contains learned vocabulary
weights, not the original training messages.

### Train a model artifact from JSON Lines

For larger datasets, keep training outside the app and export a model artifact.
Each non-empty line in the input file must be a JSON object with string `text`
and `label` fields:

```json
{"text":"Example scam text","label":"scam"}
{"text":"Example ordinary text","label":"normal"}
{"text":"Example gambling promotion","label":"gambling"}
```

Run the included trainer:

```shell
dart run tool/train_from_jsonl.dart training_examples.jsonl model.json
```

The training file stays local; the generated `model.json` contains the model
weights and vocabulary, not the source messages. Review and protect both files
according to your dataset's privacy requirements.

## Integrating with a safety pipeline

Keep deterministic high-risk rules and link checks in the host application.
Use the model as one additional text signal, not as the only source of a
safe/unsafe verdict. For example:

```dart
final prediction = model.predict(message);
final existingRuleResult = runExistingSafetyChecks(message);

final category = prediction.label;
final verdict = combineWithExistingRules(
  existingRuleResult,
  category,
);
```

`combineWithExistingRules` is intentionally app-specific: this package does
not prescribe a risk threshold or allow a model result to clear a rule-based
warning. `Prediction.scores` are ranking scores, not calibrated probabilities.

## Algorithm

1. Lowercase text and split it into Unicode letter/number tokens.
2. Build TF-IDF feature weights using the training corpus.
3. For each label, estimate smoothed token probabilities from the other
   labels' documents (the Complement Naive Bayes approach).
4. Score an input against each label's complement distribution and select the
   label with the lowest complement log-score.

Complement Naive Bayes is a lightweight baseline for sparse text, including
imbalanced classes. It can still miss context, negation, new slang, and
obfuscated wording. Measure per-class recall and false positives on a
template-separated held-out set before using it in a safety-sensitive flow.

## Develop and test

```shell
dart pub get
dart analyze
dart test
```
