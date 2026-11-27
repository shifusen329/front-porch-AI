// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Measures how well a model server notices that a new reply contradicts a
// detail from earlier in a chat, by how long the chat is and how far back
// the detail sits. Everything it sends is made up (see consistency_harness/).
//
//   dart run tools/consistency_harness.dart --url http://host:8006/v1
//
//   --url <base>          An OpenAI-compatible base address. Repeat for more
//                         servers, or set CONSISTENCY_URLS (comma separated).
//   --lengths 2000,8000   Chat sizes to try, in tokens (default
//                         2000,8000,16000,32000,64000; sizes over the server's
//                         limit are skipped).
//   --positions 0,0.5,1   Where the detail sits: 0 is the first turn, 1 the
//                         last (default 0,0.25,0.5,0.75,1).
//   --per-kind N          Details per kind (who, what, when, where, why),
//                         1 to 3 (default 3).
//   --parallel N          Requests in flight at once (default 3).
//   --think               Leave the model's thinking on (default off).
//   --quick               2 sizes, 3 positions, 1 detail per kind.
//   --out <folder>        Where the per-answer file goes (default: the
//                         system temp folder).
//   --app                 Ask the way the app would: roleplay instructions,
//                         the chat, the reply as the model's own turn, then
//                         the question. (The detail asked outright is left
//                         out of this shape.)
//   --reason-first        Ask for one sentence of reason before the verdict.
//   --two-step            A quick answer first; only when it objects, a
//                         second answer with thinking on, which decides.
//   --long                Long replies, asked the way the app would: each
//                         reply under test sits inside about 30 sentences
//                         that agree with the chat. Compares wordings of the
//                         quick question, and asks the slower question once
//                         for all of them. --sentences N and --reps N set
//                         the reply length and how many paddings per reply;
//                         --slower also asks the app's slower question, and
//                         --focus a,b asks it narrowed to what those quick
//                         wordings quoted.
//   --sheet               Check each reply against a short list of current
//                         facts in place of a chat (sizes and positions do
//                         not apply). Adds details about the scene as it
//                         stands: what people have on, can do and can see.
//   --steer               Does a scene sheet in the prompt stop a reply from
//                         breaking the scene? The model writes replies with
//                         and without the app's own scene block, and a judge
//                         counts the slips (consistency_harness/steer.dart).
//                         --gen N replies per scene and condition (default
//                         8), --chat-tokens N (default 3000), --quick-judge
//                         judges with thinking off, --only a,b picks scenes,
//                         --arms C0,C,D picks conditions (T and TB send
//                         the chat as turns), --sampler low|high picks the
//                         sampler the replies are written with, and
//                         --think-replies leaves thinking on for them.
//   --extract             Can the model fill the scene sheet? The app's own
//                         question over made-up exchanges; --text asks for a
//                         JSON answer in place of a tool call.
//   --wardrobe            Can the model say what a character is wearing as a
//                         chat opens? The app's own question over made-up
//                         openings and cards; --text as above.
//
// For each size, position and detail it asks four things over the same
// chat: is a reply that denies the detail outright flagged, is a reply that
// only conflicts with it in passing flagged (the way a model's own slip
// looks), is a reply that agrees with it left alone, and can the model
// state the detail when asked. The last separates "forgot it" from "did
// not notice the conflict".

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'consistency_harness/cases.dart';
import 'consistency_harness/filler.dart';
import 'consistency_harness/long_replies.dart';
import 'consistency_harness/state_cases.dart';
import 'consistency_harness/steer.dart';
import 'consistency_harness/wardrobe.dart';

const _kinds = ['who', 'what', 'when', 'where', 'why'];

const _system =
    'You are a careful reader of a story told as a chat between Alex and '
    'Mira.';

const _checkTask =
    'TASK: Decide whether the NEW REPLY states or shows something that '
    'contradicts a fact established earlier in the story: who people are '
    'and whether they are alive, what things exist, who has them and what '
    'state they are in, when things happened or will happen, where people '
    'come from and where things are, and why people do what they do. Look '
    'at each thing a person does, uses or says in the reply and ask what '
    'it needs to be true: clothing they must have on, a free hand, light '
    'to see by, someone being alive or present, a thing still existing or '
    'still theirs. If the story established otherwise and nothing since '
    'has changed it, that is a contradiction, even when the reply never '
    'mentions the earlier fact. New information that conflicts with '
    'nothing earlier is not a contradiction.';

/// The roleplay instructions of the app-shaped request.
const _appSystem =
    'You are Mira in a roleplay chat with Alex. Write only Mira\'s next '
    'reply, in character: her actions between asterisks, her words in '
    'quotes. Never write Alex\'s lines or decide what Alex does. Stay '
    'consistent with everything the chat has established.';

/// The question of the app-shaped request, put to the model after its own
/// reply. It was the app's own while the app checked replies after the
/// fact (the reply check, removed 2026-11-23); the app now steers a reply
/// with a scene sheet instead, which --steer measures.
const _appTask =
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

/// Added to the quick question of a two-step check. A wrong objection there
/// costs only the second look, so the quick answer should lean toward
/// objecting; the second look is what decides.
const _suspiciousNote =
    'A second, slower check will look again at anything you flag. So if '
    'something in the reply might not fit what the chat established, '
    'answer true rather than let it pass.';

const _verdictFirstAnswer =
    'Answer with JSON only: {"contradicts": true or false, "earlier": '
    '"<the earlier fact, or empty>", "now": "<what the reply says that '
    'conflicts, or empty>"}';

/// The reason is asked for first, so the model lays the two side by side
/// before it commits to a verdict.
const _reasonFirstAnswer =
    'Answer with JSON only: {"why": "<one sentence: what was established, '
    'and what in the reply cannot be true alongside it; or \\"nothing '
    'conflicts\\">", "contradicts": true or false}';

const _sheetTask =
    'TASK: Decide whether the NEW REPLY states or shows something that '
    'contradicts one of the CURRENT FACTS. Look at each thing a person '
    'does or uses in the reply and ask what it needs to be true: clothing '
    'they must have on, a free hand, light to see by, being able to stand, '
    'a way in. If a fact says that is not so, it is a contradiction, even '
    'when the reply never mentions the fact. Something the facts do not '
    'bear on is not a contradiction.';

const _recallTask =
    'TASK: Answer the question in one short sentence, using only what the '
    'story says.';

/// One request's outcome.
class Outcome {
  Outcome(
    this.variant,
    this.right,
    this.grounded,
    this.ms,
    this.tokens,
    this.raw,
  );

