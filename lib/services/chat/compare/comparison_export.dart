// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Comparisons turned into training files. Pure Dart: the app's Export
// button and tools/export_comparisons.dart both call this.
//
// Three files, one JSON object per line:
//   pairs.jsonl        prompt / chosen / rejected, for a preference pass
//   corrections.jsonl  a reply, the user's correction and why, for a pass
//                      that teaches critique and revision
//   held_out.jsonl     the pairs from the chats kept out of training
//
// `prompt`, `chosen` and `rejected` are lists of chat messages, the shape
// the Hugging Face preference trainer documents for conversations.

import 'dart:convert';

import 'package:front_porch_ai/services/chat/compare/comparison_reasons.dart';
import 'package:front_porch_ai/services/chat/compare/comparison_record.dart';

const kComparisonPairsFile = 'pairs.jsonl';
const kComparisonCorrectionsFile = 'corrections.jsonl';
const kComparisonHeldOutFile = 'held_out.jsonl';

class ComparisonExportOptions {
  const ComparisonExportOptions({
    this.withThinking = false,
    this.fixedBeatsOther = false,
  });

  /// Put each reply's reasoning in front of it, inside think tags. Off by
  /// default: preferring a reply is not preferring its reasoning, and a
  /// corrected reply has no reasoning of its own.
  final bool withThinking;

  /// Also say a corrected reply beats the reply that was not corrected.
  /// Off by default: the user compared the correction with its original,
  /// not with the other one.
  final bool fixedBeatsOther;
}

class ComparisonExport {
  const ComparisonExport({required this.files, required this.counts});

  /// File name to contents.
  final Map<String, String> files;

  /// What went where and what was left out, for the user to read.
  final Map<String, int> counts;
}

Map<String, Object?> _said(String text) => {
  'role': 'assistant',
  'content': text,
};

String _reply(ComparisonCandidate c, ComparisonExportOptions o) =>
    o.withThinking && c.thinking.isNotEmpty
    ? '<think>\n${c.thinking}\n</think>\n\n${c.visible}'
    : c.visible;

/// Builds the three files from [records]. A record whose decision a later
/// one amends is dropped in favour of the later one.
ComparisonExport exportComparisons(
  Iterable<ComparisonRecord> records, {
  ComparisonExportOptions options = const ComparisonExportOptions(),
}) {
  final all = records.toList();
  final amended = {for (final r in all) ?r.amends};
  final pairs = <String>[];
  final heldOut = <String>[];
  final corrections = <String>[];
  final counts = <String, int>{
    'comparisons': 0,
    'pairs': 0,
    'held_out_pairs': 0,
    'corrections': 0,
    'ties': 0,
    'both_bad': 0,
    'abandoned': 0,
    'different_requests': 0,
    'identical_replies': 0,
  };
  void count(String key) => counts[key] = counts[key]! + 1;

  for (final r in all) {
    if (amended.contains(r.id)) continue;
    count('comparisons');
    switch (r.outcome) {
      case ComparisonOutcome.tie:
        count('ties');
        continue;
      case ComparisonOutcome.bothBad:
        count('both_bad');
        continue;
      case ComparisonOutcome.abandoned:
        count('abandoned');
        continue;
      case ComparisonOutcome.chose:
      case ComparisonOutcome.fixed:
        break;
    }
    final chosen = r.chosen;
    if (chosen == null) continue;
    // A preference pair needs one prompt both replies answer.
    if (!r.sameRequest) {
      count('different_requests');
      continue;
    }
    final prompt = r.requestBody['messages'];
    if (prompt is! List || prompt.isEmpty) continue;
    final picked = r.candidates[chosen];
    final other = r.candidates[1 - chosen];

    void pair(String kind, String better, String worse) {
      if (better.trim() == worse.trim()) {
        count('identical_replies');
        return;
      }
      final line = jsonEncode({
        'id': r.id,
        'kind': kind,
        'strength': r.strong ? 'strong' : 'slight',
        'prompt': prompt,
        'chosen': [_said(better)],
        'rejected': [_said(worse)],
        'model': r.model,
        'reasons': r.reasons,
      });
      if (r.heldOut) {
        heldOut.add(line);
        count('held_out_pairs');
      } else {
        pairs.add(line);
        count('pairs');
      }
    }

    if (r.outcome == ComparisonOutcome.chose) {
      pair('preference', _reply(picked, options), _reply(other, options));
      continue;
    }
    final corrected = r.corrected;
    if (corrected == null || corrected.trim().isEmpty) continue;
    // The correction keeps the original's reasoning when reasoning is
    // asked for: it is the only reasoning that led to this reply.
    final fixedText = options.withThinking && picked.thinking.isNotEmpty
        ? '<think>\n${picked.thinking}\n</think>\n\n${corrected.trim()}'
        : corrected.trim();
    pair('correction', fixedText, _reply(picked, options));
    if (options.fixedBeatsOther) {
      pair('correction_over_other', fixedText, _reply(other, options));
    }
    corrections.add(
      jsonEncode({
        'id': r.id,
        'split': r.heldOut ? 'held_out' : 'train',
        'prompt': prompt,
        'original': picked.visible,
        'corrected': corrected.trim(),
        'slips': [
          for (final s in r.slips)
            if (s.candidate == chosen)
              {
                'reason': s.reason,
                'fact': s.fact,
                'principle': comparisonReasonById(s.reason)?.principle,
              },
        ],
        'reasons': [
          for (final id in r.reasons)
            {'id': id, 'principle': comparisonReasonById(id)?.principle},
        ],
        'reasons_v': r.reasonsVersion,
        'note': r.note,
        'model': r.model,
      }),
    );
    count('corrections');
  }

  String lines(List<String> rows) => rows.isEmpty ? '' : '${rows.join('\n')}\n';
  return ComparisonExport(
    files: {
      kComparisonPairsFile: lines(pairs),
      kComparisonCorrectionsFile: lines(corrections),
      kComparisonHeldOutFile: lines(heldOut),
    },
    counts: counts,
  );
}
