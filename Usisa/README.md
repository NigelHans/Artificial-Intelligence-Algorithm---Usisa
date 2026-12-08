<img src="design/icon/usisa-app-icon.svg" alt="Usisa app icon" width="96">

# Usisa

Checks suspicious messages, links and screenshots for scams in the Philippines.

![Android 7.0+](https://img.shields.io/badge/Android-7.0%2B-3DDC84?logo=android&logoColor=white)
![Flutter 3.47.5](https://img.shields.io/badge/Flutter-3.47.5-02569B?logo=flutter&logoColor=white)
![Dart 3.13.4](https://img.shields.io/badge/Dart-3.13.4-0175C2?logo=dart&logoColor=white)
![Node.js 24+](https://img.shields.io/badge/Node.js-24%2B-5FA04E?logo=nodedotjs&logoColor=white)
![Languages: English, Filipino](https://img.shields.io/badge/languages-English%20%7C%20Filipino-4A44C9)

## Why use this

- Check a pasted message, a link, a screenshot, a photo, or content shared from another app.
- The phone check runs first and works offline. Online checks ask for consent.
- An on-phone AI model adds a second opinion, also offline: it can warn about scam and gambling texts the rules miss.
- See where a link really goes, after redirects, and whether Google Safe Browsing flags it.
- Get warned about scam texts as they arrive (Auto SMS protection, opt-in).
- Use it in English or Filipino.

Verdicts are heuristic. They never guarantee that content is safe or malicious.

## Prerequisites

| Tool | Version | Needed for |
|---|---|---|
| Git | any | Cloning |
| Flutter (includes Dart 3.13.4) | 3.47.5 | Everything in the app |
| Android SDK and JDK | JDK 17 | Android builds; minimum Android SDK 24 |
| Android emulator or phone with USB debugging | API 24+ | Running the app |
| Node.js | 24+ | Only for running the gateway locally |

`adb` (Android SDK `platform-tools`) must be on your `PATH` for the `adb` commands below. Run `flutter doctor` to check the setup.

## Quick start

Start an emulator or connect a phone, then:

```sh
git clone https://github.com/heliokii/Usisa.git
cd Usisa
flutter run
```

No API keys are needed. The app uses the hosted gateway at https://usisa-gateway.onrender.com for online checks. Its first request after a quiet spell can take up to a minute.

## Configuration

Only needed to run your own gateway. API keys stay on the gateway, never in Flutter assets or `--dart-define`.

1. From the project root, copy the example file. This overwrites an existing `.env`.

   ```sh
   cp .env.example .env
   ```

2. Fill in the keys:

   | Variable | Purpose |
   |---|---|
   | `GROQ_API_KEY` | Turns on AI review ([Groq](https://console.groq.com/keys)) |
   | `GROQ_MODEL` | Must be on the allow-list in `server/ai_scan.mjs`; the example value works |
   | `SAFE_BROWSING_API_KEY` | Turns on link checks ([Google Safe Browsing](https://developers.google.com/safe-browsing)) |

3. Start the gateway (no `npm install`, it has no dependencies):

   ```sh
   cd server
   npm start
   ```

4. In a second terminal, from the project root, point the app at it.

   Emulator:

   ```sh
   flutter run --dart-define=USISA_GATEWAY_URL=http://10.0.2.2:8787
   ```

   Phone over USB:

   ```sh
   adb reverse tcp:8787 tcp:8787
   flutter run --dart-define=USISA_GATEWAY_URL=http://127.0.0.1:8787
   ```

All variables, endpoints, rate limits and timeouts: [server/README.md](server/README.md).

## Commands

Run from the project root unless the command changes directory.

| Command | What it does |
|---|---|
| `flutter pub get` | Fetch packages |
| `flutter gen-l10n` | Regenerate localizations after editing `lib/l10n/*.arb` |
| `flutter analyze` | Lint |
| `flutter build apk --debug` | Debug APK in `build/app/outputs/flutter-apk/` |
| `flutter build apk --release` | Signed APK; needs `android/key.properties` |
| `dart run tool/release_gate.dart` | Analyze, tests and phone-only evaluation; fails on any miss |
| `dart run tool/train_spam_model.dart` | Retrain the on-phone spam model (`assets/spam_model.json`) |
| `flutter test tool/tune_spam_threshold.dart` | Re-pick the spam model's threshold on the development split |
| `npm --prefix server start` | Run the gateway |

There is one build, with no flavors. The application ID is `com.usisa.app`.

## Architecture

```mermaid
flowchart LR
  input["Paste, screenshot, share"] --> pipeline["CheckPipeline"]
  sms["Incoming SMS"] --> phone
  pipeline --> phone["Phone check (offline)"]
  model["Spam model (offline)"] --> phone
  pipeline -- consent --> gateway["Node gateway"]
  gateway --> safe["Redirects + Safe Browsing"]
  gateway --> groq["Groq AI review"]
  pipeline --> verdict["Verdict"]
  phone --> verdict
```

| Path | Contents |
|---|---|
| `lib/main.dart`, `lib/app.dart` | Entry points and tab shell: Check, History, Learn, Settings |
| `lib/features/check/` | Check pipeline (`check.dart`), phone check, on-phone spam model (`spam_model.dart`), screens |
| `assets/spam_model.json` | Trained spam model weights, loaded once at start-up |
| `lib/features/sms/` | SMS setup and background check |
| `lib/features/history/` | Encrypted on-device History |
| `lib/l10n/` | English and Filipino strings |
| `android/app/src/main/kotlin/` | SMS receiver, workers, alerts, share bridge |
| `server/` | Gateway: plain `node:http`, holds the API keys |
| `tool/` | Evaluation, evaluation-set builder, release gate, spam model training and tuning |

## Testing

| Command | What it runs |
|---|---|
| `flutter test` | Dart unit and widget tests |
| `flutter test tool/evaluate.dart` | Phone-only Quality bar evaluation, with the spam model on |
| `flutter test tool/evaluate.dart --dart-define=USISA_EVAL_MODEL=false` | The same, with the rules alone, for comparison |
| `npm --prefix server test` | Gateway tests |
| `cd android && ./gradlew :app:testDebugUnitTest` | Kotlin unit tests |
| `cd android && ./gradlew :app:connectedDebugAndroidTest` | Instrumentation tests; needs a device or emulator |

The `gradlew` script is not in Git. `flutter build apk --debug` creates it. In Windows PowerShell 5.1, run `cd android`, then `.\gradlew.bat :app:testDebugUnitTest`.

### Manual SMS check (emulator)

1. `flutter run` on an emulator, turn on **Auto SMS protection** on the home card, and allow SMS and notifications.
2. Send a harmless text. The card should count "1 text checked today". Nothing is saved for it.

   ```sh
   adb emu sms send 09171234567 "Hi Ma, uuwi ako mamaya"
   ```

3. Send a scam text. A "Dangerous text" notification should appear, with the message hidden on the lock screen. Tapping it runs the check, and History marks it "From your texts".

   ```sh
   adb emu sms send 09171234567 "Your GCash account is locked. Verify at http://gcash-verify.example now"
   ```

4. If nothing changes, watch the log:

   ```sh
   adb logcat -s WM-WorkerWrapper:I flutter:I
   ```

More sample content: [MOCK_TEST.md](MOCK_TEST.md). Real-phone checks: [SMS_PHONE_CHECKLIST.md](SMS_PHONE_CHECKLIST.md).

## On-phone spam model

The phone check has two parts: hand-written rules, and a small machine-learning model that runs on the phone. The model is a **TF-IDF Complement Naive Bayes** text classifier (Rennie et al., 2003), written in pure Dart with no ML runtime. It learns which words make a text look like a Scam or a Gambling ad (`spam`) and which look like a Harmless promo or an ordinary text (`ham`). It is about 580 KiB and needs no network.

**How it affects the Verdict.** The model is one more weak sign, `model_match`, shown as "It reads like scam and gambling texts the phone's AI model has learned".

- It counts only when it prefers `spam` by a clear margin (`spamModelThreshold` in `phone_check.dart`).
- It can raise Looks safe or Couldn't check to **Be careful**. It never decides **Dangerous** on its own, and it never lowers a Verdict the rules gave.
- With AI scan, a `model_match` is a floor: a low AI answer can't clear it (rule 4 in `check.dart`).
- A public scam warning ("Babala ... ito ay scam") is not flagged, since it quotes scam wording on purpose.
- The background SMS check uses the same model.

**Training data** (`tool/spam_training_data.dart`):

| Source | Messages | Notes |
|---|---:|---|
| Philippine SMS inbox from the [Usisa text classifier project](https://github.com/NigelHans/Artificial-Intelligence-Final-Project---Usisa) | 1,450 | Real texts, 2022–2026; messages sharing a template with the sealed split are left out |
| `test/fixtures/evaluation/development.json` | 694 | Adds ordinary Filipino texts the inbox lacks; BSD 3-Clause and synthetic rows |

The sealed split is never trained on. `kaggle_development.json` is not used, because its CC BY-NC-SA licence would carry over to the model.

**Threshold.** `tool/tune_spam_threshold.dart` picks it on the development split only, with 5-fold cross-validation grouped by template, so every message is scored by a model that never saw its template. The rule fixed in advance: the smallest threshold whose out-of-fold false alarms stay at or below 2%. That gave **1.5**.

**Measured on the sealed split** (`flutter test tool/evaluate.dart`, phone only):

| | Rules alone | Rules + spam model | Phone-only target |
|---|---:|---:|---:|
| False alarms on Harmless promo + Normal | 2.9% (4 of 136) | **5.9% (8 of 136)** | ≤ 5% |
| Dangerous on Harmless promo + Normal | 2 | 2 | ≤ 2 |
| Scams caught | 64.2% | 66.0% | ≥ 60% |
| Scams Dangerous | 58.5% | 58.5% | ≥ 50% |
| Gambling ads Be careful or above | 84.3% | **94.9%** | ≥ 80% |

The model is **on by default**. It flags about 10 more gambling ads in every 100, but adds 4 false alarms on the sealed split, one over the 5% target, so `tool/evaluate.dart` and `dart run tool/release_gate.dart` currently report a miss. The extra false alarms are very short personal texts ("My pasok c Ana", "Please wait, traffic is bad"). The targets were not lowered and the threshold was not moved after seeing the sealed split; the fix is more labelled ordinary texts, then retraining and re-tuning on the development split.

To build without the model, pass `spamModel: null` to `UsisaApp` in `lib/main.dart`; the phone check then uses its rules alone.

## Deployment

- **App:** signed APK, see [RELEASE.md](RELEASE.md).
- **Gateway:** Render Free web service, see [server/README.md](server/README.md#deploying-on-render). The Free plan is not meant for production.

## Customization

- **Detection rules:** `lib/features/check/phone_check.dart` (pure Dart). Tune on the development split only.
- **Spam model:** add labelled texts, run `dart run tool/train_spam_model.dart`, then `flutter test tool/tune_spam_threshold.dart` and update `spamModelThreshold` from its table.
- **Text:** edit both `app_en.arb` and `app_fil.arb`, then run `flutter gen-l10n`.
- **AI warning codes:** change `server/ai_schema.mjs`, `lib/features/scan/ai_models.dart` and the `.arb` files together.
- **Terms and design:** [GLOSSARY.md](GLOSSARY.md), [DESIGN.md](DESIGN.md).

## Known limits

- The SMS flow has unit tests but needs the manual check above end to end. Phone-maker battery managers (Xiaomi, Oppo, Vivo, Samsung) can stop it.
- The iOS build is not validated.
- Filipino safety copy still needs human review, including the new `model_match` reason.
- With the spam model on, false alarms on the sealed split are 5.9%, over the 5% target, so the release gate fails by one message until the model gets more ordinary personal texts to learn from.
- Detection quality needs measurement against independently labelled Philippine examples.

## License

No `LICENSE` file, so reuse terms for the code are not specified. Evaluation data in `test/fixtures/evaluation/` carries its own terms; the Kaggle-derived files are CC BY-NC-SA 4.0 (non-commercial). The spam model is trained only on the classifier project's inbox data and `development.json`, not on the Kaggle-derived files.
