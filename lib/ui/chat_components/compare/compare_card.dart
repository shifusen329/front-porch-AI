// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/material.dart';

import 'package:front_porch_ai/models/models.dart';
import 'package:front_porch_ai/services/chat/chat.dart';
import 'package:front_porch_ai/ui/theme/app_colors.dart';

import 'compare_fix_dialog.dart';
import 'compare_notes.dart';
import 'compare_pane.dart';

/// Below this width the two replies are stacked.
const kCompareSideBySide = 640.0;

/// Compare mode's card: the two replies a turn wrote, for the user to
/// prefer one, fix one, or turn both down (CompareDesk). It sits under the
/// last message while the turn waits, and draws nothing otherwise.
class CompareCard extends StatefulWidget {
  const CompareCard({super.key, required this.desk, this.character});

  final CompareDesk desk;
  final CharacterCard? character;

  @override
  State<CompareCard> createState() => _CompareCardState();
}

class _CompareCardState extends State<CompareCard> {
  final _note = TextEditingController();
  final _reasons = <String>{};
  final _slips = <ComparisonSlip>[];
  bool _whyOpen = false;

  /// The comparison the notes above belong to.
  PendingComparison? _about;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  // A new pair starts with nothing ticked, and is brought into view.
  void _startOver(PendingComparison pending) {
    _about = pending;
    _note.clear();
    _reasons.clear();
    _slips.clear();
    _whyOpen = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 200),
      );
    });
  }

  void _decide(
    ComparisonOutcome outcome, {
    int? chosen,
    bool strong = false,
    String? corrected,
  }) {
    widget.desk.decide(
      ComparisonDecision(
        outcome: outcome,
        chosen: chosen,
        strong: strong,
        corrected: corrected,
        slips: List.of(_slips),
        reasons: _reasons.toList(),
        note: _note.text.trim(),
      ),
    );
  }

  Future<void> _fix(PendingComparison pending, int candidate) async {
    final fixed = await showCompareFixDialog(
      context,
      original: pending.drafts[candidate].visible,
    );
    if (fixed == null) return;
    _decide(ComparisonOutcome.fixed, chosen: candidate, corrected: fixed);
  }

  Future<void> _slip(PendingComparison pending, int candidate) async {
    final slip = await showCompareSlipDialog(
      context,
      candidate: candidate,
      facts: pending.facts,
    );
    if (slip == null || !mounted) return;
    setState(() => _slips.add(slip));
  }

  Widget _pane(PendingComparison pending, int candidate, String label) =>
      ComparePane(
        label: label,
        draft: pending.drafts[candidate],
        ready: pending.ready,
        character: widget.character,
        slips: [
          for (final slip in _slips)
            if (slip.candidate == candidate) slip,
        ],
        onPrefer: ({required strong}) =>
            _decide(ComparisonOutcome.chose, chosen: candidate, strong: strong),
        onFix: () => _fix(pending, candidate),
        onSlip: () => _slip(pending, candidate),
        onRemoveSlip: (slip) => setState(() => _slips.remove(slip)),
      );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.desk,
      builder: (context, _) {
        final pending = widget.desk.pending;
        if (pending == null) {
          _about = null;
          return const SizedBox.shrink();
        }
        if (!identical(pending, _about)) _startOver(pending);
        final faint = AppColors.textSecondary(context);
        final first = pending.order[0];
        final second = pending.order[1];
        final same = pending.identical;
        return Container(
          key: const ValueKey('compare-card'),
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.surfaceContainerOf(context),
            border: Border.all(
              color: AppColors.porchAmberOf(context).withValues(alpha: 0.5),
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.compare_arrows,
                    size: 18,
                    color: AppColors.porchAmberOf(context),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      !pending.ready
                          ? 'Writing two replies…'
                          : same
                          ? 'Both replies came out the same'
                          : pending.round > 1
                          ? 'Two more replies: which is better?'
                          : 'Two replies: which is better?',
                      key: const ValueKey('compare-title'),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (same)
                _pane(pending, first, '1')
              else
                LayoutBuilder(
                  builder: (context, constraints) {
                    final one = _pane(pending, first, '1');
                    final two = _pane(pending, second, '2');
                    return constraints.maxWidth >= kCompareSideBySide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: one),
                              const SizedBox(width: 12),
                              Expanded(child: two),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [one, const SizedBox(height: 12), two],
                          );
                  },
                ),
              const SizedBox(height: 8),
              CompareWhy(
                open: _whyOpen,
                onToggle: () => setState(() => _whyOpen = !_whyOpen),
                reasons: _reasons,
                onReason: (id, on) =>
                    setState(() => on ? _reasons.add(id) : _reasons.remove(id)),
                note: _note,
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (!same)
                    OutlinedButton(
                      key: const ValueKey('compare-tie'),
                      onPressed: pending.ready
                          ? () => _decide(ComparisonOutcome.tie)
                          : null,
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text('No real difference'),
                    ),
                  OutlinedButton(
                    key: const ValueKey('compare-both-bad'),
                    onPressed: pending.ready
                        ? () => _decide(ComparisonOutcome.bothBad)
                        : null,
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    child: Text(same ? 'Write two more' : 'Both bad, two more'),
                  ),
                  Text(
                    'Stop ends the turn without a choice.',
                    style: TextStyle(fontSize: 11.5, color: faint),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