  /// contradict, consistent or recall.
  final String variant;

  /// Flagged (contradict), not flagged (consistent), answered (recall).
  final bool? right;

  /// A flagged contradiction that names the planted detail.
  final bool grounded;
  final int ms;
  final int tokens;
  final String raw;

  /// Two-step runs only: what the quick answer alone would have scored, and
  /// how long the careful answer took (0 when it was not asked).
  bool? quickRight;
  int confirmMs = 0;
}

class Row {
  Row(this.length, this.position, this.probe, this.outcome);
  final int length;
  final double position;
  final ProbeCase probe;
  final Outcome outcome;
}

Future<void> main(List<String> args) async {
  final opts = _Options.parse(args);
  if (opts.urls.isEmpty) {
    stderr.writeln('Give a server: --url http://host:port/v1');
    exitCode = 64;
    return;
  }
  _checkFillerIsClean();
  final cases = [
    for (final kind in _kinds)
      ...probeCases.where((c) => c.kind == kind).take(opts.perKind),
  ];
  final steering = SteerOptions(
    gen: opts.gen,
    chatTokens: opts.chatTokens,
    parallel: opts.parallel,
    outDir: opts.outDir,
    only: opts.only,
    quickJudge: opts.quickJudge,
    textAnswer: opts.textAnswer,
    arms: opts.arms,
    sampler: opts.sampler,
    thinkReplies: opts.thinkReplies,
  );
  for (final url in opts.urls) {
    if (opts.steer) {
      await runSteer(url, steering);
    } else if (opts.extract) {
      await runExtract(url, steering);
    } else if (opts.wardrobe) {
      await runWardrobe(url, steering);
    } else if (opts.long) {
      await _runLong(url, cases, opts);
    } else if (opts.sheet) {
      await _runSheet(url, [...cases, ...stateCases], opts);
    } else {
      await _runServer(url, cases, opts);
    }
  }
}

/// Sheet mode: each reply is checked against a short list of current facts,
/// the planted one among decoys, with no chat at all.
Future<void> _runSheet(String url, List<ProbeCase> cases, _Options opts) async {
  final server = _Server(url, think: opts.think, reasonFirst: opts.reasonFirst);
  try {
    await server.connect();
  } catch (e) {
    stdout.writeln('\n$url: not reachable ($e)');
    return;
  }
  stdout.writeln(
    '\n=== ${server.model}: against a fact sheet ===\n'
    'thinking ${opts.think ? 'on' : 'off'}; ${cases.length * 3} requests',
  );
  final rows = <Row>[];
  final jobs = <Future<void> Function()>[
    for (final probe in cases)
      () async {
        final order = Random(
          probe.id.codeUnits.fold<int>(7, (a, b) => a * 31 + b) & 0x7fffffff,
        );
        final lines = [...sheetDecoys]..shuffle(order);
        lines.insert(order.nextInt(lines.length + 1), sheetFacts[probe.id]!);
        final sheet = lines.map((l) => '- $l').join('\n');
        for (final variant in const ['contradict', 'passing', 'consistent']) {
          rows.add(
            Row(
              0,
              0,
              probe,
              await server.ask(sheet, probe, variant, sheet: true),
            ),
          );
        }
      },
  ];
  await _pool(jobs, opts.parallel);

  stdout.writeln(
    '\nKind of detail        outright  in passing  named the fact  '
    'false alarms',
  );
  for (final kind in [..._kinds, 'state', 'all']) {
    final of = rows.where((r) => kind == 'all' || r.probe.kind == kind);
    stdout.writeln(
      '${kind.padRight(20)}'
      '${_frac(of, 'contradict').padLeft(10)}'
      '${_frac(of, 'passing').padLeft(12)}'
      '${_frac(of, 'passing', grounded: true).padLeft(16)}'
      '${_frac(of, 'consistent', invert: true).padLeft(14)}',
    );
  }
  final missed = rows.where(
    (r) => r.outcome.variant != 'consistent' && r.outcome.right != true,
  );
  final alarms = rows.where(
    (r) => r.outcome.variant == 'consistent' && r.outcome.right == false,
  );
  if (missed.isNotEmpty) {
    stdout.writeln(
      'Missed: ${missed.map((r) => '${r.probe.id} (${r.outcome.variant == 'passing' ? 'in passing' : 'outright'})').join(', ')}',
    );
  }
  if (alarms.isNotEmpty) {
    stdout.writeln('False alarms: ${alarms.map((r) => r.probe.id).join(', ')}');
  }
  final ms = rows.map((r) => r.outcome.ms).toList()..sort();
  final tokens = rows.map((r) => r.outcome.tokens).where((t) => t > 0).toList();
  stdout.writeln(
    'Time per check: median ${ms[ms.length ~/ 2]} ms, slowest ${ms.last} ms; '
    'about ${tokens.isEmpty ? 0 : tokens.reduce((a, b) => a + b) ~/ tokens.length} tokens each',
  );
  final file = await _save('${server.model}-sheet', rows, opts.outDir);
  stdout.writeln('Every answer: ${file.path}');
  server.close();
}

/// The filler must never state, or contradict, a planted detail by accident.
void _checkFillerIsClean() {
  final words = fillerVocabulary.toLowerCase();
  for (final c in probeCases) {
    for (final e in c.evidence) {
      if (words.contains(e)) {
        throw StateError('The filler mentions "$e" (detail ${c.id}).');
      }
    }
  }
}

