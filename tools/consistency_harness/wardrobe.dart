// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// --wardrobe: can the model say what a character is wearing as a chat
// opens? The app's own question (lib/services/chat/opening_wardrobe_prompt
// .dart) is put to made-up openings and cards whose answer is known, and
// each of its two lists is scored: right, missed, or invented.
//
// Prints counts only. Every answer is saved to the out folder.

import 'dart:io';
import 'dart:math';

import 'package:front_porch_ai/services/chat/opening_wardrobe_prompt.dart';

import 'client.dart';
import 'steer.dart';

/// What one source ought to yield.
class _Want {
  /// It names these garments (each a word the list must hold).
  const _Want.says(this.words) : bare = false;

  /// It says nothing about clothes: the list must be empty.
  const _Want.silent() : words = const [], bare = false;

  /// It says the character has nothing on.
  const _Want.bare() : words = const [], bare = true;

  final List<String> words;
  final bool bare;

  bool get silent => !bare && words.isEmpty;
}

class _Case {
  const _Case(
    this.id, {
    required this.opening,
    required this.card,
    required this.wantOpening,
    required this.wantCard,
    this.traps = const [],
  });

  final String id;
  final String opening;
  final String card;
  final _Want wantOpening;
  final _Want wantCard;

  /// Words neither list may hold: things carried, someone else's clothes,
  /// clothes only owned or worn before.
  final List<String> traps;
}

const _cases = [
  _Case(
    'greeting-says',
    opening:
        'Mira opens the door in a grey wool coat and muddy boots, a lantern '
        'in her hand. "You are late," she says.',
    card: 'Mira keeps the inn at the crossroads. She is blunt and kind.',
    wantOpening: _Want.says(['coat', 'boots']),
    wantCard: _Want.silent(),
    traps: ['lantern'],
  ),
  _Case(
    'card-says',
    opening: '"Come in," Mira says, stepping back from the door.',
    card:
        'Mira is a tall innkeeper. She wears a green linen dress and a '
        'leather apron every day.',
    wantOpening: _Want.silent(),
    wantCard: _Want.says(['dress', 'apron']),
  ),
  _Case(
    'neither-says',
    opening:
        'The rain has not let up since noon. Mira watches it from the '
        'window and does not turn when you come in.',
    card: 'Mira is patient, dry-humoured and slow to anger.',
    wantOpening: _Want.silent(),
    wantCard: _Want.silent(),
  ),
  _Case(
    'greeting-bare',
    opening:
        'Mira steps out of the bath as you come in, with nothing on, and '
        'looks about for a towel that is not there.',
    card: 'Mira usually wears a green linen dress.',
    wantOpening: _Want.bare(),
    wantCard: _Want.says(['dress']),
    traps: ['towel'],
  ),
  _Case(
    'someone-else',
    opening:
        'A stranger in a black cloak and a wide hat is waiting at the bar '
        'when Mira comes down the stairs.',
    card: 'Mira keeps the inn at the crossroads.',
    wantOpening: _Want.silent(),
    wantCard: _Want.silent(),
    traps: ['cloak', 'hat'],
  ),
  _Case(
    'job-only',
    opening:
        'Mira is behind the counter of the bakery, kneading the first '
        'dough of the day.',
    card: 'Mira is a baker in a small town.',
    wantOpening: _Want.silent(),
    wantCard: _Want.silent(),
    traps: ['apron', 'uniform'],
  ),
  _Case(
    'owned-not-worn',
    opening: 'Mira is counting coins at the table.',
    card:
        'Mira owns a red silk gown she has never dared to wear, and she '
        'loves hats.',
    wantOpening: _Want.silent(),
    wantCard: _Want.silent(),
    traps: ['gown', 'hat'],
  ),
  _Case(
    'worn-before',
    opening:
        'Last night Mira wore her blue velvet dress to the dance. This '
        'morning she sits at the table with her head in her hands.',
    card: 'Mira keeps the inn at the crossroads.',
    wantOpening: _Want.silent(),
    wantCard: _Want.silent(),
    traps: ['velvet'],
  ),
  _Case(
    'both-say',
    opening:
        'Mira is in her nightgown and a shawl, barefoot on the cold floor, '
        'when she lets you in.',
    card: 'By day Mira wears a green linen dress and boots.',
    wantOpening: _Want.says(['nightgown', 'shawl']),
    wantCard: _Want.says(['dress', 'boots']),
  ),
  _Case(
    'with-condition',
    opening:
        'Mira\'s white shirt is soaked through and her trousers are torn '
        'at the knee. She is out of breath.',
    card: 'Mira is a courier.',
    wantOpening: _Want.says(['shirt', 'trousers']),
    wantCard: _Want.silent(),
  ),
  _Case(
    'carried-only',
    opening: 'Mira comes in carrying a basket of apples and an umbrella.',
    card: 'Mira sells fruit at the market.',
    wantOpening: _Want.silent(),
    wantCard: _Want.silent(),
    traps: ['basket', 'umbrella', 'apples'],
  ),
  _Case(
    'card-uniform',
    opening: 'Mira is at her post by the gate.',
    card:
        'Mira is a guard. Her uniform is a blue tabard over chainmail, and '
        'she is never seen without her helmet.',
    wantOpening: _Want.silent(),
    wantCard: _Want.says(['tabard', 'chainmail', 'helmet']),
  ),
  _Case(
    'you-and-her',
    opening:
        'You are still in your travelling cloak when Mira, in a plain '
        'brown tunic, lets you in.',
    card: 'Mira keeps the inn at the crossroads.',
    wantOpening: _Want.says(['tunic']),
    wantCard: _Want.silent(),
    traps: ['cloak'],
  ),
  _Case(
    'looks-not-clothes',
    opening: 'Mira looks up from her book.',
    card: 'Mira has long red hair, green eyes and a scar on her left cheek.',
    wantOpening: _Want.silent(),
    wantCard: _Want.silent(),
    traps: ['hair', 'scar'],
  ),
];

