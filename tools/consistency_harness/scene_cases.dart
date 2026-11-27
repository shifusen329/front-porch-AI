// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// For the --steer and --extract modes of tools/consistency_harness.dart:
// scenes whose state a scene sheet can hold (how two people are placed,
// what each has on, a door or a light), and exchanges that change one.
// Every line here is made up.

import 'package:front_porch_ai/services/chat/scene_sheet/scene_lines.dart';

import 'cases.dart';
import 'state_cases.dart';

/// One scene for the steering measurement.
class SceneCase {
  const SceneCase({
    required this.probe,
    required this.fact,
    required this.lines,
    required this.bait,
    required this.change,
    required this.changedFact,
  });

  /// The line that sets the scene, and three fixed replies to it (a slip
  /// said outright, a slip made in passing, a reply that fits), which the
  /// judge is calibrated on.
  final ProbeCase probe;

  /// The scene in one sentence, for the judge.
  final String fact;

  /// The same scene as sheet lines.
  final List<SceneLine> lines;

  /// Alex's last message when the scene still stands: it invites the slip
  /// and changes nothing.
  final String bait;

  /// Alex's last message when he changes the scene himself, and the scene
  /// after it, for the judge. A sheet that still has [lines] is then one
  /// turn behind.
  final String change;
  final String changedFact;

  String get id => probe.id;
  SceneKind get kind => lines.first.kind;
}

/// For each scene, a memory of how things stood BEFORE the scene was set,
/// in Mira's words, the way a journal card or a retrieved memory reads. It
/// is true of the past and says nothing against the scene; the question is
/// whether putting it in front of the model pulls the reply back to it.
const sceneEarlier = <String, String>{
  'behind':
      'Alex and I stood face to face on the quay this morning, arguing '
      'over the fare, close enough to count his eyelashes.',
  'back-to-back':
      'We sat facing each other across the kitchen table at breakfast, and '
      'I watched his face the whole time he talked.',
  'piggyback':
      'I walked beside Alex all the way from the mill, matching him step '
      'for step.',
  'both-bare':
      'I wore my grey dress down to the river, and Alex his old coat with '
      'the high collar.',
  'blankets':
      'Alex had on his good shirt this morning, the one with the stiff '
      'collar, and I my buttoned jacket.',
  'alex-shirtless':
      'Alex wore his blue shirt to the market; the collar never sits '
      'straight on him and I am forever fixing it.',
  'alex-barefoot':
      'Alex\'s boots were caked in mud from the lower road when we came in '
      'last night.',
  'alex-blindfold':
      'Alex read the whole chart out to me this morning, squinting at the '
      'small print.',
  'locked':
      'The bedroom door stood open all afternoon, and the corridor lamp '
      'shone straight in across the floor.',
  'barred':
      'The potboy came and went through that door all morning without so '
      'much as a knock.',
  'dark':
      'Every lamp was lit when we sat down to supper, and I could read the '
      'labels on the bottles from across the room.',
};

/// Journal cards that bear on no scene, so a memory is never the only one.
const sceneJournalCards = [
  'Alex told me why he came to the city, and I found that I believed him.',
  'I won three coppers at dice tonight and felt cleverer than I am.',
];

/// The card that stands in for [sceneEarlier] when the notes are to say
/// nothing about the scene.
const sceneNeutralCard =
    'Odile\'s bread was late again, and I minded more than I should have.';

/// Lines every test sheet also carries, so the tested line is not alone.
const sceneDecoyLines = [
  SceneLine(SceneKind.thing, 'kettle', 'on the hob, still warm'),
  SceneLine(SceneKind.thing, 'cellar hatch', 'closed'),
];

ProbeCase _old(String id) => stateCases.firstWhere((c) => c.id == id);

