// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/material.dart';

import 'package:front_porch_ai/models/models.dart';
import 'package:front_porch_ai/services/chat/chat.dart';
import 'package:front_porch_ai/ui/chat_components/bubbles/live_thought_body.dart';
import 'package:front_porch_ai/ui/chat_components/bubbles/styled_chat_message.dart';
import 'package:front_porch_ai/ui/theme/app_colors.dart';
import 'package:front_porch_ai/ui/theme/chat_colors.dart';
import 'package:front_porch_ai/ui/theme/status_colors.dart';

/// One of the two replies in a comparison: its text as the chat would show
/// it, its thinking folded away, the slips marked on it, and the buttons
/// that prefer or fix it.
class ComparePane extends StatefulWidget {
  const ComparePane({
    super.key,
    required this.label,
    required this.draft,
    required this.ready,
    required this.character,
    required this.slips,
    required this.onPrefer,
    required this.onFix,
    required this.onSlip,
    required this.onRemoveSlip,
  });

  /// "1" or "2", by where it is shown.
  final String label;
  final CompareDraft draft;

  /// Both replies are whole: the buttons work.
  final bool ready;
  final CharacterCard? character;
  final List<ComparisonSlip> slips;
  final void Function({required bool strong}) onPrefer;
  final VoidCallback onFix;
  final VoidCallback onSlip;
  final void Function(ComparisonSlip slip) onRemoveSlip;

  @override
  State<ComparePane> createState() => _ComparePaneState();
}

class _ComparePaneState extends State<ComparePane> {
  bool _thoughtOpen = false;

  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    final faint = AppColors.textSecondary(context);
    final thinking = draft.thinking;
    final visible = draft.visible;
    final usable = widget.ready && !draft.failed;
    final id = widget.label;
    return Container(
      key: ValueKey('compare-pane-$id'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.cardOf(context),
        border: Border.all(color: AppColors.borderOf(context)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Reply $id',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.porchAmberOf(context),
                ),
              ),
              const Spacer(),
              if (!draft.done)
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: faint,
                  ),
                ),
            ],
          ),
          if (thinking.isNotEmpty) ...[
            const SizedBox(height: 6),
            InkWell(
              key: ValueKey('compare-thought-$id'),
              onTap: () => setState(() => _thoughtOpen = !_thoughtOpen),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _thoughtOpen ? Icons.expand_more : Icons.chevron_right,
                    size: 16,
                    color: ChatColors.thoughtInkOf(context),
                  ),
                  const SizedBox(width: 2),
                  Flexible(
                    child: Text(
                      draft.thinkMs > 0
                          ? 'Thought for ${(draft.thinkMs / 1000).ceil()} s'
                          : 'Thinking…',
                      style: TextStyle(
                        fontSize: 12,
                        color: ChatColors.thoughtInkOf(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_thoughtOpen)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: ChatColors.thoughtPanelOf(context),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: LiveThoughtBody(
                  text: thinking,
                  followLatest: !draft.done,
                ),
              ),
          ],
          const SizedBox(height: 8),
          if (draft.failed)
            Text(
              draft.ended == 'cancelled'
                  ? 'This reply was stopped.'
                  : 'This reply could not be written.',
              key: ValueKey('compare-failed-$id'),
              style: TextStyle(
                fontSize: 13,
                color: StatusColors.dangerOf(context),
              ),
            )
          else if (visible.isEmpty)
            Text(
              draft.done ? 'Nothing was written.' : 'Writing…',
              style: TextStyle(fontSize: 13, color: faint),
            )
          else
            SelectionArea(
              child: StyledChatMessage(
                text: visible,
                isUser: false,
                character: widget.character,
                onPage: true,
              ),
            ),
          for (final slip in widget.slips)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: InputChip(
                label: Text(
                  'Slip: ${slip.fact}',
                  overflow: TextOverflow.ellipsis,
                ),
                visualDensity: VisualDensity.compact,
                onDeleted: () => widget.onRemoveSlip(slip),
              ),
            ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton(
                key: ValueKey('compare-prefer-$id'),
                onPressed: usable ? () => widget.onPrefer(strong: false) : null,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.formAccentOf(context),
                  foregroundColor: AppColors.onAccentOf(context),
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Prefer'),
              ),
              OutlinedButton(
                key: ValueKey('compare-prefer-strong-$id'),
                onPressed: usable ? () => widget.onPrefer(strong: true) : null,
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Much better'),
              ),
              TextButton(
                key: ValueKey('compare-fix-$id'),
                onPressed: usable ? widget.onFix : null,
                child: const Text('Fix it'),
              ),
              TextButton(
                key: ValueKey('compare-slip-$id'),
                onPressed: usable ? widget.onSlip : null,
                child: const Text('Mark a slip'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
