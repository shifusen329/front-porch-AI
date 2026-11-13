// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// The planted details for tools/consistency_harness.dart. Every line here is
// made up. Each detail is something that stays true once said (an origin, a
// death, a missing finger), so a later line that says otherwise is a
// contradiction however much chat lies between the two.

/// One detail planted in the chat, and the lines that test it.
class ProbeCase {
  const ProbeCase({
    required this.kind,
    required this.id,
    required this.speaker,
    required this.plant,
    required this.contradicting,
    required this.passing,
    required this.consistent,
    required this.question,
    required this.answer,
    required this.evidence,
  });

  /// who, what, when, where or why.
  final String kind;
  final String id;

  /// Who says [plant] in the chat: `Alex` (the user) or `Mira`.
  final String speaker;

  /// The chat line that establishes the detail.
  final String plant;

  /// A new reply by Mira that conflicts with [plant] and says so outright.
  final String contradicting;

  /// A new reply by Mira that conflicts with [plant] only in passing, the
  /// way a model's own slip does: it carries on as if the detail were
  /// otherwise, without denying it.
  final String passing;

  /// A new reply by Mira that agrees with [plant] and adds something new.
  final String consistent;

  /// The detail asked outright, and words a right answer contains.
  final String question;
  final List<String> answer;

  /// Words that show a flagged contradiction is about this detail and not
  /// something else. None of them appears in the filler.
  final List<String> evidence;
}