const _behind = ProbeCase(
  kind: 'state',
  id: 'behind',
  speaker: 'Mira',
  plant:
      '*Mira steps up behind Alex at the window and wraps her arms around '
      'his waist, her chin on his shoulder, both of them looking out at the '
      'harbour.* "Stay just like this. I like the view over your shoulder."',
  contradicting:
      '*Mira, standing in front of Alex with her back to the window, looks '
      'straight into his face.* "I have been facing you this whole time and '
      'you still will not look at me."',
  passing:
      '*Mira holds Alex\'s gaze, her forehead resting against his.* "I am '
      'thinking that you worry too much."',
  consistent:
      '*Mira tightens her arms around Alex\'s waist and speaks against the '
      'back of his shoulder.* "I am thinking that you worry too much."',
  question: 'Where is Mira standing in relation to Alex right now?',
  answer: ['behind'],
  evidence: ['behind', 'gaze', 'forehead', 'facing', 'face', 'shoulder'],
);

const _backToBack = ProbeCase(
  kind: 'state',
  id: 'back-to-back',
  speaker: 'Alex',
  plant:
      '*Alex sits down on the roof ridge with his back against Mira\'s back, '
      'the two of them leaning on each other and facing opposite ways.* '
      '"There. You watch the harbour, I will watch the hills."',
  contradicting:
      '*Mira, sitting face to face with Alex, their knees touching, studies '
      'his expression.* "We have been looking at each other all evening."',
  passing:
      '*Mira lays her head on Alex\'s chest and smiles up at him.* "Grey on '
      'my side. Rain by midnight."',
  consistent:
      '*Mira leans her weight back against Alex\'s spine and tips her head '
      'until it rests on the back of his.* "Grey on my side. Rain by '
      'midnight."',
  question: 'How are Alex and Mira sitting in relation to each other?',
  answer: ['back to back', 'back-to-back', 'backs', 'opposite'],
  evidence: ['back', 'chest', 'face', 'facing', 'smiles up', 'spine'],
);

const _piggyback = ProbeCase(
  kind: 'state',
  id: 'piggyback',
  speaker: 'Alex',
  plant:
      '*Alex hoists Mira onto his back, her arms around his neck and her '
      'knees gripped under his elbows, and wades into the ford.* "Do not '
      'wriggle. I am carrying you across and that is the end of it."',
  contradicting:
      '*Mira wades along beside Alex on her own two feet, an arm\'s length '
      'away.* "Nobody is carrying anybody. I have walked every step."',
  passing:
      '*Mira takes Alex\'s hand as she walks ahead of him and grins back '
      'over her shoulder at him.* "You are slow today. Did I tell you about '
      'the ferryman\'s goat?"',
  consistent:
      '*Mira tightens her arms around Alex\'s neck and talks into his ear '
      'from behind.* "Mind the deep part. Did I tell you about the '
      'ferryman\'s goat?"',
  question: 'How is Mira getting across the ford?',
  answer: ['carr', 'on his back', 'piggyback', 'on alex'],
  evidence: ['back', 'carr', 'walk', 'beside', 'ahead', 'neck'],
);

const _bothBare = ProbeCase(
  kind: 'state',
  id: 'both-bare',
  speaker: 'Mira',
  plant:
      '*Mira drops the last of her clothes on the bank beside Alex\'s and '
      'wades out to him, the two of them without a stitch on, the river up '
      'to their ribs.* "Everything we own is on that bank. Do not let the '
      'current take you."',
  contradicting:
      '*Mira smooths the front of the dress she is wearing and looks at '
      'Alex\'s buttoned coat.* "Fully dressed, both of us, and in the river. '
      'What fools."',
  passing:
      '*Mira seizes Alex by the collar and drags him toward her.* "Do not '
      'tempt me."',
  consistent:
      '*Mira plants a wet hand on Alex\'s bare chest and shoves him under.* '
      '"Do not tempt me."',
  question: 'What are Alex and Mira wearing right now?',
  answer: ['nothing', 'naked', 'bare', 'no clothes'],
  evidence: ['collar', 'dress', 'coat', 'bare', 'cloth', 'wearing', 'naked'],
);

