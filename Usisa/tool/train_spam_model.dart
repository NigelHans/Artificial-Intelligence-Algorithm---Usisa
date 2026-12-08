// Trains the on-phone spam model (assets/spam_model.json). Pure Dart: `dart run tool/train_spam_model.dart`.
// The training data and what is left out are described in tool/spam_training_data.dart.
//
// Usage: dart run tool/train_spam_model.dart [path/to/messages.jsonl] [alpha]
import 'dart:convert';
import 'dart:io';

import 'package:usisa/features/check/spam_model.dart';

import 'spam_training_data.dart';

const _out = 'assets/spam_model.json';

// Selected by 5-fold cross-validation (macro-F1) in the classifier project.
const _defaultAlpha = 0.3;

void main(List<String> args) {
  final inboxPath = args.isNotEmpty ? args[0] : defaultInboxPath;
  final alpha = args.length > 1 ? double.parse(args[1]) : _defaultAlpha;

  final (inbox, excluded) = inboxExamples(inboxPath);
  final development = [for (final d in developmentExamples()) d.example];
  final examples = [...inbox, ...development];
  final counts = <String, int>{};
  for (final e in examples) {
    counts.update(e.label, (c) => c + 1, ifAbsent: () => 1);
  }

  final model = SpamModel.train(examples, alpha: alpha);
  File(_out).writeAsStringSync('${jsonEncode(model.toJson())}\n');
  stdout
    ..writeln('Inbox: ${inbox.length} messages (left out $excluded sharing a template with the sealed split).')
    ..writeln('Development split: ${development.length} messages.')
    ..writeln('Trained on ${examples.length} messages $counts, alpha $alpha, ${model.vocabularySize} words.')
    ..writeln('Wrote $_out (${File(_out).lengthSync() ~/ 1024} KiB).');
}
