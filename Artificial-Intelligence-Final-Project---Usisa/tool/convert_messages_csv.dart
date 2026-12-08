import 'dart:convert';
import 'dart:io';

/// Converts the collected SMS inbox export (`data/raw/cleaned_dataset.csv`)
/// into JSON Lines for training and evaluation.
///
/// CSV columns: date_received, date_read, sender, category, text,
/// has_redaction. Categories are `ads`, `notifs`, `otp`, `gov` and `spam`.
///
/// Steps:
/// 1. Drop rows with `has_redaction == True` and rows whose text is empty or
///    a placeholder (`<REDACTED>`, `<BLANK>`). This removes every OTP and
///    almost every personal notification, because those were redacted for
///    privacy before the data was shared.
/// 2. Map categories to the binary label Usisa needs: `spam` stays `spam`;
///    `ads`, `notifs` and `gov` become `ham` (legitimate messages). The
///    original category is kept in the `category` field for analysis.
/// 3. Remove near-duplicates. Scam and gambling texts are often sent many
///    times with only the link, amount or phone number changed. Messages are
///    compared on a normalised template key (lower case, links removed,
///    digit runs replaced by `0`, punctuation removed), and only the first
///    message of each template is kept. This stops the same template from
///    appearing in both the training and the test split.
///
/// Usage: dart run tool/convert_messages_csv.dart data/raw/cleaned_dataset.csv data/messages.jsonl
Future<void> main(List<String> arguments) async {
  if (arguments.length != 2) {
    stderr.writeln('Usage: dart run tool/convert_messages_csv.dart '
        '<cleaned_dataset.csv> <out.jsonl>');
    exitCode = 64;
    return;
  }

  final content = await File(arguments[0]).readAsString(encoding: utf8);
  final rows =
      parseCsv(content.startsWith('﻿') ? content.substring(1) : content);
  if (rows.isEmpty) throw const FormatException('CSV file is empty');

  final header = rows.first;
  int column(String name) {
    final index = header.indexOf(name);
    if (index < 0) throw FormatException('Missing CSV column "$name"');
    return index;
  }

  final categoryCol = column('category');
  final textCol = column('text');
  final redactedCol = column('has_redaction');

  const hamCategories = {'ads', 'notifs', 'gov', 'otp'};
  final seenTemplates = <String, String>{};
  final output = StringBuffer();
  final labelCounts = <String, int>{};
  final categoryCounts = <String, int>{};
  var redactedOrEmpty = 0;
  var duplicates = 0;
  var labelConflicts = 0;

  for (var i = 1; i < rows.length; i++) {
    final row = rows[i];
    if (row.length == 1 && row.first.trim().isEmpty) continue;
    if (row.length != header.length) {
      throw FormatException(
          'Row ${i + 1} has ${row.length} fields, expected ${header.length}');
    }
    final category = row[categoryCol].trim().toLowerCase();
    final text = row[textCol].trim();
    final redacted = row[redactedCol].trim().toLowerCase() == 'true';

    if (redacted || text.isEmpty || text == '<REDACTED>' || text == '<BLANK>') {
      redactedOrEmpty++;
      continue;
    }

    final String label;
    if (category == 'spam') {
      label = 'spam';
    } else if (hamCategories.contains(category)) {
      label = 'ham';
    } else {
      throw FormatException('Unexpected category "$category" on row ${i + 1}');
    }

    final key = templateKey(text);
    final previous = seenTemplates[key];
    if (previous != null) {
      duplicates++;
      if (previous != label) labelConflicts++;
      continue;
    }
    seenTemplates[key] = label;

    labelCounts.update(label, (c) => c + 1, ifAbsent: () => 1);
    categoryCounts.update(category, (c) => c + 1, ifAbsent: () => 1);
    output.writeln(
        jsonEncode({'text': text, 'label': label, 'category': category}));
  }

  final outFile = File(arguments[1]);
  await outFile.parent.create(recursive: true);
  await outFile.writeAsString(output.toString(), encoding: utf8);
  stdout
    ..writeln('Read ${rows.length - 1} rows.')
    ..writeln('Dropped $redactedOrEmpty redacted or empty rows and '
        '$duplicates near-duplicates ($labelConflicts with a different label).')
    ..writeln('Wrote ${seenTemplates.length} messages to ${outFile.path}.')
    ..writeln('Per label: $labelCounts')
    ..writeln('Per original category: $categoryCounts');
}

final RegExp _url = RegExp(r'(https?://|www\.)\S+', caseSensitive: false);
final RegExp _domain = RegExp(r'\b\S+\.[a-z]{2,}\S*', caseSensitive: false);
final RegExp _digits = RegExp(r'\d+');
final RegExp _nonWord = RegExp(r'[^a-z0 ]+');
final RegExp _spaces = RegExp(r'\s+');

/// Normalised form used to detect messages that share one template.
String templateKey(String text) => text
    .toLowerCase()
    .replaceAll(_url, '')
    .replaceAll(_domain, '')
    .replaceAll(_digits, '0')
    .replaceAll(_nonWord, ' ')
    .replaceAll(_spaces, ' ')
    .trim();

/// Minimal RFC 4180 CSV parser: quoted fields may contain commas, newlines
/// and doubled quotes (`""`).
List<List<String>> parseCsv(String input) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var inQuotes = false;

  for (var i = 0; i < input.length; i++) {
    final char = input[i];
    if (inQuotes) {
      if (char == '"') {
        if (i + 1 < input.length && input[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        field.write(char);
      }
    } else if (char == '"') {
      inQuotes = true;
    } else if (char == ',') {
      row.add(field.toString());
      field.clear();
    } else if (char == '\n' || char == '\r') {
      if (char == '\r' && i + 1 < input.length && input[i + 1] == '\n') i++;
      row.add(field.toString());
      field.clear();
      rows.add(row);
      row = <String>[];
    } else {
      field.write(char);
    }
  }
  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    rows.add(row);
  }
  return rows;
}
