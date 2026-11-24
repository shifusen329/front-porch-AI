// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:shared_preferences/shared_preferences.dart';

/// Whether a chat keeps a scene sheet: a short list of what is physically
/// true in the scene right now, read from each message and put in the
/// prompt before each reply (lib/services/chat/scene_sheet/).
///
/// Owned by StorageService, which loads it at start and saves it on change:
/// the same arrangement as `WrongWordSetting`, so the chat engine and the
/// Settings row read it here. Its own switch: it needs neither the Realism
/// Engine nor Pockets.
abstract final class SceneSheetSetting {
  static const prefKey = 'scene_sheet';

  static bool enabled = false;

  /// Someone who had the reply check on (the feature this replaced, stored
  /// under `reply_check`) starts with the scene sheet on.
  static void load(SharedPreferences? prefs, String Function(String) key) {
    enabled =
        prefs?.getBool(key(prefKey)) ??
        prefs?.getBool(key('reply_check')) ??
        false;
  }

  /// Back to how a new install starts. For tests.
  static void reset() => enabled = false;
}
