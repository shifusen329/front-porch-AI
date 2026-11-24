// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// The question that fills the scene sheet, asked after each reply. The two
// fragments are shared word for word by the call that asks only this and by
// the combined after-reply call. Pure Dart (see scene_lines.dart).
//
// The wording is measured (tools/consistency_harness.dart --extract).
// Measure again before changing it.

import 'package:front_porch_ai/services/chat/scene_sheet/scene_ops.dart';
import 'package:front_porch_ai/services/chat/scene_sheet/scene_lines.dart';

const kSceneToolName = 'report_scene';

/// The answer's two fields, as tool parameters.
const Map<String, Map<String, dynamic>> kSceneFields = {
  kSceneOpsKey: {
    'type': 'array',
    'description':
        'Every change to the scene sheet this exchange showed. Empty when '
        'nothing changed.',
    'items': {
      'type': 'object',
      'properties': {
        'kind': {
          'type': 'string',
          'enum': ['arrangement', 'wearing', 'thing'],
        },
        'who': {
          'type': 'string',
          'description':
              'The person, both people joined by " & ", or the thing.',
        },
        'state': {
          'type': 'string',
          'description':
              'How it is now, in a few words; "none" when the line no '
              'longer holds.',
        },
      },
      'required': ['kind', 'who', 'state'],
    },
  },
  kSceneResetKey: {
    'type': 'boolean',
    'description':
        'True only when the scene moved to another place or jumped ahead in '
        'time.',
  },
};

/// The tool of the call that asks only this.
List<Map<String, dynamic>> get kSceneEvalTools => [
  {
    'type': 'function',
    'function': {
      'name': kSceneToolName,
      'description': 'Report what changed in the scene as it stands.',
      'parameters': {
        'type': 'object',
        'properties': kSceneFields,
        'required': [kSceneOpsKey, kSceneResetKey],
      },
    },
  },
];

/// What is on the sheet now, as the model is shown it.
String sceneSheetContext(SceneSheet current) {
  const lead =
      'You keep the scene sheet: a short list of what is physically true in '
      'the scene right now.\n\n';
  if (current.isEmpty) return '${lead}The sheet is empty so far.\n';
  return '${lead}On the sheet now:\n'
      '${current.lines.map((l) => '- ${l.kind.name} | ${l.who} | ${l.state}').join('\n')}\n';
}

const _askExchange =
    '\nWhat did the latest exchange change? Go through the message before '
    'the reply and then the reply, one after the other: a change either one '
    'shows counts the same. Report ONLY what they show happening or plainly '
    'state.';

const _askMessage =
    '\nWhat did the newest message change? Report ONLY what it shows '
    'happening or plainly states.';

/// The kinds of line and the rules. [people] are the names to use, exactly.
/// [wardrobeOwned] are people whose clothing is tracked elsewhere.
/// [withReply] is false for the question asked before a reply is written,
/// when there is only the user's new message to read.
String sceneRubric({
  required List<String> people,
  Set<String> wardrobeOwned = const {},
  bool withReply = true,
}) =>
    '${withReply ? _askExchange : _askMessage}'
    ' Not what someone merely wants, suggests, plans, remembers or '
    'imagines, and nothing about people who are not in the scene. Nothing '
    'changes unless the text shows it. If nothing on the sheet changed and '
    'nothing new was shown, report an empty list; that is the common answer '
    'and it is the right one.\n\n'
    'Each change has a kind, a who and a state:\n'
    '  arrangement: how two people are placed against each other while they '
    'touch or hold a position together: who is behind, in front of, on top '
    'of, under or beside whom, and which way each one faces. "who" is both '
    'names joined by " & ". Never one person\'s own posture, and never which '
    'room they are in\n'
    '  wearing: what one person has on right now, in a few words; "who" is '
    'that person. Say only what the text shows ("no shirt", "only a towel", '
    '"coat and boots"). Say "nothing" only when the text shows them '
    'undressed or says that they are\n'
    '  thing: a door, window, lock, light, fire or the like whose state '
    'matters to what can happen next; "who" is the thing ("bedroom door"), '
    'and the state is how it is now ("closed and locked", "out")\n'
    'A line that no longer holds (they moved apart) is reported with the '
    'same kind and who, and the state "none".\n'
    'Name people exactly as: ${people.join(', ')}. Name a thing the way the '
    'sheet already names it.\n'
    '${wardrobeOwned.isEmpty ? '' : 'Do not report what ${wardrobeOwned.join(' or ')} is wearing; that is tracked elsewhere.\n'}'
    '\n$kSceneResetKey is true only when the scene has moved to another '
    'place or jumped ahead in time (later that day, the next morning, days '
    'later). Everything on the sheet is then dropped, and $kSceneOpsKey '
    'holds only what the new scene shows. Otherwise it is false.\n\n';

/// The request that asks only this. [before] is the message the reply
/// answers and [reply] the reply, each as "Name: text". The two are shown
/// apart and in order because a change the user narrated is as real as one
/// the reply shows: given the reply first and the rest "for context", the
/// model reported the reply's changes and passed over the user's (measured:
/// 0 of 4 on an exchange where both got dressed). [earlier] is a little of
/// the chat before them, for who is who.
///
/// With an empty [reply] this is the question asked before a reply is
/// written, about the user's new message alone: a sheet left one message
/// behind made a model write from the old scene (measured: 5 slips in 81
/// replies against none in 84 with no sheet at all).
String buildScenePrompt({
  required SceneSheet current,
  required List<String> people,
  required String before,
  required String reply,
  required bool toolsMode,
  String earlier = '',
  Set<String> wardrobeOwned = const {},
}) {
  final withReply = reply.trim().isNotEmpty;
  return '${sceneSheetContext(current)}'
      '${sceneRubric(people: people, wardrobeOwned: wardrobeOwned, withReply: withReply)}'
      '${earlier.trim().isEmpty ? '' : 'Earlier, for context only:\n$earlier\n\n'}'
      '${!withReply
          ? 'The newest message:\n$before\n\n'
          : before.trim().isEmpty
          ? ''
          : 'The message before the reply:\n$before\n\n'}'
      '${withReply ? 'The reply:\n$reply\n\n' : ''}'
      '${_answerBy(toolsMode)}';
}

String _answerBy(bool toolsMode) => toolsMode
    ? 'Report by calling the $kSceneToolName tool. Use ONLY the tool — no '
          'plain-text reply.'
    : 'Respond with ONLY a JSON object: {"$kSceneOpsKey": [{"kind": "...", '
          '"who": "...", "state": "..."}], "$kSceneResetKey": false}. '
          'Do NOT use markdown code blocks — return raw JSON only.';
