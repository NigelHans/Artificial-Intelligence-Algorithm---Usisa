import 'dart:convert';
import 'dart:io';

import 'package:usisa_text_classifier/usisa_text_classifier.dart';

Future<void> main(List<String> arguments) async {
  if (arguments.length != 2) {
    stderr.writeln(
      'Usage: dart run tool/train_from_jsonl.dart <examples.jsonl> <model.json>',
    );
    exitCode = 64;
    return;
  }

  final inputFile = File(arguments[0]);
  if (!await inputFile.exists()) {
    throw FileSystemException('Training data file does not exist', inputFile.path);
  }

  final examples = <TrainingExample>[];
  final lines = await inputFile.readAsLines();
  for (var index = 0; index < lines.length; index++) {
    final line = lines[index].trim();
    if (line.isEmpty) continue;

    final Object? decoded;
    try {
      decoded = jsonDecode(line);
    } on FormatException catch (error) {
      throw FormatException('Invalid JSON on line ${index + 1}: ${error.message}');
    }

    if (decoded is! Map ||
        decoded['text'] is! String ||
        decoded['label'] is! String) {
      throw FormatException(
        'Line ${index + 1} must be a JSON object with string "text" and "label" fields',
      );
    }
    examples.add(
      TrainingExample(
        text: decoded['text'] as String,
        label: decoded['label'] as String,
      ),
    );
  }

  final model = ComplementNaiveBayes.train(examples);
  final outputFile = File(arguments[1]);
  await outputFile.writeAsString('${jsonEncode(model.toJson())}\n');
  stdout.writeln('Trained ${model.labels.length} labels from ${examples.length} examples.');
  stdout.writeln('Model written to ${outputFile.path}');
}
