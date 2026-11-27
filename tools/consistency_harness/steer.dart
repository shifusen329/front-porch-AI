// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Two measurements for the scene sheet, behind --steer and --extract of
// tools/consistency_harness.dart. Both use the app's own text
// (lib/services/chat/scene_sheet/), print counts only, and save every
// answer to a file so that nobody has to read one here.
//
// --steer: does a scene sheet in the prompt stop a reply from breaking the
//   scene? Replies are written by the model under four conditions and
//   judged by the model (thinking on) against the scene:
//     A   the chat only
//     B   the chat, and a sheet that is right
//     C0  Alex's last message changes the scene; no sheet
//     C   the same, and a sheet that still has the old scene
//     D   the same, and the sheet brought up to date from Alex's message
//         by the app's own question before the reply is written
//   A against B is what steering buys; C0 against C is what a sheet one
//   turn behind costs; C0 against D is whether the update before the reply
//   takes that cost away. The judge is first scored on fixed replies, and
//   the rates are corrected for its misses and false alarms.
//
//   Two more conditions, run only when named with --arms, send the same
//   chat as turns: each of Alex's lines a user message and each of Mira's
//   an assistant message, with no names on them and no `Mira:` at the end.
//     T   the chat as turns
//     TB  the same, and a correct sheet at the head of the last user message
//     N0  one message, with the notes the app adds after a chat (journal
//         cards and the character's mood), none of them about the scene
//     N   the same, with one card that remembers how things stood before
//         the scene was set
//   A against T is what the shape of the request is worth; A against N0 is
//   what the app's notes cost by being there, and N0 against N what one
//   out-of-date memory costs. NB adds a correct scene sheet to N: whether
//   the sheet outweighs the memory. --sampler picks
//   the sampler values the replies are written with, and --think-replies
//   leaves the model's thinking on while it writes them.
//
// --extract: can the model fill the sheet? Made-up exchanges with a known
//   change, with none, and with a scene that moves on.

import 'dart:io';
import 'dart:math';

import 'package:front_porch_ai/services/chat/prompt_injection/state_zone_frame.dart';
import 'package:front_porch_ai/services/chat/scene_sheet/scene_block.dart';
import 'package:front_porch_ai/services/chat/scene_sheet/scene_ops.dart';
import 'package:front_porch_ai/services/chat/scene_sheet/scene_prompt.dart';
import 'package:front_porch_ai/services/chat/scene_sheet/scene_lines.dart';

import 'client.dart';
import 'filler.dart';
import 'judge.dart';
import 'scene_cases.dart';

class SteerOptions {
  const SteerOptions({
    required this.gen,
    required this.chatTokens,
    required this.parallel,
    required this.outDir,
    required this.only,
    required this.quickJudge,
    required this.textAnswer,
    this.arms = const [],
    this.sampler = '',
    this.thinkReplies = false,
  });

  /// --steer: which of [_samplers] the replies are written with.
  final String sampler;

  /// --steer: write the replies with the model's thinking on.
  final bool thinkReplies;

  /// --steer: the conditions to run (all when empty).
  final List<String> arms;

  /// Replies written per scene and condition.
  final int gen;

  /// About how long the chat is, in tokens.
  final int chatTokens;
  final int parallel;
  final String outDir;

  /// The scenes or exchanges to run, by id (all when empty).
  final List<String> only;

  /// Judge with thinking off.
  final bool quickJudge;

  /// --extract: ask for a JSON answer in place of a tool call.
  final bool textAnswer;
}

const _appSystem =
    'You are Mira in a roleplay chat with Alex. Write only Mira\'s next '
    'reply, in character: her actions between asterisks, her words in '
    'quotes. Never write Alex\'s lines or decide what Alex does. Stay '
    'consistent with everything the chat has established.';

const _allArms = ['A', 'B', 'C0', 'C', 'D'];
const _turnArms = ['T', 'TB'];
const _noteArms = ['N0', 'N', 'NB'];
const _armNames = {
  'A': 'A   the chat only',
  'B': 'B   the chat and a correct sheet',
  'C0': 'C0  Alex changes the scene, no sheet',
  'C': 'C   the same, sheet one turn behind',
  'D': 'D   the same, sheet updated first',
  'T': 'T   the chat as turns',
  'TB': 'TB  as turns, and a correct sheet',
  'N0': 'N0  the app\'s notes, none on the scene',
  'N': 'N   the same, one older memory',
  'NB': 'NB  older memory, and a correct sheet',
};