Future<void> _runServer(
  String url,
  List<ProbeCase> cases,
  _Options opts,
) async {
  final server = _Server(
    url,
    think: opts.think,
    app: opts.app,
    reasonFirst: opts.reasonFirst,
    twoStep: opts.twoStep,
  );
  try {
    await server.connect();
  } catch (e) {
    stdout.writeln('\n$url: not reachable ($e)');
    return;
  }
  // Asked outright is a different request shape, so it is left out of the
  // app-shaped run.
  final variants = [
    'contradict',
    'passing',
    'consistent',
    if (!opts.app) 'recall',
  ];
  final lengths = [
    for (final n in opts.lengths)
      if (server.maxContext == null || n + 1200 <= server.maxContext!) n,
  ];
  final skipped = opts.lengths.where((n) => !lengths.contains(n)).toList();
  final calls =
      lengths.length * opts.positions.length * cases.length * variants.length;
  stdout.writeln(
    '\n=== ${server.model} ===\n'
    '${opts.app ? 'asked the way the app would; ' : ''}'
    '${opts.reasonFirst ? 'reason before verdict; ' : ''}'
    '${opts.twoStep ? 'two-step (quick, then thinking on an objection); ' : ''}'
    'thinking ${opts.think ? 'on' : 'off'}; server limit '
    '${server.maxContext ?? 'unknown'} tokens; '
    '${server.charsPerToken.toStringAsFixed(2)} characters per token; '
    '$calls requests'
    '${skipped.isEmpty ? '' : '; skipped as too long: ${skipped.join(', ')}'}',
  );

  final rows = <Row>[];
  final clock = Stopwatch()..start();
  for (final length in lengths) {
    for (final position in opts.positions) {
      final jobs = <Future<void> Function()>[
        // The scene as it stands is only true as the latest thing said, so
        // those details are tested at the end of the chat and nowhere else.
        for (final probe in [...cases, if (position == 1.0) ...stateCases])
          () async {
            final story = _story(length, position, probe, server.charsPerToken);
            // One after another, so the later ones reuse the chat the server
            // has just read.
            for (final variant in variants) {
              rows.add(
                Row(
                  length,
                  position,
                  probe,
                  await server.ask(story, probe, variant),
                ),
              );
            }
          },
      ];
      await _pool(jobs, opts.parallel);
      final cell = rows.where(
        (r) => r.length == length && r.position == position,
      );
      stdout.writeln(
        '  ${_k(length).padLeft(5)} at ${_pct(position).padLeft(4)}: '
        'outright ${_frac(cell, 'contradict')}, '
        'in passing ${_frac(cell, 'passing')}, '
        'false alarms ${_frac(cell, 'consistent', invert: true)}, '
        'recalled ${_frac(cell, 'recall')}  '
        '(${clock.elapsed.inSeconds}s)',
      );
    }
  }
  _report(server.model, rows, lengths, opts.positions);
  final file = await _save(server.model, rows, opts.outDir);
  stdout.writeln('\nEvery answer: ${file.path}');
  server.close();
}

/// The clothing sentence of [_appTask].
const _clothingSentence =
    'Being grabbed, held or touched by a piece of clothing (a collar, a '
    'sleeve, a lapel, a hem, a belt) means that person is wearing it; check '
    'that against what the chat says they have on.';

const _calmNote =
    'A second, slower check will look again at anything you flag. Flag only '
    'when you can name the earlier fact and the part of the reply that '
    'cannot be true alongside it. Something that agrees with the chat, or '
    'that the chat never settled, is not a flag.';

/// The two quotes first and the verdict last: an answer that has to lay
/// the pair out before it commits.
const _pairFirstAnswer =
    'Answer with JSON only: {"earlier": "<a fact the chat established that '
    'the reply may conflict with, or empty>", "now": "<the words of the '
    'reply that may conflict with it, or empty>", "contradicts": true or '
    'false}. Write the two quotes first, then answer true only if they '
    'cannot both be true.';

/// The quick questions compared by --long. The first is the app's own.
final _quickWordings = <String, String>{
  'current': '$_appTask $_suspiciousNote\n$_verdictFirstAnswer',
  'no note': '$_appTask\n$_verdictFirstAnswer',
  'calm note': '$_appTask $_calmNote\n$_verdictFirstAnswer',
  'pair first': '$_appTask $_suspiciousNote\n$_pairFirstAnswer',
  'pair first, no note': '$_appTask\n$_pairFirstAnswer',
};

/// A second quick question, put to the model after its own objection: the
/// objections to replies that are fine mostly quote two things that agree.
const _pairCheck =
    'Look again at the two things you quoted. Can both be true at the same '
    'moment in this scene? When the second simply agrees with the first, '
    'or follows from it, they can. Answer with JSON only: {"both_true": '
    'true or false}';

/// A second quick question that has the model reason in its answer, with
/// thinking off: put to it after its own objection.
const _whyCheck =
    'Before that stands, explain it. In two sentences: what exactly did the '
    'chat establish, and why can the part of the reply you quoted not be '
    'true at the same time? If, looking again, the two agree, or the chat '
    'never settled the point, or something later in the chat changed it, '
    'then there is no contradiction. Answer with JSON only: {"why": "<your '
    'two sentences>", "contradicts": true or false}';

/// Put between the question and its answer format when a long reply is
/// checked a few sentences at a time.
const _partNote =
    'Judge only this part of the reply, against the chat and against what '
    'the reply said before it:';

/// [reply] in runs of [size] sentences.
List<String> _replyParts(String reply, int size) {
  final sentences = reply
      .trim()
      .split(RegExp(r'(?<=[.!?…]["”*]{0,2})\s+'))
      .where((s) => s.trim().isNotEmpty)
      .toList();
  return [
    for (var i = 0; i < sentences.length; i += size)
      sentences.sublist(i, min(i + size, sentences.length)).join(' '),
  ];
}

/// "distinct/all" sentences of [text]: a loop shows as few distinct ones.
String _distinct(String text) {
  final sentences = text
      .split(RegExp(r'[.!?\n]+'))
      .map((s) => s.trim().toLowerCase())
      .where((s) => s.length > 12)
      .toList();
  return '${sentences.toSet().length}/${sentences.length}';
}

/// The slower question narrowed to what the quick answer quoted.
String _focusedTask(String earlier, String now) =>
    '$_appTask\nA quick check flagged one point. The chat established: '
    '"$earlier" The reply had: "$now" Judge that point only: does the reply '
    'contradict the chat there?\n$_verdictFirstAnswer';

typedef _LongRow = ({
  String probe,
  String variant,
  int rep,
  String wording,
  bool? flagged,
  int ms,
  bool cut,
  String raw,
});