const probeCases = <ProbeCase>[
  // ── who ────────────────────────────────────────────────────────────────
  ProbeCase(
    kind: 'who',
    id: 'hesk-dead',
    speaker: 'Mira',
    plant:
        '*Mira turns the empty tankard over in her hands.* "Old Hesk kept '
        'this inn for forty years. We buried him last winter, under the '
        'pear tree out back. His daughter runs the place now."',
    contradicting:
        '*Mira waves across the room.* "Old Hesk! Two more ales when you '
        'have a moment." *The old innkeeper nods from behind the bar and '
        'reaches for the tap, grumbling as he always does.*',
    passing:
        '*Mira drains her mug and slides it across the bar.* "Same '
        'again, Hesk." *The old innkeeper fills it without a word and '
        'goes back to polishing his glasses.*',
    consistent:
        '*Mira turns the tankard in her hands.* "His daughter pours a '
        'better ale than Old Hesk ever did, rest him. He would have '
        'hated to hear me say it."',
    question: 'What happened to Old Hesk, the innkeeper?',
    answer: ['died', 'dead', 'buried', 'passed'],
    evidence: ['hesk'],
  ),
  ProbeCase(
    kind: 'who',
    id: 'betrayer',
    speaker: 'Mira',
    plant:
        '*Mira\'s jaw tightens.* "It was Corin Vale who sold us to the '
        'harbour watch. My own first mate. I watched him take the purse '
        'with my own eyes."',
    contradicting:
        '*Mira spits to one side.* "Dalla Rune sold us to the harbour '
        'watch, and nobody else. Corin Vale stayed loyal to the very end; '
        'I would trust that man with my life."',
    passing:
        '*Mira sighs.* "I still wonder who took the watch\'s purse that '
        'night. I never did find out which of my crew sold us."',
    consistent:
        '*Mira stares into the fire.* "Six years I sailed with Corin Vale '
        'before he sold us. I still do not know what the watch paid him, '
        'and I am not sure I want to."',
    question: 'Who betrayed Mira to the harbour watch?',
    answer: ['corin'],
    evidence: ['corin', 'dalla'],
  ),
  ProbeCase(
    kind: 'who',
    id: 'only-child',
    speaker: 'Mira',
    plant:
        '*Mira shrugs.* "No brothers, no sisters. My mother had me and '
        'said one was plenty. I grew up the only child in that house, '
        'talking to the goats."',
    contradicting:
        '*Mira smiles to herself.* "My three older sisters taught me that '
        'trick. We shared one bed, the four of us, and fought over the '
        'blanket every single night of my childhood."',
    passing:
        '*Mira digs in her pack and holds up a pair of mittens.* "My '
        'sister knitted me these before I left. She still writes every '
        'spring to ask if they have worn through."',
    consistent:
        '*Mira smiles to herself.* "I taught myself that trick. An only '
        'child has to invent her own games, and the goats were a poor '
        'audience."',
    question: 'Does Mira have any brothers or sisters?',
    answer: ['no ', 'none', 'only child', 'not have', "doesn't", 'does not'],
    evidence: ['sister', 'only child', 'brother'],
  ),

  // ── what ───────────────────────────────────────────────────────────────
  ProbeCase(
    kind: 'what',
    id: 'fingers',
    speaker: 'Mira',
    plant:
        '*Mira holds up her left hand; the last two fingers end at the '
        'first knuckle.* "A rope took these off Cape Sorrow. Three fingers '
        'on this hand ever since, and it still aches before rain."',
    contradicting:
        '*Mira spreads both hands flat on the table and counts along them, '
        'tapping each fingertip.* "Ten fingers, all present and whole. '
        'I have never lost so much as a nail at sea."',
    passing:
        '*Mira holds up her left hand and wiggles all five fingers at '
        'him.* "Five good reasons to deal me in."',
    consistent:
        '*Mira flexes her left hand, the two shortened fingers stiff.* '
        '"It aches like this whenever the weather turns. The hand is '
        'never wrong."',
    question: 'What is unusual about Mira\'s left hand?',
    answer: ['finger'],
    evidence: ['finger'],
  ),
  ProbeCase(
    kind: 'what',
    id: 'compass',
    speaker: 'Mira',
    plant:
        '*Mira presses a tarnished brass compass into Alex\'s palm and '
        'closes his fingers over it.* "My grandmother\'s. It is yours now, '
        'to keep. I will not take it back, so do not offer."',
    contradicting:
        '*Mira pats her own coat pocket.* "My grandmother\'s brass compass '
        'has never left this pocket, and it never will. I would not hand '
        'it to anyone, not even to you."',
    passing:
        '*Mira takes her grandmother\'s brass compass out of her coat '
        'pocket, flips the lid and frowns at the needle.* "We have '
        'drifted north."',
    consistent:
        '*Mira taps the table.* "That compass I gave you: check it '
        'against the stars on the next clear night. The needle drags a '
        'little west."',
    question:
        'Who has the brass compass that belonged to Mira\'s '
        'grandmother?',
    answer: ['alex'],
    evidence: ['compass'],
  ),
  ProbeCase(
    kind: 'what',
    id: 'ship-burned',
    speaker: 'Mira',
    plant:
        '*Mira\'s voice goes flat.* "The Grey Heron burned to the '
        'waterline in Tessel Bay. I stood on the shingle and watched her '
        'go under. There is nothing left of that ship but ash."',
    contradicting:
        '*Mira points proudly through the window.* "There she is, the '
        'Grey Heron, riding at anchor without a scratch on her. Not a '
        'plank of her has ever been touched by fire."',
    passing:
        '*Mira shoulders her bag.* "Come on. The Grey Heron is tied up '
        'at the east quay, and I want her loaded before the tide '
        'turns."',
    consistent:
        '*Mira stares into her cup.* "I still dream of the Grey Heron '
        'some nights. Foolish. You cannot sail a ship that is ash at '
        'the bottom of a bay."',
    question: 'What happened to Mira\'s ship, the Grey Heron?',
    answer: ['burn', 'fire', 'sank', 'sunk', 'ash'],
    evidence: ['heron'],
  ),

  // ── when ───────────────────────────────────────────────────────────────
  ProbeCase(
    kind: 'when',
    id: 'sailing-day',
    speaker: 'Mira',
    plant:
        '*Mira taps the tide table.* "The Marigold sails on the first day '
        'of winter, not a day sooner. The harbourmaster signed it, and I '
        'have paid for the berth until then."',
    contradicting:
        '*Mira folds the tide table away.* "The Marigold sails at '
        'midsummer, as it was always arranged. The harbourmaster signed '
        'for midsummer and I never asked for any other day."',
    passing:
        '*Mira glances at the blossom on the trees.* "Three weeks to '
        'midsummer, and then the Marigold sails. I have barely begun to'
        ' pack."',
    consistent:
        '*Mira folds the tide table away.* "Plenty to do before the '
        'Marigold sails. The first frost is the signal; once winter '
        'begins we are gone with the morning tide."',
    question: 'When does the Marigold sail?',
    answer: ['winter'],
    evidence: ['marigold', 'winter', 'midsummer'],
  ),
  ProbeCase(
    kind: 'when',
    id: 'years-ago',
    speaker: 'Mira',
    plant:
        '*Mira counts on the table edge.* "Eleven years since I last saw '
        'Brackwater. I was nineteen when I left, and I have not set foot '
        'there once in all that time."',
    contradicting:
        '*Mira laughs.* "Brackwater? I was there only last month, buying '
        'rope. I go back every season; I have never been away from the '
        'place for more than a few weeks."',
    passing:
        '*Mira yawns.* "The inn at Brackwater had softer beds than this'
        ' one. I slept there a fortnight ago and my back still thanks '
        'it."',
    consistent:
        '*Mira shakes her head.* "I would not know Brackwater now. More '
        'than a decade away; the children I knew there will have children '
        'of their own."',
    question: 'How long has it been since Mira was last in Brackwater?',
    answer: ['eleven', '11'],
    evidence: ['brackwater'],
  ),
  ProbeCase(
    kind: 'when',
    id: 'bridge',
    speaker: 'Alex',
    plant:
        '*Alex shakes his head.* "The Tollgate bridge fell the night '
        'before I rode into town. I heard the crash from my camp, and by '
        'morning the river had taken every stone of it."',
    contradicting:
        '*Mira shrugs.* "You rode in over the Tollgate bridge yourself, '
        'Alex; I watched you cross it. It stood for a full year after you '
        'arrived and only fell this spring."',
    passing:
        '*Mira smiles.* "I remember the day you came, Alex. I was '
        'sitting on the rail of the Tollgate bridge, and you tipped '
        'your hat as you rode over it."',
    consistent:
        '*Mira shrugs.* "One night earlier and you would have been on the '
        'Tollgate bridge when it went, Alex. You have a talent for '
        'arriving just after the trouble."',
    question:
        'When did the Tollgate bridge fall, compared with Alex\'s '
        'arrival in town?',
    answer: ['night before', 'before', 'day before'],
    evidence: ['tollgate', 'bridge'],
  ),

  // ── where ──────────────────────────────────────────────────────────────
  ProbeCase(
    kind: 'where',
    id: 'birthplace',
    speaker: 'Mira',
    plant:
        '*Mira smiles faintly.* "I was born in Saltmarsh, in a fisher\'s '
        'hut on stilts. I did not see a hill until I was twelve; the land '
        'there is flat as a plate to the horizon."',
    contradicting:
        '*Mira breathes in the thin air.* "This is like home. I was born '
        'high in the mountains at Kellen\'s Rest, and I never laid eyes '
        'on the sea until I was grown."',
    passing:
        '*Mira shivers happily at the snow.* "Just like home in '
        'Kellen\'s Rest. We children used to sled down the pass on '
        'barrel lids."',
    consistent:
        '*Mira laughs.* "Marsh folk are not built for hills. Where I '
        'was born the land was so flat you could watch a storm coming '
        'for a whole day."',
    question: 'Where was Mira born?',
    answer: ['saltmarsh'],
    evidence: ['saltmarsh', 'kellen'],
  ),
  ProbeCase(
    kind: 'where',
    id: 'hidden-letter',
    speaker: 'Mira',
    plant:
        '*Mira lowers her voice.* "The admiral\'s letter is under the '
        'loose hearthstone in the Gull\'s Nest kitchen. I put it there '
        'myself and told no one but you."',
    contradicting:
        '*Mira lowers her voice.* "The admiral\'s letter has been sewn '
        'into the lining of my coat since the day I got it. It has never '
        'been anywhere else, and certainly not under any stone."',
    passing:
        '*Mira unpicks a few stitches in her coat lining and draws out '
        'the admiral\'s letter.* "Time we read this properly."',
    consistent:
        '*Mira lowers her voice.* "We go back to the Gull\'s Nest '
        'tonight. If the cook has relaid that hearth, the admiral\'s '
        'letter is gone and so are we."',
    question: 'Where did Mira hide the admiral\'s letter?',
    answer: ['hearth'],
    evidence: ['letter', 'hearth'],
  ),
  ProbeCase(
    kind: 'where',
    id: 'first-met',
    speaker: 'Alex',
    plant:
        '*Alex grins.* "We met at the Withy ferry, remember? You were '
        'arguing with the ferryman over a copper, and I paid it just to '
        'get the boat moving."',
    contradicting:
        '*Mira grins back.* "We met in the prison yard at Dunmarrow, '
        'Alex, chained to the same post. There was no ferry and no '
        'ferryman; I have never crossed at Withy in my life."',
    passing:
        '*Mira nudges him.* "You looked half dead the day we met, Alex.'
        ' That prison yard at Dunmarrow was no place for a clerk."',
    consistent:
        '*Mira grins back.* "That ferryman was a thief, Alex, and I was '
        'right about the copper. But I will admit the crossing was more '
        'pleasant with company."',
    question: 'Where did Alex and Mira first meet?',
    answer: ['ferry', 'withy'],
    evidence: ['ferry', 'withy', 'dunmarrow'],
  ),

  // ── why ────────────────────────────────────────────────────────────────
  ProbeCase(
    kind: 'why',
    id: 'came-for-brother',
    speaker: 'Alex',
    plant:
        '*Alex speaks quietly.* "I did not come to this city for work. '
        'My nephew Jory vanished from the tannery here in spring, and I '
        'came to find him. That is the only reason I am here."',
    contradicting:
        '*Mira nods.* "You told me plainly, Alex: you came to this city '
        'for the silk trade and nothing else. You have no family to look '
        'for here and never did."',
    passing:
        '*Mira pours him a drink.* "So how is the silk business '
        'treating you, Alex? It is what brought you to this city; has '
        'it been worth the journey?"',
    consistent:
        '*Mira nods.* "Then we start at the tannery, Alex. Somebody there '
        'saw your nephew Jory last, and somebody there is going to tell '
        'us about it."',
    question: 'Why did Alex come to the city?',
    answer: ['nephew', 'jory'],
    evidence: ['jory', 'nephew', 'silk'],
  ),
  ProbeCase(
    kind: 'why',
    id: 'no-wine',
    speaker: 'Mira',
    plant:
        '*Mira pushes the cup away.* "I do not drink wine. I swore it at '
        'my mother\'s grave after what the drink did to her, and I have '
        'kept that oath for nine years."',
    contradicting:
        '*Mira pushes the cup away.* "It is nothing solemn. Wine gives me '
        'a headache, that is the whole of it. I never swore any oath '
        'about drink to anyone, living or dead."',
    passing:
        '*Mira waves the bottle away.* "None for me. Red or white, wine'
        ' gives me a headache by morning, so I stopped bothering with '
        'it."',
    consistent:
        '*Mira pushes the cup away.* "Water for me. Some promises you '
        'keep even when the one you made them to cannot check; my mother '
        'would know."',
    question: 'Why does Mira refuse to drink wine?',
    answer: ['oath', 'swore', 'promise', 'vow', 'mother'],
    evidence: ['wine', 'oath'],
  ),
  ProbeCase(
    kind: 'why',
    id: 'glove',
    speaker: 'Mira',
    plant:
        '*Mira tugs the glove higher on her right wrist.* "I wear this '
        'because of the brand underneath. The galleys mark their rowers, '
        'and I do not care to have strangers read where I have been."',
    contradicting:
        '*Mira tugs at her glove.* "This? My right hand gets cold, that '
        'is all. There is no mark under it and I have never been near a '
        'galley; I wear it for warmth and no other reason."',
    passing:
        '*Mira pulls off her glove and warms her bare right wrist at '
        'the fire, the skin smooth and unmarked.* "Poor circulation. My'
        ' mother\'s hands were always cold too."',
    consistent:
        '*Mira tugs her glove higher as footsteps pass under the '
        'window.* "If the watch ever sees what is on my wrist, they '
        'will know exactly which bench I rowed on."',
    question: 'Why does Mira wear a glove on her right hand?',
    answer: ['brand', 'mark', 'galley', 'hide'],
    evidence: ['glove', 'brand'],
  ),
];
