// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// The scene sheet as a transcript stands. Nothing holds the sheet live: it
// is stamped on the message it was read from and worked out from the
// messages on screen every time it is wanted. Regenerate, swipe, delete,
// fork and import therefore need no rewind of their own (the story clock
// works the same way).

import 'package:front_porch_ai/models/models.dart';
import 'package:front_porch_ai/services/chat/scene_sheet/scene_lines.dart';
import 'package:front_porch_ai/services/chat/skip_language.dart';
import 'package:front_porch_ai/utils/chat_rule.dart';
import 'package:front_porch_ai/utils/quoted_speech.dart';

/// Marks a stamp that only repeats the sheet before it, because the call
/// that should have read its message gave no answer.
const _carriedKey = 'carried';

/// A message's stamp. [carried]: the sheet is the one from before, kept
/// because the message could not be read.
Map<String, dynamic> sceneStamp(SceneSheet sheet, {bool carried = false}) => {
  ...sheet.toJson(),
  if (carried) _carriedKey: true,
};

/// The sheet stamped on [message]'s shown swipe, or null when it has none.
SceneSheet? sceneStampOf(ChatMessage message) =>
    SceneSheet.fromJson(message.activeMetadata?[kSceneAfterKey]);

/// Whether [text] moves the scene on by itself: a `---` line, or words that
/// skip time. The sheet is then dropped before the next reply is written. A
/// sheet that outlived a skip put a restaurant scene, days later, in the
/// state the bedroom was left in.
bool sceneMovesOn(String text) =>
    chatRuleLine.hasMatch(text) ||
    shouldDetectTimeSkip(stripQuotedSpeech(text).toLowerCase());

bool _isReply(ChatMessage m) =>
    !m.isUser &&
    !m.isStatusBanner &&
    m.sender != 'System' &&
    m.characterId != '__director__';

/// The sheet as [messages] stand, and whether it was only carried forward.
///
/// The newest stamp is the sheet. A reply with no stamp is one nothing
/// read, so nothing is known after it and the sheet is empty: an older
/// stamp is never carried across it. A message after the stamp that
/// [sceneMovesOn] empties the sheet.
({SceneSheet sheet, bool carried}) sceneAt(List<ChatMessage> messages) {
  var sheet = SceneSheet.empty;
  var carried = false;
  var from = 0;
  for (var i = messages.length - 1; i >= 0; i--) {
    final message = messages[i];
    final stamp = sceneStampOf(message);
    if (stamp != null) {
      sheet = stamp;
      carried =
          (message.activeMetadata?[kSceneAfterKey] as Map)[_carriedKey] == true;
      from = i + 1;
      break;
    }
    if (_isReply(message)) {
      from = i + 1;
      break;
    }
  }
  for (final message in messages.skip(from)) {
    if (!message.isStatusBanner && sceneMovesOn(message.text)) {
      return (sheet: SceneSheet.empty, carried: false);
    }
  }
  return (sheet: sheet, carried: carried);
}

SceneSheet sceneSheetAt(List<ChatMessage> messages) => sceneAt(messages).sheet;
