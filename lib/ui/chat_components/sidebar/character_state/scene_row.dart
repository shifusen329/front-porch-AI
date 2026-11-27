// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/material.dart';

import 'package:front_porch_ai/services/chat/chat.dart'
    show SceneLine, SceneSheet, sceneLineText;
import 'package:front_porch_ai/ui/theme/app_colors.dart';

/// Sidebar Scene rows: what the next reply will be told about the scene,
/// one line each, with a cross to take a line off.
///
/// Drawn whenever the scene sheet is switched on, an empty sheet included:
/// drawn only when it held a line, the block was missing most of the time
/// and nothing showed that the feature was on at all.
///
/// The lines are a model's reading of the chat, and a wrong one steers
/// every reply after it until the story happens to correct it. Striking it
/// out here is the way to put that right. Purely presentational: the parent
/// owns the write.
class SceneRow extends StatelessWidget {
  final SceneSheet sheet;

  /// People another record (Pockets) shows as undressed. The prompt says so
  /// alongside the sheet's lines, so they are shown here too; they are not
  /// the sheet's to remove.
  final List<String> nothingOn;

  /// Take [line] off the sheet, or with null every line.
  final void Function(SceneLine? line)? onRemove;

  const SceneRow({
    super.key,
    required this.sheet,
    this.nothingOn = const [],
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final amber = AppColors.porchAmberOf(context);
    return Column(
      key: const ValueKey('scene-row'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Scene',
                style: TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
            if (onRemove != null && !sheet.isEmpty)
              InkWell(
                key: const ValueKey('scene-clear'),
                onTap: () => onRemove!(null),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  child: Text(
                    'Clear',
                    style: TextStyle(fontSize: 10.5, color: amber),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        if (sheet.isEmpty && nothingOn.isEmpty)
          Text(
            'Nothing noted yet. Lines appear as replies show how people are '
            'placed, what they have on, and how doors and lights stand.',
            key: const ValueKey('scene-empty'),
            style: TextStyle(
              fontSize: 10.5,
              color: AppColors.textTertiary(context),
            ),
          ),
        for (var i = 0; i < sheet.lines.length; i++)
          _line(
            context,
            sceneLineText(sheet.lines[i]),
            textKey: ValueKey('scene-line-$i'),
            remove: onRemove == null
                ? null
                : (
                    key: ValueKey('scene-remove-$i'),
                    onTap: () => onRemove!(sheet.lines[i]),
                  ),
          ),
        for (final name in nothingOn)
          _line(context, '$name has nothing on (from Pockets)', dimmed: true),
      ],
    );
  }

  Widget _line(
    BuildContext context,
    String text, {
    Key? textKey,
    bool dimmed = false,
    ({Key key, VoidCallback onTap})? remove,
  }) {
    final amber = AppColors.porchAmberOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Container(
        padding: const EdgeInsets.only(left: 8, right: 4, top: 3, bottom: 3),
        decoration: BoxDecoration(
          color: amber.withValues(alpha: dimmed ? 0.04 : 0.10),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: amber.withValues(alpha: dimmed ? 0.15 : 0.30),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                key: textKey,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  color: dimmed
                      ? AppColors.textSecondary(context)
                      : AppColors.textPrimary(context),
                ),
              ),
            ),
            if (remove != null)
              InkWell(
                key: remove.key,
                onTap: remove.onTap,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Icon(
                    Icons.close,
                    size: 11,
                    color: AppColors.textTertiary(context),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
