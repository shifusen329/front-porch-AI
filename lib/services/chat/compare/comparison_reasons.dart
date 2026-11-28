// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Why one reply was preferred over another, or what a reply got wrong: the
// built-in list a comparison's tags are picked from. Pure Dart.
//
// Each record stores this list's version beside the ids it cites, so the
// list can grow, or give way to the user's own principles, without making
// an earlier record ambiguous. Never reuse an id for a different meaning.

/// Bumped whenever a reason is added, reworded or retired.
const kComparisonReasonsVersion = 1;

enum ComparisonReasonGroup {
  continuity('Continuity'),
  character('Character'),
  writing('Writing');

  const ComparisonReasonGroup(this.label);
  final String label;
}

class ComparisonReason {
  const ComparisonReason(this.id, this.group, this.label, this.principle);

  /// Stable, stored in records.
  final String id;
  final ComparisonReasonGroup group;

  /// What the user taps.
  final String label;

  /// The rule a reply should keep, as a sentence: the seed of a principle
  /// for the later pass that has the model judge its own replies.
  final String principle;
}

const kComparisonReasons = [
  ComparisonReason(
    'c.position',
    ComparisonReasonGroup.continuity,
    'Position',
    'A reply keeps people where and how the scene has them, unless it '
        'shows them move.',
  ),
  ComparisonReason(
    'c.wearing',
    ComparisonReasonGroup.continuity,
    'Clothing',
    'A reply keeps what each person has on, unless it shows them dress or '
        'undress.',
  ),
  ComparisonReason(
    'c.thing',
    ComparisonReasonGroup.continuity,
    'Door, light or object',
    'A reply keeps doors, lights and objects as the scene left them, '
        'unless it shows them change.',
  ),
  ComparisonReason(
    'c.time',
    ComparisonReasonGroup.continuity,
    'Time or place',
    'A reply stays in the time and place the scene is in, and after a '
        'skip it starts from the new one.',
  ),
  ComparisonReason(
    'c.fact',
    ComparisonReasonGroup.continuity,
    'Earlier fact',
    'A reply does not contradict what the story has already established.',
  ),
  ComparisonReason(
    'c.knows',
    ComparisonReasonGroup.continuity,
    'Knows too much',
    'A character acts only on what they could have seen, heard or been '
        'told.',
  ),
  ComparisonReason(
    'v.voice',
    ComparisonReasonGroup.character,
    'Out of character',
    'A reply sounds and acts like the character as written.',
  ),
  ComparisonReason(
    'v.user',
    ComparisonReasonGroup.character,
    'Wrote for me',
    'A reply never speaks, acts or decides for the user\'s character.',
  ),
  ComparisonReason(
    'v.ignored',
    ComparisonReasonGroup.character,
    'Ignored what I wrote',
    'A reply answers what the user just wrote.',
  ),
  ComparisonReason(
    'w.repeat',
    ComparisonReasonGroup.writing,
    'Repetitive',
    'A reply does not repeat itself or the replies before it.',
  ),
  ComparisonReason(
    'w.length',
    ComparisonReasonGroup.writing,
    'Length',
    'A reply is as long as the moment calls for.',
  ),
  ComparisonReason(
    'w.pace',
    ComparisonReasonGroup.writing,
    'Pacing',
    'A reply moves the scene on without rushing past it.',
  ),
  ComparisonReason(
    'w.prose',
    ComparisonReasonGroup.writing,
    'Better writing',
    'A reply is written well: concrete, varied and in the story\'s voice.',
  ),
];

/// The reasons a slip can be marked with: the continuity ones.
List<ComparisonReason> get kComparisonSlipReasons => [
  for (final r in kComparisonReasons)
    if (r.group == ComparisonReasonGroup.continuity) r,
];

ComparisonReason? comparisonReasonById(String id) {
  for (final r in kComparisonReasons) {
    if (r.id == id) return r;
  }
  return null;
}
