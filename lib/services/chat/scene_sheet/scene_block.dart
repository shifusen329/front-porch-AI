// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// The scene sheet as the reply prompt carries it. Stated as fact and never
// as an order: the sheet can be one message behind, and the notes it sits
// among already say the conversation wins where they disagree. Pure Dart
// (see scene_lines.dart).
//
// The wording is measured (tools/consistency_harness.dart --steer). Measure
// again before changing it.

import 'package:front_porch_ai/services/chat/scene_sheet/scene_lines.dart';

/// The block's ceiling, whatever the sheet holds.
const kSceneBlockMaxChars = 900;

/// One line as it reads, in the prompt and in the sidebar.
String sceneLineText(SceneLine line) => switch (line.kind) {
  SceneKind.wearing =>
    line.state.toLowerCase() == 'nothing'
        ? '${line.who} has nothing on'
        : '${line.who} has on: ${line.state}',
  SceneKind.arrangement || SceneKind.thing => '${line.who}: ${line.state}',
};

/// Empty when there is nothing to say. [nothingOn] names people another
/// record (Pockets) shows as undressed.
String buildSceneBlock(
  SceneSheet sheet, {
  Iterable<String> nothingOn = const [],
}) {
  final lines = [
    for (final line in sheet.lines) sceneLineText(line),
    for (final name in nothingOn) '$name has nothing on',
  ];
  if (lines.isEmpty) return '';
  final block =
      '[The scene as the last reply left it:\n'
      '${lines.map((l) => '- $l.').join('\n')}\n'
      'These were true when that reply ended. The newest message, below, '
      'comes after them: where it changes one of them, go by the message. '
      'Everything it does not touch still holds.]';
  return block.length <= kSceneBlockMaxChars
      ? block
      : '${block.substring(0, kSceneBlockMaxChars)}…]';
}