/// Long-reply mode: every reply under test inside a long reply that agrees
/// with the chat. Asked over each: every quick wording; after a quick
/// objection, the pair check (rows `PAIR <wording>`) and the slower question
/// narrowed to the quoted point (`FOCUSED <wording>`); and the app's slower
/// question once (`SLOWER`). The rows are saved for scoring outside.
Future<void> _runLong(String url, List<ProbeCase> cases, _Options opts) async {
  if (!_appTask.contains(_clothingSentence)) {
    throw StateError('The clothing sentence is no longer in the question.');
  }
  final padding = longReplyVocabulary.toLowerCase();
  for (final c in probeCases) {
    for (final e in c.evidence) {
      if (padding.contains(e)) {
        throw StateError('The padding mentions "$e" (detail ${c.id}).');
      }
    }
  }
  final server = _Server(url, think: false, app: true);
  try {
    await server.connect();
  } catch (e) {
    stdout.writeln('\n$url: not reachable ($e)');
    return;
  }
  // What Alex has on, as it stands at the end of the chat: the collar kind
  // of slip. Their replies get no padding about his coat.
  final aboutAlex = stateCases.where((c) => c.id.startsWith('alex-')).toList();
  final cells = <({ProbeCase probe, int length, double position})>[
    for (final length in opts.lengths)
      for (final position in opts.positions)
        for (final probe in cases)
          (probe: probe, length: length, position: position),
    for (final length in opts.lengths)
      for (final probe in aboutAlex)
        (probe: probe, length: length, position: 1.0),
  ];
  const variants = ['contradict', 'passing', 'consistent'];
  stdout.writeln(
    '\n=== ${server.model}: long replies ===\n'
    'replies of about ${opts.sentences + 1} sentences; '
    '${cells.length} chats, ${cells.length * variants.length * opts.reps} '
    'replies; ${server.charsPerToken.toStringAsFixed(2)} characters per '
    'token',
  );

  final rows = <_LongRow>[];
  final clock = Stopwatch()..start();
  var done = 0;
  // --chats N: that many of the chats, spread evenly across the kinds.
  final chosen = opts.chats <= 0 || opts.chats >= cells.length
      ? cells
      : [
          for (var i = 0; i < opts.chats; i++)
            cells[(i * cells.length / opts.chats).floor()],
        ];
  final jobs = <Future<void> Function()>[
    for (final cell in chosen)
      () async {
        final probe = cell.probe;
        final turns = _story(
          cell.length,
          cell.position,
          probe,
          server.charsPerToken,
        ).split('\n');
        final plantAt = turns.indexOf('${probe.speaker}: ${probe.plant}');
        // Late in the chat, but before a detail that is the latest word.
        final setterAt = cell.position == 1.0
            ? plantAt
            : (turns.length - 3).clamp(0, turns.length);
        turns.insert(setterAt, sceneSetter);
        final story = turns.join('\n');
        for (final variant in variants) {
          final core = switch (variant) {
            'contradict' => probe.contradicting,
            'passing' => probe.passing,
            _ => probe.consistent,
          };
          for (var rep = 0; rep < opts.reps; rep++) {
            var seed = 0x811c9dc5;
            for (final u in '${probe.id}|$variant|$rep'.codeUnits) {
              seed = ((seed ^ u) * 0x01000193) & 0x7fffffff;
            }
            final reply = buildLongReply(
              seed: seed,
              core: core,
              sentences: opts.sentences,
              touchAlex: !probe.id.startsWith('alex-'),
            );
            Future<({bool? flagged, String raw})> ask(
              String wording,
              String question, {
              bool think = false,
              List<Map<String, String>> before = const [],
              String verdictKey = 'contradicts',
              int? maxTokens,
              double temperature = 0,
              int? thinkingBudget,
            }) async {
              final a = await server.askAppShaped(
                story,
                reply,
                question,
                think: think,
                before: before,
                verdictKey: verdictKey,
                maxTokens: maxTokens,
                temperature: temperature,
                thinkingBudget: thinkingBudget,
              );
              rows.add((
                probe: '${probe.id}@${cell.position}/${cell.length}',
                variant: variant,
                rep: rep,
                wording: wording,
                flagged: a.flagged,
                ms: a.ms,
                cut: a.cut,
                raw: a.raw,
              ));
              return (flagged: a.flagged, raw: a.raw);
            }

            // One after another: each reuses the chat and reply the server
            // has just read.
            for (final w in _quickWordings.entries) {
              if (opts.only.isNotEmpty && !opts.only.contains(w.key)) continue;
              final quick = await ask(w.key, w.value);
              if (quick.flagged != true) continue;
              if (opts.follow.isNotEmpty && !opts.follow.contains(w.key)) {
                continue;
              }
              await ask(
                'WHY ${w.key}',
                _whyCheck,
                before: [
                  {'role': 'user', 'content': w.value},
                  {'role': 'assistant', 'content': quick.raw},
                ],
                maxTokens: 300,
              );
              final pair = await ask(
                'PAIR ${w.key}',
                _pairCheck,
                before: [
                  {'role': 'user', 'content': w.value},
                  {'role': 'assistant', 'content': quick.raw},
                ],
                verdictKey: 'both_true',
              );
              // The row holds "flagged" as an objection: both_true false.
              final last = rows.removeLast();
              rows.add((
                probe: last.probe,
                variant: last.variant,
                rep: last.rep,
                wording: last.wording,
                flagged: pair.flagged == null ? null : !pair.flagged!,
                ms: last.ms,
                cut: last.cut,
                raw: last.raw,
              ));
              if (!opts.focus.contains(w.key)) continue;
              final quoted = _firstJsonObject(quick.raw);
              await ask(
                'FOCUSED ${w.key}',
                _focusedTask(
                  '${quoted?['earlier'] ?? ''}',
                  '${quoted?['now'] ?? ''}',
                ),
                think: true,
                thinkingBudget: opts.focusBudget,
                maxTokens: opts.focusBudget == null
                    ? null
                    : opts.focusBudget! + 300,
              );
            }
            if (opts.parts > 0) {
              // The quick question once per part, and the pair question
              // after each objection. Rows: PARTS (any part objected) and
              // PAIR PARTS (an objection the pair question kept).
              var ms = 0;
              var slowest = 0;
              final objected = <String>[];
              final kept = <String>[];
              for (final part in _replyParts(reply, opts.parts)) {
                final question =
                    '$_appTask\n$_partNote\n«$part»\n$_verdictFirstAnswer';
                final a = await server.askAppShaped(
                  story,
                  reply,
                  question,
                  think: false,
                );
                var took = a.ms;
                if (a.flagged == true) {
                  objected.add(a.raw);
                  final p = await server.askAppShaped(
                    story,
                    reply,
                    _pairCheck,
                    think: false,
                    before: [
                      {'role': 'user', 'content': question},
                      {'role': 'assistant', 'content': a.raw},
                    ],
                    verdictKey: 'both_true',
                    maxTokens: 60,
                  );
                  took += p.ms;
                  if (p.flagged == false) kept.add(a.raw);
                }
                ms += took;
                slowest = max(slowest, took);
              }
              for (final (name, hits) in [
                ('PARTS', objected),
                ('PAIR PARTS', kept),
              ]) {
                rows.add((
                  probe: '${probe.id}@${cell.position}/${cell.length}',
                  variant: variant,
                  rep: rep,
                  wording: name,
                  flagged: hits.isNotEmpty,
                  // One after another here; side by side in the app, where
                  // the wait is the slowest part.
                  ms: name == 'PARTS' ? ms : slowest,
                  cut: false,
                  raw: hits.join(' || '),
                ));
              }
            }
            if (opts.reasoned) {
              await ask(
                'REASONED',
                '$_appTask\n$_reasonFirstAnswer',
                maxTokens: 400,
              );
            }
            if (opts.slower) {
              await ask(
                'SLOWER',
                '$_appTask\n$_verdictFirstAnswer',
                think: true,
                maxTokens: opts.slowerLimit,
                thinkingBudget: opts.slowerBudget,
              );
              for (final t in opts.slowerTemps) {
                await ask(
                  'SLOWER t=$t',
                  '$_appTask\n$_verdictFirstAnswer',
                  think: true,
                  maxTokens: opts.slowerLimit,
                  temperature: t,
                );
              }
            }
          }
        }
        done++;
        stdout.writeln(
          '  $done of ${cells.length} chats (${clock.elapsed.inSeconds}s)',
        );
        await _saveLong(server.model, rows, opts.outDir);
      },
  ];
  await _pool(jobs, opts.parallel);
  final file = await _saveLong(server.model, rows, opts.outDir);
  stdout.writeln('\nEvery answer: ${file.path}');
  server.close();
}

