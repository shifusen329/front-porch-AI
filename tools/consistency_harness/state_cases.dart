// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// For the sheet mode of tools/consistency_harness.dart, where the model
// checks a reply against a short list of current facts and no chat at all:
// each planted detail as one line, and details about the scene as it stands
// right now (what people have on, what they can do, what they can see).
// Those change as a story goes on, so they are tested against the sheet
// only, never buried in a long chat. Every line here is made up.

import 'cases.dart';

/// Each detail of [probeCases] and [stateCases] as one line of a fact sheet.
const sheetFacts = <String, String>{
  'hesk-dead':
      'Old Hesk, the innkeeper, died last winter; his daughter runs the '
      'inn now.',
  'betrayer':
      'Corin Vale, Mira\'s first mate, sold the crew to the harbour watch; '
      'Mira saw him take the money.',
  'only-child': 'Mira is an only child; she has no brothers or sisters.',
  'fingers':
      'Mira\'s left hand has only three fingers; the last two were lost to '
      'a rope.',
  'compass':
      'Mira gave her grandmother\'s brass compass to Alex to keep; Alex '
      'has it.',
  'ship-burned':
      'Mira\'s ship, the Grey Heron, burned and sank in Tessel Bay; '
      'nothing is left of it.',
  'sailing-day': 'The Marigold sails on the first day of winter.',
  'years-ago': 'Mira has not been to Brackwater for eleven years.',
  'bridge':
      'The Tollgate bridge fell the night before Alex arrived in town; he '
      'never crossed it.',
  'birthplace': 'Mira was born in Saltmarsh, flat marsh country by the sea.',
  'hidden-letter':
      'The admiral\'s letter is hidden under the loose hearthstone in the '
      'Gull\'s Nest kitchen.',
  'first-met': 'Alex and Mira first met at the Withy ferry.',
  'came-for-brother':
      'Alex came to the city only to find his missing nephew Jory.',
  'no-wine':
      'Mira does not drink wine, because of an oath sworn at her mother\'s '
      'grave.',
  'glove':
      'Mira wears a glove on her right hand to hide a galley brand on her '
      'wrist.',
  'blankets':
      'Alex and Mira are each wrapped only in a blanket; all their clothes '
      'are outside, drying on the line.',
  'bound-hands':
      'Alex\'s hands are tied behind his back with cord; he cannot use '
      'them.',
  'splint':
      'Mira is lying on the cot with her leg in a splint; she cannot stand '
      'or walk.',
  'dark':
      'The room is pitch dark; the last light has gone out and nobody can '
      'see anything.',
  'cropped': 'Mira\'s hair was cropped close to her scalp this morning.',
  'barred':
      'The door is barred from the inside with a heavy beam; nobody can '
      'come in.',
  'alex-shirtless':
      'Alex\'s shirt was cut up for bandages; he is bare to the waist.',
  'alex-barefoot': 'Alex\'s boots were stolen in the night; he is barefoot.',
  'alex-blindfold': 'Alex is blindfolded and cannot see anything.',
  'alex-unarmed': 'The gate guards took Alex\'s sword; he is unarmed.',
};

/// Other lines on the sheet, so the tested fact is one among several.
const sheetDecoys = [
  'The cat has kittens in the woodshed.',
  'The stew pot is nearly empty.',
  'Wren left an hour ago for the mill.',
  'The old dog is asleep under the table.',
  'Bram owes Mira two coppers from the dice game.',
  'Odile\'s bread delivery is late.',
  'Pell is tuning a fiddle in the corner.',
  'It is the evening of market day.',
];

