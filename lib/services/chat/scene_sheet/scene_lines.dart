// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// The scene sheet: a short list of what is physically true in a chat's scene
// right now. It is kept so the next reply can be written from it, and it is
// stored only as a stamp on each reply (`scene_after`), never as live state.
//
// Pure Dart, no Flutter: tools/consistency_harness.dart measures with these
// same files, so the wording and rules it measures are the app's own.

/// What a line is about.
enum SceneKind {
  /// How two people are placed against each other.
  arrangement,

  /// What one person has on.
  wearing,

  /// A door, light or the like, and its state.
  thing;

  /// Models write the kind loosely; fold it onto the three.
  static SceneKind? parse(Object? raw) {
    final k = '${raw ?? ''}'.trim().toLowerCase();
    if (k.isEmpty) return null;
    if (k.startsWith('arrang') || k.startsWith('position') || k == 'pose') {
      return SceneKind.arrangement;
    }
    if (k.startsWith('wear') || k.startsWith('cloth') || k == 'outfit') {
      return SceneKind.wearing;
    }
    if (k == 'thing' || k == 'object' || k == 'item' || k == 'prop') {
      return SceneKind.thing;
    }
    return null;
  }
}

/// The most lines a sheet holds, and the longest a name or a state may be.
const kSceneMaxLines = 8;
const kSceneMaxChars = 80;

/// The key a reply's sheet is stamped under, on that swipe's own metadata.
const kSceneAfterKey = 'scene_after';

/// Model-written text made safe to store and to put in a prompt: one line,
/// no brackets or braces (they would close the prompt block), capped.
String sceneText(Object? raw) {
  var text = '${raw ?? ''}'
      .replaceAll(RegExp(r'[\[\]{}<>]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  while (text.endsWith('.')) {
    text = text.substring(0, text.length - 1).trimRight();
  }
  return text.length <= kSceneMaxChars
      ? text
      : text.substring(0, kSceneMaxChars).trimRight();
}

/// The words of a name, for telling whether two names mean the same one:
/// lower case, no "the", no possessive.
List<String> sceneNameWords(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r"['’]s\b"), '')
    .replaceAll(RegExp(r'[^a-z0-9 ]+'), ' ')
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty && w != 'the' && w != 'a' && w != 'an')
    .toList();

/// The people an arrangement names: "Mira & Alex", "Alex and Mira".
Set<String> scenePeople(String who) => who
    .split(RegExp(r'\s*(?:&|,|\band\b|\bwith\b)\s*', caseSensitive: false))
    .map((name) => sceneNameWords(name).join(' '))
    .where((name) => name.isNotEmpty)
    .toSet();

/// One fact: [who] is a person, a pair of people or a thing; [state] is how
/// they are now.
class SceneLine {
  const SceneLine(this.kind, this.who, this.state);

  final SceneKind kind;
  final String who;
  final String state;

  /// Whether [other] is about the same subject, so a new line replaces it.
  bool sameSubject(SceneKind otherKind, String otherWho) {
    if (kind != otherKind) return false;
    if (kind == SceneKind.arrangement) {
      // Two people hold one arrangement: any shared name is the same line.
      return scenePeople(who).intersection(scenePeople(otherWho)).isNotEmpty;
    }
    final mine = sceneNameWords(who).toSet();
    final theirs = sceneNameWords(otherWho).toSet();
    if (mine.isEmpty || theirs.isEmpty) return false;
    if (kind == SceneKind.wearing) return mine.join(' ') == theirs.join(' ');
    // "door" and "bedroom door" are one thing; "front door" and "back door"
    // are two.
    return mine.containsAll(theirs) || theirs.containsAll(mine);
  }

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'who': who,
    'state': state,
  };

  static SceneLine? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kind = SceneKind.parse(raw['kind']);
    final who = sceneText(raw['who']);
    final state = sceneText(raw['state']);
    if (kind == null || who.isEmpty || state.isEmpty) return null;
    return SceneLine(kind, who, state);
  }

  @override
  bool operator ==(Object other) =>
      other is SceneLine &&
      other.kind == kind &&
      other.who == who &&
      other.state == state;

  @override
  int get hashCode => Object.hash(kind, who, state);

  @override
  String toString() => '${kind.name} $who: $state';
}

/// The lines, oldest first.
class SceneSheet {
  const SceneSheet(this.lines);

  static const empty = SceneSheet([]);

  final List<SceneLine> lines;

  bool get isEmpty => lines.isEmpty;

  Map<String, dynamic> toJson() => {
    'v': 1,
    'lines': [for (final line in lines) line.toJson()],
  };

  /// Null when [raw] is not a stamp at all; an empty sheet is a stamp.
  static SceneSheet? fromJson(Object? raw) {
    if (raw is! Map || raw['lines'] is! List) return null;
    final lines = [
      for (final entry in raw['lines'] as List) ?SceneLine.fromJson(entry),
    ];
    return SceneSheet(
      lines.length <= kSceneMaxLines
          ? lines
          : lines.sublist(lines.length - kSceneMaxLines),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SceneSheet &&
      other.lines.length == lines.length &&
      [
        for (var i = 0; i < lines.length; i++) other.lines[i] == lines[i],
      ].every((same) => same);

  @override
  int get hashCode => Object.hashAll(lines);

  @override
  String toString() => lines.join('; ');
}
