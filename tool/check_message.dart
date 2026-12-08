import 'dart:convert';
import 'dart:io';

import 'package:usisa_text_classifier/usisa_text_classifier.dart';

import '../example/lib/message_checker.dart';

/// Command-line version of the demo app's check, using the same model asset
/// and integration logic.
///
/// Usage: dart run tool/check_message.dart "message text" ["another message" ...]
Future<void> main(List<String> arguments) async {
  if (arguments.isEmpty) {
    stderr.writeln('Usage: dart run tool/check_message.dart "message text"');
    exitCode = 64;
    return;
  }
  final raw = await File('example/assets/model.json').readAsString();
  final model =
      ComplementNaiveBayes.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  final checker = MessageChecker(model);

  for (final message in arguments) {
    final result = checker.check(message);
    stdout.writeln('Message : $message');
    stdout.writeln('Verdict : ${result.verdict.name} '
        '(model: ${result.modelLabel ?? 'no known words'})');
    for (final reason in result.reasons) {
      stdout.writeln('  - $reason');
    }
    stdout.writeln();
  }
}
