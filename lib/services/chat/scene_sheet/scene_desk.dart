// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Keeps a chat's scene sheet: reads each new message for what it changes,
// stamps the result on that message, and hands the prompt its block.
//
// Two calls a turn, both short. Before the reply, the user's new message is
// read on its own, so the sheet the reply is written from is never one
// message behind (measured: a sheet left behind made a model write from the
// old scene). After the reply, the reply is read.

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:front_porch_ai/models/models.dart';
import 'package:front_porch_ai/services/chat/llm_eval_engine/eval_window.dart';
import 'package:front_porch_ai/services/chat/scene_sheet/scene_block.dart';
import 'package:front_porch_ai/services/chat/scene_sheet/scene_lines.dart';
import 'package:front_porch_ai/services/chat/scene_sheet/scene_ops.dart';
import 'package:front_porch_ai/services/chat/scene_sheet/scene_prompt.dart';
import 'package:front_porch_ai/services/chat/scene_sheet/scene_reader.dart';
import 'package:front_porch_ai/utils/chat_rule.dart';

/// How long the call before a reply may take. The reply waits on it, so
/// past this the reply is written from the sheet as it was.
const kSceneBeforeReplyTimeout = Duration(seconds: 8);

class SceneDesk {
  SceneDesk({
    required this.messages,
    required this.enabled,
    required this.people,
    required this.wardrobeOwned,
    required this.nothingOn,
    required this.fire,
  });

  /// The chat's own message list.
  final List<ChatMessage> Function() messages;

  /// The feature's switch, read live.
  final bool Function() enabled;

  /// Everyone in the scene, by name: the user's character and the cast.
  final List<String> Function() people;

  /// People whose clothing Pockets tracks; the sheet leaves theirs alone.
  final Set<String> Function() wardrobeOwned;

  /// Of those, the ones Pockets shows undressed.
  final List<String> Function() nothingOn;

  /// Asks the model. Null when it gave no answer.
  final Future<String?> Function(
    String Function({required bool toolsMode}) buildPrompt,
  )
  fire;

  /// The sheet as the chat stands. [skipPending]: a time skip was read from
  /// the message being answered, which empties it.
  SceneSheet current({bool skipPending = false}) =>
      skipPending ? SceneSheet.empty : sceneSheetAt(messages());

  /// The prompt's block, with a trailing newline; empty when the feature is
  /// off or there is nothing to say.
  String block({bool skipPending = false}) {
    if (!enabled()) return '';
    final block = buildSceneBlock(
      current(skipPending: skipPending),
      nothingOn: nothingOn(),
    );
    return block.isEmpty ? '' : '$block\n';
  }

  Future<SceneAnswer?> _ask({
    required SceneSheet sheet,
    required String before,
    required String reply,
  }) async {
    final names = people();
    final owned = wardrobeOwned();
    try {
      return parseSceneAnswer(
        await fire(
          ({required bool toolsMode}) => buildScenePrompt(
            current: sheet,
            people: names,
            before: before,
            reply: reply,
            toolsMode: toolsMode,
            wardrobeOwned: owned,
          ),
        ),
      );
    } catch (e) {
      // The reply is not held up, and never lost, over a sheet update.
      debugPrint('[Scene] no answer: $e');
      return null;
    }
  }

  SceneSheet _applied(SceneSheet sheet, SceneAnswer answer) => applySceneOps(
    sheet,
    answer,
    people: people(),
    wardrobeOwned: wardrobeOwned(),
  );

  static String _line(ChatMessage m, [String? text]) =>
      '${m.sender}: ${clampEvalMessage(text ?? m.promptText)}';

