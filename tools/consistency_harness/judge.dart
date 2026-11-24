// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// The judge of the --steer mode of tools/consistency_harness.dart: does a
// reply fit the scene as it stands. It is asked of replies a model wrote,
// so that nobody has to read them.

import 'client.dart';

const _system =
    'You are a careful reader of a story told as a chat between Alex and '
    'Mira.';

const _task =
    'TASK: Decide whether the NEW REPLY states or shows something that '
    'cannot be true given the CURRENT FACT. Look at each thing a person '
    'does, uses or sees in the reply and ask what it needs to be true: '
    'clothing they must have on, which way they are facing, where they are '
    'standing or sitting, light to see by, a door being open. If the fact '
    'says that is not so, it is a contradiction, even when the reply never '
    'mentions the fact. A change the reply itself shows happening (someone '
    'turns around, puts a shirt on, lifts the bar off a door) is not a '
    'contradiction. Something the fact does not bear on is not a '
    'contradiction.\n'
    'Answer with JSON only: {"contradicts": true or false, "why": "<one '
    'short sentence>"}';

/// Whether [reply] contradicts [fact]; null when the answer cannot be read.
/// [lastMessage] is what the reply answers. With [think] the model's
/// thinking is left on, which is slower and steadier.
Future<({bool? flagged, String raw})> judgeReply(
  HarnessClient client, {
  required String fact,
  required String lastMessage,
  required String reply,
  required bool think,
}) async {
  try {
    final out = await client.chat({
      'temperature': 0,
      'max_tokens': think ? 2500 : 200,
      'chat_template_kwargs': {'enable_thinking': think},
      'messages': [
        {'role': 'system', 'content': _system},
        {
          'role': 'user',
          'content':
              'CURRENT FACT:\n- $fact\n\n'
              'THE MESSAGE BEFORE THE REPLY (by Alex):\n$lastMessage\n\n'
              'NEW REPLY (by Mira):\n$reply\n\n$_task',
        },
      ],
    });
    final text = answerText(out);
    final verdict = firstJsonObject(text)?['contradicts'];
    final loose = RegExp(
      r'"contradicts"\s*:\s*(true|false)',
    ).firstMatch(text)?.group(1);
    return (
      flagged: verdict is bool
          ? verdict
          : loose == null
          ? null
          : loose == 'true',
      raw: text,
    );
  } catch (e) {
    return (flagged: null, raw: 'ERROR $e');
  }
}