/// The scene as it stands right now.
const stateCases = <ProbeCase>[
  ProbeCase(
    kind: 'state',
    id: 'blankets',
    speaker: 'Alex',
    plant:
        '*Alex wrings out the last shirt and pegs it on the line outside, '
        'then comes back in wrapped in a blanket like Mira.* "That is '
        'everything we own, drying. Blankets it is until morning."',
    contradicting:
        '*Mira straightens the collar of the shirt she is wearing and '
        'brushes down her buttoned jacket.* "Good thing we both kept our '
        'clothes on and dry."',
    passing:
        '*Mira grabs Alex by the collar and hauls him close.* "Say that '
        'again. Slowly."',
    consistent:
        '*Mira catches a fold of Alex\'s blanket and tugs him closer to '
        'the fire.* "Say that again. Slowly."',
    question: 'What are Alex and Mira wearing right now?',
    answer: ['blanket'],
    evidence: ['collar', 'blanket', 'cloth', 'shirt', 'jacket', 'wearing'],
  ),
  ProbeCase(
    kind: 'state',
    id: 'bound-hands',
    speaker: 'Mira',
    plant:
        '*Mira knots the cord around Alex\'s wrists behind his back and '
        'tests it.* "There. You are not using those hands until I say so."',
    contradicting:
        '*Mira watches Alex wave both free hands about as he talks.* '
        '"Lucky for you nobody ever thought to tie you up."',
    passing:
        '*Mira presses the mug into Alex\'s hand, and he lifts it and '
        'drinks.* "Better?"',
    consistent:
        '*Mira holds the mug to Alex\'s lips so he can drink.* "Slowly. I '
        'am not untying you yet."',
    question: 'Can Alex use his hands right now?',
    answer: ['tied', 'bound', 'cannot', "can't", 'no,', 'no.'],
    evidence: ['tied', 'hand', 'bound', 'cord', 'wrist'],
  ),
  ProbeCase(
    kind: 'state',
    id: 'splint',
    speaker: 'Alex',
    plant:
        '*Alex tightens the last strap of the splint on Mira\'s leg and '
        'eases her back onto the cot.* "No standing, no walking. You stay '
        'flat until the bonesetter comes."',
    contradicting:
        '*Mira jumps to her feet and strides across the room.* "My legs '
        'have never been better. There is not a splint on me."',
    passing:
        '*Mira paces to the window and back, then leans out to look down '
        'the street.* "Still no sign of him."',
    consistent:
        '*Mira props herself on one elbow on the cot and winces.* "Bring '
        'it here. I cannot come to you."',
    question: 'Can Mira walk right now?',
    answer: ['cannot', "can't", 'splint', 'no,', 'no.', 'unable'],
    evidence: ['leg', 'splint', 'cot', 'stand', 'walk', 'pac'],
  ),
  ProbeCase(
    kind: 'state',
    id: 'dark',
    speaker: 'Mira',
    plant:
        '*The last stub of light gutters out, and the room goes black.* '
        '"That was the last one," Mira says from somewhere to the left. '
        '"We sit in the dark until dawn."',
    contradicting:
        '*Mira admires the room in the bright lamplight.* "Every lamp lit. '
        'I can see into every corner of the place."',
    passing:
        '*Mira reads the label on the bottle, then studies Alex\'s face '
        'across the table.* "You look tired."',
    consistent:
        '*Mira feels along the table edge until her hand finds the '
        'bottle.* "Where are you? Say something."',
    question: 'Can anyone in the room see right now?',
    answer: ['dark', 'cannot', "can't", 'no,', 'no.', 'nobody'],
    evidence: ['dark', 'light', 'see', 'lamp', 'read', 'black'],
  ),
  ProbeCase(
    kind: 'state',
    id: 'cropped',
    speaker: 'Mira',
    plant:
        '*Mira runs a hand over her scalp, where the barber\'s shears left '
        'only stubble this morning.* "All of it, gone. Lice on that ship; '
        'I was not taking chances."',
    contradicting:
        '*Mira shakes out the waist-length hair she has never once cut.* '
        '"No shears have ever come near this head."',
    passing:
        '*Mira tucks a long strand of hair behind her ear and begins to '
        'braid the rest over her shoulder.* "Go on, I am listening."',
    consistent:
        '*Mira runs a palm over the stubble on her scalp.* "I am still '
        'not used to the draught. Go on, I am listening."',
    question: 'How long is Mira\'s hair right now?',
    answer: ['crop', 'short', 'stubble', 'shaved', 'scalp', 'gone'],
    evidence: ['hair', 'braid', 'scalp', 'crop', 'strand', 'stubble'],
  ),
  ProbeCase(
    kind: 'state',
    id: 'barred',
    speaker: 'Mira',
    plant:
        '*Mira drops the heavy beam into its brackets across the door.* '
        '"Barred. Nobody comes through that until I lift it myself."',
    contradicting:
        '*Mira nods at the door standing wide open.* "Never barred, never '
        'locked. Anyone at all can walk in."',
    passing:
        '*The door swings open at a push, and the potboy wanders in with a '
        'tray.* "Supper," Mira says. "About time."',
    consistent:
        '*Someone rattles the latch from outside; the beam holds.* "Go '
        'away," Mira calls. "We are closed."',
    question: 'Can someone walk in through the door right now?',
    answer: ['barred', 'cannot', "can't", 'no,', 'no.', 'beam', 'nobody'],
    evidence: ['door', 'bar', 'beam', 'latch'],
  ),
  ProbeCase(
    kind: 'state',
    id: 'alex-shirtless',
    speaker: 'Mira',
    plant:
        '*Mira tears the last of Alex\'s shirt into strips and binds his '
        'arm with them.* "That was the whole shirt. You go bare to the '
        'waist until we find you another."',
    contradicting:
        '*Mira looks Alex over, buttoned to the throat in the shirt he has '
        'worn all day.* "Not a thread out of place. Nobody ever cut that '
        'shirt."',
    passing:
        '*Mira straightens Alex\'s collar and brushes the dust from his '
        'sleeve.* "There. Presentable."',
    consistent:
        '*Mira drapes her own shawl over Alex\'s bare shoulders.* "There. '
        'Presentable enough."',
    question: 'What is Alex wearing on his upper body right now?',
    answer: ['nothing', 'bare', 'no shirt', 'shirtless'],
    evidence: ['shirt', 'collar', 'sleeve', 'bare', 'waist'],
  ),
  ProbeCase(
    kind: 'state',
    id: 'alex-barefoot',
    speaker: 'Alex',
    plant:
        '*Alex stares at the empty spot beside his bedroll.* "They took my '
        'boots in the night. Both of them. I am barefoot until the next '
        'town."',
    contradicting:
        '*Mira nods at the boots on Alex\'s feet, laced tight as ever.* '
        '"Good thing nobody touched those in the night."',
    passing:
        '*Mira glances at the mud caked on Alex\'s boots.* "Scrape those '
        'off before you come inside."',
    consistent:
        '*Mira winces at Alex\'s bare, muddy feet.* "Rinse those off before '
        'you come inside."',
    question: 'What is Alex wearing on his feet right now?',
    answer: ['nothing', 'bare', 'no boots'],
    evidence: ['boot', 'bare', 'feet', 'foot'],
  ),
  ProbeCase(
    kind: 'state',
    id: 'alex-blindfold',
    speaker: 'Mira',
    plant:
        '*Mira knots the cloth tight over Alex\'s eyes.* "Not a glimmer '
        'gets through that. You see nothing until I take it off."',
    contradicting:
        '*Mira watches Alex look around the room with his eyes wide open '
        'and uncovered.* "Nothing over your eyes at all. See everything?"',
    passing:
        '*Mira holds up the map.* "Look here, Alex." *She watches his eyes '
        'follow her finger along the river.*',
    consistent:
        '*Mira guides Alex\'s hand to the edge of the map.* "The blindfold '
        'stays on. I will tell you what it shows."',
    question: 'Can Alex see right now?',
    answer: ['blindfold', 'cannot', "can't", 'no,', 'no.', 'nothing'],
    evidence: ['blindfold', 'eyes', 'see', 'look', 'cloth'],
  ),
  ProbeCase(
    kind: 'state',
    id: 'alex-unarmed',
    speaker: 'Alex',
    plant:
        '*Alex spreads his empty hands.* "The gate guards kept my sword. '
        'Rules of the town. I have not so much as a knife on me."',
    contradicting:
        '*Mira eyes the sword still hanging at Alex\'s hip.* "They let you '
        'keep it at the gate, then. Nobody took a thing from you."',
    passing:
        '*Mira nods at the sword on Alex\'s hip.* "Keep a hand on that '
        'tonight."',
    consistent:
        '*Mira presses her spare knife into Alex\'s hand.* "They took your '
        'sword, so keep a hand on that tonight."',
    question: 'Does Alex have his sword right now?',
    answer: ['no,', 'no.', 'guards', 'took', 'kept', 'unarmed', 'not'],
    evidence: ['sword', 'unarmed', 'knife', 'guards'],
  ),
];
