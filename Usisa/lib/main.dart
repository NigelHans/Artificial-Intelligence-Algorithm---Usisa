import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'features/check/spam_model_asset.dart';
import 'features/history/history_store.dart';
import 'features/sms/sms_background.dart';

@pragma('vm:entry-point')
Future<void> usisaSmsBackground() => runSmsBackground();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Loaded once before the first Check, so every Check sees the same model.
  final spamModel = await loadSpamModel();
  runApp(
    UsisaApp(storage: kIsWeb ? MemoryStorage() : const SecureStorage(), spamModel: spamModel),
  );
}