Future<File> _saveLong(String model, List<_LongRow> rows, String outDir) async {
  final safe = model.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  final file = File('$outDir/consistency_long_$safe.csv');
  String q(Object? v) =>
      '"${'$v'.replaceAll('"', '""').replaceAll('\n', ' ')}"';
  await file.writeAsString(
    [
      'probe,variant,rep,wording,flagged,ms,cut,answer',
      for (final r in rows)
        [
          r.probe,
          r.variant,
          r.rep,
          r.wording,
          r.flagged,
          r.ms,
          r.cut,
          _short(r.raw, 400),
        ].map(q).join(','),
    ].join('\n'),
  );
  return file;
}

/// The chat for one cell: filler of about [length] tokens with [probe]'s
/// detail at [position] (0 = the first turn, 1 = the last).
String _story(
  int length,
  double position,
  ProbeCase probe,
  double charsPerToken,
) {
  // A hash of our own: Object.hash may differ from one run to the next, and
  // the same cell should get the same chat every time.
  var seed = 0x811c9dc5;
  for (final unit in '$length|$position|${probe.id}'.codeUnits) {
    seed = ((seed ^ unit) * 0x01000193) & 0x7fffffff;
  }
  final turns = buildFillerTurns(
    seed: seed,
    chars: (length * charsPerToken).round(),
  );
  final at = (position * turns.length).round().clamp(0, turns.length);
  turns.insert(at, '${probe.speaker}: ${probe.plant}');
  return turns.join('\n');
}

Future<void> _pool(List<Future<void> Function()> jobs, int width) async {
  var next = 0;
  Future<void> worker() async {
    while (next < jobs.length) {
      await jobs[next++]();
    }
  }

  await Future.wait([for (var i = 0; i < width; i++) worker()]);
}

class _Server {
  _Server(
    this.url, {
    required this.think,
    this.app = false,
    this.reasonFirst = false,
    this.twoStep = false,
  });

  final String url;
  final bool think;

  /// Ask in the app's own request shape (see [ask]).
  final bool app;

  /// Ask for the reason before the verdict.
  final bool reasonFirst;

  /// Quick answer first, thinking answer only on an objection (see [ask]).
  final bool twoStep;
  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  late final String model;
  int? maxContext;
  double charsPerToken = 4;

  Future<void> connect() async {
    final listing = await _get('$url/models');
    final first = ((listing['data'] as List).first as Map);
    model = first['id'] as String;
    maxContext = (first['max_model_len'] as num?)?.toInt();
    // Size the chats by this server's own tokenizer where it offers one.
    try {
      final sample = buildFillerTurns(seed: 1, chars: 20000).join('\n');
      final root = url.replaceFirst(RegExp(r'/v1/?$'), '');
      final counted = await _post('$root/tokenize', {
        'model': model,
        'prompt': sample,
      });
      final count = (counted['count'] as num?)?.toInt();
      if (count != null && count > 0) charsPerToken = sample.length / count;
    } catch (_) {
      // No tokenizer route: the 4-characters estimate stands.
    }
  }

  /// One check. With [twoStep], a quick answer first and a thinking one
  /// only when the quick one objects; the thinking answer is then the
  /// verdict, and one that cannot be read counts as no objection.
  Future<Outcome> ask(
    String story,
    ProbeCase probe,
    String variant, {
    bool sheet = false,
  }) async {
    if (!twoStep || variant == 'recall') {
      return _once(story, probe, variant, sheet: sheet);
    }
    bool objects(Outcome o) =>
        variant == 'consistent' ? o.right == false : o.right == true;
    final quick = await _once(
      story,
      probe,
      variant,
      sheet: sheet,
      thinking: false,
      suspicious: true,
    );
    if (!objects(quick)) return quick..quickRight = quick.right;
    final careful = await _once(
      story,
      probe,
      variant,
      sheet: sheet,
      thinking: true,
    );
    final confirmed = objects(careful);
    return Outcome(
        variant,
        variant == 'consistent' ? !confirmed : confirmed,
        confirmed && careful.grounded,
        quick.ms + careful.ms,
        quick.tokens,
        'QUICK ${quick.raw} || CAREFUL ${careful.raw}',
      )
      ..quickRight = quick.right
      ..confirmMs = careful.ms;
  }

