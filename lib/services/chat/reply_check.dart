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
//
// The reply check: after a reply is written, the model is asked whether it
// contradicts the chat it was written from. This file is the pure part: the
// question, the request, reading the answer, and what the screen is told.
// Deciding which turns are checked and rewriting a reply live with the chat
// engine (chat_service_generation_entry.dart).

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:front_porch_ai/services/llm_service.dart';
import 'package:front_porch_ai/utils/utils.dart';

/// The question, put to the model after its own reply.
///
/// The wording was measured (tools/consistency_harness.dart). Telling the
/// model to ask what each action needs is what catches a slip the reply
/// never states outright, such as grabbing the collar of someone who has no
/// shirt on. The verdict comes first in the answer: asking for a reason
/// first raised false alarms on one model and halved what another caught.
const kReplyCheckQuestion =
    '[Out of character: stop the roleplay for this one answer.] Check the '
    'reply you just wrote against the chat above. Does it state or show '
    'something that contradicts what the chat established: who people are '
    'and whether they are alive, what things exist, who has them and what '
    'state they are in, when things happened or will happen, where people '
    'come from and where things are, and why people do what they do? Look '
    'at each thing a person does, uses or says in the reply and ask what '
    'it needs to be true: clothing they must have on, a free hand, light '
    'to see by, someone being alive or present, a thing still existing or '
    'still theirs. Being grabbed, held or touched by a piece of clothing '
    '(a collar, a sleeve, a lapel, a hem, a belt) means that person is '
    'wearing it; check that against what the chat says they have on. This '
    'goes for every person in the scene, the user\'s character as much as '
    'yours. If the chat established otherwise and nothing since has '
    'changed it, that is a contradiction, even when the reply never '
    'mentions the earlier fact. New information that conflicts with '
    'nothing earlier is not a contradiction.';

/// Added to the quick question of a two-step check, on a short reply only
/// ([replyCheckLeansToObject]). A wrong objection there costs only the
/// second look, never a rewrite, so the quick answer should lean toward
/// objecting.
///
/// Measured on replies of a sentence or two: with it the two steps together
/// caught 39 of 40 slips made in passing against 32 without, with no fine
/// reply rewritten; the price was a second look at about one good reply in
/// three. Measured on replies of about 30 sentences: it bought nothing (23
/// of 32 slips in passing caught with it and without it) and sent 27 of 30
/// good replies to the second look, against 9 of 30 without.
const kReplyCheckSuspiciousNote =
    'A second, slower check will look again at anything you flag. So if '
    'something in the reply might not fit what the chat established, '
    'answer true rather than let it pass.';

/// The longest reply, in words, whose quick question leans toward
/// objecting. A guess between the two lengths that were measured.
const kReplyCheckLeanWords = 60;

/// Whether the quick question of a two-step check on [reply] carries
/// [kReplyCheckSuspiciousNote].
bool replyCheckLeansToObject(String reply) =>
    reply.trim().split(RegExp(r'\s+')).length <= kReplyCheckLeanWords;

const kReplyCheckAnswerFormat =
    'Answer with JSON only: {"contradicts": true or false, "earlier": '
    '"<the earlier fact, or empty>", "now": "<what the reply says that '
    'conflicts, or empty>"}';

/// The second quick question of the default check, put to the model after
/// its own objection. An objection to a reply that is fine mostly quotes
/// two things that agree, and asked this the model says so.
///
/// Measured with thinking off on replies of about 30 sentences. Gemma 4:
/// its quick answer alone objected to 16 of 19 good replies; with this
/// after it, 1 of 19, while 11 of 19 slips said outright and 7 of 19 made
/// in passing were still caught, in about a quarter of a second more.
/// Qwen3.8-Flash-Next: 1 of 30 good replies, 27 and 11 of 32 slips.
const kReplyCheckPairTask =
    'Look again at the two things you quoted. Can both be true at the same '
    'moment in this scene? When the second simply agrees with the first, '
    'or follows from it, they can. Answer with JSON only: {"both_true": '
    'true or false}';

/// The question as asked: [kReplyCheckQuestion], then the answer format.
const kReplyCheckTask = '$kReplyCheckQuestion\n$kReplyCheckAnswerFormat';

/// The question for one answer. [suspicious] is the quick answer of a
/// two-step check (see [kReplyCheckSuspiciousNote]).
String replyCheckTask({bool suspicious = false}) => suspicious
    ? '$kReplyCheckQuestion $kReplyCheckSuspiciousNote\n'
          '$kReplyCheckAnswerFormat'
    : kReplyCheckTask;

