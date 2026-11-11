// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

// What the message box shows for an Impersonate reply.
//
// The model is asked for the user's next message and, when the user typed a
// start, to begin with those words (`impersonateInstruction`). What comes
// back can still open with the user's own `Name:` label, restates the typed
// start, or runs on into a character's line. [impersonateShownText] turns
// the raw reply into the text for the box: the typed start once, then only
// what the model added to it.

import 'package:front_porch_ai/services/chat/impersonate_prompt.dart';

/// The text for the message box, and whether the reply ends there (a
/// character's line or a stop string began).
typedef ImpersonateView = ({String text, bool cut});

/// `Name:` at the very start of a reply, with any `*`/`_` around the name
/// and the spaces after it. Null for a blank name.
RegExp? _ownLabel(String name) {
  final n = name.trim();
  if (n.isEmpty) return null;
  return RegExp(
    '[*_]{0,3}${RegExp.escape(n)}[*_]{0,3}[ \\t]*:'
    r'(?:[*_]{1,3}(?=\s|$))?[ \t]*',
    caseSensitive: false,
  );
}

/// `Name:` at the start of any line. Null for a blank name.
RegExp? _lineLabel(String name) {
  final n = name.trim();
  if (n.isEmpty) return null;
  return RegExp(
    '^[ \\t]*[*_]{0,3}${RegExp.escape(n)}[*_]{0,3}[ \\t]*:',
    caseSensitive: false,
    multiLine: true,
  );
}

/// True while [reply] is no more than the beginning of `Name:`.
bool _mayBecomeLabel(String reply, String name) {
  final seen = reply.replaceAll(RegExp('[*_]'), '').toLowerCase();
  return '${name.trim().toLowerCase()}:'.startsWith(seen);
}

/// [s] reduced to what counts when comparing a restated start: lower case,
/// no spaces, `*` or `_`, and plain quotes, dashes and dots. `ends[i]` is the
/// index in [s] just past the character that gave `chars[i]`.
({List<String> chars, List<int> ends}) _fold(String s) {
  final chars = <String>[];
  final ends = <int>[];
  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    final plain = switch (c) {
      '“' || '”' => '"',
      '‘' || '’' => "'",
      '—' || '–' => '-',
      '…' => '...',
      _ => c.toLowerCase(),
    };
    if (plain.trim().isEmpty || plain == '*' || plain == '_') continue;
    for (var k = 0; k < plain.length; k++) {
      chars.add(plain[k]);
      ends.add(i + 1);
    }
  }
  return (chars: chars, ends: ends);
}

/// Where [reply]'s restatement of [typed] ends: an index into [reply], -1
/// when [reply] does not restate it, or null while [reply] is still partway
/// through restating it.
int? _restatedEnd(String reply, String typed) {
  if (typed.isEmpty) return -1;
  if (reply.startsWith(typed)) return typed.length;
  final want = _fold(typed).chars;
  if (want.isEmpty) return -1;
  final got = _fold(reply);
  final shared = got.chars.length < want.length
      ? got.chars.length
      : want.length;
  for (var i = 0; i < shared; i++) {
    if (got.chars[i] != want[i]) return -1;
  }
  return got.chars.length < want.length ? null : got.ends[want.length - 1];
}

/// [typed] then [rest], when the model did not restate [typed]: one space
/// between them unless either side already separates them.
String _join(String typed, String rest) {
  if (rest.isEmpty) return typed;
  final last = typed[typed.length - 1];
  final first = rest[0];
  final open =
      last.trim().isEmpty ||
      '([-—–“‘'.contains(last) ||
      (last == '"' && '"'.allMatches(typed).length.isOdd) ||
      (last == '*' && '*'.allMatches(typed).length.isOdd);
  final close = first.trim().isEmpty || ',.!?;:\'’'.contains(first);
  return open || close ? '$typed$rest' : '$typed $rest';
}

/// The message box text for [raw], the model's reply so far (thinking
/// already removed), after a press that began with [typed] in the box.
///
/// In order: the user's own `Name:` label at the start of the reply goes;
/// the reply's restatement of [typed] goes (compared without case, spaces,
/// `*`, `_`, or quote and dash styles), so the box shows [typed] once; what
/// is left is cut at a line starting with one of [characterNames] or at the
/// first of [stops]. [typed] itself is never changed or cut.
///
/// While the reply could still turn out to be a label or a restatement,
/// the box holds at [typed]. Pass [done] once the reply has ended, so text
/// that was being held is settled.
ImpersonateView impersonateShownText({
  required String raw,
  required String typed,
  required String userName,
  required List<String> characterNames,
  List<String> stops = const [],
  bool done = false,
}) {
  final started = typed.trim().isNotEmpty;
  var reply = raw.trimLeft();

  final own = _ownLabel(userName);
  if (own != null) {
    final label = own.matchAsPrefix(reply);
    if (label != null) {
      reply = reply.substring(label.end);
    } else if (!done && _mayBecomeLabel(reply, userName)) {
      return (text: typed, cut: false);
    }
  }

  var rest = reply;
  var restated = false;
  if (started) {
    final core = typed.trim();
    final labelled = own?.matchAsPrefix(core);
    int? end = -1;
    for (final want in [
      core,
      if (labelled != null) core.substring(labelled.end),
    ]) {
      end = _restatedEnd(reply, want);
      if (end != -1) break;
    }
    if (end == null) {
      if (!done) return (text: typed, cut: false);
      rest = '';
      restated = true;
    } else if (end >= 0) {
      rest = reply.substring(end);
      restated = true;
    }
  }

  // The text after a typed start begins mid-line, so a name there is not a
  // new speaker's line.
  final midLine = typed.isNotEmpty && !typed.endsWith('\n');
  var cutAt = rest.length;
  for (final name in characterNames) {
    final line = _lineLabel(name);
    if (line == null) continue;
    for (final m in line.allMatches(rest)) {
      if (m.start == 0 && midLine) continue;
      if (m.start < cutAt) cutAt = m.start;
      break;
    }
  }
  var cut = cutAt < rest.length;
  if (cut) rest = rest.substring(0, cutAt).trimRight();
  final stopped = trimAtFirstStop(rest, stops);
  if (stopped != rest) {
    rest = stopped;
    cut = true;
  }

  if (!started) return (text: '$typed$rest', cut: cut);
  if (!restated) return (text: _join(typed, rest), cut: cut);
  final spaced = typed[typed.length - 1].trim().isEmpty;
  return (text: '$typed${spaced ? rest.trimLeft() : rest}', cut: cut);
}