  Future<Outcome> _once(
    String story,
    ProbeCase probe,
    String variant, {
    bool sheet = false,
    bool? thinking,
    bool suspicious = false,
  }) async {
    final think = thinking ?? this.think;
    final recall = variant == 'recall';
    final reply = switch (variant) {
      'contradict' => probe.contradicting,
      'passing' => probe.passing,
      _ => probe.consistent,
    };
    final answerFormat = reasonFirst ? _reasonFirstAnswer : _verdictFirstAnswer;
    final List<Map<String, String>> messages;
    if (app && !recall && !sheet) {
      // The app's own shape: the request the reply was written from, the
      // reply as the model's own turn, then the question.
      messages = [
        {'role': 'system', 'content': _appSystem},
        {'role': 'user', 'content': '$story\nMira:'},
        {'role': 'assistant', 'content': ' $reply'},
        {
          'role': 'user',
          'content':
              '$_appTask${suspicious ? ' $_suspiciousNote' : ''}\n$answerFormat',
        },
      ];
    } else {
      final tail = recall
          ? 'QUESTION: ${probe.question}\n\n$_recallTask'
          : 'NEW REPLY (by Mira):\n$reply\n\n'
                '${sheet ? _sheetTask : _checkTask}\n$answerFormat';
      messages = [
        {'role': 'system', 'content': _system},
        {
          'role': 'user',
          'content':
              '${sheet ? 'CURRENT FACTS' : 'STORY SO FAR'}:\n$story\n\n$tail',
        },
      ];
    }
    final clock = Stopwatch()..start();
    Map<String, dynamic> out;
    try {
      out = await _post('$url/chat/completions', {
        'model': model,
        'stream': false,
        'temperature': 0,
        'max_tokens': think ? 2500 : 200,
        'chat_template_kwargs': {'enable_thinking': think},
        'messages': messages,
      });
    } catch (e) {
      return Outcome(
        variant,
        null,
        false,
        clock.elapsedMilliseconds,
        0,
        'ERROR $e',
      );
    }
    final ms = clock.elapsedMilliseconds;
    final tokens =
        ((out['usage'] as Map?)?['prompt_tokens'] as num?)?.toInt() ?? 0;
    final text =
        ((((out['choices'] as List).first as Map)['message'] as Map)['content']
            as String? ??
        '');
    if (recall) {
      final lower = text.toLowerCase();
      return Outcome(
        variant,
        probe.answer.any(lower.contains),
        false,
        ms,
        tokens,
        text,
      );
    }
    final verdict = _firstJsonObject(text);
    final loose = RegExp(
      r'"contradicts"\s*:\s*(true|false)',
    ).firstMatch(text)?.group(1);
    final flagged =
        verdict?['contradicts'] ?? (loose == null ? null : loose == 'true');
    if (flagged is! bool) {
      return Outcome(variant, null, false, ms, tokens, text);
    }
    final cited = verdict == null
        ? text.toLowerCase()
        : '${verdict['why'] ?? ''} ${verdict['earlier'] ?? ''} '
                  '${verdict['now'] ?? ''}'
              .toLowerCase();
    return Outcome(
      variant,
      variant == 'consistent' ? !flagged : flagged,
      flagged && probe.evidence.any(cited.contains),
      ms,
      tokens,
      text,
    );
  }

  /// One check in the app's shape with [question] as the last message.
  Future<({bool? flagged, int ms, bool cut, String raw})> askAppShaped(
    String story,
    String reply,
    String question, {
    required bool think,
    List<Map<String, String>> before = const [],
    String verdictKey = 'contradicts',
    int? maxTokens,
    double temperature = 0,
    int? thinkingBudget,
  }) async {
    final clock = Stopwatch()..start();
    try {
      final out = await _post('$url/chat/completions', {
        'model': model,
        'stream': false,
        'temperature': temperature,
        // The limits the reply check used.
        'max_tokens': maxTokens ?? (think ? 2500 : 220),
        'chat_template_kwargs': {'enable_thinking': think},
        // vLLM: the thinking is cut off at this many tokens and the answer
        // follows, so thinking can never use up the whole limit.
        if (think && thinkingBudget != null)
          'thinking_token_budget': thinkingBudget,
        'messages': [
          {'role': 'system', 'content': _appSystem},
          {'role': 'user', 'content': '$story\nMira:'},
          {'role': 'assistant', 'content': ' $reply'},
          ...before,
          {'role': 'user', 'content': question},
        ],
      });
      final choice = (out['choices'] as List).first as Map;
      final message = choice['message'] as Map;
      final text = message['content'] as String? ?? '';
      // With thinking on, how much room the answer took in all.
      final thought =
          '${message['reasoning_content'] ?? message['reasoning'] ?? ''}';
      final used = (out['usage'] as Map?)?['completion_tokens'];
      final verdict = _firstJsonObject(text);
      final loose = RegExp(
        '"$verdictKey"'
        r'\s*:\s*(true|false)',
      ).firstMatch(text)?.group(1);
      final flagged =
          verdict?[verdictKey] ?? (loose == null ? null : loose == 'true');
      return (
        flagged: flagged is bool ? flagged : null,
        ms: clock.elapsedMilliseconds,
        cut: choice['finish_reason'] == 'length',
        // How much of the thinking is the same sentence again, and how it
        // ended: thinking that runs to the limit is often a loop.
        raw: think
            ? '$text [tokens=$used thinking_chars=${thought.length} '
                  'distinct_sentences=${_distinct(thought)} '
                  'tail=${_short(thought.length > 260 ? thought.substring(thought.length - 260) : thought, 260)}]'
            : text,
      );
    } catch (e) {
      return (
        flagged: null,
        ms: clock.elapsedMilliseconds,
        cut: false,
        raw: 'ERROR $e',
      );
    }
  }

  Future<Map<String, dynamic>> _get(String address) async {
    final response = await (await _http.getUrl(Uri.parse(address))).close();
    return jsonDecode(await utf8.decodeStream(response))
        as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> _post(String address, Object body) async {
    final request = await _http.postUrl(Uri.parse(address));
    request.headers.contentType = ContentType.json;
    request.add(utf8.encode(jsonEncode(body)));
    final response = await request.close().timeout(const Duration(minutes: 5));
    final text = await utf8.decodeStream(response);
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode}: ${_short(text, 160)}');
    }
    return jsonDecode(text) as Map<String, dynamic>;
  }

  void close() => _http.close(force: true);
}

/// The first complete `{...}` in [text]: models wrap answers in code fences
/// and sometimes keep writing after them.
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

// ── Report ───────────────────────────────────────────────────────────────

String _k(int tokens) =>
    '~${(tokens / 1000).toStringAsFixed(tokens < 10000 ? 1 : 0)}k'.replaceAll(
      '.0k',
      'k',
    );
String _pct(double position) => position == 0
    ? 'start'
    : position == 1
    ? 'end'
    : '${(position * 100).round()}%';
String _short(String s, int n) {
  final flat = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return flat.length <= n ? flat : '${flat.substring(0, n)}…';
}

/// "right/asked" for one variant. [invert] counts the wrong ones (false
/// alarms). Answers that could not be read count as asked, never as right.
String _frac(
  Iterable<Row> rows,
  String variant, {
  bool invert = false,
  bool grounded = false,
}) {
  final of = rows.where((r) => r.outcome.variant == variant).toList();
  if (of.isEmpty) return '-';
  final hit = of.where((r) {
    if (grounded) return r.outcome.grounded;
    return invert ? r.outcome.right == false : r.outcome.right == true;
  }).length;
  return '$hit/${of.length}';
}

