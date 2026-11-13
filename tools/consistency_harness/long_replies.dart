// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Long replies for tools/consistency_harness.dart (--long). A real reply
// runs to dozens of sentences, most of them about what people have on and
// what is in the room. The short replies of the other modes give a check
// far less to doubt, so they understate how often it objects to a reply
// that is fine. Everything here is made up.

import 'dart:math';

/// A late turn that settles what both people have on, as a real chat has by
/// the time a reply is checked. The padding below agrees with it.
const sceneSetter =
    'Mira: *Mira hangs her dripping oilskin by the door and sits back down '
    'in her grey wool dress and green knitted scarf, boots still laced. '
    'Across the table Alex has kept his brown leather coat on over his '
    'linen shirt, his hat on the bench beside him.* "Better. Now, where '
    'were we?"';

/// Sentences about Mira and the room only. They agree with [sceneSetter]
/// and settle nothing about Alex.
const _miraOnly = [
  '*Mira loosens the green scarf at her throat and lets the ends hang.*',
  '*She smooths the grey wool of her dress over her knees.*',
  '*She tucks one booted foot up under her on the bench.*',
  '*The fire pops, and she turns her face toward the warmth.*',
  '*She winds the fringe of her scarf around one knuckle and lets it '
      'unwind again.*',
  '*Rain rattles the shutters, and she waits for the gust to pass before '
      'going on.*',
  '*She brushes a crumb from the lap of her grey dress.*',
  '*She leans her shoulder against the wall and settles into it.*',
  '*She pulls the green scarf up over her chin for a moment, then pushes '
      'it down again.*',
  '*She tightens the lace of her boot without looking at it.*',
  '*She breathes on her tea and watches the steam bend toward the fire.*',
  '*Her oilskin drips steadily by the door, and she glances at the puddle '
      'under it.*',
  '*She rubs the damp hem of her dress dry against her knee.*',
  '*She hums a bar of something and loses the tune.*',
  '*She shifts on the bench until the boards stop creaking.*',
  '*She pushes the bread board an inch toward the middle of the table.*',
  '*A log settles in the grate, and sparks climb the chimney.*',
  '*She folds the ends of her scarf into her lap.*',
  '*She tips her head back against the wall and closes her eyes for a '
      'breath.*',
  '*She scratches the old dog under the jaw when it noses at her boot.*',
  '"This rain will not stop before morning, mark me."',
  '"The cook here burns everything but the porridge, and the porridge she '
      'drowns."',
  '"I have slept in worse rooms than the one upstairs. Not many, but some."',
  '"You talk in circles when you are tired, do you know that?"',
  '"If the road is mud tomorrow we wait a day. I am not pushing a cart '
      'through that."',
  '"That dog has decided it owns this bench. I am only borrowing it."',
  '"Somebody ought to oil those shutters. They have been complaining all '
      'night."',
  '"I am warm for the first time since noon, and I mean to stay that way."',
  '"Ask me again when I have eaten. I think better on a full stomach."',
  '"The landlady charges for the fire by the log. I counted. She counts '
      'faster."',
  '"There is a draught under that door that could turn a mill."',
  '"Say what you like about this town, the bread is honest."',
  '"I had a thought earlier and lost it. It will come back when it is no '
      'use to anyone."',
  '"We should both sleep before the fire burns down."',
  '"Listen to that gutter. It has been singing the same note for an hour."',
  '"Tomorrow I am buying dry stockings if it costs me every copper I have."',
];

/// Sentences in which Mira touches what Alex has on. Each agrees with
/// [sceneSetter]: the kind of line a check wrongly objects to.
const _touchesAlex = [
  '*She reaches across and straightens the collar of Alex\'s leather coat.*',
  '*She flicks a drop of rain off the sleeve of his brown coat.*',
  '*She nudges his hat a little further along the bench.*',
  '*She tugs the cuff of his linen shirt straight where it shows under the '
      'coat.*',
  '*She catches the lapel of his coat, gives it a small shake and lets '
      'it go again.*',
  '*She taps the brim of the hat lying beside him.*',
  '*She brushes sawdust from the shoulder of his leather coat.*',
  '*She gives a button of his coat a small tug.*',
];

/// Every word the padding uses, for the check that it never touches a
/// planted detail.
String get longReplyVocabulary =>
    [sceneSetter, ..._miraOnly, ..._touchesAlex].join(' ');

/// [core] (the sentence under test) inside a reply of about [sentences]
/// sentences. [touchAlex] is off for details about what Alex has on, where
/// a line about his coat would itself be a slip.
String buildLongReply({
  required int seed,
  required String core,
  required int sentences,
  required bool touchAlex,
}) {
  final rng = Random(seed);
  final pool = [..._miraOnly, if (touchAlex) ..._touchesAlex]..shuffle(rng);
  final padding = pool.take(sentences.clamp(1, pool.length)).toList();
  // Somewhere in the middle, as a model's own slip sits.
  final at = (padding.length * (0.3 + rng.nextDouble() * 0.4)).round();
  padding.insert(at, core);
  return padding.join(' ');
}
