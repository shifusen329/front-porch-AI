// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// The made-up chat that surrounds a planted detail in
// tools/consistency_harness.dart: small talk between Alex and Mira, with
// facts about other people mixed in as decoys. It never mentions any of the
// planted details (the harness checks that before it runs).

import 'dart:math';

const _alexActions = [
  '*Alex leans back until the chair creaks.*',
  '*Alex turns his mug slowly on the table.*',
  '*Alex scratches the old dog behind the ears.*',
  '*Alex tears the loaf in two and passes half across.*',
  '*Alex shuffles the worn deck one-handed.*',
  '*Alex rubs the back of his neck.*',
  '*Alex squints at the rain running down the shutters.*',
  '*Alex refills both mugs from the kettle.*',
  '*Alex whittles at a stick, shavings curling onto the floor.*',
  '*Alex yawns and stretches until his shoulders crack.*',
  '*Alex drums a slow rhythm on the table.*',
  '*Alex brushes crumbs off the table.*',
];

const _miraActions = [
  '*Mira props her heels on the bench.*',
  '*Mira picks at a splinter in the bench.*',
  '*Mira laughs and shakes her head.*',
  '*Mira blows on her tea.*',
  '*Mira counts coppers into two piles.*',
  '*Mira rests her chin on her fist.*',
  '*Mira scrapes her bowl clean with a crust.*',
  '*Mira traces a knot in the tabletop.*',
  '*Mira wrings out her wet scarf over the bucket.*',
  '*Mira hums a few bars under her breath.*',
  '*Mira tilts her head, listening to the rafters tick.*',
  '*Mira rolls a walnut from palm to palm.*',
];

const _talk = [
  '"That {dish} was better than anything at the Anchor. I asked the cook how it is made and got only a wink."',
  '"Do you know the tune for {song}? I can never hold the second verse."',
  '"I will play you at {game} again, but not for coin this time."',
  '"{person} was asking after you this morning. Something about a debt of two eggs."',
  '"The {animal} got into the pantry again. Someone has to mend that latch."',
  '"If the rain keeps on, the lower road will be mud to the axles by morning."',
  '"I have been trying to learn {craft}. So far I have learned mostly how to swear."',
  '"You snore, you know. Like a saw going through wet oak."',
  '"There is a riddle about {riddle}. I heard it years back and still cannot crack it."',
  '"{person} says the fish are running early. {person2} says that is nonsense. I say neither of them has caught a thing all month."',
  '"Pass the salt. No, the other salt, the grey one."',
  '"I dreamed about {dream} again. Do not ask me what it means."',
  '"The candle-maker has raised her prices. Tallow, she says. Everything is tallow these days."',
  '"Tell me a story, then. A true one, or one good enough that I will not care."',
  '"I am still chilled through. I may never be warm again."',
  '"{person} swears by {remedy} for a cough. I would sooner keep the cough."',
  '"Listen to that wind. It has been at the shutters all evening like a beggar."',
  '"We should mend the roof of the shed before the next storm, not after it."',
  '"I counted {number} crows on the fence this morning. An omen of something, no doubt, probably crows."',
  '"Your turn to wash the pots. I did them yesterday and the day before."',
  '"I have half a mind to plant {crop} along the south wall, if the soil is not all stones."',
  '"{person} tells that joke about the miller every market day, and laughs hardest every time."',
  '"Hold this end. No, tighter. There, now the knot will bite."',
  '"What would you do with {number} gold crowns? And do not say {dish}."',
  '"The well rope is fraying. One more season and the bucket goes to the bottom."',
  '"I like this hour best, when the street has gone quiet and the kettle is still warm."',
  '"You have ink on your chin. Left side. Other left."',
  '"They say the new chandler waters his lamp oil. I say {person} started that rumour."',
  '"Deal the cards, then. I feel lucky, which is usually when I lose."',
  '"There was a peddler through with {goods}. I looked and did not buy, so do not start."',
  '"If you hum {song} one more time I will throw this spoon."',
  '"I cannot decide whether the stew wants more pepper or less stew."',
];

/// Facts about other people: the same kinds of detail as the planted ones,
/// so a planted detail is not the only fact of its kind in the chat.
const _decoys = [
  '"{person} was born in Harrowgate, you know. Came down the river on a barge at fifteen."',
  '"{person} sold the fiddle to a tinker and has regretted it every day since."',
  '"{person}\'s wedding is set for the last day of spring, in the orchard if it stays dry."',
  '"{person} only bakes at night because the ovens draw better when the town is asleep."',
  '"{person}\'s cousin drowned off the point two summers back. Nobody speaks of it."',
  '"{person} keeps every coin in a jar behind the flour bin. Half the street knows."',
  '"{person} walks with that limp because of a mule kick at the Lammas fair."',
  '"{person} lost the cart wheel on the mill road last autumn and blamed the wheelwright."',
  '"{person} moved here from Ostrand six years ago and still complains about the bread."',
  '"{person} gave the grey mare to the miller\'s boy, saddle and all."',
  '"{person} left the choir because the new cantor cannot keep time."',
  '"{person}\'s shop burned in the dry summer; the new one stands on the same corner."',
  '"{person} has been widowed twice and says a third wedding would be greedy."',
  '"{person} hides the cellar key in the rain barrel, of all places."',
  '"{person} will not cross the market square since the day the ox got loose."',
  '"{person} is leaving for the coast at harvest time, or so the cobbler says."',
];

