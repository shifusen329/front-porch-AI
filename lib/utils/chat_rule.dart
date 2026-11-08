// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

/// A `---` line: three or more hyphens alone on their line. A message draws
/// it as a horizontal line, and the story clock's judge reads it as a scene
/// break where time passed. The phone web app's twin is
/// `web_ui/src/components/chatMarkdown.tsx`; keep the two the same.
final chatRuleLine = RegExp(r'^[ \t]*-{3,}[ \t\r]*$', multiLine: true);

/// What a `---` line says about the time that passed, from the message's
/// `time_passed` chip: "3 hr later", "Next morning". Null when there is
/// nothing to say: no chip yet, or the same moment.
String? chatRuleLabel(String? timePassed) {
  final passed = timePassed?.trim() ?? '';
  if (passed.isEmpty || passed == 'same moment') return null;
  return RegExp(r'^\d').hasMatch(passed) ? '$passed later' : passed;
}
