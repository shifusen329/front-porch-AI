// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/material.dart';

import 'package:front_porch_ai/services/chat/chat.dart'
    show SceneLine, SceneSheet, sceneLineText;
import 'package:front_porch_ai/ui/theme/app_colors.dart';

/// Sidebar Scene rows: the scene sheet as the next reply will be written
/// from it, one line each, with a cross to take a line off.
///
/// The lines are a model's reading of the chat, and a wrong one steers
/// every reply after it until the story happens to correct it. Striking it
/// out here is the way to put that right. Purely presentational: the parent
/// owns the write.
class SceneRow extends StatelessWidget {
  final SceneSheet sheet;

  /// Take [line] off the sheet, or with null every line.
  final void Function(SceneLine? line)? onRemove;

  const SceneRow({super.key, required this.sheet, this.onRemove});

  @override
  Widget build(BuildContext context) {
    if (sheet.isEmpty) return const SizedBox.shrink();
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
            if (onRemove != null)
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
        for (var i = 0; i < sheet.lines.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Container(
              padding: const EdgeInsets.only(
                left: 8,
                right: 4,
                top: 3,
                bottom: 3,
              ),
              decoration: BoxDecoration(
                color: amber.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: amber.withValues(alpha: 0.30)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      sceneLineText(sheet.lines[i]),
                      key: ValueKey('scene-line-$i'),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                  ),
                  if (onRemove != null)
                    InkWell(
                      key: ValueKey('scene-remove-$i'),
                      onTap: () => onRemove!(sheet.lines[i]),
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
          ),
      ],
    );
  }
}