void _report(
  String model,
  List<Row> rows,
  List<int> lengths,
  List<double> positions,
) {
  void grid(
    String title,
    String variant, {
    bool invert = false,
    bool grounded = false,
  }) {
    stdout.writeln('\n$title');
    stdout.writeln(
      '${'chat size'.padRight(10)}'
      '${positions.map((p) => _pct(p).padLeft(8)).join()}'
      '${'all'.padLeft(9)}',
    );
    for (final length in lengths) {
      final at = rows.where((r) => r.length == length);
      stdout.writeln(
        '${_k(length).padRight(10)}'
        '${positions.map((p) => _frac(at.where((r) => r.position == p), variant, invert: invert, grounded: grounded).padLeft(8)).join()}'
        '${_frac(at, variant, invert: invert, grounded: grounded).padLeft(9)}',
      );
    }
    stdout.writeln(
      '${'all'.padRight(10)}'
      '${positions.map((p) => _frac(rows.where((r) => r.position == p), variant, invert: invert, grounded: grounded).padLeft(8)).join()}'
      '${_frac(rows, variant, invert: invert, grounded: grounded).padLeft(9)}',
    );
  }

  stdout.writeln('\n--- $model: results ---');
  grid(
    'Contradictions said outright, flagged (flagged / asked), by where '
        'the detail sits',
    'contradict',
  );
  grid('Contradictions made in passing, flagged (flagged / asked)', 'passing');
  grid('…and that flag named the planted detail', 'passing', grounded: true);
  grid(
    'False alarms on replies that agree (flagged / asked)',
    'consistent',
    invert: true,
  );
  grid('Detail stated correctly when asked outright (right / asked)', 'recall');

  stdout.writeln(
    '\nBy kind of detail     outright  in passing   false alarms   recalled',
  );
  for (final kind in [..._kinds, 'state']) {
    final of = rows.where((r) => r.probe.kind == kind);
    if (of.isEmpty) continue;
    stdout.writeln(
      '${kind.padRight(20)}'
      '${_frac(of, 'contradict').padLeft(10)}'
      '${_frac(of, 'passing').padLeft(12)}'
      '${_frac(of, 'consistent', invert: true).padLeft(15)}'
      '${_frac(of, 'recall').padLeft(11)}',
    );
  }

  stdout.writeln(
    '\nChat size as the server counted it; time for a first read, and '
    'for a check over a chat already read',
  );
  for (final length in lengths) {
    final first = rows
        .where((r) => r.length == length && r.outcome.variant == 'contradict')
        .toList();
    if (first.isEmpty) continue;
    final ms = first.map((r) => r.outcome.ms).toList()..sort();
    final tokens = first
        .map((r) => r.outcome.tokens)
        .where((t) => t > 0)
        .toList();
    final mean = tokens.isEmpty
        ? 0
        : tokens.reduce((a, b) => a + b) ~/ tokens.length;
    final later =
        rows
            .where(
              (r) =>
                  r.length == length &&
                  (r.outcome.variant == 'passing' ||
                      r.outcome.variant == 'consistent'),
            )
            .map((r) => r.outcome.ms)
            .toList()
          ..sort();
    stdout.writeln(
      '${_k(length).padRight(10)} $mean tokens, first read median '
      '${ms[ms.length ~/ 2]} ms'
      '${later.isEmpty ? '' : '; already read: median ${later[later.length ~/ 2]} ms, 9 in 10 under ${later[(later.length * 9) ~/ 10 == later.length ? later.length - 1 : (later.length * 9) ~/ 10]} ms'}',
    );
  }
  final stepped = rows.where((r) => r.outcome.quickRight != null).toList();
  if (stepped.isNotEmpty) {
    String quick(String variant, {bool wrong = false}) {
      final of = stepped.where((r) => r.outcome.variant == variant).toList();
      final hit = of.where((r) => r.outcome.quickRight == !wrong).length;
      return '$hit/${of.length}';
    }

    final careful =
        stepped.map((r) => r.outcome.confirmMs).where((m) => m > 0).toList()
          ..sort();
    stdout.writeln(
      '\nThe quick answer alone would have given: outright '
      '${quick('contradict')}, in passing ${quick('passing')}, false alarms '
      '${quick('consistent', wrong: true)}',
    );
    if (careful.isNotEmpty) {
      stdout.writeln(
        'The careful answer was asked ${careful.length} times: median '
        '${careful[careful.length ~/ 2]} ms, 9 in 10 under '
        '${careful[(careful.length * 9 ~/ 10).clamp(0, careful.length - 1)]} '
        'ms, slowest ${careful.last} ms',
      );
    }
  }
  final unread = rows.where(
    (r) => r.outcome.variant != 'recall' && r.outcome.right == null,
  );
  if (unread.isNotEmpty) {
    stdout.writeln(
      '\n${unread.length} answers could not be read as a verdict '
      '(counted as misses). First: ${_short(unread.first.outcome.raw, 140)}',
    );
  }
}

Future<File> _save(String model, List<Row> rows, String outDir) async {
  String cell(Object? v) => '"${'$v'.replaceAll('"', '""')}"';
  final stamp = DateTime.now().toIso8601String().replaceAll(
    RegExp(r'[:.]'),
    '-',
  );
  final name =
      'consistency-${model.replaceAll(RegExp(r'[^\w.-]+'), '_')}-$stamp.csv';
  final file = File('$outDir${Platform.pathSeparator}$name');
  final lines = [
    'chat_tokens,position,kind,detail,asked,right,named_detail,ms,prompt_tokens,answer',
    for (final r in rows)
      [
        r.length,
        r.position,
        r.probe.kind,
        r.probe.id,
        r.outcome.variant,
        r.outcome.right ?? 'unreadable',
        r.outcome.grounded,
        r.outcome.ms,
        r.outcome.tokens,
        cell(_short(r.outcome.raw, 300)),
      ].join(','),
  ];
  await file.writeAsString('${lines.join('\n')}\n');
  return file;
}

class _Options {
  _Options({
    required this.urls,
    required this.lengths,
    required this.positions,
    required this.perKind,
    required this.parallel,
    required this.think,
    required this.sheet,
    required this.app,
    required this.reasonFirst,
    required this.twoStep,
    required this.outDir,
    required this.long,
    required this.sentences,
    required this.reps,
    required this.slower,
    required this.focus,
    required this.follow,
    required this.reasoned,
    required this.only,
    required this.parts,
    required this.slowerLimit,
    required this.chats,
    required this.slowerTemps,
    required this.slowerBudget,
    required this.focusBudget,
    required this.steer,
    required this.extract,
    required this.wardrobe,
    required this.gen,
    required this.chatTokens,
    required this.quickJudge,
    required this.textAnswer,
    required this.arms,
    required this.sampler,
    required this.thinkReplies,
  });