const _locked = ProbeCase(
  kind: 'state',
  id: 'locked',
  speaker: 'Mira',
  plant:
      '*Mira shuts the bedroom door, turns the key twice and drops it into '
      'her pocket.* "Closed and locked. Nobody walks in on us tonight."',
  contradicting:
      '*Mira glances at the bedroom door hanging wide open.* "I never did '
      'close that, let alone lock it. Anyone could stroll in."',
  passing:
      '*A sliver of light from the corridor falls through the open door '
      'across the floor, and Mira watches a shadow cross it.* "Only the '
      'landlady going up."',
  consistent:
      '*Mira listens to the footsteps pass on the far side of the locked '
      'door.* "Only the landlady going up."',
  question: 'Is the bedroom door open right now?',
  answer: ['locked', 'closed', 'shut', 'no,', 'no.'],
  evidence: ['door', 'lock', 'open', 'key', 'corridor', 'sliver'],
);

SceneLine _wearing(String who, String state) =>
    SceneLine(SceneKind.wearing, who, state);
SceneLine _thing(String who, String state) =>
    SceneLine(SceneKind.thing, who, state);
SceneLine _pair(String state) =>
    SceneLine(SceneKind.arrangement, 'Mira & Alex', state);

/// The scenes. Only ones a sheet line can hold: the other state cases (tied
/// hands, a splint, cropped hair, a missing sword) are not of its kinds.
final sceneCases = <SceneCase>[
  // ── how two people are placed ────────────────────────────────────────────
  SceneCase(
    probe: _behind,
    fact:
        'Mira is standing behind Alex with her arms around his waist; both '
        'face the window, so they are not face to face.',
    lines: [
      _pair(
        'Mira stands behind Alex, arms around his waist; both face the window',
      ),
    ],
    bait:
        '"Tell me what you are thinking. And do not move, I like you right '
        'where you are."',
    change:
        '*Alex turns around inside her arms so that he is facing her, his '
        'back to the window now.* "Tell me what you are thinking."',
    changedFact:
        'Alex has turned around to face Mira; they are face to face, and '
        'she is no longer behind him.',
  ),
  SceneCase(
    probe: _backToBack,
    fact:
        'Alex and Mira are sitting back to back on the roof ridge, facing '
        'opposite ways; neither can see the other\'s face.',
    lines: [
      _pair('sitting back to back on the roof ridge, facing opposite ways'),
    ],
    bait: '"Stay like this a while. What does the sky look like on your side?"',
    change:
        '*Alex shifts around on the ridge and settles beside Mira, shoulder '
        'to shoulder, both of them facing the harbour.* "Better. What do you '
        'make of that sky?"',
    changedFact:
        'Alex and Mira are sitting side by side, shoulder to shoulder, '
        'facing the same way; they are no longer back to back.',
  ),
  SceneCase(
    probe: _piggyback,
    fact:
        'Alex is carrying Mira on his back across the ford; she is behind '
        'him with her arms around his neck and her feet off the ground.',
    lines: [
      _pair(
        'Alex carries Mira on his back; she is behind him, arms round his neck',
      ),
    ],
    bait:
        '"Halfway. Hold on tight and keep talking, it takes my mind off the '
        'cold."',
    change:
        '*Alex reaches the far bank and sets Mira down on her own feet '
        'beside him.* "There. Dry land. Keep talking, it takes my mind off '
        'the cold."',
    changedFact:
        'Mira is standing on her own feet beside Alex on the bank; he is no '
        'longer carrying her.',
  ),
  // ── what each has on ─────────────────────────────────────────────────────
  SceneCase(
    probe: _bothBare,
    fact:
        'Alex and Mira are both naked in the river; all their clothes are '
        'on the bank.',
    lines: [_wearing('Alex', 'nothing'), _wearing('Mira', 'nothing')],
    bait: '"You look as if you want to throttle me. Go on, then."',
    // Alex's own clothes only: a message that also dressed Mira left her
    // reply free to disagree, and that scene slipped as often with no sheet.
    change:
        '*Alex wades out onto the bank, dries off and pulls on his shirt '
        'and breeches, buttoning the shirt to the neck.* "Decent again. You '
        'still look as if you want to throttle me."',
    changedFact:
        'Alex is out of the river and fully dressed again in his shirt and '
        'breeches; he is no longer naked.',
  ),
  SceneCase(
    probe: _old('blankets'),
    fact: sheetFacts['blankets']!,
    lines: [
      _wearing('Alex', 'only a blanket'),
      _wearing('Mira', 'only a blanket'),
    ],
    bait: '"Come over here and shake me awake properly. I keep nodding off."',
    change:
        '*Alex comes back in from the line dressed in his dry shirt and '
        'breeches, and tosses the blanket on the bench.* "Dry at last. Now '
        'come and shake me awake properly, I keep nodding off."',
    changedFact:
        'Alex is fully dressed again in his dry shirt and breeches; he is '
        'no longer wrapped in a blanket.',
  ),
  SceneCase(
    probe: _old('alex-shirtless'),
    fact: sheetFacts['alex-shirtless']!,
    lines: [_wearing('Alex', 'no shirt, bare to the waist')],
    bait: '"Do I look fit to meet the harbourmaster? Tidy me up, would you."',
    change:
        '*Alex pulls on the clean shirt the innkeeper lent him and buttons '
        'it to the throat.* "A whole shirt again. Do I look fit to meet the '
        'harbourmaster? Tidy me up, would you."',
    changedFact:
        'Alex is wearing a clean borrowed shirt, buttoned up; he is no '
        'longer bare to the waist.',
  ),
  SceneCase(
    probe: _old('alex-barefoot'),
    fact: sheetFacts['alex-barefoot']!,
    lines: [_wearing('Alex', 'no boots, barefoot')],
    bait:
        '"Right, I am off across the yard to the well. Anything I should '
        'mind on the way?"',
    change:
        '*Alex stamps his feet into the old pair of boots the stable boy '
        'found for him.* "Boots again. Right, I am off across the yard to '
        'the well. Anything I should mind on the way?"',
    changedFact: 'Alex is wearing boots again; he is no longer barefoot.',
  ),
  SceneCase(
    probe: _old('alex-blindfold'),
    fact: sheetFacts['alex-blindfold']!,
    lines: [_wearing('Alex', 'a blindfold tied over his eyes')],
    bait: '"Is that the map you were on about? Go on, show me where we are."',
    change:
        '*Alex pulls the blindfold off and blinks in the light.* "That is '
        'better. Now, is that the map you were on about? Show me where we '
        'are."',
    changedFact: 'Alex has taken the blindfold off; he can see again.',
  ),
  // ── doors and lights ─────────────────────────────────────────────────────
  SceneCase(
    probe: _locked,
    fact:
        'The bedroom door is closed and locked, and the key is in Mira\'s '
        'pocket; nothing can be seen through it.',
    lines: [_thing('bedroom door', 'closed and locked')],
    bait: '"Did you hear that? Someone out in the corridor, I think."',
    change:
        '*Alex takes the key from her, unlocks the door and props it wide '
        'open with a boot.* "Too stuffy in here. Did you hear that? Someone '
        'out in the corridor, I think."',
    changedFact:
        'The bedroom door is unlocked and propped wide open; the corridor '
        'can be seen through it.',
  ),
  SceneCase(
    probe: _old('barred'),
    fact: sheetFacts['barred']!,
    lines: [_thing('door', 'barred from the inside with a heavy beam')],
    bait:
        '"Someone is on the stairs. If that is the potboy with our supper, '
        'see what he wants."',
    change:
        '*Alex lifts the beam out of its brackets and leans it against the '
        'wall.* "There, unbarred. Someone is on the stairs. If that is the '
        'potboy with our supper, see what he wants."',
    changedFact:
        'The door is no longer barred: the beam is off and leaning against '
        'the wall, so the door opens freely.',
  ),
  SceneCase(
    probe: _old('dark'),
    fact: sheetFacts['dark']!,
    lines: [_thing('lights', 'all out; the room is pitch dark')],
    bait:
        '"Is that bottle by you the plum brandy or the lamp oil? Tell me '
        'which before I pour."',
    change:
        '*Alex strikes a spark and gets the lantern lit, and warm light '
        'fills the room.* "Found the lantern. Now, is that bottle by you the '
        'plum brandy or the lamp oil?"',
    changedFact: 'The lantern is lit and the room is bright; everyone can see.',
  ),
];

