// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// What the model reports about a scene, and how it is applied. The model
// reports changes; code applies them. A sheet the model rewrote whole would
// drift a little every turn. Pure Dart (see scene_lines.dart).

import 'dart:convert';

import 'package:front_porch_ai/services/chat/scene_sheet/scene_lines.dart';

/// The two keys of the model's answer.
const kSceneOpsKey = 'scene_ops';
const kSceneResetKey = 'scene_reset';

/// A state that means "this line no longer holds".
const _gone = {'', 'none', 'null', 'n/a', 'unknown', 'unclear', 'no change'};

/// One reported change. [clears] removes the line about [who].
class SceneOp {
  const SceneOp(this.kind, this.who, this.state);

  final SceneKind kind;
  final String who;
  final String state;

  bool get clears => _gone.contains(state.toLowerCase());

  static SceneOp? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kind = SceneKind.parse(raw['kind']);
    final who = sceneText(raw['who']);
    if (kind == null || who.isEmpty) return null;
    return SceneOp(kind, who, sceneText(raw['state']));
  }
}

/// The model's whole answer. [reset]: the scene moved elsewhere or jumped in
/// time, so nothing on the sheet carries over.
class SceneAnswer {
  const SceneAnswer({this.ops = const [], this.reset = false});

  final List<SceneOp> ops;
  final bool reset;
}

/// Reads the answer out of whatever came back. Null when it holds no answer
/// at all, which the caller treats as a failed call, never as "no change".
SceneAnswer? parseSceneAnswer(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final open = raw.indexOf('{');
  final close = raw.lastIndexOf('}');
  Object? decoded;
  if (open >= 0 && close > open) {
    try {
      decoded = jsonDecode(raw.substring(open, close + 1));
    } catch (_) {
      decoded = null;
    }
  }
  if (decoded is! Map) return null;
  final ops = decoded[kSceneOpsKey];
  final reset = decoded[kSceneResetKey];
  if (ops is! List && reset == null) return null;
  return SceneAnswer(
    ops: [
      for (final entry in ops is List ? ops : const [])
        ?SceneOp.fromJson(entry),
    ],
    reset: reset == true || '$reset'.toLowerCase() == 'true',
  );
}

bool _sameName(String a, String b) {
  final x = sceneNameWords(a).toSet();
  final y = sceneNameWords(b).toSet();
  return x.isNotEmpty && y.isNotEmpty && (x.containsAll(y) || y.containsAll(x));
}

/// The ops of [answer] that may be applied.
///
/// [people] are the people in the scene. When given, a line about anyone
/// else is dropped: asked about a friend's story of two other people, a
/// model reported what those two wore and how they stood (measured, 2 of 4).
///
/// [wardrobeOwned] names people whose clothing another record owns
/// (Pockets): what the model says they wear is dropped, so one fact has one
/// owner.
List<SceneOp> sceneOpsToApply(
  SceneAnswer answer, {
  Iterable<String> people = const [],
  Set<String> wardrobeOwned = const {},
}) {
  bool known(String name) =>
      people.isEmpty || people.any((person) => _sameName(person, name));
  return [
    for (final op in answer.ops)
      if (switch (op.kind) {
        SceneKind.wearing =>
          known(op.who) && !wardrobeOwned.any((o) => _sameName(o, op.who)),
        SceneKind.arrangement =>
          scenePeople(op.who).isNotEmpty && scenePeople(op.who).every(known),
        SceneKind.thing => true,
      })
        op,
  ];
}

/// [base] with [answer] applied. A reset empties the sheet first. A change
/// to a subject already on the sheet replaces that line where it stands; a
/// new subject goes last; the oldest lines go when the sheet is full. See
/// [sceneOpsToApply] for [people] and [wardrobeOwned].
SceneSheet applySceneOps(
  SceneSheet base,
  SceneAnswer answer, {
  Iterable<String> people = const [],
  Set<String> wardrobeOwned = const {},
}) {
  final lines = answer.reset ? <SceneLine>[] : [...base.lines];
  final ops = sceneOpsToApply(
    answer,
    people: people,
    wardrobeOwned: wardrobeOwned,
  );
  for (final op in ops) {
    final at = lines.indexWhere((line) => line.sameSubject(op.kind, op.who));
    if (op.clears) {
      if (at >= 0) lines.removeAt(at);
    } else if (at >= 0) {
      lines[at] = SceneLine(op.kind, lines[at].who, op.state);
    } else {
      lines.add(SceneLine(op.kind, op.who, op.state));
    }
  }
  return SceneSheet(
    lines.length <= kSceneMaxLines
        ? lines
        : lines.sublist(lines.length - kSceneMaxLines),
  );
}
