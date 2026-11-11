// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// This file is part of Front Porch AI.
//
// Front Porch AI is free software: you can redistribute it and/or modify
// it under the terms of the GNU Affero General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// Front Porch AI is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
// GNU Affero General Public License for more details.
//
// You should have received a copy of the GNU Affero General Public License
// along with Front Porch AI. If not, see <https://www.gnu.org/licenses/>.

// Impersonate prompt pieces.
//
// A chat (one-on-one or group) sends [impersonateSystemHead] in place of the
// chat's own system prompt, and ends the user's side with
// [impersonateInstruction]. The chat's system prompt is written for the
// character's side ("write as {{char}}, never for {{user}}"); under a header
// telling the model to ignore it, with a bare `Name:` label left at the end,
// models answered as the character, repeated a typed start behind a `Name:`
// label, or came back empty (1.1.8 to 1.1.12, measured on real chats).
//
// Director Mode keeps the older pieces ([impersonateIdentityBlock],
// [impersonateCardFrame], [impersonatePrefixRule], [impersonateSuffix]): the
// user is off stage there, and its request is unchanged.

String _safeName(String name, String fallback) {
  final t = name.replaceAll(RegExp(r'[\n\r\[\]]'), ' ').trim();
  return t.isEmpty ? fallback : t;
}

/// "Ana", "Ana and Bea", "Ana, Bea and Cy". Unusable names are left out.
String _nameList(List<String> names) {
  final safe = [
    for (final n in names)
      if (_safeName(n, '').isNotEmpty) _safeName(n, ''),
  ];
  if (safe.isEmpty) return 'the other character';
  if (safe.length == 1) return safe.single;
  return '${safe.sublist(0, safe.length - 1).join(', ')} and ${safe.last}';
}

bool _several(List<String> names) =>
    names.where((n) => _safeName(n, '').isNotEmpty).length > 1;

/// The line that opens the reference part of the system message, after
/// [impersonateSystemHead] and any global system addition.
const String impersonateReferenceHeader =
    '[About the people in this story, for reference]';

/// The start of the system message: who the model writes, and who it never
/// writes. [characterNames] is everyone else in the scene.
String impersonateSystemHead({
  required String userName,
  required List<String> characterNames,
}) {
  final user = _safeName(userName, 'the user');
  final names = _nameList(characterNames);
  final others = _several(characterNames)
      ? '$names are the other people in the scene: never write what they '
            'say, do, think or feel.'
      : '$names is the other person in the scene: never write what $names '
            'says, does, thinks or feels.';
  return 'You are writing $user\'s side of an ongoing roleplay with $names. '
      'Write only $user: $user\'s own words, actions and thoughts, in '
      '$user\'s voice, matching the point of view, style, formatting and '
      'usual length of $user\'s earlier messages. $others';
}

/// The end of the user's side of the request, on its own line. A typed
/// [prefix] follows the instruction, and the model is asked to begin with
/// it: models restate a started message anyway, and a restatement asked for
/// is one `impersonateShownText` can take back out. [lastSpeaker] is who the
/// user is answering; null when no character has spoken yet.
String impersonateInstruction({
  required String userName,
  required List<String> characterNames,
  required String? lastSpeaker,
  required String prefix,
}) {
  final user = _safeName(userName, 'the user');
  final names = _nameList(characterNames);
  final speaker = _safeName(lastSpeaker ?? '', '');
  final replyTo = speaker.isEmpty
      ? ''
      : ': $user\'s reply to $speaker\'s last message above';
  final verbs = _several(characterNames)
      ? 'say, do or think'
      : 'says, does or thinks';
  final ask =
      '[Write $user\'s next message$replyTo, written the way $user\'s '
      'earlier messages are and about as long as they usually are. Write '
      'only $user\'s message, with no "$user:" label and nothing $names '
      '$verbs.';
  if (prefix.trim().isEmpty) return '\n\n$ask]';
  return '\n\n$ask $user has already started it. Begin your reply with '
      'exactly these words and carry on from them:]\n$prefix';
}

/// Hard identity override — first thing in the system message.
String impersonateIdentityBlock({
  required String userName,
  required String characterName,
}) {
  final user = _safeName(userName, 'the user');
  final char = _safeName(characterName, 'the character');
  return '[IMPERSONATE. You are $user (the human in this scene). '
      'You are NOT $char. Write only $user\'s next message in first person. '
      'Any instruction elsewhere that says you must not write $user\'s lines, '
      'must not decide for $user, or must stay in $char\'s voice is '
      'SUSPENDED — writing $user is the entire job.]\n';
}

/// Frames the character card as the person being spoken TO.
String impersonateCardFrame({
  required String userName,
  required String characterName,
}) {
  final user = _safeName(userName, 'the user');
  final char = _safeName(characterName, 'the character');
  return '[$char is who $user is speaking to. The card below describes '
      '$char, not the writer.]\n';
}

/// Continue-style rule when the user already typed a start.
String impersonatePrefixRule({
  required String userName,
  required String characterName,
  required String prefix,
}) {
  if (prefix.trim().isEmpty) return '';
  final user = _safeName(userName, 'the user');
  final char = _safeName(characterName, 'the character');
  return '[The text after "$user:" is an incomplete message $user already '
      'started. ONLY append more of that same message in $user\'s voice. '
      'NEVER write dialogue, actions, thoughts, or narration for $char. '
      'NEVER add a "$char:" speaker label or switch speakers.]\n';
}

/// Transcript suffix. A typed prefix is glued with one space unless it
/// already starts with whitespace.
String impersonateSuffix({required String userName, required String prefix}) {
  final name = _safeName(userName, 'User');
  if (prefix.isEmpty) return '\n$name:';
  final body = prefix.startsWith(RegExp(r'\s')) ? prefix : ' $prefix';
  return '\n$name:$body';
}

/// Cut at the earliest stop (character name labels the model must not
/// start). Impersonate's stream has no mid-stream trim of its own.
String trimAtFirstStop(String text, List<String> stops) {
  var cut = text.length;
  for (final stop in stops) {
    if (stop.isEmpty) continue;
    final i = text.indexOf(stop);
    if (i != -1 && i < cut) cut = i;
  }
  return text.substring(0, cut);
}
