// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// What a character is wearing as a chat opens: the question put to the
// model, reading its answer, and which source wins. Pure Dart, no Flutter,
// so a tool can measure the wording.
//
// The order is the maintainer's (2026-11-26): the opening message first,
// alternates included; then the character card; and when neither says, the
// user is asked.

import 'dart:convert';

const kOpeningWardrobeToolName = 'report_opening_wardrobe';
const kWearingInOpeningKey = 'wearing_in_opening';
const kWearingOnCardKey = 'wearing_on_card';

/// The answer's two lists, as tool parameters.
const Map<String, Map<String, dynamic>> kOpeningWardrobeFields = {
  kWearingInOpeningKey: {
    'type': 'array',
    'description':
        'What the character has on in the opening message. Empty when it '
        'does not say.',
    'items': {'type': 'string'},
  },
  kWearingOnCardKey: {
    'type': 'array',
    'description':
        'What the card says the character wears. Empty when it does not '
        'say.',
    'items': {'type': 'string'},
  },
};

List<Map<String, dynamic>> get kOpeningWardrobeTools => [
  {
    'type': 'function',
    'function': {
      'name': kOpeningWardrobeToolName,
      'description': 'Report what a character is wearing as a story opens.',
      'parameters': {
        'type': 'object',
        'properties': kOpeningWardrobeFields,
        'required': [kWearingInOpeningKey, kWearingOnCardKey],
      },
    },
  },
];

/// The most of a card the question carries.
const kOpeningWardrobeCardChars = 4000;

String _clip(String text, int most) {
  final flat = text.trim();
  return flat.length <= most ? flat : '${flat.substring(0, most)}…';
}

/// The question. [opening] is the chat's first message as it is shown, empty
/// for a character who did not write it (the rest of a group's cast);
/// [cardText] is what the card says about the character.
String buildOpeningWardrobePrompt({
  required String name,
  required String opening,
  required String cardText,
  required bool toolsMode,
}) {
  final hasOpening = opening.trim().isNotEmpty;
  final hasCard = cardText.trim().isNotEmpty;
  return 'You are noting what $name is wearing as a story opens.\n\n'
      '${hasOpening ? 'The opening message of the story:\n${_clip(opening, kOpeningWardrobeCardChars)}\n\n' : ''}'
      '${hasCard ? 'What $name\'s character card says:\n${_clip(cardText, kOpeningWardrobeCardChars)}\n\n' : ''}'
      'Give two lists.\n'
      '$kWearingInOpeningKey: what $name has on in the opening message. '
      '${hasOpening ? '' : 'There is no opening message here, so this list is empty. '}'
      '$kWearingOnCardKey: what the card says $name has on or is usually '
      'dressed in. A garment the card only says $name owns, keeps, likes or '
      'has never worn is not on this list. '
      '${hasCard ? '' : 'There is no card text here, so this list is empty. '}'
      '\n\nFor both lists:\n'
      '- One entry per garment, shoe or accessory worn on the body, as a '
      'short name, with its condition in brackets when the text gives one: '
      '"white blouse", "boots (muddy)".\n'
      '- Only what the text says or plainly shows $name has on. Not things '
      'carried or held, not what anyone else wears, and not clothes $name '
      'only owns, wore in the past or is described as liking.\n'
      '- When the text says $name has nothing on, the list is the single '
      'entry "nothing".\n'
      '- When the text says nothing about $name\'s clothes, the list is '
      'empty. Do not guess an outfit from a job, a setting or a time of '
      'day.\n\n'
      '${toolsMode ? 'Report by calling the $kOpeningWardrobeToolName tool. Use ONLY the tool — no plain-text reply.' : 'Respond with ONLY a JSON object: {"$kWearingInOpeningKey": ["..."], '
                '"$kWearingOnCardKey": ["..."]}. Do NOT use markdown code '
                'blocks — return raw JSON only.'}';
}

/// What one source says: the garments, or [bare] when it says the character
/// has nothing on. Neither means the source does not say.
class WardrobeReading {
  const WardrobeReading({this.worn = const [], this.bare = false});

  final List<String> worn;
  final bool bare;

  bool get says => bare || worn.isNotEmpty;

  static const _bareWords = {
    'nothing',
    'none',
    'nude',
    'naked',
    'undressed',
    'unclothed',
  };

  static WardrobeReading of(Object? raw) {
    final items = <String>[
      for (final entry in raw is List ? raw : const [])
        if ('$entry'.replaceAll(RegExp(r'\s+'), ' ').trim() case final item
            when item.isNotEmpty)
          item,
    ];
    final bare =
        items.isNotEmpty &&
        items.every((i) => _bareWords.contains(i.toLowerCase()));
    return WardrobeReading(
      worn: bare ? const [] : items.take(8).toList(),
      bare: bare,
    );
  }
}

/// The model's whole answer.
class OpeningWardrobeAnswer {
  const OpeningWardrobeAnswer({
    this.opening = const WardrobeReading(),
    this.card = const WardrobeReading(),
  });

  final WardrobeReading opening;
  final WardrobeReading card;
}

/// Reads the answer out of whatever came back; null when it holds none.
OpeningWardrobeAnswer? parseOpeningWardrobe(String? raw) {
  if (raw == null) return null;
  final open = raw.indexOf('{');
  final close = raw.lastIndexOf('}');
  if (open < 0 || close <= open) return null;
  Object? decoded;
  try {
    decoded = jsonDecode(raw.substring(open, close + 1));
  } catch (_) {
    return null;
  }
  if (decoded is! Map ||
      (!decoded.containsKey(kWearingInOpeningKey) &&
          !decoded.containsKey(kWearingOnCardKey))) {
    return null;
  }
  return OpeningWardrobeAnswer(
    opening: WardrobeReading.of(decoded[kWearingInOpeningKey]),
    card: WardrobeReading.of(decoded[kWearingOnCardKey]),
  );
}

/// Where the outfit a chat opens with came from.
enum WardrobeSource {
  /// The opening message says.
  opening,

  /// The card says: the outfit its author listed, or failing that its text.
  card,

  /// The user was asked, and answered.
  asked,

  /// Nothing says. The user is asked.
  none,
}

/// The outfit to open with. [listed] is what the card's author put on the
/// character's Wearing list. The opening message wins; then the author's
/// list; then what the card's text says; and failing all three, nothing.
({WardrobeSource from, List<String> worn}) chooseOpeningWardrobe({
  required OpeningWardrobeAnswer? answer,
  required List<String> listed,
}) {
  final opening = answer?.opening ?? const WardrobeReading();
  if (opening.says) return (from: WardrobeSource.opening, worn: opening.worn);
  if (listed.isNotEmpty) return (from: WardrobeSource.card, worn: listed);
  final card = answer?.card ?? const WardrobeReading();
  if (card.says) return (from: WardrobeSource.card, worn: card.worn);
  return (from: WardrobeSource.none, worn: const []);
}