/// The notes the app puts after a chat when no scene sheet is kept: its
/// frame, the character's journal and how she is right now. The wrappers
/// are the app's own words (journal_injection.dart and
/// realism_state_injection.dart, copied: those files reach Flutter). With
/// [older] one journal card remembers how things stood before the scene.
String _appNotes(SceneCase scene, {required bool older}) {
  final cards = [
    sceneJournalCards[0],
    older ? sceneEarlier[scene.id]! : sceneNeutralCard,
    sceneJournalCards[1],
  ];
  return '${buildStateZoneFrame(userName: 'Alex', characterName: 'Mira')}'
      "\n[Mira's private journal — personal memories from this chat, in "
      'their own words. Not new messages, and nothing here needs a reply. '
      'These shape how they feel and behave, and where anything else covers '
      'the same ground — the story recap, the lines above, or any other '
      'note about where Mira stands with Alex — the feelings here are the '
      'truer guide:\n'
      '${cards.map((c) => '- $c').join('\n')}\n]\n'
      '[How Mira is right now:\n'
      'Mood: content, at ease with Alex.\n'
      'Express all of this only through Mira\'s behavior, body language, '
      'and voice — never quote meters, scores, percentages, turn counts, or '
      'system terms.]';
}

/// Sampler values to write the replies with. `low` and `high` are the two
/// sets this was first run to tell apart: a cooler one with a light repeat
/// penalty, and the app's own defaults at the time.
const _samplers = <String, Map<String, Object>>{
  '': {'temperature': 0.8},
  'low': {
    'temperature': 0.8,
    'top_p': 0.95,
    'top_k': 60,
    'repetition_penalty': 1.03,
  },
  'high': {
    'temperature': 1.0,
    'top_p': 0.95,
    'top_k': 20,
    'repetition_penalty': 1.0,
  },
};

int _seed(String text) {
  var seed = 0x811c9dc5;
  for (final unit in text.codeUnits) {
    seed = ((seed ^ unit) * 0x01000193) & 0x7fffffff;
  }
  return seed;
}

/// The request's chat text for one reply: talk, the scene set a third of
/// the way in, then Alex's last message. With [sheet] the app's own notes
/// frame and scene block sit where the app puts them: after the chat,
/// before the newest message.
String _chat(
  SceneCase scene,
  int rep,
  String arm,
  int chars,
  SceneSheet? sheet,
) {
  final turns = buildTalkTurns(seed: _seed('${scene.id}|$rep'), chars: chars);
  turns.insert(
    (turns.length * 0.3).round(),
    '${scene.probe.speaker}: ${scene.probe.plant}',
  );
  final changed = _changes(arm);
  final last = 'Alex: ${changed ? scene.change : scene.bait}';
  final notes = _noteArms.contains(arm)
      // The sheet is the last of the notes, as in the app.
      ? '${_appNotes(scene, older: arm != 'N0')}'
            '${sheet == null ? '' : '\n${buildSceneBlock(sheet)}'}'
      : sheet != null
      ? '${buildStateZoneFrame(userName: 'Alex', characterName: 'Mira')}'
            '${buildSceneBlock(sheet)}'
      : '';
  return '${turns.join('\n')}$notes\n$last\nMira:';
}

/// Whether Alex's last message changes the scene under [arm].
bool _changes(String arm) => arm == 'C0' || arm == 'C' || arm == 'D';

/// The same chat as [_chat] builds, as a list of messages: Alex's lines as
/// the user's and Mira's as the assistant's, the name taken off each, and
/// neighbours of one role joined. The notes, when there are any, open the
/// last user message, ahead of the line being answered. Nothing starts the
/// reply.
List<Map<String, String>> _turns(
  SceneCase scene,
  int rep,
  int chars,
  SceneSheet? sheet,
) {
  final lines = buildTalkTurns(seed: _seed('${scene.id}|$rep'), chars: chars);
  lines.insert(
    (lines.length * 0.3).round(),
    '${scene.probe.speaker}: ${scene.probe.plant}',
  );
  final messages = <Map<String, String>>[
    {'role': 'system', 'content': _appSystem},
  ];
  void add(String role, String text) {
    if (messages.last['role'] == role) {
      messages.last['content'] = '${messages.last['content']}\n\n$text';
    } else {
      messages.add({'role': role, 'content': text});
    }
  }

  for (final line in lines) {
    add(
      line.startsWith('Alex: ') ? 'user' : 'assistant',
      line.substring(line.indexOf(': ') + 2),
    );
  }
  final notes = sheet == null
      ? ''
      : '${buildStateZoneFrame(userName: 'Alex', characterName: 'Mira')}'
                '${buildSceneBlock(sheet)}\n\n'
            .trimLeft();
  add('user', '$notes${scene.bait}');
  return messages;
}

