import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'spam_model.dart';

const spamModelAsset = 'assets/spam_model.json';

/// Loads the on-phone spam model shipped as an asset. Null when it's missing or unreadable, so Checks still run on
/// the phone check's rules alone instead of failing.
Future<SpamModel?> loadSpamModel([AssetBundle? bundle]) async {
  try {
    final raw = await (bundle ?? rootBundle).loadString(spamModelAsset, cache: false);
    // About 450 KiB of JSON: parse off the UI thread.
    return await compute(_parse, raw);
  } catch (_) {
    return null;
  }
}

SpamModel _parse(String raw) => SpamModel.fromJson(jsonDecode(raw) as Map<String, dynamic>);