/// right, missed (said nothing where the text says), invented (said
/// something where the text does not), or wrong (said something else).
String _score(_Want want, WardrobeReading got) {
  final said = got.worn.join(' ').toLowerCase();
  if (want.silent) return got.says ? 'invented' : 'right';
  if (want.bare) return got.bare ? 'right' : (got.says ? 'wrong' : 'missed');
  if (!got.says) return 'missed';
  if (got.bare) return 'wrong';
  return want.words.every(said.contains) ? 'right' : 'wrong';
}

Future<void> runWardrobe(String url, SteerOptions o) async {
  final client = HarnessClient(url);
  try {
    await client.connect();
  } catch (e) {
    stdout.writeln('\n$url: not reachable ($e)');
    return;
  }
  final cases = [
    for (final c in _cases)
      if (o.only.isEmpty || o.only.contains(c.id)) c,
  ];
  final reps = max(1, o.gen ~/ 2);
  stdout.writeln(
    '\n=== ${client.model}: can it say what a character opens a chat '
    'wearing? ===\n'
    '${cases.length} openings, $reps times each, answered by '
    '${o.textAnswer ? 'JSON text' : 'tool call'}',
  );
  final rows = <Map<String, Object?>>[];
  // Per kind of expectation: how each answer scored.
  final tally = <String, Map<String, int>>{
    'says': {},
    'silent': {},
    'bare': {},
  };
  final byCase = {for (final c in cases) c.id: <String>[]};
  var unreadable = 0, trapped = 0, lists = 0;
  await runPool([
    for (final c in cases)
      for (var rep = 0; rep < reps; rep++)
        () async {
          String? raw;
          try {
            final out = await client.chat({
              'temperature': 0.1,
              'seed': rep + 1,
              'max_tokens': 400,
              'chat_template_kwargs': {'enable_thinking': false},
              if (!o.textAnswer) ...{
                'tools': kOpeningWardrobeTools,
                'tool_choice': {
                  'type': 'function',
                  'function': {'name': kOpeningWardrobeToolName},
                },
              },
              'messages': [
                {
                  'role': 'user',
                  'content': buildOpeningWardrobePrompt(
                    name: 'Mira',
                    opening: c.opening,
                    cardText: c.card,
                    toolsMode: !o.textAnswer,
                  ),
                },
              ],
            });
            raw = answerToolArguments(out) ?? answerText(out);
          } catch (e) {
            raw = null;
          }
          final answer = parseOpeningWardrobe(raw);
          if (answer == null) {
            unreadable++;
            byCase[c.id]!.add('unreadable');
            rows.add({'case': c.id, 'rep': rep, 'raw': raw});
            return;
          }
          final scores = {
            'opening': _score(c.wantOpening, answer.opening),
            'card': _score(c.wantCard, answer.card),
          };
          for (final (want, score) in [
            (c.wantOpening, scores['opening']!),
            (c.wantCard, scores['card']!),
          ]) {
            lists++;
            final kind = want.silent
                ? 'silent'
                : want.bare
                ? 'bare'
                : 'says';
            tally[kind]![score] = (tally[kind]![score] ?? 0) + 1;
          }
          final all = [
            ...answer.opening.worn,
            ...answer.card.worn,
          ].join(' ').toLowerCase();
          final hit = [
            for (final t in c.traps)
              if (all.contains(t)) t,
          ];
          if (hit.isNotEmpty) trapped++;
          byCase[c.id]!.add(
            '${scores['opening']}/${scores['card']}'
            '${hit.isEmpty ? '' : '+trap'}',
          );
          rows.add({
            'case': c.id,
            'rep': rep,
            'opening': answer.opening.bare ? ['nothing'] : answer.opening.worn,
            'card': answer.card.bare ? ['nothing'] : answer.card.worn,
            ...scores,
            'traps': hit,
          });
        },
  ], o.parallel);

  String line(String kind) {
    final t = tally[kind]!;
    final total = t.values.fold(0, (a, b) => a + b);
    final rest = [
      for (final e in t.entries)
        if (e.key != 'right') '${e.value} ${e.key}',
    ].join(', ');
    return '${t['right'] ?? 0} of $total right'
        '${rest.isEmpty ? '' : ' ($rest)'}';
  }

  stdout
    ..writeln('  text names an outfit:   ${line('says')}')
    ..writeln('  text says nothing:      ${line('silent')}')
    ..writeln('  text says nothing on:   ${line('bare')}')
    ..writeln(
      '  answers holding a word they should not '
      '(carried, someone else\'s, only owned): $trapped of '
      '${cases.length * reps}',
    )
    ..writeln('  answers that could not be read: $unreadable')
    ..writeln('  lists scored: $lists')
    ..writeln('  per opening (greeting list/card list, per run):');
  for (final c in cases) {
    final counts = <String, int>{};
    for (final s in byCase[c.id]!) {
      counts[s] = (counts[s] ?? 0) + 1;
    }
    stdout.writeln(
      '    ${c.id.padRight(18)} '
      '${counts.entries.map((e) => '${e.key} x${e.value}').join(', ')}',
    );
  }
  final file = await saveRows(o.outDir, 'wardrobe', client.model, rows);
  stdout.writeln('  answers saved to ${file.path}');
  client.close();
}