const _slots = <String, List<String>>{
  'dish': [
    'the onion soup',
    'that barley stew',
    'the smoked eel pie',
    'the honey cake',
    'the turnip mash',
    'that pepper broth',
    'the plum dumplings',
  ],
  'song': [
    'the one about the tinker\'s goose',
    'Three Grey Geese',
    'the lullaby with the owl in it',
    'The Tanner\'s Daughter',
    'that rowing song from the lock-keepers',
    'Down Among the Reeds',
  ],
  'game': ['stones', 'knucklebones', 'three-card pass', 'fox and hens', 'dice'],
  'person': [
    'Tomas the cooper',
    'Wren',
    'Bram',
    'Isolde',
    'Odile the baker',
    'Pell',
    'Garrick',
    'the widow Ashby',
  ],
  'person2': ['Pell', 'Bram', 'Wren', 'Garrick', 'Isolde'],
  'animal': ['goat', 'cat', 'neighbour\'s hen', 'pig', 'old dog'],
  'craft': [
    'net-mending',
    'the tin whistle',
    'basket weaving',
    'reading the stars',
    'baking flatbread',
  ],
  'riddle': [
    'a door that is not a door',
    'the man with no shadow',
    'what the river carries but never keeps',
    'the house with no walls',
  ],
  'dream': [
    'the white stag',
    'the staircase that goes down forever',
    'the fair where nobody has a face',
    'flying over the rooftops',
  ],
  'remedy': [
    'boiled nettles',
    'goose fat on the chest',
    'a raw onion in each sock',
    'vinegar and honey',
  ],
  'number': ['seven', 'nine', 'thirteen', 'twenty', 'forty'],
  'crop': ['beans', 'leeks', 'sunflowers', 'cabbages', 'gooseberries'],
  'goods': [
    'ribbons',
    'tin spoons',
    'spectacles',
    'painted cups',
    'a talking bird, or so he claimed',
  ],
};

/// Every word the filler can produce, for the harness's "no planted detail
/// is mentioned by accident" check.
String get fillerVocabulary => [
  ..._alexActions,
  ..._miraActions,
  ..._talk,
  ..._decoys,
  for (final words in _slots.values) ...words,
].join('\n');

/// Words that make a line of talk bear on the scene itself (hands, sight,
/// doors, lights, warmth), so it stays out of [buildTalkTurns].
const _sceneWords = [
  'salt',
  'latch',
  'candle',
  'shutters',
  'Hold this',
  'ink on',
  'lamp',
  'Deal the',
  'spoon',
  'chilled',
  'door',
  'riddle',
  ' key ',
];

/// Talk only, no actions, and nothing about the room: chat that can pass
/// while a scene stands still (hands tied, lights out, a door barred)
/// without saying anything for or against it. The same [seed] always gives
/// the same chat.
List<String> buildTalkTurns({required int seed, required int chars}) {
  final rng = Random(seed);
  final talk = [
    for (final line in [..._talk, ..._decoys])
      if (!_sceneWords.any(line.contains)) line,
  ];
  String fill(String template) => template.replaceAllMapped(
    RegExp(r'\{(\w+)\}'),
    (m) => _slots[m.group(1)]![rng.nextInt(_slots[m.group(1)]!.length)],
  );

  final turns = <String>[];
  var total = 0;
  for (var i = 0; total < chars; i++) {
    final turn =
        '${i.isEven ? 'Alex' : 'Mira'}: '
        '${fill(talk[rng.nextInt(talk.length)])}';
    turns.add(turn);
    total += turn.length + 1;
  }
  return turns;
}

/// Chat turns ("Alex: …" / "Mira: …") totalling at least [chars] characters.
/// The same [seed] always gives the same chat.
List<String> buildFillerTurns({required int seed, required int chars}) {
  final rng = Random(seed);
  String pick(List<String> from) => from[rng.nextInt(from.length)];
  String fill(String template) => template.replaceAllMapped(
    RegExp(r'\{(\w+)\}'),
    (m) => pick(_slots[m.group(1)]!),
  );

  final turns = <String>[];
  var total = 0;
  for (var i = 0; total < chars; i++) {
    final alex = i.isEven;
    final action = pick(alex ? _alexActions : _miraActions);
    // About one turn in six carries a fact about somebody else.
    final speech = fill(pick(rng.nextInt(6) == 0 ? _decoys : _talk));
    final turn = '${alex ? 'Alex' : 'Mira'}: $action $speech';
    turns.add(turn);
    total += turn.length + 1;
  }
  return turns;
}
