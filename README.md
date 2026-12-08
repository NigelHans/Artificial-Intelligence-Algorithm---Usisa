# Usisa: On-Device Spam Message Detection with Complement Naive Bayes

AI Final Project. This repository holds the AI component chosen for the
**Usisa** app, the scripts used to train and evaluate it, and a Flutter demo
app that shows how it is integrated.

**Summary:** Usisa checks a text message and tells the user whether it looks
like spam or a scam. We use a **TF-IDF Complement Naive Bayes** classifier,
written from scratch in pure Dart, so it runs **fully offline on the phone**.
We trained it on **real SMS messages collected from a Philippine phone
inbox** (2022–2026): gambling and phishing spam, plus legitimate bank, telco
and government messages in English and Filipino. On a held-out test set it
reaches **98.29 % accuracy** and **96.4 % spam recall at 99.1 % spam
precision**. One message takes about 23 µs to classify, and the model file is
about 460 KiB.

---

## Contents

1. [Problem](#1-problem)
2. [Algorithm choice](#2-algorithm-choice)
3. [How the algorithm works](#3-how-the-algorithm-works)
4. [Implementation](#4-implementation)
5. [Dataset](#5-dataset)
6. [Training and evaluation method](#6-training-and-evaluation-method)
7. [Results](#7-results)
8. [Integration with the app](#8-integration-with-the-app)
9. [How to run everything](#9-how-to-run-everything)
10. [Limitations and future work](#10-limitations-and-future-work)
11. [Repository structure](#11-repository-structure)
12. [References](#12-references)

---

## 1. Problem

Users in the Philippines get SMS messages that try to trick them: online
gambling "free bonus" offers, fake GCash/bank account warnings with phishing
links, fake parcel and traffic-fine notices, and "task" job scams. These
arrive next to many legitimate promotional texts from banks and telcos that
look similar on the surface. Usisa should warn the user before they act on a
scam message, without flagging the legitimate ones.

Requirements for the AI part:

| Requirement | Why |
|---|---|
| Runs on the device | Private messages should not be uploaded to a server. |
| Works offline | Users may have no data connection or limited data. |
| Small and fast | It has to fit in a mobile app and answer instantly. |
| Explainable | We must be able to explain why a message was flagged. |
| Handles class imbalance | Spam is the smaller class (about 38 % of our training data), and a much smaller share of a real inbox. |
| Handles mixed language | Messages mix English and Filipino (Taglish). |

This is a **supervised text-classification** problem. The input is the
message text and the output is a label: `spam` or `ham` (normal).

## 2. Algorithm choice

We compared common text-classification approaches against the requirements:

| Approach | Accuracy on short text | On-device size / speed | Needs network | Explainable | Notes |
|---|---|---|---|---|---|
| **Complement Naive Bayes + TF-IDF** (chosen) | High | Tiny (KB), µs per message | No | Yes: per-word weights | Designed for imbalanced text classes (Rennie et al., 2003) |
| Multinomial Naive Bayes | High | Tiny | No | Yes | Biased toward the majority class when data is imbalanced |
| Logistic regression / linear SVM | High | Small | No | Partly | Iterative optimisation; similar accuracy on this task |
| Fine-tuned transformer (e.g. BERT) | Highest | Tens to hundreds of MB, needs an ML runtime (TFLite/ONNX) | No | Hard | Too heavy for a student-scale mobile app |
| Cloud LLM API | High | None on device | **Yes** | Partly | Sends private messages to a third party, costs per call, fails offline |

**Why Complement Naive Bayes:**

- **Built for imbalanced text.** Standard Multinomial NB learns each class
  only from that class's own documents, so the minority class (spam) gets
  poorly estimated weights. CNB learns each class from its *complement* (all
  the other classes). Every class's weights then use plenty of data, which
  reduces bias toward the majority class (Rennie et al., 2003).
- **Very small and fast.** A trained model is just one weight per word per
  class. Training takes milliseconds and prediction takes microseconds.
- **No dependencies.** It is simple enough to implement in about 250 lines of
  pure Dart, so the app needs no native ML runtime and no network.
- **Explainable.** Each word adds a known amount to the score, so we can show
  which words made a message look like spam.
- **Strong on this task.** Naive Bayes variants are the standard baseline for
  SMS spam filtering (Almeida et al., 2011), and our results confirm it
  (section 7).

## 3. How the algorithm works

### 3.1 Text to features (tokenisation and TF-IDF)

1. Lowercase the message and split it into tokens: runs of Unicode letters
   and digits (`[\p{L}\p{N}]+`). For example, *"Nanalo ka ng P5,000 bonus!"*
   becomes `nanalo`, `ka`, `ng`, `p5`, `000`, `bonus`. Because tokens are
   language-independent, English and Filipino words are handled the same way.
2. **Term frequency** `tf(t, d)` is how many times token `t` appears in
   message `d`.
3. **Inverse document frequency** down-weights words that appear in many
   messages, such as *the*, *you* and *to*. With `n` training messages and
   `df(t)` the number of messages containing `t`, we use the smoothed form
   (the same as scikit-learn's default):

   ```
   idf(t) = ln( (1 + n) / (1 + df(t)) ) + 1
   ```

4. The feature value of token `t` in message `d` is
   `x_t = tf(t, d) · idf(t)`.

### 3.2 Training (complement estimates)

For each class `c`, sum the TF-IDF weights of every token over all training
messages **not** in class `c`, then apply additive (Laplace/Lidstone)
smoothing `α`:

```
              α + Σ_{d : y_d ≠ c} x_{t,d}
θ̃_{c,t} =  ───────────────────────────────────
           α·|V| + Σ_{t'} Σ_{d : y_d ≠ c} x_{t',d}
```

`|V|` is the vocabulary size. `θ̃_{c,t}` is the probability of word `t` in
documents that are *not* class `c`. The model stores `ln θ̃_{c,t}` for every
class and word.

### 3.3 Prediction

For a new message with features `x_t`, score each class by how well the
message matches that class's **complement**:

```
score(c) = Σ_t x_t · ln θ̃_{c,t}
ŷ = argmin_c score(c)
```

We pick the class with the **lowest** score. A message that fits the
complement of `spam` poorly (that is, fits non-spam poorly) is classified as
spam. Words never seen in training are ignored. If a message contains **no**
known words, the model returns no label, and the app falls back to its rules
(section 8).

This matches the CNB decision rule of Rennie et al. (2003) and scikit-learn's
`ComplementNB(norm=False)` applied to TF-IDF features. We do not use the
paper's optional weight normalisation step.

### 3.4 Hyperparameter

`α` (smoothing) is the only hyperparameter. We chose it by cross-validation
(section 6). The selected value is **α = 0.3**.

## 4. Implementation

Everything is pure Dart with no runtime dependencies, so the same code runs
in Flutter (Android, iOS, web, desktop), on a Dart server, or from the command
line.

| File | Purpose |
|---|---|
| [lib/src/complement_naive_bayes.dart](lib/src/complement_naive_bayes.dart) | The algorithm: tokeniser, TF-IDF, training (`ComplementNaiveBayes.train`), prediction (`predict`), and JSON save/load (`toJson` / `fromJson`) with validation of malformed model files. |
| [lib/src/evaluation.dart](lib/src/evaluation.dart) | Evaluation utilities: stratified train/test split, stratified k-fold, confusion matrix, accuracy, per-class precision, recall and F1, and macro-F1. |
| [tool/convert_messages_csv.dart](tool/convert_messages_csv.dart) | Converts the raw CSV inbox export to JSONL: drops redacted rows, maps categories to `spam`/`ham`, removes near-duplicate templates. |
| [tool/evaluate.dart](tool/evaluate.dart) | Full reproducible experiment: split, alpha search with cross-validation, test evaluation, baseline, timing. Writes [results/](results/). |
| [tool/train_from_jsonl.dart](tool/train_from_jsonl.dart) | Trains the final model on all data and writes `model.json`. |
| [tool/check_message.dart](tool/check_message.dart) | Command-line demo of the app's check. |
| [example/](example/) | Flutter demo app that integrates the model (section 8). |
| [test/](test/) | Unit tests for the algorithm, metrics, splits, and the app's integration logic with the real model. |

Minimal use of the library:

```dart
import 'package:usisa_text_classifier/usisa_text_classifier.dart';

final model = ComplementNaiveBayes.train([
  const TrainingExample(text: 'Claim your FREE 777 bonus now', label: 'spam'),
  const TrainingExample(text: 'Your bill is due on June 5', label: 'ham'),
  // ...
], alpha: 0.3);

final prediction = model.predict('Mag-register at kunin ang bonus');
print(prediction.label);  // 'spam', 'ham', or null if no known words
print(prediction.scores); // raw complement scores per class (lower = more likely)
```

`Prediction.scores` are ranking scores, **not** calibrated probabilities.

## 5. Dataset

**Collected Philippine SMS inbox** ([data/raw/cleaned_dataset.csv](data/raw/cleaned_dataset.csv)):
8,806 real SMS messages received on one phone between September 2022 and
August 2026, from 861 senders. Each message was labelled by hand with one of
five categories:

| Category | Meaning | Rows | Rows with usable text | After removing near-duplicates | Training label |
|---|---|---:|---:|---:|---|
| `spam` | Gambling promos, phishing, fake bank/e-wallet warnings, job/task scams | 830 | 814 | 556 | `spam` |
| `ads` | Legitimate promotions from banks, telcos, shops | 1,174 | 1,009 | 850 | `ham` |
| `gov` | Government advisories (NTC, SSS, Pag-IBIG, DICT, ...) | 146 | 125 | 53 | `ham` |
| `notifs` | Transaction and service notifications | 5,660 | 11 | 9 | `ham` |
| `otp` | One-time passwords | 996 | 0 | 0 | — |
| **total** | | **8,806** | **1,959** | **1,468** | 912 `ham` / 556 `spam` |

Preparation ([tool/convert_messages_csv.dart](tool/convert_messages_csv.dart)):

1. **Privacy redaction.** Before sharing, every message containing personal
   data (OTPs, balances, transfers, messages from contacts) was replaced by
   `<REDACTED>`. These rows, and blank messages, are dropped. This is why
   almost no `notifs` and no `otp` text remains.
2. **Binary labels.** Usisa needs a spam warning, so `spam` stays `spam` and
   the legitimate categories become `ham`. There are too few `gov` and
   `notifs` examples to learn them as separate classes. The original category
   is kept in each JSONL row.
3. **Near-duplicate removal before splitting.** Scam texts are sent many
   times with only the link, amount or phone number changed. We compare
   messages on a normalised template (lower case, links removed, digits
   replaced, punctuation removed) and keep one per template. This removed 491
   rows and stops the same template from appearing in both training and test
   sets, which would inflate the scores. No template had conflicting labels.

The task is harder than it looks: most `ham` messages are **promotions**
("Get P500 cashback", "BUY NOW PAY LATER at 0% interest"), so the model
cannot just learn "promo words = spam". It has to separate legitimate bank
and telco offers from gambling and phishing texts. See
[data/README.md](data/README.md) for the file format and privacy notes.

## 6. Training and evaluation method

All steps are in [tool/evaluate.dart](tool/evaluate.dart) and are
deterministic (seed 42):

1. **Hold out a test set.** We used a stratified 80/20 split: 1,175 training
   and 293 test messages, with the same spam ratio in both. The test set is
   used **once**, at the end.
2. **Tune α with 5-fold stratified cross-validation on the training set
   only.** We tried α ∈ {0.01, 0.03, 0.1, 0.3, 1, 3, 10, 30} and kept the
   value with the best mean **macro-F1**. Macro-F1 weights both classes
   equally, which matters with imbalanced data.
3. **Retrain** on the full training set with the chosen α and evaluate on the
   test set.
4. **Compare with a majority-class baseline** that always predicts `ham`.
   This shows how misleading accuracy alone is on imbalanced data.
5. **Train the shipped model** on all 1,468 messages with α = 0.3 and save it
   as [example/assets/model.json](example/assets/model.json).

We report precision, recall and F1 for the **spam** class because those
matter most for users. **Spam recall** is the share of spam we catch.
**Spam precision** is the share of warnings that are correct, so low
precision means false alarms on legitimate messages.

## 7. Results

The full generated report is in [results/RESULTS.md](results/RESULTS.md),
and the machine-readable numbers are in
[results/metrics.json](results/metrics.json).

### 7.1 Choosing α (5-fold cross-validation on the training set, mean ± std)

| α | CV accuracy | CV macro-F1 | CV spam precision | CV spam recall |
|---:|---:|---:|---:|---:|
| 0.01 | 0.9719 ± 0.0092 | 0.9709 ± 0.0101 | 0.9815 ± 0.0115 | 0.9438 ± 0.0236 |
| 0.03 | 0.9736 ± 0.0106 | 0.9728 ± 0.0115 | 0.9793 ± 0.0133 | 0.9506 ± 0.0242 |
| 0.1 | 0.9745 ± 0.0117 | 0.9737 ± 0.0128 | 0.9793 ± 0.0133 | 0.9528 ± 0.0260 |
| **0.3** | **0.9745 ± 0.0111** | **0.9737 ± 0.0121** | **0.9772 ± 0.0158** | **0.9551 ± 0.0236** |
| 1.0 | 0.9728 ± 0.0110 | 0.9720 ± 0.0117 | 0.9686 ± 0.0174 | 0.9596 ± 0.0242 |
| 3.0 | 0.9668 ± 0.0099 | 0.9657 ± 0.0105 | 0.9578 ± 0.0182 | 0.9551 ± 0.0293 |
| 10.0 | 0.9600 ± 0.0128 | 0.9585 ± 0.0136 | 0.9468 ± 0.0214 | 0.9483 ± 0.0298 |
| 30.0 | 0.9489 ± 0.0081 | 0.9459 ± 0.0093 | 0.9644 ± 0.0161 | 0.8989 ± 0.0256 |

α = 0.1 and α = 0.3 tie to four decimals; 0.3 has the slightly higher
unrounded mean and was selected. Results are stable across α from 0.01 to
1, so the model is not sensitive to this choice. Very large α over-smooths
and recall drops.

### 7.2 Held-out test set (293 messages, α = 0.3)

| Model | Accuracy | Macro-F1 | Spam precision | Spam recall | Spam F1 |
|---|---:|---:|---:|---:|---:|
| **TF-IDF Complement Naive Bayes** | **98.29 %** | **0.9818** | **99.07 %** | **96.40 %** | **0.9772** |
| Majority baseline (always `ham`) | 62.12 % | 0.3832 | 0.00 % | 0.00 % | 0.0000 |

The baseline gets 62 % accuracy while catching **no** spam at all. This is
why we use macro-F1 and spam recall, not accuracy alone.

**Confusion matrix** (rows = actual, columns = predicted):

| actual \ predicted | ham | spam | no prediction |
|---|---:|---:|---:|
| **ham** (182) | 181 | 1 | 0 |
| **spam** (111) | 4 | 107 | 0 |

- **107 of 111 spam messages caught.** The 4 misses are spam written like
  ordinary business text: a car-loan offer, a "money-making" investment
  pitch, a gambling promo whose only giveaway is an obfuscated link, and an
  unsubscribe confirmation from a bank that was labelled `spam` in the source
  data (arguably a labelling mistake).
- **1 false alarm out of 182 legitimate messages.** A subscription
  confirmation ("Reply Yes within 12hrs to continue") that uses wording common
  in spam.

### 7.3 Size and speed

| Metric | Value |
|---|---|
| Training time | 32 ms for 1,175 messages |
| Prediction time | about 23 µs per message |
| Vocabulary | 5,040 tokens (test-split model) |
| Model file | 414 KiB JSON (test-split model), 463 KiB shipped model |

Measured with the Dart VM on a Windows laptop. Phones are slower, but still
far below anything a user would notice.

## 8. Integration with the app

### 8.1 Architecture

```mermaid
flowchart LR
    A[User pastes or receives a message] --> B[MessageChecker]
    subgraph Device["On the phone (offline)"]
        M[(assets/model.json)] -->|loaded once at start-up| C
        B --> C[Complement NB<br/>predict]
        B --> R[Rule checks<br/>links, phone numbers / short codes,<br/>money and prize words]
        C --> V{Combine}
        R --> V
    end
    V --> U[Verdict and reasons shown in the UI]
```

1. **Offline training.** The model is trained on a computer with
   `tool/train_from_jsonl.dart` and exported as `model.json`.
2. **Shipping.** `model.json` is bundled as a Flutter **asset**, declared in
   [example/pubspec.yaml](example/pubspec.yaml).
3. **Loading.** At start-up the app reads the asset with `rootBundle` and
   rebuilds the model with `ComplementNaiveBayes.fromJson`. This is done once.
4. **Checking.** [`MessageChecker`](example/lib/message_checker.dart) runs the
   model and the rule checks, and combines them into a verdict.
5. **Display.** The UI ([example/lib/main.dart](example/lib/main.dart)) shows
   the verdict with a colour and an icon, and lists the reasons.

No message ever leaves the device.

### 8.2 Combining the AI with rules

The model is one signal. Simple deterministic rules are the other. Our design
rule: **the model may raise a warning, but it may never clear a warning raised
by a rule.**

| Model says | A rule fired? | Verdict shown |
|---|---|---|
| spam | yes or no | 🔴 **Likely spam** |
| ham | yes | 🟠 **Be careful** |
| ham | no | 🟢 **Looks normal** |
| no known words | yes | 🟠 **Be careful** |
| no known words | no | ⚪ **Not sure** |

Rules currently check for links (including the domain endings common in local
scam texts, such as `.xyz`, `.online`, `.top`, `.tv`), phone numbers or
5-digit short codes, and money or prize words (peso amounts such as
`P5,000`, and words such as *bonus*, *claim*, *panalo*, *premyo*). Each verdict comes with plain-language reasons, for
example *"The AI model classified this text as spam"* and *"Contains a link.
Do not open links from unknown senders."*

### 8.3 Key integration code

```dart
// Load the bundled model once (example/lib/main.dart)
Future<MessageChecker> loadChecker() async {
  final raw = await rootBundle.loadString('assets/model.json');
  final model = ComplementNaiveBayes.fromJson(
    jsonDecode(raw) as Map<String, dynamic>,
  );
  return MessageChecker(model);
}

// Check a message (example/lib/message_checker.dart)
final result = checker.check(messageText);
// result.verdict  -> likelySpam | caution | looksNormal | unknown
// result.reasons  -> list of explanations for the UI
```

### 8.4 Adding the classifier to the main Usisa app

In the main app's `pubspec.yaml`:

```yaml
dependencies:
  usisa_text_classifier:
    git:
      url: https://github.com/NigelHans/Artificial-Intelligence-Final-Project---Usisa.git

flutter:
  assets:
    - assets/model.json   # copy from example/assets/model.json
```

Then copy [example/lib/message_checker.dart](example/lib/message_checker.dart)
(or adapt its rules) and call `checker.check(text)` wherever the app handles a
message.

## 9. How to run everything

Requirements: the **Dart SDK ≥ 3.3** for the library, tools and tests, and
the **Flutter SDK** for the demo app.

```shell
# Install dependencies, run static analysis and the test suite
dart pub get
dart analyze
dart test

# Re-create the dataset JSONL from the raw CSV
dart run tool/convert_messages_csv.dart data/raw/cleaned_dataset.csv data/messages.jsonl

# Re-run the full experiment (writes results/metrics.json and results/RESULTS.md)
dart run tool/evaluate.dart data/messages.jsonl results

# Train the shipped model on all data with the selected alpha
dart run tool/train_from_jsonl.dart data/messages.jsonl example/assets/model.json 0.3

# Try the checker from the command line
dart run tool/check_message.dart "Congrats! Nanalo ka ng P5,000 bonus. Mag-register at mag-deposit ng P100 para ma-claim: luckyspin77.xyz" "Get 20% OFF at Jollibee with your Metrobank Credit Card until Sept 30. T&Cs apply."
```

Run the Flutter demo app:

```shell
cd example
flutter pub get
flutter test                                  # widget tests: real model loaded in the UI
flutter run -d chrome                         # or a connected Android device / Windows
```

Example command-line output:

```
Message : Congrats! Nanalo ka ng P5,000 bonus. Mag-register at mag-deposit ng P100 para ma-claim: luckyspin77.xyz
Verdict : likelySpam (model: spam)
  - The AI model classified this text as spam.
  - Contains a link. Do not open links from unknown senders.
  - Mentions money, a prize or a reward.

Message : Get 20% OFF at Jollibee with your Metrobank Credit Card until Sept 30. T&Cs apply.
Verdict : looksNormal (model: ham)
  - The AI model classified this text as normal.
```

## 10. Limitations and future work

- **One inbox, small dataset.** All messages come from one phone, so the
  senders and promo styles reflect that user's banks and telcos. After
  removing duplicates there are 1,468 messages, and the test set has only 293,
  so each test error moves the scores by about 0.3–0.9 points. More inboxes
  from more users would make the model and the evaluation more reliable.
- **No personal conversations.** Personal messages and transaction
  notifications were redacted for privacy, so the model has almost never seen
  normal chat between people. The rules and the "Be careful" verdict cover
  this gap, but labelled (and anonymised) personal messages would help.
- **More classes.** Spam is one class today. With more data the tools can
  learn finer labels (for example `gambling`, `phishing`, `loan`), because
  they accept any JSONL file with any set of labels.
- **Bag of words.** The model ignores word order, so it can miss negation,
  sarcasm and context. Obfuscated spelling (e.g. `fr33 pr1ze`) creates words
  it has never seen.
- **Spam that reads like business text.** The missed spam (loan offers,
  investment pitches) uses ordinary business wording. Sender information,
  which this model does not use, could help here.
- **Scores are not probabilities.** For a confidence percentage, calibrate
  the scores (e.g. Platt scaling) on a validation set.
- **Possible improvements:** character n-grams to resist obfuscation, word
  bigrams, the weight normalisation step from Rennie et al., and
  probability calibration. We would only move to a small on-device
  transformer if the gain justifies the size.

## 11. Repository structure

```
.
├── lib/                      # The classifier library (pure Dart)
│   ├── usisa_text_classifier.dart
│   └── src/
│       ├── complement_naive_bayes.dart
│       └── evaluation.dart
├── tool/                     # Scripts: convert data, evaluate, train, CLI demo
├── data/                     # Collected SMS inbox (raw CSV + prepared JSONL)
├── results/                  # Generated evaluation report and metrics
├── example/                  # Flutter demo app integrating the model
│   ├── assets/model.json     # Trained model shipped with the app
│   └── lib/
│       ├── main.dart         # UI
│       └── message_checker.dart  # Integration layer (model + rules)
├── test/                     # Unit tests
└── docs/VIDEO_SCRIPT.md      # Outline for the video presentation
```

## 12. References

1. Rennie, J. D. M., Shih, L., Teevan, J., & Karger, D. R. (2003). Tackling
   the poor assumptions of naive Bayes text classifiers. *Proceedings of the
   20th International Conference on Machine Learning (ICML-2003)*, 616–623.
2. Almeida, T. A., Gómez Hidalgo, J. M., & Yamakami, A. (2011). Contributions
   to the study of SMS spam filtering: New collection and results.
   *Proceedings of the 11th ACM Symposium on Document Engineering (DocEng
   '11)*, 259–262. <https://doi.org/10.1145/2034691.2034742>
3. Manning, C. D., Raghavan, P., & Schütze, H. (2008). *Introduction to
   Information Retrieval*. Cambridge University Press. Ch. 6 (tf-idf
   weighting) and Ch. 13 (Naive Bayes text classification).
4. Salton, G., & Buckley, C. (1988). Term-weighting approaches in automatic
   text retrieval. *Information Processing & Management, 24*(5), 513–523.
5. Pedregosa, F., et al. (2011). Scikit-learn: Machine learning in Python.
   *Journal of Machine Learning Research, 12*, 2825–2830. (Reference for the
   smoothed IDF formula and `ComplementNB`.)
6. Flutter documentation: [Adding assets](https://docs.flutter.dev/ui/assets/assets-and-images).