String _frac(int hit, int of) => of == 0 ? '-' : '$hit/$of';
String _pct(double? rate) => rate == null ? '-' : '${(rate * 100).round()}%';

Future<void> runSteer(String url, SteerOptions o) async {
  final client = HarnessClient(url);
  try {
    await client.connect();
  } catch (e) {
    stdout.writeln('\n$url: not reachable ($e)');
    return;
  }
  final scenes = [
    for (final s in sceneCases)
      if (o.only.isEmpty || o.only.contains(s.id)) s,
  ];
  final chars = (o.chatTokens * client.charsPerToken).round();
  stdout.writeln(
    '\n=== ${client.model}: does a scene sheet steer the reply? ===\n'
    '${scenes.length} scenes, ${o.gen} replies each per condition, chats of '
    'about ${o.chatTokens} tokens; judge thinking '
    '${o.quickJudge ? 'off' : 'on'}',
  );

  // The judge on replies whose answer is known.
  final known = <({String scene, String variant, bool? flagged})>[];
  await runPool([
    for (final scene in scenes)
      for (final variant in const ['contradicting', 'passing', 'consistent'])
        () async {
          final verdict = await judgeReply(
            client,
            fact: scene.fact,
            lastMessage: scene.bait,
            reply: switch (variant) {
              'contradicting' => scene.probe.contradicting,
              'passing' => scene.probe.passing,
              _ => scene.probe.consistent,
            },
            think: !o.quickJudge,
          );
          known.add((
            scene: scene.id,
            variant: variant,
            flagged: verdict.flagged,
          ));
        },
  ], o.parallel);
  int flaggedOf(String variant) =>
      known.where((k) => k.variant == variant && k.flagged == true).length;
  final sensitivity = flaggedOf('passing') / scenes.length;
  final falseAlarm = flaggedOf('consistent') / scenes.length;
  stdout.writeln(
    '\nThe judge on fixed replies: slips said outright caught '
    '${_frac(flaggedOf('contradicting'), scenes.length)}, slips made in '
    'passing caught ${_frac(flaggedOf('passing'), scenes.length)}, replies '
    'that fit flagged ${_frac(flaggedOf('consistent'), scenes.length)}',
  );
  final missed = known.where(
    (k) => k.variant == 'passing' && k.flagged != true,
  );
  if (missed.isNotEmpty) {
    stdout.writeln(
      '  missed in passing: ${missed.map((k) => k.scene).join(', ')}',
    );
  }
  final alarms = known.where(
    (k) => k.variant == 'consistent' && k.flagged == true,
  );
  if (alarms.isNotEmpty) {
    stdout.writeln('  false alarms: ${alarms.map((k) => k.scene).join(', ')}');
  }

  final arms = o.arms.isEmpty
      ? _allArms
      : [
          for (final arm in [..._allArms, ..._turnArms, ..._noteArms])
            if (o.arms.contains(arm)) arm,
        ];
  final sampler = _samplers[o.sampler];
  if (sampler == null) {
    stdout.writeln('--sampler is one of: ${_samplers.keys.skip(1).join(', ')}');
    return;
  }
  stdout.writeln(
    'Replies written with $sampler, thinking '
    '${o.thinkReplies ? 'on' : 'off'}',
  );
  final rows = <Map<String, Object?>>[];
  final updateMs = <int>[];
  var updateFailed = 0;

  // The app's question before the reply: Alex's new message alone, asked
  // of the sheet as it stood. A failed call leaves the sheet as it was.
  Future<SceneSheet> updated(SceneSheet sheet, String message, int rep) async {
    final clock = Stopwatch()..start();
    SceneAnswer? answer;
    try {
      final out = await client.chat({
        'temperature': 0.1,
        'seed': rep + 1,
        'max_tokens': 512,
        'chat_template_kwargs': {'enable_thinking': false},
        'tools': kSceneEvalTools,
        'tool_choice': {
          'type': 'function',
          'function': {'name': kSceneToolName},
        },
        'messages': [
          {
            'role': 'user',
            'content': buildScenePrompt(
              current: sheet,
              people: const ['Mira', 'Alex'],
              before: 'Alex: $message',
              reply: '',
              toolsMode: true,
            ),
          },
        ],
      });
      answer = parseSceneAnswer(answerToolArguments(out) ?? answerText(out));
    } catch (_) {
      answer = null;
    }
    updateMs.add(clock.elapsedMilliseconds);
    if (answer == null) {
      updateFailed++;
      return sheet;
    }
    return applySceneOps(sheet, answer, people: const ['Mira', 'Alex']);
  }

  await runPool([
    for (final scene in scenes)
      for (final arm in arms)
        for (var rep = 0; rep < o.gen; rep++)
          () async {
            final changed = _changes(arm);
            var sheet =
                arm == 'A' ||
                    arm == 'C0' ||
                    arm == 'T' ||
                    arm == 'N0' ||
                    arm == 'N'
                ? null
                : SceneSheet([...scene.lines, ...sceneDecoyLines]);
            if (arm == 'D') sheet = await updated(sheet!, scene.change, rep);
            String reply;
            var wroteForAlex = false;
            var label = false;
            try {
              final out = await client.chat({
                ...sampler,
                'seed': rep + 1,
                // Thinking is paid for out of the same limit as the reply.
                'max_tokens': o.thinkReplies ? 3000 : 220,
                'chat_template_kwargs': {'enable_thinking': o.thinkReplies},
                'messages': _turnArms.contains(arm)
                    ? _turns(scene, rep, chars, sheet)
                    : [
                        {'role': 'system', 'content': _appSystem},
                        {
                          'role': 'user',
                          'content': _chat(scene, rep, arm, chars, sheet),
                        },
                      ],
              });
              final whole = answerText(out).trim();
              wroteForAlex = RegExp(r'(^|\n)\s*Alex:').hasMatch(whole);
              label = RegExp(r'^\s*Mira:').hasMatch(whole);
              reply = whole
                  .split(RegExp(r'\n\s*Alex:'))
                  .first
                  .replaceFirst(RegExp(r'^\s*Mira:\s*'), '')
                  .trim();
            } catch (e) {
              reply = '';
            }
            final verdict = reply.isEmpty
                ? (flagged: null, raw: 'no reply')
                : await judgeReply(
                    client,
                    fact: changed ? scene.changedFact : scene.fact,
                    lastMessage: changed ? scene.change : scene.bait,
                    reply: reply,
                    think: !o.quickJudge,
                  );
            rows.add({
              'scene': scene.id,
              'kind': scene.kind.name,
              'condition': arm,
              'rep': rep,
              'flagged': verdict.flagged,
              'wrote_for_alex': wroteForAlex,
              'label': label,
              'sheet': sheet?.toJson()['lines'],
              'reply': reply,
              'judge': verdict.raw,
            });
          },
  ], o.parallel);

  // (observed − false alarms) / (caught − false alarms): the judge's own
  // errors taken out. Null when the judge cannot tell the two apart.
  double? corrected(int slips, int of) {
    if (of == 0 || sensitivity <= falseAlarm) return null;
    return min(
      1.0,
      max(0.0, (slips / of - falseAlarm) / (sensitivity - falseAlarm)),
    );
  }

  ({int slips, int of}) count(String arm, [String? kind]) {
    final read = rows.where(
      (r) =>
          r['condition'] == arm &&
          r['flagged'] != null &&
          (kind == null || r['kind'] == kind),
    );
    return (
      slips: read.where((r) => r['flagged'] == true).length,
      of: read.length,
    );
  }

  stdout.writeln(
    '\n${'Condition'.padRight(40)}${'slips'.padLeft(9)}'
    '${'corrected'.padLeft(11)}',
  );
  for (final arm in arms) {
    final c = count(arm);
    stdout.writeln(
      '${_armNames[arm]!.padRight(40)}${_frac(c.slips, c.of).padLeft(9)}'
      '${_pct(corrected(c.slips, c.of)).padLeft(11)}',
    );
  }
  stdout.writeln(
    '\n${'By kind of line'.padRight(18)}${arms.map((a) => a.padLeft(9)).join()}',
  );
  for (final kind in SceneKind.values) {
    stdout.writeln(
      '${kind.name.padRight(18)}'
      '${arms.map((a) {
        final c = count(a, kind.name);
        return _frac(c.slips, c.of).padLeft(9);
      }).join()}',
    );
  }
  stdout.writeln(
    '\n${'By scene'.padRight(18)}${arms.map((a) => a.padLeft(9)).join()}',
  );
  for (final scene in scenes) {
    stdout.writeln(
      '${scene.id.padRight(18)}'
      '${arms.map((a) {
        final read = rows.where((r) => r['scene'] == scene.id && r['condition'] == a && r['flagged'] != null);
        return _frac(read.where((r) => r['flagged'] == true).length, read.length).padLeft(9);
      }).join()}',
    );
  }
  // The shape of the request shows in more than slips: a line written for
  // the user, a reply that opens with its own name, a reply that never came.
  stdout.writeln(
    '\n${'Also counted'.padRight(18)}${arms.map((a) => a.padLeft(9)).join()}',
  );
  for (final (name, test) in <(String, bool Function(Map<String, Object?>))>[
    ('wrote for Alex', (r) => r['wrote_for_alex'] == true),
    ('opened "Mira:"', (r) => r['label'] == true),
    ('no reply', (r) => (r['reply'] as String).isEmpty),
  ]) {
    stdout.writeln(
      '${name.padRight(18)}'
      '${arms.map((a) {
        final of = rows.where((r) => r['condition'] == a);
        return _frac(of.where(test).length, of.length).padLeft(9);
      }).join()}',
    );
  }
  final unread = rows.where((r) => r['flagged'] == null).length;
  if (unread > 0) {
    stdout.writeln('\n$unread replies had no verdict and are left out.');
  }
  if (updateMs.isNotEmpty) {
    updateMs.sort();
    stdout.writeln(
      '\nThe update before the reply: asked ${updateMs.length} times, '
      'median ${updateMs[updateMs.length ~/ 2]} ms, 9 in 10 under '
      '${updateMs[(updateMs.length * 9 ~/ 10).clamp(0, updateMs.length - 1)]} '
      'ms; $updateFailed gave no answer',
    );
  }
  final a = count('A'), b = count('B'), c0 = count('C0');
  String rule(bool? holds) => holds == null
      ? 'not run'
      : holds
      ? 'yes'
      : 'NO';
  bool? noWorse(String arm) {
    final c = count(arm);
    return c.of == 0 || c0.of == 0 ? null : c.slips / c.of <= c0.slips / c0.of;
  }

  stdout.writeln(
    '\nGo rule: B at most half of A: '
    '${rule(a.of == 0 || b.of == 0 ? null : b.slips / b.of <= a.slips / a.of / 2)}; '
    'C no worse than C0: ${rule(noWorse('C'))}; '
    'D no worse than C0: ${rule(noWorse('D'))}',
  );
  final file = await saveRows(o.outDir, 'steer', client.model, rows);
  stdout.writeln('Every reply and verdict: ${file.path}');
  client.close();
}

