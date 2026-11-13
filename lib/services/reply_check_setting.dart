// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// This file is part of Front Porch AI.
//
// Front Porch AI is free software: you can redistribute it and/or modify
// it under the terms of the GNU Affero General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// Front Porch AI is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
// GNU Affero General Public License for more details.
//
// You should have received a copy of the GNU Affero General Public License
// along with Front Porch AI. If not, see <https://www.gnu.org/licenses/>.

import 'package:shared_preferences/shared_preferences.dart';

/// How a reply is judged.
enum ReplyCheckApproach {
  /// A quick answer on every reply; when it objects, a second quick
  /// question about what it quoted, and that second answer decides. No
  /// thinking anywhere, so it works on a model whose thinking runs long.
  twoStep,

  /// A quick answer on every reply; when it objects, a second answer with
  /// thinking on, which decides.
  thinking,

  /// The quick answer alone.
  quick,

  /// An answer with thinking on, for every reply.
  careful,
}

/// Which model does the judging.
enum ReplyCheckServer {
  /// The model that wrote the reply. Its server has just read the chat, so
  /// the check does not read it again.
  chatModel,

  /// The helper model set up in Settings, Backend.
  helperModel,

  /// The address and model in [ReplyCheckSetting.ownUrl] and
  /// [ReplyCheckSetting.ownModel].
  own,
}

/// The reply check's settings: whether a finished reply is checked against
/// the chat, and rewritten when it contradicts it.
///
/// Owned by StorageService, which loads it at start and saves it on change:
/// the same arrangement as `WrongWordSetting`, so the chat engine and the
/// Settings row read it here.
abstract final class ReplyCheckSetting {
  static const mostRewrites = 3;

  static bool enabled = false;

  /// How many times a contradicting reply is rewritten before the last one
  /// stands, 1 to [mostRewrites].
  static int rewrites = 1;
  static ReplyCheckApproach approach = ReplyCheckApproach.twoStep;
  static ReplyCheckServer server = ReplyCheckServer.chatModel;

  /// An OpenAI-compatible base address (`http://host:port/v1`) and a model
  /// name, used when [server] is [ReplyCheckServer.own].
  static String ownUrl = '';
  static String ownModel = '';

  /// Whether the pop-up that shows a check in progress is collapsed to one
  /// line above the message box.
  static bool collapsed = false;

  /// Whether [server] can be used as it is set.
  static bool get ownIsSet =>
      ownUrl.trim().isNotEmpty && ownModel.trim().isNotEmpty;

  static void load(SharedPreferences? prefs, String Function(String) key) {
    T named<T extends Enum>(List<T> values, String? name, T fallback) =>
        values.where((v) => v.name == name).firstOrNull ?? fallback;
    enabled = prefs?.getBool(key('reply_check')) ?? false;
    rewrites = (prefs?.getInt(key('reply_check_rewrites')) ?? 1).clamp(
      1,
      mostRewrites,
    );
    approach = named(
      ReplyCheckApproach.values,
      prefs?.getString(key('reply_check_approach')),
      ReplyCheckApproach.twoStep,
    );
    server = named(
      ReplyCheckServer.values,
      prefs?.getString(key('reply_check_server')),
      ReplyCheckServer.chatModel,
    );
    ownUrl = prefs?.getString(key('reply_check_own_url')) ?? '';
    ownModel = prefs?.getString(key('reply_check_own_model')) ?? '';
    collapsed = prefs?.getBool(key('reply_check_collapsed')) ?? false;
  }

  static Future<void> save(
    SharedPreferences? prefs,
    String Function(String) key,
  ) async {
    await prefs?.setBool(key('reply_check'), enabled);
    await prefs?.setInt(key('reply_check_rewrites'), rewrites);
    await prefs?.setString(key('reply_check_approach'), approach.name);
    await prefs?.setString(key('reply_check_server'), server.name);
    await prefs?.setString(key('reply_check_own_url'), ownUrl);
    await prefs?.setString(key('reply_check_own_model'), ownModel);
    await prefs?.setBool(key('reply_check_collapsed'), collapsed);
  }

  /// Back to how a new install starts. For tests.
  static void reset() {
    enabled = false;
    rewrites = 1;
    approach = ReplyCheckApproach.twoStep;
    server = ReplyCheckServer.chatModel;
    ownUrl = '';
    ownModel = '';
    collapsed = false;
  }
}
