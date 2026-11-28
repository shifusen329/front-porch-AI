// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Compare mode's switch, one per chat: "write two replies and let me
/// choose" (lib/services/chat/compare/).
///
/// Kept in this device's settings by chat id, not in the chat database: the
/// database is copied whole by library sync, and comparing is something a
/// person does at one screen. Read live at the turn.
abstract final class CompareSetting {
  static const prefKey = 'compare_chats';

  /// The most chats remembered; the oldest switch-on is dropped first.
  static const most = 300;

  static final List<String> _on = [];
  static SharedPreferences? _prefs;
  static String Function(String) _key = _same;
  static String _same(String key) => key;

  /// Changes whenever a chat's switch does.
  static final ValueNotifier<int> revision = ValueNotifier(0);

  static bool enabledFor(String? chatId) =>
      chatId != null && _on.contains(chatId);

  /// Reads the saved switches. [key] adds the nightly build's prefix.
  static void load(SharedPreferences? prefs, String Function(String) key) {
    _prefs = prefs;
    _key = key;
    _on.clear();
    final saved = prefs?.getString(key(prefKey));
    if (saved == null) return;
    try {
      final ids = jsonDecode(saved);
      if (ids is List) _on.addAll([for (final id in ids) '$id']);
    } catch (e) {
      debugPrint('[Compare] saved switches not read: $e');
    }
  }

  static Future<void> setFor(String chatId, bool on) async {
    if (enabledFor(chatId) == on) return;
    _on.remove(chatId);
    if (on) {
      _on.add(chatId);
      if (_on.length > most) _on.removeRange(0, _on.length - most);
    }
    revision.value++;
    await _prefs?.setString(_key(prefKey), jsonEncode(_on));
  }

  /// Back to nothing switched on, for tests.
  @visibleForTesting
  static void reset() {
    _on.clear();
    _prefs = null;
    _key = _same;
  }
}
