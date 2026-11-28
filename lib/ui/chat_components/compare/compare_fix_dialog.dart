// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/material.dart';

import 'package:front_porch_ai/ui/theme/app_colors.dart';
import 'package:front_porch_ai/ui/theme/status_colors.dart';
import 'package:front_porch_ai/ui/widgets/widgets.dart';
import 'package:front_porch_ai/utils/word_diff.dart';

/// Lets the user correct a reply. The corrected text, or null when closed
/// or left unchanged.
Future<String?> showCompareFixDialog(
  BuildContext context, {
  required String original,
}) => showWarmDialogOf<String>(
  context,
  builder: (_) => _FixDialog(original: original),
);

class _FixDialog extends StatefulWidget {
  const _FixDialog({required this.original});

  final String original;

  @override
  State<_FixDialog> createState() => _FixDialogState();
}

class _FixDialogState extends State<_FixDialog> {
  late final _text = TextEditingController(text: widget.original);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _changed =>
      _text.text.trim().isNotEmpty && _text.text.trim() != widget.original;

  void _save() {
    if (_changed) Navigator.of(context).pop(_text.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final faint = AppColors.textSecondary(context);
    final ink = AppColors.textPrimary(context);
    final parts = wordDiff(widget.original, _text.text.trim());
    return WarmDialog(
      title: 'Fix this reply',
      icon: Icons.edit_note,
      accent: AppColors.porchAmberOf(context),
      width: 720,
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Change only what is wrong. A small fix teaches the model '
              'what broke; a rewrite teaches it your style instead.',
              style: TextStyle(fontSize: 13, color: faint),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('compare-fix-field'),
              controller: _text,
              autofocus: true,
              minLines: 4,
              maxLines: 12,
              onChanged: (_) => setState(() {}),
              style: TextStyle(fontSize: 14, color: ink),
              decoration: const InputDecoration(isDense: true),
            ),
            const SizedBox(height: 12),
            Text(
              _changed ? 'What you changed' : 'Nothing changed yet',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: faint,
              ),
            ),
            if (_changed) ...[
              const SizedBox(height: 6),
              Text.rich(
                key: const ValueKey('compare-fix-diff'),
                TextSpan(
                  children: [
                    for (final part in parts)
                      TextSpan(
                        text: part.text,
                        style: switch (part.kind) {
                          WordDiffKind.same => TextStyle(color: faint),
                          WordDiffKind.added => TextStyle(
                            color: StatusColors.successOf(context),
                            fontWeight: FontWeight.w600,
                          ),
                          WordDiffKind.removed => TextStyle(
                            color: StatusColors.dangerOf(context),
                            decoration: TextDecoration.lineThrough,
                          ),
                        },
                      ),
                  ],
                ),
                style: const TextStyle(fontSize: 13, height: 1.35),
              ),
            ],
          ],
        ),
      ),
      actions: [
        warmDialogCancel(context),
        warmDialogConfirm(
          context,
          key: const ValueKey('compare-fix-save'),
          label: 'Use my version',
          onPressed: _changed ? _save : null,
        ),
      ],
    );
  }
}
