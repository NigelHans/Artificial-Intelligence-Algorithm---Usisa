// Training data for the on-phone spam model, shared by tool/train_spam_model.dart and tool/tune_spam_threshold.dart.
// Pure Dart (no Flutter), so the trainer runs with `dart run`.
//
// Two sources, both labelled spam (Scams and Gambling ads) or ham (Harmless promos and ordinary texts):
// 1. The Philippine SMS inbox from the Usisa text classifier project
//    (https://github.com/NigelHans/Artificial-Intelligence-Final-Project---Usisa, data/messages.jsonl).
// 2. The development split's own fixture, test/fixtures/evaluation/development.json (BSD 3-Clause Yissuh rows and
//    Usisa's synthetic rows). The inbox has almost no personal texts, so without these the model treats ordinary
//    Filipino chat as spam. kaggle_development.json is not used: its CC BY-NC-SA licence would carry over to the model.
// The sealed split is never trained on: inbox messages sharing a template with it are left out too.
import 'dart:convert';
import 'dart:io';

import 'package:usisa/features/check/spam_model.dart';

import 'evaluation_split.dart';

const defaultInboxPath = '../Artificial-Intelligence-Final-Project---Usisa/data/messages.jsonl';
const _fixtures = 'test/fixtures/evaluation';

/// A development-split message usable for training, with its template (for grouped cross-validation).
class DevExample {
  const DevExample(this.example, this.template);
  final SpamExample example;
  final String template;
}

String spamLabelFor(String evaluationLabel) =>
    const {'scam', 'gambling_ad'}.contains(evaluationLabel) ? 'spam' : 'ham';

/// Inbox messages, minus any that share a template with a sealed message. Returns the examples and how many were left out.
(List<SpamExample>, int) inboxExamples(String path) {
  final sealed = <String>{
    for (final name in ['sealed.json', 'kaggle_sealed.json'])
      for (final m in _messages(name)) templateKey(m['text'] as String),
  };
  final examples = <SpamExample>[];
  var excluded = 0;
  for (final line in File(path).readAsLinesSync()) {
    if (line.trim().isEmpty) continue;
    final row = jsonDecode(line) as Map<String, dynamic>;
    final text = row['text'] as String;
    final label = row['label'] as String;
    if (label != 'spam' && label != 'ham') throw FormatException('Unexpected label "$label"');
    if (sealed.contains(templateKey(text))) {
      excluded++;
      continue;
    }
    examples.add(SpamExample(text: text, label: label));
  }
  return (examples, excluded);
}

/// The development fixture's messages (never the sealed split), as training examples.
List<DevExample> developmentExamples() => [
  for (final m in _messages('development.json'))
    if (!isSealedTemplate(m['template'] as String))
      DevExample(
        SpamExample(text: m['text'] as String, label: spamLabelFor(m['label'] as String)),
        m['template'] as String,
      ),
];

List<Map<String, dynamic>> _messages(String name) =>
    ((jsonDecode(File('$_fixtures/$name').readAsStringSync()) as Map<String, dynamic>)['messages'] as List)
        .cast<Map<String, dynamic>>();

/// The same template key the classifier project uses to drop near-duplicates: lower case, links removed,
/// digit runs as 0, punctuation removed.
String templateKey(String text) => text
    .toLowerCase()
    .replaceAll(RegExp(r'(https?://|www\.)\S+'), '')
    .replaceAll(RegExp(r'\b\S+\.[a-z]{2,}\S*'), '')
    .replaceAll(RegExp(r'\d+'), '0')
    .replaceAll(RegExp(r'[^a-z0 ]+'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