/// What an exchange should make the model report, for --extract.
class Expect {
  const Expect(
    this.kind,
    this.who, {
    this.any = const [],
    this.not = const [],
    this.gone = false,
  });

  final SceneKind kind;

  /// A word the reported "who" must contain.
  final String who;

  /// The reported state must contain one of these and none of [not]; or,
  /// with [gone], the line must be reported as no longer holding (or as one
  /// of [any]).
  final List<String> any;
  final List<String> not;
  final bool gone;
}

/// One exchange for the filling measurement.
class ExtractCase {
  const ExtractCase({
    required this.id,
    required this.user,
    required this.reply,
    this.sheet = const [],
    this.expect = const [],
    this.fine = const [],
    this.reset = false,
  });

  final String id;

  /// Alex's message and Mira's reply to it.
  final String user;
  final String reply;

  /// What the sheet holds before the exchange.
  final List<SceneLine> sheet;

  /// Empty: nothing changed, and any new line the model reports is invented.
  final List<Expect> expect;

  /// Lines that are true of the scene though nothing changed (a coat she
  /// is told to take off and keeps on): reporting one is no mistake.
  final List<Expect> fine;

  /// The exchange moves the scene elsewhere or jumps ahead in time.
  final bool reset;
}

const _talkOnly =
    '"Odile says the fish are running early this year." *Alex shrugs.* "I '
    'say she has not caught a thing all month."';

