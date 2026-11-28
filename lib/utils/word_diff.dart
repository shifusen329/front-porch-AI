// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

/// One run of a comparison between two texts.
enum WordDiffKind { same, added, removed }

class WordDiffPart {
  const WordDiffPart(this.kind, this.text);
  final WordDiffKind kind;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is WordDiffPart && other.kind == kind && other.text == text;

  @override
  int get hashCode => Object.hash(kind, text);

  @override
  String toString() => '${kind.name}:"$text"';
}

/// Past this many words a side, the whole text is shown as replaced: the
/// table below is words × words.
const kWordDiffMostWords = 1500;

final _token = RegExp(r'\s+|[^\s]+');

/// What changed between [before] and [after], word by word, with the white
/// space kept so the parts joined give back each text: `same` and `removed`
/// parts are [before], `same` and `added` parts are [after].
List<WordDiffPart> wordDiff(String before, String after) {
  if (before == after) {
    return before.isEmpty
        ? const []
        : [WordDiffPart(WordDiffKind.same, before)];
  }
  final a = [for (final m in _token.allMatches(before)) m.group(0)!];
  final b = [for (final m in _token.allMatches(after)) m.group(0)!];
  if (a.length > kWordDiffMostWords || b.length > kWordDiffMostWords) {
    return [
      if (before.isNotEmpty) WordDiffPart(WordDiffKind.removed, before),
      if (after.isNotEmpty) WordDiffPart(WordDiffKind.added, after),
    ];
  }
  // Longest common run of words, filled from the end so the walk below
  // reads forwards.
  final width = b.length + 1;
  final table = List<int>.filled((a.length + 1) * width, 0);
  for (var i = a.length - 1; i >= 0; i--) {
    for (var j = b.length - 1; j >= 0; j--) {
      table[i * width + j] = a[i] == b[j]
          ? table[(i + 1) * width + j + 1] + 1
          : (table[(i + 1) * width + j] >= table[i * width + j + 1]
                ? table[(i + 1) * width + j]
                : table[i * width + j + 1]);
    }
  }
  final parts = <WordDiffPart>[];
  void add(WordDiffKind kind, String text) {
    if (parts.isNotEmpty && parts.last.kind == kind) {
      parts[parts.length - 1] = WordDiffPart(kind, parts.last.text + text);
    } else {
      parts.add(WordDiffPart(kind, text));
    }
  }

  var i = 0, j = 0;
  while (i < a.length && j < b.length) {
    if (a[i] == b[j]) {
      add(WordDiffKind.same, a[i]);
      i++;
      j++;
    } else if (table[(i + 1) * width + j] >= table[i * width + j + 1]) {
      add(WordDiffKind.removed, a[i++]);
    } else {
      add(WordDiffKind.added, b[j++]);
    }
  }
  while (i < a.length) {
    add(WordDiffKind.removed, a[i++]);
  }
  while (j < b.length) {
    add(WordDiffKind.added, b[j++]);
  }
  return parts;
}
