// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/material.dart';

import 'package:front_porch_ai/services/chat/chat.dart';
import 'package:front_porch_ai/ui/theme/app_colors.dart';
import 'package:front_porch_ai/ui/widgets/widgets.dart';

/// The optional "why": reasons to tick and a note. Collapsed until wanted.
class CompareWhy extends StatelessWidget {
  const CompareWhy({
    super.key,
    required this.open,
    required this.onToggle,
    required this.reasons,
    required this.onReason,
    required this.note,
  });

  final bool open;
  final VoidCallback onToggle;
  final Set<String> reasons;
  final void Function(String id, bool on) onReason;
  final TextEditingController note;

  @override
  Widget build(BuildContext context) {
    final faint = AppColors.textSecondary(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          key: const ValueKey('compare-why'),
          onTap: onToggle,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  open ? Icons.expand_more : Icons.chevron_right,
                  size: 18,
                  color: faint,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    reasons.isEmpty && note.text.trim().isEmpty
                        ? 'Say why (optional)'
                        : 'Why: ${reasons.length} ticked'
                              '${note.text.trim().isEmpty ? '' : ', with a note'}',
                    style: TextStyle(fontSize: 12.5, color: faint),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (open) ...[
          for (final group in ComparisonReasonGroup.values) ...[
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 4),
              child: Text(
                group.label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: faint,
                ),
              ),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final reason in kComparisonReasons)
                  if (reason.group == group)
                    FilterChip(
                      key: ValueKey('compare-reason-${reason.id}'),
                      label: Text(reason.label),
                      tooltip: reason.principle,
                      selected: reasons.contains(reason.id),
                      onSelected: (on) => onReason(reason.id, on),
                      visualDensity: VisualDensity.compact,
                      selectedColor: AppColors.formAccentOf(
                        context,
                      ).withValues(alpha: 0.25),
                    ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('compare-note'),
            controller: note,
            minLines: 1,
            maxLines: 3,
            style: const TextStyle(fontSize: 13),
            decoration: const InputDecoration(
              isDense: true,
              hintText: 'A note on what was wrong or what you liked',
            ),
          ),
        ],
      ],
    );
  }
}

/// Asks which settled fact a reply broke. Null when closed without one.
Future<ComparisonSlip?> showCompareSlipDialog(
  BuildContext context, {
  required int candidate,
  required List<String> facts,
}) => showWarmDialogOf<ComparisonSlip>(
  context,
  builder: (_) => _SlipDialog(candidate: candidate, facts: facts),
);

class _SlipDialog extends StatefulWidget {
  const _SlipDialog({required this.candidate, required this.facts});

  final int candidate;
  final List<String> facts;

  @override
  State<_SlipDialog> createState() => _SlipDialogState();
}

class _SlipDialogState extends State<_SlipDialog> {
  final _fact = TextEditingController();
  String _reason = kComparisonSlipReasons.first.id;

  @override
  void dispose() {
    _fact.dispose();
    super.dispose();
  }

  void _save() {
    final fact = _fact.text.trim();
    if (fact.isEmpty) return;
    Navigator.of(context).pop(
      ComparisonSlip(candidate: widget.candidate, reason: _reason, fact: fact),
    );
  }

  @override
  Widget build(BuildContext context) {
    final faint = AppColors.textSecondary(context);
    return WarmDialog(
      title: 'What did it break?',
      icon: Icons.report_gmailerrorred_outlined,
      accent: AppColors.porchAmberOf(context),
      width: 460,
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Name the fact the reply got wrong, as it should have been.',
              style: TextStyle(fontSize: 13, color: faint),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final reason in kComparisonSlipReasons)
                  ChoiceChip(
                    key: ValueKey('compare-slip-${reason.id}'),
                    label: Text(reason.label),
                    selected: _reason == reason.id,
                    onSelected: (_) => setState(() => _reason = reason.id),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            if (widget.facts.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'As the scene stood:',
                style: TextStyle(fontSize: 12, color: faint),
              ),
              const SizedBox(height: 4),
              for (final (i, fact) in widget.facts.indexed)
                InkWell(
                  key: ValueKey('compare-fact-$i'),
                  onTap: () => setState(() => _fact.text = fact),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      '• $fact',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('compare-slip-fact'),
              controller: _fact,
              minLines: 1,
              maxLines: 3,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _save(),
              decoration: const InputDecoration(
                isDense: true,
                hintText: 'The door is locked',
              ),
            ),
          ],
        ),
      ),
      actions: [
        warmDialogCancel(context),
        warmDialogConfirm(
          context,
          key: const ValueKey('compare-slip-save'),
          label: 'Mark',
          onPressed: _fact.text.trim().isEmpty ? null : _save,
        ),
      ],
    );
  }
}
