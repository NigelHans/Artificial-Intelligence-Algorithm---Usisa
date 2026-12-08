import 'dart:convert';
import 'dart:io';

import 'package:usisa_text_classifier/usisa_text_classifier.dart';

import 'src/jsonl.dart';

/// Trains a model on every example in a JSONL file and writes model JSON.
///
/// Usage: dart run tool/train_from_jsonl.dart <examples.jsonl> <model.json> [alpha]
Future<void> main(List<String> arguments) async {
  if (arguments.length < 2 || arguments.length > 3) {
    stderr.writeln(
      'Usage: dart run tool/train_from_jsonl.dart <examples.jsonl> '
      '<model.json> [alpha]',
    );
    exitCode = 64;
    return;
  }

  final alpha = arguments.length == 3 ? double.parse(arguments[2]) : 1.0;
  final examples = await readJsonlExamples(arguments[0]);

  final model = ComplementNaiveBayes.train(examples, alpha: alpha);
  final outputFile = File(arguments[1]);
  await outputFile.parent.create(recursive: true);
  await outputFile.writeAsString('${jsonEncode(model.toJson())}\n');
  stdout.writeln(
    'Trained ${model.labels.length} labels from ${examples.length} examples '
    '(alpha=$alpha).',
  );
  stdout.writeln('Model written to ${outputFile.path}');
}
