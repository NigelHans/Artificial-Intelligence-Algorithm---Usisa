// Pure Dart (no Flutter imports) so it can be unit-tested with `dart test`
// from the repository root: see test/message_checker_test.dart.
import 'package:usisa_text_classifier/usisa_text_classifier.dart';

/// Final verdict shown to the user.
enum Verdict {
  /// The model predicts spam/scam.
  likelySpam,

  /// The model predicts normal, but a rule found a risky pattern.
  caution,

  /// The model predicts normal and no rule fired.
  looksNormal,

  /// The model saw no known words; only rules could be applied.
  unknown,
}

/// Result of checking one message.
class CheckResult {
  const CheckResult({
    required this.verdict,
    required this.modelLabel,
    required this.reasons,
  });

  final Verdict verdict;

  /// Raw model output (`spam`, `ham`) or null when no known words were found.
  final String? modelLabel;

  /// Human-readable explanations: model signal and every rule that fired.
  final List<String> reasons;
}

final RegExp _urlPattern = RegExp(
  r'(https?://|www\.)\S+|\b[a-z0-9-]+\.(com|net|org|co|info|biz|xyz|ly|me|'
  r'ph|online|site|top|tv|uk|de|eu|icu|bid|vin|live|world|life|cc|io|so|'
  r'club|vip|fun|loan|tw|mx|cfd)\b',
  caseSensitive: false,
);
final RegExp _phoneOrShortCode = RegExp(r'(\+?\d[\d\s-]{7,}\d)|\b\d{5}\b');
final RegExp _moneyOrPrize = RegExp(
  r'([£$€₱]\s?\d+)|\bP\s?\d[\d,]*\b|'
  r'\b(prize|winner|won|cash|reward|claim|bonus|panalo|nanalo|premyo)\b',
  caseSensitive: false,
);

/// The Usisa integration layer: combines the on-device Complement Naive Bayes
/// prediction with deterministic rules.
///
/// Design rule: the model can raise a warning, but it can never clear a
/// warning raised by a rule. A rule hit on a message the model calls normal
/// gives [Verdict.caution], not [Verdict.looksNormal].
class MessageChecker {
  MessageChecker(this.model, {this.spamLabel = 'spam'}) {
    if (!model.labels.contains(spamLabel)) {
      throw ArgumentError('Model has no "$spamLabel" label: ${model.labels}');
    }
  }

  final ComplementNaiveBayes model;
  final String spamLabel;

  CheckResult check(String message) {
    final reasons = <String>[];
    final prediction = model.predict(message);

    if (_urlPattern.hasMatch(message)) {
      reasons.add('Contains a link. Do not open links from unknown senders.');
    }
    if (_phoneOrShortCode.hasMatch(message)) {
      reasons.add('Asks you to call or text a number or short code.');
    }
    if (_moneyOrPrize.hasMatch(message)) {
      reasons.add('Mentions money, a prize or a reward.');
    }
    final ruleHit = reasons.isNotEmpty;

    final label = prediction.label;
    final Verdict verdict;
    if (label == null) {
      reasons.insert(0, 'The model did not recognise any words in this text.');
      verdict = ruleHit ? Verdict.caution : Verdict.unknown;
    } else if (label == spamLabel) {
      reasons.insert(0, 'The AI model classified this text as spam.');
      verdict = Verdict.likelySpam;
    } else {
      reasons.insert(0, 'The AI model classified this text as normal.');
      verdict = ruleHit ? Verdict.caution : Verdict.looksNormal;
    }

    return CheckResult(verdict: verdict, modelLabel: label, reasons: reasons);
  }
}