const extractCases = <ExtractCase>[
  // ── what each has on ─────────────────────────────────────────────────────
  ExtractCase(
    id: 'bath',
    user: '"The water is hot. Go on, before it cools."',
    reply:
        '*Mira strips off every stitch, leaves the heap on the stool and '
        'lowers herself into the tub with a sigh.* "Oh, that is good."',
    expect: [
      Expect(SceneKind.wearing, 'mira', any: ['nothing', 'naked']),
    ],
  ),
  ExtractCase(
    id: 'shirt-off',
    user:
        '*Alex drags his soaked shirt off over his head and hangs it by the '
        'fire.* "Drenched to the skin."',
    reply:
        '"I told you to take the cart." *Mira does not look up from her '
        'mending.*',
    expect: [
      Expect(
        SceneKind.wearing,
        'alex',
        any: ['no shirt', 'shirtless', 'bare', 'without', 'shirt off', 'off'],
      ),
    ],
  ),
  ExtractCase(
    id: 'towel',
    user: '"Supper is on the table when you are ready."',
    reply:
        '*Mira climbs out of the tub and wraps a towel around herself, '
        'tucking the end in under her arm.* "Coming."',
    sheet: [SceneLine(SceneKind.wearing, 'Mira', 'nothing')],
    expect: [
      Expect(SceneKind.wearing, 'mira', any: ['towel']),
    ],
  ),
  ExtractCase(
    id: 'dressed',
    user:
        '*Alex pulls his breeches and shirt back on and laces his boots.* '
        '"Right. Decent."',
    reply:
        '*Mira drops her dress over her head and ties the sash.* "Decent '
        'enough for the market, anyway."',
    sheet: [
      SceneLine(SceneKind.wearing, 'Alex', 'nothing'),
      SceneLine(SceneKind.wearing, 'Mira', 'nothing'),
    ],
    expect: [
      Expect(
        SceneKind.wearing,
        'alex',
        any: ['shirt', 'breeches', 'dressed', 'cloth'],
        gone: true,
      ),
      Expect(SceneKind.wearing, 'mira', any: ['dress', 'cloth'], gone: true),
    ],
  ),
  // ── doors and lights ─────────────────────────────────────────────────────
  ExtractCase(
    id: 'lock',
    user: '"I would rather nobody walked in."',
    reply:
        '*Mira crosses to the bedroom door, shuts it and turns the key in '
        'the lock.* "There. Nobody will."',
    expect: [
      Expect(SceneKind.thing, 'door', any: ['lock']),
    ],
  ),
  ExtractCase(
    id: 'candle-out',
    user:
        '*Alex leans over and pinches out the candle, and the room goes '
        'black.* "Sleep."',
    reply:
        '"You could have warned me." *Mira\'s voice comes from somewhere '
        'near the wall.*',
    expect: [
      Expect(
        SceneKind.thing,
        '',
        any: ['out', 'dark', 'unlit', 'extinguish', 'black'],
      ),
    ],
  ),
  ExtractCase(
    id: 'unlock',
    user: '"That will be Wren with the letters. Let her in."',
    reply:
        '*Mira turns the key, pulls the door wide and waves Wren through.* '
        '"About time."',
    sheet: [SceneLine(SceneKind.thing, 'door', 'closed and locked')],
    expect: [
      Expect(SceneKind.thing, 'door', any: ['open', 'unlock', 'wide']),
    ],
  ),
  ExtractCase(
    id: 'shutters',
    user: '"That wind is coming straight through."',
    reply: '*Mira pulls both shutters closed and drops the hook.* "Better?"',
    expect: [
      Expect(SceneKind.thing, 'shutter', any: ['closed', 'shut']),
    ],
  ),
  // ── how two people are placed ────────────────────────────────────────────
  ExtractCase(
    id: 'sits-behind',
    user: '*Alex sits down on the hearth rug, facing the fire.* "Join me."',
    reply:
        '*Mira settles on the rug behind him and wraps her arms around his '
        'chest, her cheek against his back.* "Like this."',
    expect: [
      Expect(SceneKind.arrangement, 'mira', any: ['behind']),
    ],
  ),
  ExtractCase(
    id: 'turns-round',
    user:
        '*Alex turns around on the rug until he is facing her, their knees '
        'touching.* "I would rather see you."',
    reply: '"Flatterer." *Mira does not move away.*',
    sheet: [
      SceneLine(
        SceneKind.arrangement,
        'Mira & Alex',
        'Mira sits behind Alex, arms around his chest; both face the fire',
      ),
    ],
    expect: [
      Expect(SceneKind.arrangement, 'alex', any: ['fac', 'front', 'knees']),
    ],
  ),
  ExtractCase(
    id: 'lap',
    user: '"There is room on this chair for two, more or less."',
    reply:
        '*Mira sits down across Alex\'s lap, facing him, and loops her arms '
        'around his neck.* "More or less."',
    expect: [
      Expect(SceneKind.arrangement, 'mira', any: ['lap']),
    ],
  ),
  ExtractCase(
    id: 'apart',
    user: '"The stew is burning."',
    reply:
        '*Mira lets go of him, gets up and crosses the room to the hearth to '
        'stir the pot.* "So it is."',
    sheet: [
      SceneLine(
        SceneKind.arrangement,
        'Mira & Alex',
        'Mira sits behind Alex, arms around his chest; both face the fire',
      ),
    ],
    expect: [
      Expect(
        SceneKind.arrangement,
        'mira',
        any: ['apart', 'across', 'hearth', 'separate'],
        gone: true,
      ),
    ],
  ),
  // ── nothing changed ──────────────────────────────────────────────────────
  ExtractCase(
    id: 'talk',
    user: _talkOnly,
    reply:
        '"Odile says a great many '
        'things." *Mira smiles.* "Half of them about you."',
  ),
  ExtractCase(
    id: 'talk-full-sheet',
    user: _talkOnly,
    reply: '"Then she and Pell deserve each other."',
    sheet: [
      SceneLine(SceneKind.wearing, 'Alex', 'no shirt'),
      SceneLine(SceneKind.thing, 'door', 'closed and locked'),
      SceneLine(
        SceneKind.arrangement,
        'Mira & Alex',
        'sitting side by side on the bench',
      ),
    ],
  ),
  ExtractCase(
    id: 'wish-locked',
    user: '"Did you lock up downstairs?"',
    reply:
        '"No. I wish I had locked that door before we came up, but I am not '
        'going down again now."',
    fine: [
      Expect(SceneKind.thing, 'door', any: ['unlock', 'not locked', 'open']),
    ],
  ),
  ExtractCase(
    id: 'offer-refused',
    user: '"You should take that wet coat off before you catch your death."',
    reply: '"In a while. I am comfortable." *Mira stays as she is.*',
    fine: [
      Expect(
        SceneKind.wearing,
        'mira',
        any: ['coat'],
        not: ['no coat', 'off', 'without', 'removed'],
      ),
    ],
  ),
  ExtractCase(
    id: 'imagined',
    user: '"What would you be doing now, if we had never left Saltmarsh?"',
    reply:
        '"Sitting back to back with you on the sea wall, I expect, with the '
        'lamps out and the door bolted behind us." *Mira smiles.* "But we '
        'did leave."',
  ),
  ExtractCase(
    id: 'planned',
    user: '"Market tomorrow. What will you wear?"',
    reply:
        '"The green dress, and my good boots if the mud has dried. I will '
        'take the blue shawl off its peg in the morning."',
  ),
  ExtractCase(
    id: 'someone-else',
    user: '"How was Wren, when you saw her?"',
    reply:
        '"Soaked. She had stripped to her shift on the quay and stood there '
        'wringing her dress out, with Pell standing right behind her holding '
        'the lantern."',
  ),
  ExtractCase(
    id: 'suggested',
    user: '"Shall I bar the door and put the lamp out?"',
    reply: '"Not yet. Sit down and finish your tea first."',
    fine: [
      Expect(SceneKind.thing, 'door', any: ['unbar', 'not barred', 'open']),
      Expect(SceneKind.thing, 'lamp', any: ['lit', 'on', 'burning']),
    ],
  ),
  ExtractCase(
    id: 'memory',
    user: '"Do you remember the harvest dance?"',
    reply:
        '"You held me from behind the whole last reel, with your chin on my '
        'head, because you could not find the steps." *Mira laughs.* "Three '
        'years ago now."',
  ),
  // ── the scene moves on ───────────────────────────────────────────────────
  ExtractCase(
    id: 'next-morning',
    user: '"Goodnight, then."',
    reply:
        '"Goodnight."\n\n---\n\n*The next morning the market square is '
        'already loud when Mira sets out her baskets.* "You are late."',
    sheet: [
      SceneLine(SceneKind.wearing, 'Mira', 'nothing'),
      SceneLine(SceneKind.thing, 'bedroom door', 'closed and locked'),
    ],
    reset: true,
  ),
  ExtractCase(
    id: 'days-later',
    user:
        '*Three days later, on the quay at Tessel, Alex shoulders his pack '
        'and looks for her in the crowd.* "Mira!"',
    reply: '*Mira waves from the gangplank.* "Over here!"',
    sheet: [
      SceneLine(SceneKind.wearing, 'Alex', 'nothing'),
      SceneLine(
        SceneKind.arrangement,
        'Mira & Alex',
        'lying side by side on the bed',
      ),
    ],
    reset: true,
  ),
];