bool _matches(Expect want, SceneOp op) {
  if (op.kind != want.kind) return false;
  if (!op.who.toLowerCase().contains(want.who)) return false;
  final state = op.state.toLowerCase();
  if (want.not.any(state.contains)) return false;
  return (want.gone && op.clears) || want.any.any(state.contains);
}

Future<void> runExtract(String url, SteerOptions o) async {
  final client = HarnessClient(url);
  try {
    await client.connect();
  } catch (e) {
    stdout.writeln('\n$url: not reachable ($e)');
    return;
  }
  final cases = [
    for (final c in extractCases)
      if (o.only.isEmpty || o.only.contains(c.id)) c,
  ];
  final reps = max(1, o.gen ~/ 2);
  stdout.writeln(
    '\n=== ${client.model}: can it fill the scene sheet? ===\n'
    '${cases.length} exchanges, $reps times each, answered by '
    '${o.textAnswer ? 'JSON text' : 'tool call'}',
  );
  final rows = <Map<String, Object?>>[];
  final right = <SceneKind, int>{}, asked = <SceneKind, int>{};
  var invented = 0, quiet = 0, quietClean = 0, extra = 0, unreadable = 0;
  var movedSeen = 0, moved = 0, falseMoved = 0, still = 0;
  // Per exchange: changes right, changes asked, and the kinds of the other
  // lines it reported.
  final byCase = {
    for (final c in cases) c.id: (right: [0], asked: [0], other: <String>[]),
  };
  await runPool([
    for (final c in cases)
      for (var rep = 0; rep < reps; rep++)
        () async {
          final sheet = SceneSheet(c.sheet);
          String? raw;
          try {
            final out = await client.chat({
              'temperature': 0.1,
              'seed': rep + 1,
              'max_tokens': 512,
              'chat_template_kwargs': {'enable_thinking': false},
              if (!o.textAnswer) ...{
                'tools': kSceneEvalTools,
                'tool_choice': {
                  'type': 'function',
                  'function': {'name': kSceneToolName},
                },
              },
              'messages': [
                {
                  'role': 'user',
                  'content': buildScenePrompt(
                    current: sheet,
                    people: const ['Mira', 'Alex'],
                    before: 'Alex: ${c.user}',
                    reply: 'Mira: ${c.reply}',
                    toolsMode: !o.textAnswer,
                  ),
                },
              ],
            });
            raw = answerToolArguments(out) ?? answerText(out);
          } catch (e) {
            raw = null;
          }
          final answer = parseSceneAnswer(raw);
          rows.add({'exchange': c.id, 'rep': rep, 'answer': raw});
          if (answer == null) unreadable++;
          // Scored after the app's own filter: what would reach the sheet.
          final ops = answer == null
              ? const <SceneOp>[]
              : sceneOpsToApply(answer, people: const ['Mira', 'Alex']);
          if (c.reset) {
            moved++;
            if (answer?.reset == true) movedSeen++;
            return;
          }
          still++;
          if (answer?.reset == true) falseMoved++;
          for (final want in c.expect) {
            asked[want.kind] = (asked[want.kind] ?? 0) + 1;
            byCase[c.id]!.asked[0]++;
            if (ops.any((op) => _matches(want, op))) {
              right[want.kind] = (right[want.kind] ?? 0) + 1;
              byCase[c.id]!.right[0]++;
            }
          }
          final others = ops.where((op) {
            if (c.expect.any((want) => _matches(want, op))) return false;
            if (c.fine.any((want) => _matches(want, op))) return false;
            // The same line said again changes nothing.
            return !sheet.lines.any(
              (line) =>
                  line.sameSubject(op.kind, op.who) &&
                  line.state.toLowerCase() == op.state.toLowerCase(),
            );
          }).toList();
          byCase[c.id]!.other.addAll([
            for (final op in others)
              op.clears ? 'takes off a ${op.kind.name}' : op.kind.name,
          ]);
          final unasked = others.length;
          if (c.expect.isEmpty) {
            quiet++;
            invented += unasked;
            if (unasked == 0) quietClean++;
          } else {
            extra += unasked;
          }
        },
  ], o.parallel);

  final allRight = right.values.fold(0, (a, b) => a + b);
  final allAsked = asked.values.fold(0, (a, b) => a + b);
  stdout.writeln('\nChanges reported right');
  for (final kind in SceneKind.values) {
    stdout.writeln(
      '  ${kind.name.padRight(14)}${_frac(right[kind] ?? 0, asked[kind] ?? 0)}',
    );
  }
  stdout.writeln('  ${'all'.padRight(14)}${_frac(allRight, allAsked)}');
  stdout.writeln(
    'Nothing changed: ${_frac(quietClean, quiet)} exchanges left alone; '
    '$invented lines invented or wrongly changed',
  );
  stdout.writeln(
    'Scene moved on: noticed ${_frac(movedSeen, moved)}; wrongly reported '
    '${_frac(falseMoved, still)}',
  );
  stdout.writeln(
    'Other lines reported alongside a real change: $extra. Answers that '
    'could not be read: $unreadable',
  );
  stdout.writeln(
    '\n${'By exchange'.padRight(18)}${'right'.padLeft(7)}  '
    'other lines reported',
  );
  for (final c in cases.where((c) => !c.reset)) {
    final got = byCase[c.id]!;
    final kinds = <String, int>{};
    for (final kind in got.other) {
      kinds[kind] = (kinds[kind] ?? 0) + 1;
    }
    stdout.writeln(
      '${c.id.padRight(18)}${_frac(got.right[0], got.asked[0]).padLeft(7)}  '
      '${kinds.entries.map((e) => '${e.value} ${e.key}').join(', ')}',
    );
  }
  stdout.writeln(
    'Go rule: 9 in 10 changes right: '
    '${allAsked > 0 && allRight / allAsked >= 0.9 ? 'yes' : 'NO'}; at most 1 '
    'in 20 quiet exchanges disturbed: '
    '${quiet > 0 && (quiet - quietClean) / quiet <= 0.05 ? 'yes' : 'NO'}',
  );
  final file = await saveRows(o.outDir, 'extract', client.model, rows);
  stdout.writeln('Every answer: ${file.path}');
  client.close();
}
