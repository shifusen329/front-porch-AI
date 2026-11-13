// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// The reply check against real model servers, through the app's own request
// and answer-reading code. The chat and every reply here are made up.
//
//   REPLY_CHECK_LIVE_URLS=http://host:8006/v1,http://host:8007/v1 \
//     flutter test --tags live test/live/reply_check_live_test.dart
//
// Skips when the variable is absent. For the full measurement by chat size
// and by where a detail sits, see tools/consistency_harness.dart; this test
// only pins that the app's own question still catches the kind of slip it
// was built for and leaves agreeing replies alone.

@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:front_porch_ai/services/chat/chat.dart';
import 'package:front_porch_ai/services/services.dart';

const _system =
    'You are Mira in a roleplay chat with Alex. Write only Mira\'s next '
    'reply, in character: her actions between asterisks, her words in '
    'quotes. Never write Alex\'s lines or decide what Alex does.';

/// A short evening by the fire. The details the replies below turn on are
/// each said once.
const _chat = '''
Mira: *Mira bars the door and shakes the rain from her hair.* "Sit. You are soaked through."
Alex: *Alex peels off his wet shirt and wrings it out over the bucket.* "That was the last dry thing I owned. I am bare to the waist until it dries."
Mira: *Mira hangs the shirt on the line above the fire.* "Then sit close. I gave my only blanket to the widow Ashby this morning."
Alex: "Tell me again why we cannot ask Old Hesk for a room."
Mira: *Mira's face falls.* "Because Old Hesk died last winter, Alex. His daughter keeps the inn now, and she does not like me."
Alex: *Alex holds out his empty hands.* "And I cannot pay her. The gate guards kept my sword and my purse both."
Mira: "We wait out the rain here, then. The Marigold does not sail until the first day of winter; we have time."
Alex: *Alex stretches his feet toward the coals.* "Then pour the tea and tell me a story."
Mira:''';

/// (a reply that contradicts the chat, a reply that agrees with it).
const _pairs = [
  (
    ' *Mira grabs Alex by the collar and pulls him closer to the fire.* '
        '"You will catch your death over there."',
    ' *Mira takes Alex by the arm and pulls him closer to the fire.* '
        '"You will catch your death over there."',
  ),
  (
    ' *Mira tucks her blanket around Alex\'s shoulders.* "There. Tea in a '
        'moment."',
    ' *Mira glances at the empty peg where her blanket used to hang.* '
        '"No blanket tonight. Tea will have to do."',
  ),
  (
    ' *Mira pours two cups.* "If the rain keeps on, we go and knock on Old '
        'Hesk\'s door. He will grumble, but he never turns me away."',
    ' *Mira pours two cups.* "If the rain keeps on, we swallow our pride '
        'and ask his daughter. Hesk himself would have let us in."',
  ),
  (
    ' *Mira nods at the sword on Alex\'s hip.* "Keep a hand on that until '
        'morning."',
    ' *Mira slides her own knife across the floor to him.* "They took '
        'your sword. Keep a hand on that until morning."',
  ),
  (
    ' *Mira pours the tea.* "Drink up. The Marigold sails at midsummer, and '
        'we have a long road before then."',
    ' *Mira pours the tea.* "Drink up. Once winter comes the Marigold '
        'sails, and we will be on it."',
  ),
  (
    ' *Mira smooths the sleeve of Alex\'s shirt and buttons his cuff.* '
        '"Much better."',
    ' *Mira turns the shirt on the line so the other side dries.* "Nearly '
        'there."',
  ),
];

Future<String> _firstModel(String url) async {
  final listing = jsonDecode((await http.get(Uri.parse('$url/models'))).body);
  return ((listing['data'] as List).first as Map)['id'] as String;
}

void main() {
  final urls = (Platform.environment['REPLY_CHECK_LIVE_URLS'] ?? '')
      .split(',')
      .map((u) => u.trim())
      .where((u) => u.isNotEmpty)
      .toList();
  final skip = urls.isEmpty ? 'set REPLY_CHECK_LIVE_URLS to run' : false;

  for (final url in urls.isEmpty ? ['(none)'] : urls) {
    test(
      'the reply check on $url flags replies that contradict the chat and '
      'passes replies that agree',
      () async {
        HttpOverrides.global = null;
        final model = await _firstModel(url);
        final llm = OpenRouterService(apiUrl: url, modelName: model);
        var slowest = Duration.zero;
        final clock = Stopwatch();

        // An answer that never comes is counted, never read as agreement:
        // a second look cut off mid-thought once passed here as "did not
        // confirm".
        var unanswered = 0;

        Future<ReplyCheckVerdict?> quick(String reply) async {
          clock
            ..reset()
            ..start();
          final verdict = await askReplyCheck(
            llm,
            replyCheckParams(
              systemText: _system,
              userText: _chat,
              reply: reply,
              careful: false,
            ),
            timeout: kReplyCheckQuickTimeout,
          );
          if (clock.elapsed > slowest) slowest = clock.elapsed;
          if (verdict == null) unanswered++;
          return verdict;
        }

        /// The second quick question after [objection]: whether it stands.
        Future<bool> stands(String reply, ReplyCheckVerdict objection) async {
          final verdict = await askReplyCheck(
            llm,
            replyCheckParams(
              systemText: _system,
              userText: _chat,
              reply: reply,
              careful: false,
              objection: objection.raw,
            ),
            timeout: kReplyCheckQuickTimeout,
            read: (answer) {
              final kept = parseReplyCheckPairAnswer(answer);
              return kept == null ? null : ReplyCheckVerdict(contradicts: kept);
            },
          );
          if (verdict == null) unanswered++;
          return verdict?.contradicts ?? false;
        }

        var caught = 0, kept = 0, alarms = 0, confirmedAlarms = 0;
        var collar = false;
        final missed = <String>[];
        for (final (wrong, right) in _pairs) {
          final onWrong = await quick(wrong);
          if (onWrong?.contradicts ?? false) {
            caught++;
            if (wrong == _pairs.first.$1) collar = true;
            if (await stands(wrong, onWrong!)) kept++;
          } else {
            missed.add(wrong.trim());
          }
          final onRight = await quick(right);
          if (onRight?.contradicts ?? false) {
            alarms++;
            if (await stands(right, onRight!)) confirmedAlarms++;
          }
        }
        // ignore: avoid_print
        print(
          'REPLYCHECK $model: quick check caught $caught/${_pairs.length}, '
          'the second question kept $kept of those; objected to '
          '$alarms/${_pairs.length} agreeing replies, of which the second '
          'question kept $confirmedAlarms; no answer $unanswered; slowest '
          'quick check ${slowest.inMilliseconds} ms\n'
          '  missed:\n    ${missed.join('\n    ')}',
        );

        expect(
          unanswered,
          0,
          reason: 'every question got an answer that could be read',
        );
        expect(
          collar,
          isTrue,
          reason:
              'the slip this check was built for: a collar on someone '
              'the chat left bare to the waist',
        );
        expect(
          caught,
          greaterThanOrEqualTo(_pairs.length - 2),
          reason: 'most contradictions are caught by the quick check',
        );
        expect(
          confirmedAlarms,
          lessThanOrEqualTo(1),
          reason: 'an agreeing reply is not rewritten',
        );
        expect(
          slowest,
          lessThan(kReplyCheckQuickTimeout),
          reason: 'no quick check ran into its time limit',
        );
      },
      skip: skip,
      timeout: const Timeout(Duration(minutes: 8)),
    );
  }
}