/// The metadata key every checked reply carries:
/// `{status: …, rewrites: n, reason: …}`. The status is `passed` (no
/// objection), `cleared` (a first look objected and the closer look did
/// not agree; the reason is what the first look doubted), `rewritten`,
/// `unresolved` (still objected to after the last rewrite) or `unchecked`
/// (asked, and no answer came).
const kReplyCheckMetaKey = 'reply_check';

/// How long each answer may take before the reply is accepted without it.
const kReplyCheckQuickTimeout = Duration(seconds: 8);
const kReplyCheckCarefulTimeout = Duration(seconds: 30);

/// The longest note handed to a rewrite.
const kReplyCheckNoteChars = 400;

/// The model's answer to [kReplyCheckTask].
@immutable
class ReplyCheckVerdict {
  const ReplyCheckVerdict({
    required this.contradicts,
    this.earlier = '',
    this.now = '',
    this.raw = '',
  });

  final bool contradicts;

  /// The answer as the model wrote it, thinking left out: what a second
  /// question is put after.
  final String raw;

  /// What the chat established, and what the reply says against it.
  final String earlier;
  final String now;

  /// The note for a rewrite, and the reason shown on a reply left as it is.
  String get note {
    final parts = [
      if (earlier.isNotEmpty) 'The chat established: $earlier',
      if (now.isNotEmpty) 'The reply had: $now',
    ];
    final text = parts.isEmpty
        ? 'The reply contradicted something the chat established.'
        : '${parts.join(' ')} Keep to what the chat established.';
    return text.length <= kReplyCheckNoteChars
        ? text
        : '${text.substring(0, kReplyCheckNoteChars)}…';
  }
}

/// Reads the model's [answer]. Null when it gives no verdict, which the
/// caller treats as "no objection": an answer that cannot be read must never
/// cost the user a reply.
ReplyCheckVerdict? parseReplyCheckAnswer(String answer) {
  final body = stripThinkBlocks(answer);
  final object = _firstJsonObject(body);
  if (object != null && object['contradicts'] is bool) {
    String text(Object? v) => v is String ? v.trim() : '';
    return ReplyCheckVerdict(
      contradicts: object['contradicts'] as bool,
      earlier: text(object['earlier']),
      now: text(object['now']),
      raw: body.trim(),
    );
  }
  // JSON that does not quite parse still carries its verdict, and as much of
  // its reasons as it had written: a stray quote inside a string, or an
  // answer that reached its length limit part-way through quoting a long
  // reply.
  final loose = RegExp(
    r'"contradicts"\s*:\s*(true|false)',
  ).firstMatch(body)?.group(1);
  if (loose == null) return null;
  String part(String key) {
    final m = RegExp(
      '"$key"'
      r'\s*:\s*"((?:[^"\\]|\\.)*)',
    ).firstMatch(body);
    if (m == null) return '';
    final text = m
        .group(1)!
        .replaceAll(r'\"', '"')
        .replaceAll(r'\n', ' ')
        .trim();
    return m.end == body.length && text.isNotEmpty ? '$text…' : text;
  }

  return ReplyCheckVerdict(
    contradicts: loose == 'true',
    earlier: part('earlier'),
    now: part('now'),
    raw: body.trim(),
  );
}

/// Reads the answer to [kReplyCheckPairTask]: true when the objection
/// stands (the two cannot both be true), false when it does not, null when
/// the answer cannot be read.
bool? parseReplyCheckPairAnswer(String answer) {
  final said = RegExp(
    r'"both_true"\s*:\s*(true|false)',
  ).firstMatch(stripThinkBlocks(answer))?.group(1);
  return said == null ? null : said == 'false';
}

