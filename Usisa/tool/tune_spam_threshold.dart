// Picks the spam model's margin threshold (spamModelThreshold in phone_check.dart) on the DEVELOPMENT split only.
// The sealed split is never read here; it is measured once, afterwards, by tool/evaluate.dart.
//
//   flutter test --no-pub tool/tune_spam_threshold.dart
//
// The shipped model trains on development.json too (tool/spam_training_data.dart), so its margins on those messages
// would be optimistic. Instead every development message gets its margin from a model that never saw its template:
// 5-fold cross-validation grouped by template over development.json, and the full model for kaggle_development.json
// (never trained on). The sweep then shows the Quality bar numbers each threshold gives, where the model only lifts
// Looks safe (or Couldn't check) to Be careful.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:usisa/features/check/check.dart';

import 'evaluation.dart';
import 'spam_training_data.dart';

const _folds = 5;
const _alpha = 0.3;
const _thresholds = [0.0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.8, 1.0, 1.25, 1.5, 2.0];

int _fold(String template) {
  var hash = 0x811c9dc5;
  for (final byte in utf8.encode('cv:$template')) {
    hash = ((hash ^ byte) * 0x01000193) & 0xffffffff;
  }
  return hash % _folds;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('spam model threshold sweep (development split only, grouped cross-validation)', () async {
    final (inbox, _) = inboxExamples(defaultInboxPath);
    final development = developmentExamples();
    final foldModels = [
      for (var k = 0; k < _folds; k++)
        SpamModel.train([
          ...inbox,
          for (final d in development)
            if (_fold(d.template) != k) d.example,
        ], alpha: _alpha),
    ];
    final fullModel = SpamModel.train([...inbox, for (final d in development) d.example], alpha: _alpha);

    final rows = <(LabelledMessage, Verdict, double)>[];
    for (final m in loadSplit(sealed: false)) {
      final model = m.id.startsWith('kaggle') ? fullModel : foldModels[_fold(m.template)];
      final base = (await const CheckPipeline().run(CheckInput(m.text, source: CheckSource.message))).verdict;
      rows.add((m, base, model.predict(m.text).margin('spam') ?? double.negativeInfinity));
    }

    String pct(double v) => '${(100 * v).toStringAsFixed(1)}%';
    String spread(String label) {
      final ms = [
        for (final r in rows)
          if (r.$1.label == label && r.$3.isFinite) r.$3,
      ]..sort();
      String q(double p) => ms[(p * (ms.length - 1)).round()].toStringAsFixed(2);
      return '$label (${ms.length}): p10 ${q(.1)}  p50 ${q(.5)}  p90 ${q(.9)}  max ${q(1)}';
    }

    final out = <String>[
      '# Spam model margin on the development split (out-of-fold)',
      for (final l in labels) spread(l),
      '',
      '| threshold | false alarms | scams caught | gambling Be careful+ |',
      '|---:|---:|---:|---:|',
    ];
    for (final t in [double.infinity, ..._thresholds]) {
      final report = Report([
        for (final (m, base, margin) in rows)
          (m, (base == Verdict.looksSafe || base == Verdict.couldntCheck) && margin >= t ? Verdict.beCareful : base),
      ]);
      out.add(
        '| ${t.isInfinite ? 'model off' : t} | ${pct(report.falseAlarmRate)} | ${pct(report.scamsCaught)} | '
        '${pct(report.gamblingCareful)} |',
      );
    }
    // The harmless messages the rules pass but the model is most sure are spam: what it still gets wrong.
    final worst = [
      for (final r in rows)
        if ({normal, harmlessPromo}.contains(r.$1.label) && r.$2 != Verdict.beCareful && r.$2 != Verdict.dangerous) r,
    ]..sort((a, b) => b.$3.compareTo(a.$3));
    out
      ..add('')
      ..add('Harmless messages with the highest out-of-fold spam margin:');
    for (final (m, _, margin) in worst.take(10)) {
      final text = m.text.replaceAll(RegExp(r'\s+'), ' ');
      out.add('${margin.toStringAsFixed(2)} [${m.label}/${m.reason}] ${text.length > 100 ? text.substring(0, 100) : text}');
    }
    // ignore: avoid_print
    print(out.join('\n'));
  }, timeout: const Timeout(Duration(minutes: 10)));
}