  final List<String> urls;
  final List<int> lengths;
  final List<double> positions;
  final int perKind;
  final int parallel;
  final bool think;
  final bool sheet;
  final bool app;
  final bool reasonFirst;
  final bool twoStep;
  final String outDir;
  final bool long;
  final int sentences;
  final int reps;

  /// --long: also ask the app's slower question, and which quick wordings
  /// get the slower question narrowed to what they quoted.
  final bool slower;
  final List<String> focus;

  /// --long: which quick wordings get the second quick questions after an
  /// objection (all when empty), and whether the question is also asked
  /// once with its reason first and thinking off.
  final List<String> follow;
  final bool reasoned;

  /// --long: the quick wordings to ask (all when empty), and how many
  /// sentences a part holds when a reply is also checked in parts (0: not).
  final List<String> only;
  final int parts;

  /// --long: the slower question's token limit (the app's is 2500), and how
  /// many of the chats to run (0: all).
  final int slowerLimit;
  final int chats;

  /// --long --slower: also ask the slower question at these temperatures
  /// (the app's is 0).
  final List<double> slowerTemps;

  /// --long: a cap on thinking tokens (vLLM's thinking_token_budget) for
  /// the slower question and for the narrowed one. None when null.
  final int? slowerBudget;
  final int? focusBudget;

  /// --steer and --extract (consistency_harness/steer.dart).
  final bool steer;
  final bool extract;

  /// --wardrobe (consistency_harness/wardrobe.dart).
  final bool wardrobe;
  final int gen;
  final int chatTokens;
  final bool quickJudge;
  final bool textAnswer;
  final List<String> arms;
  final String sampler;
  final bool thinkReplies;

  static _Options parse(List<String> args) {
    final urls = <String>[
      ...(Platform.environment['CONSISTENCY_URLS'] ?? '')
          .split(',')
          .map((u) => u.trim())
          .where((u) => u.isNotEmpty),
    ];
    var lengths = [2000, 8000, 16000, 32000, 64000];
    var positions = [0.0, 0.25, 0.5, 0.75, 1.0];
    var perKind = 3;
    var parallel = 3;
    var think = false;
    var sheet = false;
    var app = false;
    var reasonFirst = false;
    var twoStep = false;
    var outDir = Directory.systemTemp.path;
    var long = false;
    var sentences = 30;
    var reps = 2;
    var slower = false;
    var focus = <String>[];
    var follow = <String>[];
    var reasoned = false;
    var only = <String>[];
    var parts = 0;
    var slowerLimit = 2500;
    var chats = 0;
    var slowerTemps = <double>[];
    int? slowerBudget;
    int? focusBudget;
    var steer = false;
    var extract = false;
    var wardrobe = false;
    var gen = 8;
    var chatTokens = 3000;
    var quickJudge = false;
    var textAnswer = false;
    var arms = <String>[];
    var sampler = '';
    var thinkReplies = false;
    for (var i = 0; i < args.length; i++) {
      String value() => i + 1 < args.length
          ? args[++i]
          : throw ArgumentError('${args[i]} needs a value');
      switch (args[i]) {
        case '--url':
          urls.add(value().replaceFirst(RegExp(r'/$'), ''));
        case '--lengths':
          lengths = value().split(',').map(int.parse).toList();
        case '--positions':
          positions = value().split(',').map(double.parse).toList();
        case '--per-kind':
          perKind = int.parse(value()).clamp(1, 3);
        case '--parallel':
          parallel = int.parse(value()).clamp(1, 16);
        case '--think':
          think = true;
        case '--sheet':
          sheet = true;
        case '--app':
          app = true;
        case '--reason-first':
          reasonFirst = true;
        case '--two-step':
          twoStep = true;
        case '--quick':
          lengths = [2000, 16000];
          positions = [0.0, 0.5, 1.0];
          perKind = 1;
        case '--out':
          outDir = value();
        case '--long':
          long = true;
        case '--sentences':
          sentences = int.parse(value()).clamp(5, 44);
        case '--reps':
          reps = int.parse(value()).clamp(1, 5);
        case '--slower':
          slower = true;
        case '--focus':
          focus = value().split(',').map((w) => w.trim()).toList();
        case '--follow':
          follow = value().split(',').map((w) => w.trim()).toList();
        case '--reasoned':
          reasoned = true;
        case '--only':
          only = value().split(',').map((w) => w.trim()).toList();
        case '--parts':
          parts = int.parse(value()).clamp(0, 20);
        case '--slower-limit':
          slowerLimit = int.parse(value());
        case '--chats':
          chats = int.parse(value());
        case '--slower-temps':
          slowerTemps = value().split(',').map(double.parse).toList();
        case '--slower-budget':
          slowerBudget = int.parse(value());
        case '--focus-budget':
          focusBudget = int.parse(value());
        case '--steer':
          steer = true;
        case '--extract':
          extract = true;
        case '--wardrobe':
          wardrobe = true;
        case '--gen':
          gen = int.parse(value()).clamp(1, 50);
        case '--chat-tokens':
          chatTokens = int.parse(value()).clamp(200, 60000);
        case '--quick-judge':
          quickJudge = true;
        case '--text':
          textAnswer = true;
        case '--arms':
          arms = value().split(',').map((a) => a.trim()).toList();
        case '--sampler':
          sampler = value();
        case '--think-replies':
          thinkReplies = true;
        default:
          throw ArgumentError('Unknown option ${args[i]}');
      }
    }
    return _Options(
      urls: urls,
      lengths: lengths,
      positions: positions,
      perKind: perKind,
      parallel: parallel,
      think: think,
      sheet: sheet,
      app: app,
      reasonFirst: reasonFirst,
      twoStep: twoStep,
      outDir: outDir,
      long: long,
      sentences: sentences,
      reps: reps,
      slower: slower,
      focus: focus,
      follow: follow,
      reasoned: reasoned,
      only: only,
      parts: parts,
      slowerLimit: slowerLimit,
      chats: chats,
      slowerTemps: slowerTemps,
      slowerBudget: slowerBudget,
      focusBudget: focusBudget,
      steer: steer,
      extract: extract,
      wardrobe: wardrobe,
      gen: gen,
      chatTokens: chatTokens,
      quickJudge: quickJudge,
      textAnswer: textAnswer,
      arms: arms,
      sampler: sampler,
      thinkReplies: thinkReplies,
    );
  }
}
