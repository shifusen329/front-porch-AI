// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/material.dart';

import 'selectable_bubble_body.dart';

/// A message's `---` line: a line across it, and how much time passed under
/// it when the story clock knows ([label]). [ink] is the message's own text
/// colour, so the line reads on any bubble.
class ChatRuleLine extends StatelessWidget {
  const ChatRuleLine({
    super.key,
    required this.ink,
    this.label,
    this.style,
    required this.textScaler,
  });

  final Color ink;
  final String? label;
  final TextStyle? style;
  final TextScaler textScaler;

  @override
  Widget build(BuildContext context) {
    final label = this.label;
    return Unselectable(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          children: [
            Divider(
              height: 1,
              thickness: 1,
              color: ink.withValues(alpha: 0.35),
            ),
            if (label != null) ...[
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                textScaler: textScaler,
                style: style?.copyWith(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                  color: ink.withValues(alpha: 0.7),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