/// The check as a follow-up to the request the reply was written from: the
/// same system text and chat text, the reply as the model's own turn, then
/// the question. A server that has just read that chat does not read it
/// again.
///
/// [careful] turns the model's thinking on, which is slower and far less
/// likely to object to a reply that is fine. [suspicious] is the quick
/// answer of a two-step check. With [objection] (the model's own quick
/// answer) the request goes on to ask [kReplyCheckPairTask] about it.
GenerationParams replyCheckParams({
  required String systemText,
  required String userText,
  required String reply,
  required bool careful,
  bool suspicious = false,
  String? objection,
  bool Function()? stillWant,
}) => GenerationParams(
  prompt: userText,
  systemPrompt: systemText,
  chatMessages: [
    {'role': 'user', 'content': userText},
    {'role': 'assistant', 'content': reply},
    {'role': 'user', 'content': replyCheckTask(suspicious: suspicious)},
    // The second quick question: after the model's own objection.
    if (objection != null) ...[
      {'role': 'assistant', 'content': objection},
      {'role': 'user', 'content': kReplyCheckPairTask},
    ],
  ],
  // Thinking is paid for out of the same budget as the answer.
  maxLength: careful
      ? 2500
      : objection != null
      ? 60
      : 220,
  temperature: 0,
  topP: 1,
  repeatPenalty: 1,
  reasoningEnabled: careful,
  // Empty: the model's own default strength, the one that was measured.
  reasoningEffort: '',
  reasoningMaxTokens: careful ? null : 0,
  stillWant: stillWant,
);

/// Asks [llm] and reads the verdict with [read]. Null when there is none: the
/// server is not ready, the answer took longer than [timeout], was skipped
/// through [skipped], threw, or could not be read.
Future<ReplyCheckVerdict?> askReplyCheck(
  LLMService llm,
  GenerationParams params, {
  required Duration timeout,
  Future<void>? skipped,
  void Function(String soFar)? onText,
  ReplyCheckVerdict? Function(String answer) read = parseReplyCheckAnswer,
}) async {
  if (!llm.isReady) return null;
  final done = Completer<String?>();
  void finish(String? answer) {
    if (!done.isCompleted) done.complete(answer);
  }

  final answer = StringBuffer();
  final listening = llm
      .generateStream(params)
      .listen(
        (chunk) {
          answer.write(chunk);
          onText?.call(answer.toString());
        },
        onError: (Object e) {
          debugPrint('[ReplyCheck] no verdict: $e');
          finish(null);
        },
        onDone: () => finish(answer.toString()),
        cancelOnError: true,
      );
  final tooSlow = Timer(timeout, () => finish(null));
  unawaited(skipped?.then((_) => finish(null)));
  try {
    final whole = await done.future;
    return whole == null ? null : read(whole);
  } finally {
    // A wait that ended early leaves nothing running: no late text for the
    // next check's pop-up, and the server is not kept answering.
    tooSlow.cancel();
    unawaited(
      listening.cancel().catchError((Object e) {
        debugPrint('[ReplyCheck] closing the request: $e');
      }),
    );
  }
}

/// What the reply check is doing right now, for its pop-up and the line it
/// collapses to.
enum ReplyCheckStage { idle, checking, confirming, rewriting }

/// [finding] is the objection so far: empty while the first look runs, then
/// what the chat established and what the reply had against it.
typedef ReplyCheckPhase = ({
  ReplyCheckStage stage,
  int attempt,
  int of,
  String finding,
});

const kReplyCheckIdle = (
  stage: ReplyCheckStage.idle,
  attempt: 0,
  of: 0,
  finding: '',
);

/// One chat is open at a time, so there is one phase. A plain notifier, read
/// by the pop-up directly: the chat engine's test doubles need no new member.
final ValueNotifier<ReplyCheckPhase> replyCheckPhase = ValueNotifier(
  kReplyCheckIdle,
);

/// The model's answer to the question being asked right now, as it arrives.
final ValueNotifier<String> replyCheckLive = ValueNotifier('');

Completer<void>? _skip;

/// A check starts waiting: the future completes if [skipReplyCheck] is
/// called before the next one starts.
Future<void> beginReplyCheckWait() => (_skip = Completer<void>()).future;

/// The Skip button: the reply being checked is accepted as it is.
void skipReplyCheck() {
  final waiting = _skip;
  if (waiting != null && !waiting.isCompleted) waiting.complete();
}

/// The first complete `{...}` in [text]: models wrap an answer in a code
/// fence, and some keep writing after it.
Map<String, dynamic>? _firstJsonObject(String text) {
  final open = text.indexOf('{');
  if (open < 0) return null;
  var depth = 0;
  var inString = false;
  for (var i = open; i < text.length; i++) {
    final c = text[i];
    if (inString) {
      if (c == r'\') {
        i++;
      } else if (c == '"') {
        inString = false;
      }
    } else if (c == '"') {
      inString = true;
    } else if (c == '{') {
      depth++;
    } else if (c == '}' && --depth == 0) {
      try {
        final decoded = jsonDecode(text.substring(open, i + 1));
        return decoded is Map<String, dynamic> ? decoded : null;
      } catch (_) {
        return null;
      }
    }
  }
  return null;
}
