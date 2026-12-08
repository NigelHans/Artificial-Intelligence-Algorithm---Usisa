# Video presentation script (about 8–10 minutes)

A suggested structure for the presentation. The **Show** lines say what to
have on screen, and the **Say** lines are talking points, not a script to
read word for word. Split the parts between team members as you like.

---

## 1. Introduction (≈ 45 s)

**Show:** Title slide: "Usisa: On-Device Spam Detection with Complement Naive Bayes", plus team names.

**Say:**
- Who we are, and what Usisa does: it helps users spot spam and scam messages.
- The problem: gambling "free bonus" texts, fake GCash/bank warnings and phishing links reach Filipino phones every day, mixed in with real bank and telco promos.
- Our goal: give a warning **on the phone, offline, instantly**, without
  sending private messages anywhere.

## 2. Requirements → algorithm choice (≈ 1.5 min)

**Show:** README section 2, the comparison table.

**Say:**
- Requirements: on-device, offline, small, fast, explainable, handles English and Filipino, and copes with spam being the smaller class.
- Alternatives we considered:
  - A **transformer** is the most accurate but takes tens to hundreds of MB and needs an ML runtime.
  - A **cloud LLM** sends private messages away and fails offline.
  - **Logistic regression and SVM** are good, but give no clear advantage here.
- Why **Complement Naive Bayes**: it was designed for imbalanced text
  (Rennie et al., 2003). The model is tiny, it runs in microseconds, and we
  can see exactly which words drive a decision.

## 3. How the algorithm works (≈ 2 min)

**Show:** README section 3 with the formulas. Optionally walk through one example message.

**Say:**
1. **Tokenise:** lowercase the text and split it into words and numbers.
   *"Nanalo ka ng P5,000 bonus!"* becomes `nanalo`, `ka`, `ng`, `p5`, `000`, `bonus`.
2. **TF-IDF:** count each word, then down-weight words that appear in
   almost every message ("you", "the").
3. **Training, the "complement" idea:** for each class, learn word
   probabilities from all the **other** classes. Spam's weights come from
   the 912 ham messages instead of only the 556 spam messages, which gives
   better estimates and less majority-class bias.
4. **Prediction:** score the message against each class's complement and
   pick the class whose complement fits **worst**.
5. **α smoothing** is the only hyperparameter, so unseen word counts never become zero.

**Show (optional):** [lib/src/complement_naive_bayes.dart](../lib/src/complement_naive_bayes.dart), the `train` and `predict` methods. Point out that it's about 250 lines of pure Dart.

## 4. Data and experiment (≈ 1.5 min)

**Show:** README sections 5 and 6, then run in a terminal:

```shell
dart run tool/evaluate.dart data/messages.jsonl results
```

**Say:**
- The data is our own: 8,806 real SMS from one Philippine inbox (2022–2026), hand-labelled as spam, ads, gov, notifs or OTP.
- Private messages were redacted, so we keep the 1,959 with text, map spam vs everything else, and remove near-duplicate scam templates: 1,468 messages (556 spam).
- Point out why it is hard: most normal messages are bank and telco promos, so "promo words" alone don't mean spam.
- We removed duplicates first so the test set is honest (no template in both train and test).
- Method:
  - a stratified 80/20 split;
  - α chosen with 5-fold cross-validation on the **training** set only;
  - the test set is used once, at the end.
- We use macro-F1 and spam precision/recall, not just accuracy.

## 5. Results (≈ 1.5 min)

**Show:** README section 7 (tables and confusion matrix).

**Say:**
- **98.29 % accuracy, 96.4 % of spam caught, 99.1 % of warnings correct.**
- The baseline that always says "ham" scores 62 % accuracy but catches **zero** spam. That's why accuracy alone is misleading.
- Confusion matrix: 107 of 111 spam caught; 1 false alarm out of 182 normal messages.
- Error analysis:
  - Missed spam reads like business text: a car-loan offer, an investment pitch, one likely mislabelled bank message.
  - The one false alarm is a subscription confirmation with spam-like wording.
- Speed: about 23 µs per message. Size: about 460 KB.

## 6. Integration with the app (≈ 2 min)

**Show:** The README section 8 architecture diagram, then the demo app running (`cd example && flutter run`), or the command-line demo:

```shell
dart run tool/check_message.dart "Congrats! Nanalo ka ng P5,000 bonus. Mag-register at mag-deposit ng P100 para ma-claim: luckyspin77.xyz" "GCash Advisory: Your account will be deactivated today. Verify here: gcash-verify.online" "Get 20% OFF at Jollibee with your Metrobank Credit Card until Sept 30. T&Cs apply."
```

**Say:**
- Pipeline: train offline, export `model.json`, bundle it as a Flutter asset, load it once at start-up, check messages on the device.
- `MessageChecker` combines the AI prediction with simple rules (links, phone numbers or short codes, money and prize words).
- Design rule: **the AI can raise a warning but can never cancel a rule's
  warning.** Walk through the verdict table.
- **Demo:** tap the sample chips and show:
  - "Likely spam" for the gambling bonus and the GCash phishing message;
  - "Looks normal" for the bank promo and the maintenance notice;
  - the reasons shown under each verdict.
- Privacy: nothing leaves the phone.

## 7. Limitations, future work, and close (≈ 45 s)

**Show:** README section 10.

**Say:**
- The data comes from one inbox and has no personal chats (redacted). Next steps: collect more inboxes, add classes (e.g. gambling, phishing, loan).
- Bag-of-words misses context and obfuscated spelling. Character n-grams and probability calibration are planned improvements.
- Wrap-up: a small, explainable, offline model that meets Usisa's needs, with reproducible results in the repo.

---

### Recording checklist

- [ ] `dart test` passes on the recording machine (show it briefly if there's time)
- [ ] Demo app runs: `cd example && flutter run -d chrome` (built and tested with Flutter 3.50.2)
- [ ] Terminal font large enough to read
- [ ] README open in a browser on GitHub for the tables and diagram