  /// Before a reply is written: reads the user's new message, the last in
  /// the chat, and stamps it with the sheet it leaves.
  ///
  /// Nothing is asked when the sheet is empty or the message moves the
  /// scene on, for then nothing on it can be stale; the call after the
  /// reply reads this message again. A call that fails or runs past
  /// [kSceneBeforeReplyTimeout] stamps nothing.
  Future<void> readNewestMessage() async {
    if (!enabled()) return;
    final list = messages();
    if (list.isEmpty) return;
    final newest = list.last;
    if (!newest.isUser || sceneStampOf(newest) != null) return;
    if (sceneMovesOn(newest.text)) return;
    final sheet = sceneSheetAt(list.sublist(0, list.length - 1));
    if (sheet.isEmpty) return;
    final answer = await _ask(
      sheet: sheet,
      before: _line(newest),
      reply: '',
    ).timeout(kSceneBeforeReplyTimeout, onTimeout: () => null);
    if (answer == null) return;
    final now = messages();
    if (now.isEmpty || !identical(now.last, newest)) return;
    _stamp(newest, sceneStamp(_applied(sheet, answer)));
  }

  /// After [reply] is written: reads it, with the message it answers, and
  /// stamps it with the sheet it leaves. [newText] is what this turn wrote:
  /// the whole reply, or on Continue only the part that was added, read
  /// against the reply's own earlier stamp.
  ///
  /// [stillWanted] is asked once the model has answered: a turn that was
  /// stopped stamps nothing. A call that gives no answer keeps the sheet
  /// from before once, and empties it the second time running, so a sheet
  /// nothing is reading cannot go on steering replies.
  Future<void> readReply(
    ChatMessage reply, {
    required String newText,
    required bool isContinue,
    bool skipped = false,
    bool Function()? stillWanted,
  }) async {
    if (!enabled() || newText.trim().isEmpty) return;
    final list = messages();
    final at = list.indexWhere((m) => identical(m, reply));
    if (at < 0) return;
    final own = isContinue ? sceneStampOf(reply) : null;
    final before = sceneAt(list.sublist(0, at));
    final movedOn = skipped || chatRuleLine.hasMatch(newText);
    final sheet = movedOn ? SceneSheet.empty : own ?? before.sheet;
    final asked = !isContinue && at > 0 && list[at - 1].isUser
        ? _line(list[at - 1])
        : '';
    final answer = await _ask(
      sheet: sheet,
      before: asked,
      reply: _line(reply, newText),
    );
    if (!(stillWanted?.call() ?? true)) return;
    if (!messages().any((m) => identical(m, reply))) return;
    if (answer != null) {
      _stamp(reply, sceneStamp(_applied(sheet, answer)));
    } else if (own == null && before.carried) {
      _stamp(reply, sceneStamp(SceneSheet.empty));
    } else {
      _stamp(reply, sceneStamp(sheet, carried: true));
    }
  }

  /// Takes [line] off the sheet by hand. The stamp it came from is
  /// rewritten, and so are the ones just before it that hold the same line,
  /// or regenerating the last reply would bring it straight back.
  bool removeLine(SceneLine line) => _rewrite(
    (sheet) => SceneSheet([
      for (final l in sheet.lines)
        if (l != line) l,
    ]),
    until: (sheet) => !sheet.lines.contains(line),
  );

  /// Empties the sheet by hand.
  bool clear() =>
      _rewrite((_) => SceneSheet.empty, until: (sheet) => sheet.isEmpty);

  bool _rewrite(
    SceneSheet Function(SceneSheet) change, {
    required bool Function(SceneSheet) until,
  }) {
    var changed = false;
    final list = messages();
    for (var i = list.length - 1; i >= 0; i--) {
      final stamp = sceneStampOf(list[i]);
      if (stamp == null) continue;
      if (until(stamp)) break;
      _stamp(list[i], sceneStamp(change(stamp)));
      changed = true;
    }
    return changed;
  }

  // A copy, never a write into the map: a message's first swipe shares its
  // map with the message, and a stamp written in place would show on every
  // swipe that falls back to it.
  static void _stamp(ChatMessage message, Map<String, dynamic> stamp) {
    message.activeMetadata = {
      ...?message.activeMetadata,
      kSceneAfterKey: stamp,
    };
  }
}
