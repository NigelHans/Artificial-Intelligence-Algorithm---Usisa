import 'dart:convert';
import 'dart:io';

import 'package:usisa_text_classifier/usisa_text_classifier.dart';

/// Reads labeled examples from a JSON Lines file.
///
/// Each non-empty line must be an object with string `text` and `label`.
Future<List<TrainingExample>> readJsonlExamples(String path) async {
  final file = File(path);
  if (!await file.exists()) {
    throw FileSystemException('Training data file does not exist', path);
  }

  final examples = <TrainingExample>[];
  final lines = await file.readAsLines();
  for (var index = 0; index < lines.length; index++) {
    final line = lines[index].trim();
    if (line.isEmpty) continue;

    final Object? decoded;
    try {
      decoded = jsonDecode(line);
    } on FormatException catch (error) {
      throw FormatException(
          'Invalid JSON on line ${index + 1}: ${error.message}');
    }

    if (decoded is! Map ||
        decoded['text'] is! String ||
        decoded['label'] is! String) {
      throw FormatException(
        'Line ${index + 1} must be a JSON object with string "text" and '
        '"label" fields',
      );
    }
    examples.add(
      TrainingExample(
        text: decoded['text'] as String,
        label: decoded['label'] as String,
      ),
    );
  }
  return examples;
}
